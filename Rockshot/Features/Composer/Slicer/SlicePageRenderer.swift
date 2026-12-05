//
//  SlicePageRenderer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 SmartImageSlicerService 的切线与裁切；依赖 AnnotateBackdropRenderer.draw（只读调用）画丝绸背景；
 *          依赖 ComposerDrawing 的卡片、磨砂角标。
 * [OUTPUT]: 提供 SlicePageRenderer：renderPages（整套）、renderPage（单页，含 1 / N 角标）。
 * [POS]: 把原图切片变成最终出图。无背景框时输出裁切原图；有背景框时每页是固定比例画布：
 *        背景 → 同心圆角卡片（统一阴影）→ 角标。页高偏离目标时内容按比例收缩并居中，画布比例不变。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum SlicePageRenderer {
  /// 渲染整套页面。每页独立绘制，调用方可在后台线程执行。
  static func renderPages(source: CGImage, plan: SlicePlan, configuration: SliceConfiguration) -> [CGImage] {
    let slices = SmartImageSlicerService.crop(source, plan: plan)
    guard let framing = configuration.framing else { return slices }
    return slices.enumerated().compactMap { index, slice in
      renderPage(
        slice: slice,
        index: index,
        total: slices.count,
        framing: framing,
        aspect: configuration.aspect
      )
    }
  }

  /// 画一页。`index` 从 0 开始。
  static func renderPage(
    slice: CGImage,
    index: Int,
    total: Int,
    framing: SliceFraming,
    aspect: SliceAspect
  ) -> CGImage? {
    let contentWidth = CGFloat(slice.width)
    let padding = (contentWidth * framing.paddingFraction).rounded()
    let pageWidth = Int((contentWidth + 2 * padding).rounded())
    let pageHeight = Int((CGFloat(pageWidth) / aspect.ratio).rounded())
    guard let context = ComposerDrawing.makeContext(width: pageWidth, height: pageHeight) else { return nil }

    let canvas = CGRect(x: 0, y: 0, width: pageWidth, height: pageHeight)
    let innerRadius = contentWidth * framing.cornerFraction
    // 同心圆角：外框半径 = 内圆角 + 留白，两条弧共圆心。
    let outerRadius = innerRadius + padding

    context.saveGState()
    if framing.roundsCanvas {
      context.addPath(ComposerDrawing.roundedPath(canvas, radius: outerRadius))
      context.clip()
    }
    AnnotateBackdropRenderer.draw(framing.backdrop, in: context, rect: canvas)

    let slot = canvas.insetBy(dx: padding, dy: padding)
    let cardRect = ComposerDrawing.aspectFitRect(
      imageSize: CGSize(width: slice.width, height: slice.height),
      in: slot
    )
    ComposerDrawing.drawCard(
      in: context,
      image: slice,
      drawRect: cardRect,
      clipRect: cardRect,
      radius: innerRadius,
      shadowOpacity: framing.shadowOpacity,
      shadowBlur: padding * 0.9
    )

    if framing.showsPageBadge, total > 1 {
      drawPageBadge(in: context, index: index, total: total, canvas: canvas, cardRect: cardRect, padding: padding)
    }
    context.restoreGState()
    return context.makeImage()
  }

  /// 角标放在卡片右下角下方的留白带里，垂直居中；留白过窄时压在画布右下角。
  private static func drawPageBadge(
    in context: CGContext,
    index: Int,
    total: Int,
    canvas: CGRect,
    cardRect: CGRect,
    padding: CGFloat
  ) {
    let fontSize = max(11, min(padding * 0.34, canvas.width * 0.03))
    let text = "\(index + 1) / \(total)"
    let size = ComposerDrawing.measureLabel(text, fontSize: fontSize)
    let pillWidth = size.width + fontSize * 1.7
    let bottomBand = cardRect.minY - canvas.minY
    let centerY = bottomBand >= fontSize * 2.4 ? bottomBand / 2 : canvas.minY + fontSize * 1.4
    let rightEdge = bottomBand >= fontSize * 2.4 ? cardRect.maxX : canvas.maxX - fontSize
    ComposerDrawing.drawPill(
      in: context,
      text: text,
      center: CGPoint(x: rightEdge - pillWidth / 2, y: centerY),
      fontSize: fontSize,
      canvasHeight: canvas.height
    )
  }
}
