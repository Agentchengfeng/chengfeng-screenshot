//
//  AnnotateCalloutCardRenderer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Models/AnnotateMagnifierGeometry.swift 与 Models/AnnotateAnnotationItem.swift；依赖 AppKit 与 CoreGraphics。
 * [OUTPUT]: 提供 AnnotateCalloutCardRenderer（焦点放大卡片的同心圆角、柔和双层海拔阴影、0.5pt 高光边框与卡片外画布压暗层）。
 * [POS]: Apple / Linear 发布日志风格的圆角焦点放大卡片 CoreGraphics 渲染器。画布预览与导出共用同一套绘制管线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics

nonisolated enum AnnotateCalloutCardRenderer {
  enum Metrics {
    static let ambientDimAlpha: CGFloat = 0.22
    static let specularLineWidth: CGFloat = 0.5
    static let outerKeylineWidth: CGFloat = 0.5
    static let outerKeylineAlpha: CGFloat = 0.18
    static let specularTopAlpha: CGFloat = 0.84
    static let specularBottomAlpha: CGFloat = 0.24
    static let ambientShadowAlpha: CGFloat = 0.28
    static let contactShadowAlpha: CGFloat = 0.16
  }

  static func elevationMetrics(for card: CGRect) -> (blur: CGFloat, offsetY: CGFloat, contactBlur: CGFloat, contactOffsetY: CGFloat) {
    let shortSide = min(card.width, card.height)
    let blur = min(max(18, shortSide * 0.18), 44)
    let offsetY = min(max(6, card.height * 0.055), 20)
    return (blur: blur, offsetY: offsetY, contactBlur: 4.5, contactOffsetY: 2)
  }

  static func drawnBounds(for item: AnnotationItem, geometry: MagnifierGeometry) -> CGRect {
    let card = item.bounds.standardized
    var result = card.insetBy(dx: -1, dy: -1)
    if geometry.showsShadow {
      let shadow = elevationMetrics(for: card)
      let expanded = card
        .insetBy(dx: -shadow.blur, dy: -shadow.blur)
        .offsetBy(dx: 0, dy: -shadow.offsetY)
      result = result.union(expanded)
    }
    if geometry.showsConnector {
      let lineWidth = max(1, item.properties.strokeWidth * 0.6)
      result = result.union(geometry.sourceRect(forLens: card).insetBy(dx: -lineWidth, dy: -lineWidth))
    }
    return result
  }

  /// Draws the subtle editorial ambient canvas dim outside all active Callout Cards using an
  /// even-odd CoreGraphics clip so the interior of every Callout Card remains 100% untinted.
  static func drawAmbientDimOverlay(
    items: [AnnotationItem],
    previewItem: AnnotationItem?,
    canvasRect: CGRect,
    cornerRadius: CGFloat = 0,
    in context: CGContext
  ) {
    guard canvasRect.width > 0, canvasRect.height > 0 else { return }

    var cardItems: [AnnotationItem] = items.filter { item in
      guard case .magnifier(let geometry) = item.type else { return false }
      return geometry.shape == .calloutCard && geometry.dimsCanvas
    }
    if let previewItem,
       case .magnifier(let previewGeometry) = previewItem.type,
       previewGeometry.shape == .calloutCard,
       previewGeometry.dimsCanvas {
      cardItems.append(previewItem)
    }
    guard !cardItems.isEmpty else { return }

    let clampedCanvasRadius = min(max(0, cornerRadius), min(canvasRect.width, canvasRect.height) / 2)
    let canvasPath: CGPath = clampedCanvasRadius > 0
      ? CGPath(roundedRect: canvasRect, cornerWidth: clampedCanvasRadius, cornerHeight: clampedCanvasRadius, transform: nil)
      : CGPath(rect: canvasRect, transform: nil)

    let cutoutMask = CGMutablePath()
    cutoutMask.addPath(canvasPath)
    for item in cardItems {
      let card = item.bounds.standardized
      guard card.width > 0, card.height > 0 else { continue }
      let localCardPath = MagnifierGeometry.path(for: .calloutCard, in: card)
      if let rotation = item.rotationTransform {
        var transform = rotation
        if let rotatedPath = localCardPath.copy(using: &transform) {
          cutoutMask.addPath(rotatedPath)
        }
      } else {
        cutoutMask.addPath(localCardPath)
      }
    }

    context.saveGState()
    context.addPath(canvasPath)
    context.clip()
    context.addPath(cutoutMask)
    context.setFillColor(CGColor(gray: 0, alpha: Metrics.ambientDimAlpha))
    context.fillPath(using: .evenOdd)
    context.restoreGState()
  }

  /// Renders the Editorial Callout Card: connector, dual-layer soft elevation shadow, magnified
  /// pixels, 0.5pt outer dark keyline, and concentric 0.5pt top-lit specular glass border.
  static func drawCard(
    _ item: AnnotationItem,
    geometry: MagnifierGeometry,
    drawConnector: () -> Void,
    drawMagnifiedContent: (_ clipPath: CGPath) -> Void,
    in context: CGContext
  ) {
    let card = item.bounds.standardized
    guard card.width > 0, card.height > 0 else { return }

    let outerPath = MagnifierGeometry.path(for: .calloutCard, in: card)

    if geometry.showsConnector {
      drawConnector()
    }

    if geometry.showsShadow {
      let shadow = elevationMetrics(for: card)
      // 1. Ambient soft elevation shadow (clipped outside card silhouette so transparent source pixels stay clean).
      let outsideBounds = card
        .insetBy(dx: -(shadow.blur * 2 + 8), dy: -(shadow.blur * 2 + shadow.offsetY + 8))
      let outsideMask = CGMutablePath()
      outsideMask.addRect(outsideBounds)
      outsideMask.addPath(outerPath)

      context.saveGState()
      context.addPath(outsideMask)
      context.clip(using: .evenOdd)

      context.setShadow(
        offset: CGSize(width: 0, height: -shadow.offsetY),
        blur: shadow.blur,
        color: CGColor(gray: 0, alpha: Metrics.ambientShadowAlpha)
      )
      context.addPath(outerPath)
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fillPath()

      // 2. Tight contact shadow for crisp card separation.
      context.setShadow(
        offset: CGSize(width: 0, height: -shadow.contactOffsetY),
        blur: shadow.contactBlur,
        color: CGColor(gray: 0, alpha: Metrics.contactShadowAlpha)
      )
      context.addPath(outerPath)
      context.fillPath()
      context.restoreGState()
    }

    drawMagnifiedContent(outerPath)

    // 3. Outer 0.5pt subtle dark definition hairline (concentric).
    let outerInset = Metrics.outerKeylineWidth / 2
    let keylineRect = card.insetBy(dx: outerInset, dy: outerInset)
    if keylineRect.width > 1, keylineRect.height > 1 {
      let keylineRadius = MagnifierGeometry.calloutCardCornerRadius(forCard: card, inset: outerInset)
      let keylinePath = CGPath(
        roundedRect: keylineRect,
        cornerWidth: keylineRadius,
        cornerHeight: keylineRadius,
        transform: nil
      )
      context.saveGState()
      context.addPath(keylinePath)
      context.setStrokeColor(CGColor(gray: 0, alpha: Metrics.outerKeylineAlpha))
      context.setLineWidth(Metrics.outerKeylineWidth)
      context.setLineDash(phase: 0, lengths: [])
      context.strokePath()
      context.restoreGState()
    }

    // 4. Inner 0.5pt concentric specular glass border (brighter along the top rim, softer below).
    let specularInset = Metrics.outerKeylineWidth + Metrics.specularLineWidth / 2
    let specularRect = card.insetBy(dx: specularInset, dy: specularInset)
    if specularRect.width > 2, specularRect.height > 2 {
      let specularRadius = MagnifierGeometry.calloutCardCornerRadius(forCard: card, inset: specularInset)
      let specularPath = CGPath(
        roundedRect: specularRect,
        cornerWidth: specularRadius,
        cornerHeight: specularRadius,
        transform: nil
      )
      drawSpecularBorder(path: specularPath, bounds: specularRect, lineWidth: Metrics.specularLineWidth, in: context)
    }
  }

  private static func drawSpecularBorder(
    path: CGPath,
    bounds: CGRect,
    lineWidth: CGFloat,
    in context: CGContext
  ) {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let colors = [
      CGColor(srgbRed: 1, green: 1, blue: 1, alpha: Metrics.specularTopAlpha),
      CGColor(srgbRed: 1, green: 1, blue: 1, alpha: Metrics.specularBottomAlpha),
    ] as CFArray
    let locations: [CGFloat] = [0, 1]

    context.saveGState()
    defer { context.restoreGState() }
    context.addPath(path)
    context.setLineWidth(lineWidth)
    context.setLineJoin(.round)
    context.replacePathWithStrokedPath()
    context.clip()

    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: locations) {
      context.drawLinearGradient(
        gradient,
        start: CGPoint(x: bounds.midX, y: bounds.maxY),
        end: CGPoint(x: bounds.midX, y: bounds.minY),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
      )
    } else {
      context.setFillColor(CGColor(gray: 1, alpha: Metrics.specularTopAlpha * 0.6))
      context.fill(bounds.insetBy(dx: -lineWidth, dy: -lineWidth))
    }
  }
}
