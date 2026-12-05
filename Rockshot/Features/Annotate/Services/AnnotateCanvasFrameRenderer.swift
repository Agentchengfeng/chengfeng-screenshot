//
//  AnnotateCanvasFrameRenderer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Models/AnnotateBackgroundStyle.swift 的 CanvasFrameStyle；依赖 CoreGraphics。
 * [OUTPUT]: 提供 AnnotateCanvasFrameRenderer 的 drawUnderlay / drawOverlay 与共享视觉常量 Metrics。
 * [POS]: 截图边框的唯一画法。导出器在画截图前后各调一次；
 *        AnnotateCanvasView 的 SwiftUI 预览读同一组 Metrics，保证预览与导出一致。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics

nonisolated enum AnnotateCanvasFrameRenderer {
  /// 预览与导出共用的数值。
  enum Metrics {
    static let glassFillAlpha: CGFloat = 0.38
    static let glassEdgeAlpha: CGFloat = 0.7
    static let glassInnerShadeAlpha: CGFloat = 0.10
    static let hairlineAlpha: CGFloat = 0.16
    static let lineWidth: CGFloat = 1
  }

  /// 玻璃边垫在截图下方：在截图外围画一圈半透明白色，外缘再描一道亮线。
  static func drawUnderlay(
    _ style: CanvasFrameStyle,
    imageRect: CGRect,
    cornerRadius: CGFloat,
    in context: CGContext
  ) {
    guard style == .glass else { return }
    let rim = style.outset(for: imageRect.size)
    let outer = imageRect.insetBy(dx: -rim, dy: -rim)
    let radius = clampedRadius(cornerRadius + rim, in: outer)
    let path = CGPath(roundedRect: outer, cornerWidth: radius, cornerHeight: radius, transform: nil)

    context.saveGState()
    context.addPath(path)
    context.setFillColor(CGColor(gray: 1, alpha: Metrics.glassFillAlpha))
    context.fillPath()

    let edgeInset = Metrics.lineWidth / 2
    let edgeRect = outer.insetBy(dx: edgeInset, dy: edgeInset)
    let edgeRadius = clampedRadius(radius - edgeInset, in: edgeRect)
    context.addPath(CGPath(roundedRect: edgeRect, cornerWidth: edgeRadius, cornerHeight: edgeRadius, transform: nil))
    context.setStrokeColor(CGColor(gray: 1, alpha: Metrics.glassEdgeAlpha))
    context.setLineWidth(Metrics.lineWidth)
    context.strokePath()
    context.restoreGState()
  }

  /// 细线（以及玻璃边的内缘）压在截图边缘上：一道 1pt 的深色描边。
  static func drawOverlay(
    _ style: CanvasFrameStyle,
    imageRect: CGRect,
    cornerRadius: CGFloat,
    in context: CGContext
  ) {
    let alpha: CGFloat
    switch style {
    case .none: return
    case .hairline: alpha = Metrics.hairlineAlpha
    case .glass: alpha = Metrics.glassInnerShadeAlpha
    }
    let inset = Metrics.lineWidth / 2
    let rect = imageRect.insetBy(dx: inset, dy: inset)
    let radius = clampedRadius(cornerRadius - inset, in: rect)
    context.saveGState()
    context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.setStrokeColor(CGColor(gray: 0, alpha: alpha))
    context.setLineWidth(Metrics.lineWidth)
    context.strokePath()
    context.restoreGState()
  }

  static func clampedRadius(_ radius: CGFloat, in rect: CGRect) -> CGFloat {
    min(max(radius, 0), min(rect.width, rect.height) / 2)
  }
}
