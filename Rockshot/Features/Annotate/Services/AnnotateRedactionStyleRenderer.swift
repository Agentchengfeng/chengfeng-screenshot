//
//  AnnotateRedactionStyleRenderer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、CoreGraphics；仅采样遮挡框外围环带像素，彻底丢弃框内原始像素。
 * [OUTPUT]: 提供 AnnotateRedactionStyleRenderer（磨砂骨架屏胶囊条 skeleton 与不可逆实心胶囊遮挡 secureRedact）。
 * [POS]: 现代隐私脱敏渲染器。由 AnnotateBlurEffectRenderer / AnnotateBlurCacheManager / AnnotationRenderer 统一调度，
 *        预览与导出走完全一致的 CoreGraphics 管线，且对被遮挡字符执行 100% 不可逆像素擦除。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics

nonisolated enum AnnotateRedactionStyleRenderer {
  struct SampledSurface: Equatable, Sendable {
    var red: CGFloat
    var green: CGFloat
    var blue: CGFloat

    static let lightDefault = SampledSurface(red: 0.96, green: 0.965, blue: 0.975)

    var luminance: CGFloat {
      func linear(_ c: CGFloat) -> CGFloat {
        c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
      }
      return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    var isLight: Bool {
      luminance >= 0.45
    }

    var cgColor: CGColor {
      CGColor(srgbRed: red, green: green, blue: blue, alpha: 1)
    }

    func shifted(toward target: SampledSurface, fraction: CGFloat) -> SampledSurface {
      let t = min(max(fraction, 0), 1)
      return SampledSurface(
        red: red + (target.red - red) * t,
        green: green + (target.green - green) * t,
        blue: blue + (target.blue - blue) * t
      )
    }
  }

  // MARK: - Public Entry Points

  static func drawSkeletonRegion(
    in context: CGContext,
    sourceImage: NSImage,
    sourceRegion: CGRect,
    destRegion: CGRect,
    controlValue: CGFloat
  ) {
    let cgImage = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
    let surface = cgImage.map {
      sampleSurroundingSurface(cgImage: $0, sourceSize: sourceImage.size, sourceRegion: sourceRegion)
    } ?? .lightDefault
    renderSkeleton(in: context, destRegion: destRegion, surface: surface, controlValue: controlValue)
  }

  static func drawSkeletonRegion(
    in context: CGContext,
    sourceCGImage: CGImage,
    sourceSize: CGSize,
    sourceRegion: CGRect,
    destRegion: CGRect,
    controlValue: CGFloat
  ) {
    let surface = sampleSurroundingSurface(cgImage: sourceCGImage, sourceSize: sourceSize, sourceRegion: sourceRegion)
    renderSkeleton(in: context, destRegion: destRegion, surface: surface, controlValue: controlValue)
  }

  static func drawSecureRedactRegion(
    in context: CGContext,
    sourceImage: NSImage,
    sourceRegion: CGRect,
    destRegion: CGRect,
    controlValue: CGFloat
  ) {
    let cgImage = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil)
    let surface = cgImage.map {
      sampleSurroundingSurface(cgImage: $0, sourceSize: sourceImage.size, sourceRegion: sourceRegion)
    } ?? .lightDefault
    renderSecureRedact(in: context, destRegion: destRegion, surface: surface, controlValue: controlValue)
  }

  static func drawSecureRedactRegion(
    in context: CGContext,
    sourceCGImage: CGImage,
    sourceSize: CGSize,
    sourceRegion: CGRect,
    destRegion: CGRect,
    controlValue: CGFloat
  ) {
    let surface = sampleSurroundingSurface(cgImage: sourceCGImage, sourceSize: sourceSize, sourceRegion: sourceRegion)
    renderSecureRedact(in: context, destRegion: destRegion, surface: surface, controlValue: controlValue)
  }

  // MARK: - Irreversible CoreGraphics Drawing

  static func renderSkeleton(
    in context: CGContext,
    destRegion: CGRect,
    surface: SampledSurface,
    controlValue: CGFloat
  ) {
    let rect = destRegion.standardized
    guard rect.width > 0, rect.height > 0 else { return }

    let normalizedControl = min(max(controlValue, 1), 20)
    let contrastBoost = (normalizedControl - 1) / 19 * 0.06

    // Palette derived strictly from surrounding surface luminance & hue (zero interior leakage).
    let containerSurface: SampledSurface
    let boneSurface: SampledSurface
    let specularAlpha: CGFloat
    let rimAlpha: CGFloat

    if surface.isLight {
      let coolAnchor = SampledSurface(red: 0.42, green: 0.45, blue: 0.52)
      containerSurface = surface.shifted(toward: coolAnchor, fraction: 0.13 + contrastBoost)
      boneSurface = surface.shifted(toward: coolAnchor, fraction: 0.25 + contrastBoost)
      specularAlpha = 0.62
      rimAlpha = 0.08
    } else {
      let elevatedAnchor = SampledSurface(red: 0.88, green: 0.90, blue: 0.95)
      containerSurface = surface.shifted(toward: elevatedAnchor, fraction: 0.14 + contrastBoost)
      boneSurface = surface.shifted(toward: elevatedAnchor, fraction: 0.27 + contrastBoost)
      specularAlpha = 0.18
      rimAlpha = 0.14
    }

    context.saveGState()
    defer { context.restoreGState() }
    context.clip(to: rect)

    // 1. Opaque surface plate irreversibly destroys 100% of underlying pixels (including corners).
    context.setFillColor(surface.cgColor)
    context.fill(rect)

    // 2. Outer frosted skeleton capsule / card.
    let outerRadius = min(max(4, min(rect.width, rect.height) * 0.36), 12)
    let containerPath = CGPath(
      roundedRect: rect,
      cornerWidth: outerRadius,
      cornerHeight: outerRadius,
      transform: nil
    )
    context.addPath(containerPath)
    context.setFillColor(containerSurface.cgColor)
    context.fillPath()

    // Subtle frosted top sheen inside the capsule.
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let sheenColors = [
      CGColor(srgbRed: 1, green: 1, blue: 1, alpha: specularAlpha * 0.32),
      CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0),
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0, 1]) {
      context.saveGState()
      context.addPath(containerPath)
      context.clip()
      context.drawLinearGradient(
        gradient,
        start: CGPoint(x: rect.midX, y: rect.maxY),
        end: CGPoint(x: rect.midX, y: rect.minY),
        options: []
      )
      context.restoreGState()
    }

    // 3. Clean UI mockup skeleton bone bar(s) inside the frosted container.
    drawSkeletonBones(in: rect, outerRadius: outerRadius, boneColor: boneSurface.cgColor, context: context)

    // 4. Crisp 0.5pt concentric border.
    let rimInset: CGFloat = 0.5
    let rimRect = rect.insetBy(dx: rimInset, dy: rimInset)
    if rimRect.width > 1, rimRect.height > 1 {
      let rimRadius = min(max(0, outerRadius - rimInset), min(rimRect.width, rimRect.height) / 2)
      let rimPath = CGPath(roundedRect: rimRect, cornerWidth: rimRadius, cornerHeight: rimRadius, transform: nil)
      context.addPath(rimPath)
      context.setStrokeColor(
        surface.isLight
          ? CGColor(gray: 0, alpha: rimAlpha)
          : CGColor(gray: 1, alpha: rimAlpha)
      )
      context.setLineWidth(0.5)
      context.strokePath()
    }
  }

  private static func drawSkeletonBones(
    in rect: CGRect,
    outerRadius: CGFloat,
    boneColor: CGColor,
    context: CGContext
  ) {
    guard rect.width >= 14, rect.height >= 8 else { return }
    let horizontalInset = min(max(5, rect.height * 0.28), rect.width * 0.16)
    let availableWidth = max(4, rect.width - horizontalInset * 2)

    context.saveGState()
    context.setFillColor(boneColor)

    if rect.height <= 38 {
      // Single-line pill: primary bone bar + optional compact trailing chip on wide fields.
      let barHeight = min(max(3.5, rect.height * 0.36), 10)
      let barY = rect.midY - barHeight / 2
      let barRadius = barHeight / 2
      if availableWidth >= 72 {
        let primaryWidth = availableWidth * 0.66
        let secondaryWidth = availableWidth * 0.20
        let gap = availableWidth * 0.06
        let first = CGRect(x: rect.minX + horizontalInset, y: barY, width: primaryWidth, height: barHeight)
        let second = CGRect(x: first.maxX + gap, y: barY, width: secondaryWidth, height: barHeight)
        context.addPath(CGPath(roundedRect: first, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil))
        context.addPath(CGPath(roundedRect: second, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil))
      } else {
        let single = CGRect(x: rect.minX + horizontalInset, y: barY, width: availableWidth * 0.82, height: barHeight)
        context.addPath(CGPath(roundedRect: single, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil))
      }
      context.fillPath()
    } else {
      // Multi-line block: 2–4 clean UI skeleton rows.
      let verticalInset = min(max(7, outerRadius * 0.7), rect.height * 0.2)
      let innerHeight = max(8, rect.height - verticalInset * 2)
      let rowCount = min(max(Int((innerHeight / 15).rounded(.down)), 2), 4)
      let barHeight = min(max(5, innerHeight / CGFloat(rowCount * 2)), 9)
      let step = rowCount > 1 ? (innerHeight - barHeight) / CGFloat(rowCount - 1) : 0
      let widthFractions: [CGFloat] = [0.86, 0.70, 0.78, 0.54]
      let barRadius = barHeight / 2

      for row in 0 ..< rowCount {
        // CoreGraphics Y grows upward, so top row sits near maxY.
        let y = rect.maxY - verticalInset - barHeight - CGFloat(row) * step
        let width = availableWidth * widthFractions[row % widthFractions.count]
        let barRect = CGRect(x: rect.minX + horizontalInset, y: y, width: width, height: barHeight)
        context.addPath(CGPath(roundedRect: barRect, cornerWidth: barRadius, cornerHeight: barRadius, transform: nil))
      }
      context.fillPath()
    }

    context.restoreGState()
  }

  static func renderSecureRedact(
    in context: CGContext,
    destRegion: CGRect,
    surface: SampledSurface,
    controlValue: CGFloat
  ) {
    let rect = destRegion.standardized
    guard rect.width > 0, rect.height > 0 else { return }

    let normalizedControl = min(max(controlValue, 1), 20)
    let radiusFactor = 0.26 + (normalizedControl - 1) / 19 * 0.22

    context.saveGState()
    defer { context.restoreGState() }
    context.clip(to: rect)

    // 1. Erase underlying pixels completely using surrounding surface color.
    context.setFillColor(surface.cgColor)
    context.fill(rect)

    // 2. Solid opaque editorial redaction pill.
    let pillRadius = min(max(3, min(rect.width, rect.height) * radiusFactor), 12)
    let pillPath = CGPath(roundedRect: rect, cornerWidth: pillRadius, cornerHeight: pillRadius, transform: nil)
    let fill = surface.isLight
      ? CGColor(srgbRed: 0.10, green: 0.11, blue: 0.14, alpha: 1)
      : CGColor(srgbRed: 0.15, green: 0.17, blue: 0.21, alpha: 1)
    context.addPath(pillPath)
    context.setFillColor(fill)
    context.fillPath()

    // 3. Subtle 0.5pt rim so dark-on-dark pills remain cleanly delineated.
    let rimInset: CGFloat = 0.5
    let rimRect = rect.insetBy(dx: rimInset, dy: rimInset)
    if rimRect.width > 1, rimRect.height > 1 {
      let rimRadius = min(max(0, pillRadius - rimInset), min(rimRect.width, rimRect.height) / 2)
      context.addPath(CGPath(roundedRect: rimRect, cornerWidth: rimRadius, cornerHeight: rimRadius, transform: nil))
      context.setStrokeColor(CGColor(gray: 1, alpha: surface.isLight ? 0.10 : 0.20))
      context.setLineWidth(0.5)
      context.strokePath()
    }
  }

  // MARK: - Perimeter-Only Surface Sampling (Zero Interior Pixel Access)

  static func sampleSurroundingSurface(
    cgImage: CGImage,
    sourceSize: CGSize,
    sourceRegion: CGRect
  ) -> SampledSurface {
    guard sourceSize.width > 0, sourceSize.height > 0,
          cgImage.width > 0, cgImage.height > 0 else {
      return .lightDefault
    }

    let scaleX = CGFloat(cgImage.width) / sourceSize.width
    let scaleY = CGFloat(cgImage.height) / sourceSize.height
    let clamped = sourceRegion.standardized.intersection(CGRect(origin: .zero, size: sourceSize))
    guard !clamped.isNull, clamped.width > 0, clamped.height > 0 else {
      return .lightDefault
    }

    // Annotate bottom-left → CGImage top-left pixels.
    let innerPx = CGRect(
      x: floor(clamped.minX * scaleX),
      y: floor((sourceSize.height - clamped.maxY) * scaleY),
      width: max(1, ceil(clamped.width * scaleX)),
      height: max(1, ceil(clamped.height * scaleY))
    )
    let ringPad = max(3, min(10, ceil(min(innerPx.width, innerPx.height) * 0.25)))
    let imageBoundsPx = CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
    let outerPx = innerPx.insetBy(dx: -ringPad, dy: -ringPad).intersection(imageBoundsPx).integral
    guard !outerPx.isNull, outerPx.width >= 2, outerPx.height >= 2,
          let cropped = cgImage.cropping(to: outerPx) else {
      return .lightDefault
    }

    let maxDim: CGFloat = 96
    let factor = min(1, maxDim / max(outerPx.width, outerPx.height))
    let w = max(2, Int((outerPx.width * factor).rounded()))
    let h = max(2, Int((outerPx.height * factor).rounded()))
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let ctx = CGContext(
              data: ptr.baseAddress,
              width: w,
              height: h,
              bitsPerComponent: 8,
              bytesPerRow: w * 4,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
      ctx.interpolationQuality = .low
      ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard ok else { return .lightDefault }

    let innerMinX = Int(((innerPx.minX - outerPx.minX) * factor).rounded(.down))
    let innerMaxX = Int(((innerPx.maxX - outerPx.minX) * factor).rounded(.up))
    let innerMinY = Int(((innerPx.minY - outerPx.minY) * factor).rounded(.down))
    let innerMaxY = Int(((innerPx.maxY - outerPx.minY) * factor).rounded(.up))

    var reds: [CGFloat] = []
    var greens: [CGFloat] = []
    var blues: [CGFloat] = []
    reds.reserveCapacity(w * 4 + h * 4)
    greens.reserveCapacity(w * 4 + h * 4)
    blues.reserveCapacity(w * 4 + h * 4)

    for y in 0 ..< h {
      for x in 0 ..< w {
        let isInterior = x >= innerMinX && x < innerMaxX && y >= innerMinY && y < innerMaxY
        if isInterior { continue }
        let idx = (y * w + x) * 4
        let alpha = CGFloat(bytes[idx + 3]) / 255
        guard alpha > 0.1 else { continue }
        reds.append(CGFloat(bytes[idx]) / 255)
        greens.append(CGFloat(bytes[idx + 1]) / 255)
        blues.append(CGFloat(bytes[idx + 2]) / 255)
      }
    }

    guard !reds.isEmpty else { return .lightDefault }
    return SampledSurface(
      red: median(reds),
      green: median(greens),
      blue: median(blues)
    )
  }

  private static func median(_ values: [CGFloat]) -> CGFloat {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }
}
