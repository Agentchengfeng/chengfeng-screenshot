//
//  VideoEditorFrameInsetHelper.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、CoreGraphics、CoreImage、CoreVideo，以及 VideoEditorExportLayout、RGBAColor、CanvasFrameStyle、AnnotateCanvasFrameRenderer、AnnotateOuterCorner。
 * [OUTPUT]: 提供 VideoEditorFrameInsetHelper：inset 范围与裁剪排版、视频帧四边主色快速采样、以及 CoreImage 导出用的卡片遮罩/阴影/边框/外框圆角渲染辅助。
 * [POS]: VideoEditor/Services 的纯函数几何与像素辅助层，供 Live Preview（ZoomableVideoPlayerSection）、状态采样（VideoEditorState）与导出合成器（ZoomCompositor）共用，保证所见即所得。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation

nonisolated enum VideoEditorFrameInsetHelper {
  static let insetRange: ClosedRange<CGFloat> = 0 ... 120
  static let maximumSampleCountPerEdge = 256
  static let supportedFrameStyles: [CanvasFrameStyle] = [.none, .hairline, .glass]

  struct FrameLayout: Equatable, Sendable {
    let cardRect: CGRect
    let videoContentRect: CGRect
    let clampedInset: CGFloat
  }

  static func clampInset(_ value: CGFloat) -> CGFloat {
    guard value.isFinite else { return 0 }
    return min(max(value, insetRange.lowerBound), insetRange.upperBound)
  }

  static func sanitizedFrameStyle(_ style: CanvasFrameStyle) -> CanvasFrameStyle {
    supportedFrameStyles.contains(style) ? style : .none
  }

  /// Computes the inner `videoContentRect` inside `cardRect` while preserving `sourceSize` aspect ratio.
  static func layout(cardRect: CGRect, sourceSize: CGSize, inset: CGFloat) -> FrameLayout {
    let normalizedCard = cardRect.standardized
    let requested = clampInset(inset)
    guard requested > 0.0001,
          normalizedCard.width > 2,
          normalizedCard.height > 2,
          sourceSize.width > 0,
          sourceSize.height > 0
    else {
      return FrameLayout(cardRect: normalizedCard, videoContentRect: normalizedCard, clampedInset: 0)
    }

    let maxInset = max(0, min(normalizedCard.width, normalizedCard.height) * 0.45)
    let clampedInset = min(requested, maxInset)
    let innerBounds = normalizedCard.insetBy(dx: clampedInset, dy: clampedInset)
    guard innerBounds.width >= 2, innerBounds.height >= 2 else {
      return FrameLayout(cardRect: normalizedCard, videoContentRect: normalizedCard, clampedInset: 0)
    }

    let fitted = VideoEditorExportLayout.aspectFitRect(sourceSize: sourceSize, in: innerBounds.size)
    let contentRect = CGRect(
      x: innerBounds.minX + fitted.minX,
      y: innerBounds.minY + fitted.minY,
      width: fitted.width,
      height: fitted.height
    )
    return FrameLayout(cardRect: normalizedCard, videoContentRect: contentRect, clampedInset: clampedInset)
  }

  // MARK: - Perimeter Edge Color Sampling

  static func dominantEdgeColor(nsImage: NSImage) -> RGBAColor? {
    guard let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      return nil
    }
    return dominantEdgeColor(cgImage: cgImage)
  }

  /// Samples the four perimeter edges of a `CGImage` and returns the dominant quantized edge color.
  static func dominantEdgeColor(cgImage: CGImage) -> RGBAColor? {
    let width = cgImage.width
    let height = cgImage.height
    guard width > 0, height > 0 else { return nil }

    let bytesPerRow = width * 4
    var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
      guard let base = raw.baseAddress,
            let ctx = CGContext(
              data: base,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: bytesPerRow,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
      else { return false }
      ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard ok else { return nil }

    return bytes.withUnsafeBufferPointer { buffer in
      guard let base = buffer.baseAddress else { return nil }
      return samplePerimeter(
        width: width,
        height: height,
        region: (minX: 0, maxX: width - 1, minY: 0, maxY: height - 1),
        bytesPerRow: bytesPerRow,
        isBGRA: false,
        baseAddress: base
      )
    }
  }

  /// Fast perimeter sampling directly on a `32BGRA` `CVPixelBuffer` (zero copy).
  /// `cropRect` is expressed in Core Image bottom-left pixel coordinates if zoomed.
  static func dominantEdgeColor(pixelBuffer: CVPixelBuffer, cropRect: CGRect? = nil) -> RGBAColor? {
    let width = CVPixelBufferGetWidth(pixelBuffer)
    let height = CVPixelBufferGetHeight(pixelBuffer)
    guard width > 0, height > 0 else { return nil }

    let pixelFormat = CVPixelBufferGetPixelFormatType(pixelBuffer)
    guard pixelFormat == kCVPixelFormatType_32BGRA, !CVPixelBufferIsPlanar(pixelBuffer) else {
      let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
      let targetRect = cropRect?.intersection(ciImage.extent) ?? ciImage.extent
      guard !targetRect.isEmpty else { return nil }
      let context = CIContext(options: [.useSoftwareRenderer: false])
      guard let cgImage = context.createCGImage(ciImage, from: targetRect) else { return nil }
      return dominantEdgeColor(cgImage: cgImage)
    }

    CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }

    guard let rawBase = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
    let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
    let base = rawBase.assumingMemoryBound(to: UInt8.self)

    let region: (minX: Int, maxX: Int, minY: Int, maxY: Int)
    if let cropRect {
      let clamped = cropRect.standardized.intersection(CGRect(x: 0, y: 0, width: width, height: height))
      guard clamped.width >= 1, clamped.height >= 1 else {
        region = (0, width - 1, 0, height - 1)
        return samplePerimeter(
          width: width,
          height: height,
          region: region,
          bytesPerRow: bytesPerRow,
          isBGRA: true,
          baseAddress: base
        )
      }
      let minX = max(0, min(width - 1, Int(floor(clamped.minX))))
      let maxX = max(minX, min(width - 1, Int(ceil(clamped.maxX)) - 1))
      // Convert Core Image bottom-left Y to top-down pixel buffer row indices.
      let topRow = max(0, min(height - 1, height - Int(ceil(clamped.maxY))))
      let bottomRow = max(topRow, min(height - 1, height - 1 - Int(floor(clamped.minY))))
      region = (minX, maxX, topRow, bottomRow)
    } else {
      region = (0, width - 1, 0, height - 1)
    }

    return samplePerimeter(
      width: width,
      height: height,
      region: region,
      bytesPerRow: bytesPerRow,
      isBGRA: true,
      baseAddress: base
    )
  }

  private static func samplePerimeter(
    width: Int,
    height: Int,
    region: (minX: Int, maxX: Int, minY: Int, maxY: Int),
    bytesPerRow: Int,
    isBGRA: Bool,
    baseAddress: UnsafePointer<UInt8>
  ) -> RGBAColor? {
    let spanW = max(1, region.maxX - region.minX + 1)
    let spanH = max(1, region.maxY - region.minY + 1)
    let stepX = max(1, spanW / maximumSampleCountPerEdge)
    let stepY = max(1, spanH / maximumSampleCountPerEdge)

    var buckets: [UInt32: (count: Int, rSum: Int, gSum: Int, bSum: Int, aSum: Int)] = [:]
    buckets.reserveCapacity(32)

    @inline(__always)
    func addPixel(x: Int, y: Int) {
      guard x >= 0, x < width, y >= 0, y < height else { return }
      let offset = y * bytesPerRow + x * 4
      let b0 = baseAddress[offset]
      let b1 = baseAddress[offset + 1]
      let b2 = baseAddress[offset + 2]
      let a = baseAddress[offset + 3]
      guard a >= 8 else { return }
      let r = isBGRA ? b2 : b0
      let g = b1
      let b = isBGRA ? b0 : b2

      let key = (UInt32(r >> 3) << 15) | (UInt32(g >> 3) << 10) | (UInt32(b >> 3) << 5) | UInt32(a >> 3)
      var entry = buckets[key] ?? (0, 0, 0, 0, 0)
      entry.count += 1
      entry.rSum += Int(r)
      entry.gSum += Int(g)
      entry.bSum += Int(b)
      entry.aSum += Int(a)
      buckets[key] = entry
    }

    var x = region.minX
    while x <= region.maxX {
      addPixel(x: x, y: region.minY)
      if region.maxY != region.minY {
        addPixel(x: x, y: region.maxY)
      }
      x += stepX
    }
    if (region.maxX - region.minX) % stepX != 0 {
      addPixel(x: region.maxX, y: region.minY)
      if region.maxY != region.minY {
        addPixel(x: region.maxX, y: region.maxY)
      }
    }

    if region.maxY - region.minY >= 2 {
      var y = region.minY + 1
      while y <= region.maxY - 1 {
        addPixel(x: region.minX, y: y)
        if region.maxX != region.minX {
          addPixel(x: region.maxX, y: y)
        }
        y += stepY
      }
    }

    guard let best = buckets.values.max(by: { $0.count < $1.count }), best.count > 0 else {
      return nil
    }
    let avgA = Double(best.aSum) / Double(best.count) / 255.0
    guard avgA > 0 else { return RGBAColor(red: 0, green: 0, blue: 0, alpha: 1) }
    let r = min(max(Double(best.rSum) / Double(best.count) / 255.0 / avgA, 0), 1)
    let g = min(max(Double(best.gSum) / Double(best.count) / 255.0 / avgA, 0), 1)
    let b = min(max(Double(best.bSum) / Double(best.count) / 255.0 / avgA, 0), 1)
    return RGBAColor(red: r, green: g, blue: b, alpha: 1)
  }

  // MARK: - CoreImage / CoreGraphics Rendering Parity Helpers

  /// Resolves corner radius scaled to `cardRect` relative to `canvasSize`, clamped to half the short edge.
  static func resolvedCardCornerRadius(
    cornerRadius: CGFloat,
    cardRect: CGRect,
    canvasSize: CGSize
  ) -> CGFloat {
    guard cornerRadius > 0, cardRect.width > 0, cardRect.height > 0,
          canvasSize.width > 0, canvasSize.height > 0
    else { return 0 }
    let scale = min(cardRect.width, cardRect.height) / min(canvasSize.width, canvasSize.height)
    let maxRadius = min(cardRect.width, cardRect.height) / 2
    return min(cornerRadius * scale, maxRadius)
  }

  static func roundedRectMask(size: CGSize, rect: CGRect, cornerRadius: CGFloat) -> CIImage? {
    let w = Int(size.width.rounded())
    let h = Int(size.height.rounded())
    guard w > 0, h > 0 else { return nil }
    guard let cgContext = CGContext(
      data: nil,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let clamped = min(max(cornerRadius, 0), min(rect.width, rect.height) / 2)
    cgContext.setFillColor(CGColor.white)
    cgContext.addPath(CGPath(roundedRect: rect, cornerWidth: clamped, cornerHeight: clamped, transform: nil))
    cgContext.fillPath()
    return cgContext.makeImage().map { CIImage(cgImage: $0) }
  }

  static func applyMask(_ mask: CIImage, to image: CIImage, extent: CGRect) -> CIImage {
    guard let blendFilter = CIFilter(name: "CIBlendWithAlphaMask") else { return image }
    let clear = CIImage(color: .clear).cropped(to: extent)
    blendFilter.setValue(image.cropped(to: extent), forKey: kCIInputImageKey)
    blendFilter.setValue(clear, forKey: kCIInputBackgroundImageKey)
    blendFilter.setValue(mask, forKey: kCIInputMaskImageKey)
    return (blendFilter.outputImage ?? image).cropped(to: extent)
  }

  static func cardShadowImage(
    canvasSize: CGSize,
    cardRect: CGRect,
    cornerRadius: CGFloat,
    intensity: CGFloat,
    frameStyle: CanvasFrameStyle
  ) -> CIImage? {
    let opacity = min(max(intensity, 0), 1)
    guard opacity > 0.001, cardRect.width > 0, cardRect.height > 0 else { return nil }
    let w = Int(canvasSize.width.rounded())
    let h = Int(canvasSize.height.rounded())
    guard w > 0, h > 0 else { return nil }

    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: nil,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: w * 4,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let silhouette = sanitizedFrameStyle(frameStyle).windowRect(for: cardRect)
    let shadowRadius = sanitizedFrameStyle(frameStyle).resolvedWindowCornerRadius(
      baseCornerRadius: cornerRadius,
      imageSize: cardRect.size
    )
    let clamped = min(max(shadowRadius, 0), min(silhouette.width, silhouette.height) / 2)
    let path = CGPath(roundedRect: silhouette, cornerWidth: clamped, cornerHeight: clamped, transform: nil)

    // Clip out the card interior so shadow never darkens translucent edges, matching AnnotateExporter.
    let outerClip = CGMutablePath()
    outerClip.addRect(CGRect(origin: .zero, size: canvasSize))
    outerClip.addPath(path)
    ctx.saveGState()
    ctx.addPath(outerClip)
    ctx.clip(using: .evenOdd)

    let blur = opacity * 32
    let offsetY = -(opacity * 10)
    ctx.setShadow(
      offset: CGSize(width: 0, height: offsetY),
      blur: blur,
      color: CGColor(gray: 0, alpha: Double(opacity) * 0.5)
    )
    ctx.addPath(path)
    ctx.setFillColor(CGColor(gray: 0, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    return ctx.makeImage().map { CIImage(cgImage: $0) }
  }

  static func frameLayerImage(
    style: CanvasFrameStyle,
    cardRect: CGRect,
    canvasSize: CGSize,
    cornerRadius: CGFloat,
    isOverlay: Bool
  ) -> CIImage? {
    let resolvedStyle = sanitizedFrameStyle(style)
    guard resolvedStyle != .none else { return nil }
    if !isOverlay && resolvedStyle == .hairline { return nil }

    let w = Int(canvasSize.width.rounded())
    let h = Int(canvasSize.height.rounded())
    guard w > 0, h > 0 else { return nil }

    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: nil,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: w * 4,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    if isOverlay {
      AnnotateCanvasFrameRenderer.drawOverlay(resolvedStyle, imageRect: cardRect, cornerRadius: cornerRadius, in: ctx)
    } else {
      AnnotateCanvasFrameRenderer.drawUnderlay(resolvedStyle, imageRect: cardRect, cornerRadius: cornerRadius, in: ctx)
    }
    return ctx.makeImage().map { CIImage(cgImage: $0) }
  }

  static func outerCornerMask(size: CGSize, radius: CGFloat) -> CIImage? {
    let resolved = min(max(radius, 0), AnnotateOuterCorner.maximum)
    guard resolved > 0 else { return nil }
    return roundedRectMask(size: size, rect: CGRect(origin: .zero, size: size), cornerRadius: resolved)
  }
}

/// Per-compositor cache for invariant card masks, shadows, frame chrome, and edge-color hysteresis.
nonisolated final class VideoEditorCompositorFrameCache {
  private var cornerMaskKey: String?
  private var cornerMask: CIImage?
  private var shadowKey: String?
  private var shadowImage: CIImage?
  private var frameUnderlayKey: String?
  private var frameUnderlay: CIImage?
  private var frameOverlayKey: String?
  private var frameOverlay: CIImage?
  private var outerMaskKey: String?
  private var outerMask: CIImage?
  private var lastSampledEdgeColor: RGBAColor?

  func resolvedEdgeColor(from buffer: CVPixelBuffer, cropRect: CGRect?) -> RGBAColor {
    if let sampled = VideoEditorFrameInsetHelper.dominantEdgeColor(pixelBuffer: buffer, cropRect: cropRect) {
      if let previous = lastSampledEdgeColor,
         abs(previous.red - sampled.red) < 0.025,
         abs(previous.green - sampled.green) < 0.025,
         abs(previous.blue - sampled.blue) < 0.025 {
        return previous
      }
      lastSampledEdgeColor = sampled
      return sampled
    }
    return lastSampledEdgeColor ?? RGBAColor(red: 0, green: 0, blue: 0, alpha: 1)
  }

  func compositeCardAndBackdrop(
    cardContent: CIImage,
    sourceBuffer: CVPixelBuffer,
    sampledCropRect: CGRect?,
    fittedCardRect: CGRect,
    insetLayout: VideoEditorFrameInsetHelper.FrameLayout,
    renderSize: CGSize,
    paddedRenderSize: CGSize,
    padding: CGFloat,
    hasBackground: Bool,
    hasCardEffects: Bool,
    cornerRadius: CGFloat,
    outerCornerRadius: CGFloat,
    shadowIntensity: CGFloat,
    frameStyle: CanvasFrameStyle,
    backgroundProvider: () -> CIImage
  ) -> CIImage {
    var card = cardContent
    if insetLayout.clampedInset > 0 {
      let edgeColor = resolvedEdgeColor(from: sourceBuffer, cropRect: sampledCropRect)
      let matteColor = CIColor(red: edgeColor.red, green: edgeColor.green, blue: edgeColor.blue, alpha: 1.0)
      let matte = CIImage(color: matteColor).cropped(to: fittedCardRect)
      card = card.composited(over: matte).cropped(to: CGRect(origin: .zero, size: renderSize))
    }

    let resolvedCorner = VideoEditorFrameInsetHelper.resolvedCardCornerRadius(
      cornerRadius: cornerRadius,
      cardRect: fittedCardRect,
      canvasSize: renderSize
    )
    if hasCardEffects, resolvedCorner > 0,
       let mask = cachedCornerMask(size: renderSize, rect: fittedCardRect, cornerRadius: resolvedCorner) {
      card = VideoEditorFrameInsetHelper.applyMask(
        mask,
        to: card,
        extent: CGRect(origin: .zero, size: renderSize)
      )
    }

    let paddedCardRect = fittedCardRect.offsetBy(dx: padding, dy: padding)
    if hasBackground {
      let translatedCard = card.transformed(by: CGAffineTransform(translationX: padding, y: padding))
      var composited = backgroundProvider()
      if let shadow = cachedShadow(
        canvasSize: paddedRenderSize,
        cardRect: paddedCardRect,
        cornerRadius: resolvedCorner,
        intensity: shadowIntensity,
        frameStyle: frameStyle
      ) {
        composited = shadow.composited(over: composited)
      }
      if let underlay = cachedFrameLayer(
        style: frameStyle,
        cardRect: paddedCardRect,
        canvasSize: paddedRenderSize,
        cornerRadius: resolvedCorner,
        isOverlay: false
      ) {
        composited = underlay.composited(over: composited)
      }
      composited = translatedCard.composited(over: composited)
      if let overlay = cachedFrameLayer(
        style: frameStyle,
        cardRect: paddedCardRect,
        canvasSize: paddedRenderSize,
        cornerRadius: resolvedCorner,
        isOverlay: true
      ) {
        composited = overlay.composited(over: composited)
      }
      if let outer = cachedOuterMask(size: paddedRenderSize, radius: outerCornerRadius) {
        composited = VideoEditorFrameInsetHelper.applyMask(
          outer,
          to: composited,
          extent: CGRect(origin: .zero, size: paddedRenderSize)
        )
      }
      return composited
    }

    guard frameStyle != .none else { return card }
    var framed = card
    if let underlay = cachedFrameLayer(
      style: frameStyle,
      cardRect: paddedCardRect,
      canvasSize: paddedRenderSize,
      cornerRadius: resolvedCorner,
      isOverlay: false
    ) {
      framed = framed.composited(over: underlay)
    }
    if let overlay = cachedFrameLayer(
      style: frameStyle,
      cardRect: paddedCardRect,
      canvasSize: paddedRenderSize,
      cornerRadius: resolvedCorner,
      isOverlay: true
    ) {
      framed = overlay.composited(over: framed)
    }
    return framed
  }

  private func cachedCornerMask(size: CGSize, rect: CGRect, cornerRadius: CGFloat) -> CIImage? {
    let key = "\(Int(size.width))x\(Int(size.height)):\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height)):\(String(format: "%.2f", cornerRadius))"
    if cornerMaskKey == key, let cornerMask { return cornerMask }
    let mask = VideoEditorFrameInsetHelper.roundedRectMask(size: size, rect: rect, cornerRadius: cornerRadius)
    cornerMaskKey = key
    cornerMask = mask
    return mask
  }

  private func cachedShadow(
    canvasSize: CGSize,
    cardRect: CGRect,
    cornerRadius: CGFloat,
    intensity: CGFloat,
    frameStyle: CanvasFrameStyle
  ) -> CIImage? {
    guard intensity > 0.001 else { return nil }
    let key = "\(Int(canvasSize.width))x\(Int(canvasSize.height)):\(Int(cardRect.minX)),\(Int(cardRect.minY)),\(Int(cardRect.width)),\(Int(cardRect.height)):\(String(format: "%.2f:%.3f", cornerRadius, intensity)):\(frameStyle.rawValue)"
    if shadowKey == key, let shadowImage { return shadowImage }
    let shadow = VideoEditorFrameInsetHelper.cardShadowImage(
      canvasSize: canvasSize,
      cardRect: cardRect,
      cornerRadius: cornerRadius,
      intensity: intensity,
      frameStyle: frameStyle
    )
    shadowKey = key
    shadowImage = shadow
    return shadow
  }

  private func cachedFrameLayer(
    style: CanvasFrameStyle,
    cardRect: CGRect,
    canvasSize: CGSize,
    cornerRadius: CGFloat,
    isOverlay: Bool
  ) -> CIImage? {
    let resolved = VideoEditorFrameInsetHelper.sanitizedFrameStyle(style)
    guard resolved != .none else { return nil }
    if !isOverlay && resolved == .hairline { return nil }
    let key = "\(resolved.rawValue):\(Int(canvasSize.width))x\(Int(canvasSize.height)):\(Int(cardRect.minX)),\(Int(cardRect.minY)),\(Int(cardRect.width)),\(Int(cardRect.height)):\(String(format: "%.2f", cornerRadius))"
    if isOverlay {
      if frameOverlayKey == key, let frameOverlay { return frameOverlay }
      let image = VideoEditorFrameInsetHelper.frameLayerImage(
        style: resolved, cardRect: cardRect, canvasSize: canvasSize, cornerRadius: cornerRadius, isOverlay: true
      )
      frameOverlayKey = key
      frameOverlay = image
      return image
    } else {
      if frameUnderlayKey == key, let frameUnderlay { return frameUnderlay }
      let image = VideoEditorFrameInsetHelper.frameLayerImage(
        style: resolved, cardRect: cardRect, canvasSize: canvasSize, cornerRadius: cornerRadius, isOverlay: false
      )
      frameUnderlayKey = key
      frameUnderlay = image
      return image
    }
  }

  private func cachedOuterMask(size: CGSize, radius: CGFloat) -> CIImage? {
    guard radius > 0 else { return nil }
    let key = "\(Int(size.width))x\(Int(size.height)):\(String(format: "%.2f", radius))"
    if outerMaskKey == key, let outerMask { return outerMask }
    let mask = VideoEditorFrameInsetHelper.outerCornerMask(size: size, radius: radius)
    outerMaskKey = key
    outerMask = mask
    return mask
  }
}
