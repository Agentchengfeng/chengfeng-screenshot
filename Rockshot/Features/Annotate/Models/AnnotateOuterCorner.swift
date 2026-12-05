//
//  AnnotateOuterCorner.swift
//  Rockshot
//
/**
 * [INPUT]: 仅依赖 CoreGraphics。
 * [OUTPUT]: 提供 AnnotateOuterCorner：外框圆角的自动值与 CoreGraphics 裁切。
 * [POS]: 背景外框圆角的唯一公式。导出器（AnnotateExporter）与画布预览（AnnotateCanvasView）都调它，
 *        保证所见即所得。nil 表示「自动」：外框与截图同心。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics

nonisolated enum AnnotateOuterCorner {
  /// 自动值里边距的权重。完全同心（权重 1）在大边距下近乎胶囊，取一半更耐看。
  static let paddingWeight: CGFloat = 0.5
  /// 手动滑杆的上限，也是自动值的上限。
  static let maximum: CGFloat = 80

  /// 外框圆角。`manual` 为 nil 时取自动值：截图圆角 + 边距 × 0.5。
  static func resolved(manual: CGFloat?, innerRadius: CGFloat, padding: CGFloat) -> CGFloat {
    if let manual { return min(max(manual, 0), maximum) }
    guard padding > 0 else { return 0 }
    return min((max(innerRadius, 0) + padding * paddingWeight).rounded(), maximum)
  }

  /// 把后续绘制裁到圆角外框内。角外保持透明（PNG、剪贴板）；JPEG 编码时再铺白底。
  static func clip(_ context: CGContext, size: CGSize, radius: CGFloat) {
    guard radius > 0 else { return }
    let rect = CGRect(origin: .zero, size: size)
    let r = min(radius, min(size.width, size.height) / 2)
    context.addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
    context.clip()
  }
}
