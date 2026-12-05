//
//  AnnotateContentBalancer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics；依赖 Models/AnnotateCanvasPreset.swift 的 RGBAColor。
 * [OUTPUT]: 提供 AnnotateBalanceLayout 与 AnnotateContentBalancer 的 analyze（像素分析）、layout（按平衡与 Inset 排版）、balancedMargin。
 * [POS]: 「自动平衡」与「Inset」的唯一算法。纯函数，不碰界面状态。
 *        像素分析与排版分开：拖动 Inset 滑杆只重算排版，不重扫像素。
 *        四边不是纯色时仍返回分析：内容框取整个区域，底色取四边最多的颜色。
 *        这时自动平衡不生效，Inset 照常用该底色向外补边（对标 CleanShot X）。
 *        AnnotateState 缓存它的结果并据此扩展画布；导出器按结果用底色填补新增区域。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

/// 平衡结果。`canvasRect` 是图片坐标（点，y 轴向上），可以越出图片边界；
/// 越出部分用 `fill` 填补，与截图底色无缝衔接。
nonisolated struct AnnotateBalanceLayout: Equatable, Sendable {
  var canvasRect: CGRect
  var fill: RGBAColor
}

nonisolated enum AnnotateContentBalancer {
  /// 两色各通道差都不超过此值即视为同色（0...255）。容忍 JPEG 噪点与抗锯齿。
  static let colorTolerance = 14
  /// 每条边至少这么多像素与底色相同，才认为边缘是纯色。
  static let minimumEdgeAgreement = 0.94
  /// 超过这么多像素时放弃分析，避免在超长滚动截图上卡住。
  static let maximumPixelCount = 40_000_000

  // ============================================================
  // MARK: - 入口
  // ============================================================

  /// 一次像素分析的结果，与留白参数无关，可以缓存后反复排版。
  struct ContentAnalysis: Equatable, Sendable {
    /// 分析区域（图片坐标，点，y 轴向上）。
    var region: CGRect
    /// 内容包围框（同一坐标系）。
    var contentRect: CGRect
    var edgeColor: RGBAColor
    /// 每点的像素数，用于像素对齐。
    var scale: CGFloat
    /// 四边是同一种纯色且中间有内容。为 false 时只能补边，不能平衡。
    var hasSolidEdges: Bool = true
  }

  /// 分析 `region` 内的截图。
  /// 四边是同一种纯色、中间有内容时，返回内容框与底色。
  /// 否则内容框取整个区域，底色取四边最多的颜色，`hasSolidEdges` 为 false。
  /// 区域越出图片、过小或过大时返回 nil。
  static func analyze(image: CGImage, region: CGRect, imagePointSize: CGSize) -> ContentAnalysis? {
    guard imagePointSize.width > 0, imagePointSize.height > 0 else { return nil }
    let imageBounds = CGRect(origin: .zero, size: imagePointSize)
    let region = region.standardized
    // 区域越出图片（例如裁剪框拉到图外）时，边缘不是截图像素，不做分析。
    guard imageBounds.insetBy(dx: -0.5, dy: -0.5).contains(region) else { return nil }

    let scale = CGFloat(image.width) / imagePointSize.width
    let pixelRect = CGRect(
      x: (region.minX * scale).rounded(),
      y: ((imagePointSize.height - region.maxY) * scale).rounded(),
      width: (region.width * scale).rounded(),
      height: (region.height * scale).rounded()
    ).intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard pixelRect.width >= 8, pixelRect.height >= 8,
          Int(pixelRect.width) * Int(pixelRect.height) <= maximumPixelCount,
          let cropped = image.cropping(to: pixelRect),
          let bitmap = RGBABitmap(image: cropped) else { return nil }
    guard let analysis = analyze(bitmap) else {
      guard let edge = dominantEdgeColor(bitmap) else { return nil }
      return ContentAnalysis(
        region: region,
        contentRect: region,
        edgeColor: edge.unpremultiplied,
        scale: scale,
        hasSolidEdges: false
      )
    }

    let pointsPerPixel = 1 / scale
    let contentWidth = CGFloat(bitmap.width - analysis.left - analysis.right) * pointsPerPixel
    let contentHeight = CGFloat(bitmap.height - analysis.top - analysis.bottom) * pointsPerPixel
    let contentRect = CGRect(
      x: region.minX + CGFloat(analysis.left) * pointsPerPixel,
      y: region.maxY - CGFloat(analysis.top) * pointsPerPixel - contentHeight,
      width: contentWidth,
      height: contentHeight
    )
    return ContentAnalysis(region: region, contentRect: contentRect, edgeColor: analysis.edgeColor, scale: scale)
  }

  /// 按分析结果排版画布。
  /// - balances: 开启自动平衡且四边是纯色时，四周留白统一为 `balancedMargin`。
  /// - inset: 在此基础上四周再多留的底色宽度（点），对应 CleanShot 的 Inset。
  /// 结果与原区域相同（差距不到 1pt）时返回 nil，导出与关闭时逐像素一致。
  static func layout(for analysis: ContentAnalysis, balances: Bool, inset: CGFloat) -> AnnotateBalanceLayout? {
    let region = analysis.region
    let content = analysis.contentRect
    let extra = max(inset, 0)
    let canvas: CGRect
    if balances, analysis.hasSolidEdges {
      let margins = [
        content.minX - region.minX,
        region.maxX - content.maxX,
        region.maxY - content.maxY,
        content.minY - region.minY,
      ]
      let target = balancedMargin(margins, contentSize: content.size) + extra
      canvas = content.insetBy(dx: -target, dy: -target)
    } else {
      canvas = region.insetBy(dx: -extra, dy: -extra)
    }
    let aligned = pixelAligned(canvas, scale: analysis.scale)
    let differs = abs(aligned.minX - region.minX) >= 1 || abs(aligned.maxX - region.maxX) >= 1
      || abs(aligned.minY - region.minY) >= 1 || abs(aligned.maxY - region.maxY) >= 1
    guard differs else { return nil }
    return AnnotateBalanceLayout(canvasRect: aligned, fill: analysis.edgeColor)
  }

  /// 分析与排版一步完成。自动套用预设的导出路径用它。
  static func layout(
    for image: CGImage,
    region: CGRect,
    imagePointSize: CGSize,
    balances: Bool = true,
    inset: CGFloat = 0
  ) -> AnnotateBalanceLayout? {
    analyze(image: image, region: region, imagePointSize: imagePointSize)
      .flatMap { layout(for: $0, balances: balances, inset: inset) }
  }

  /// 目标留白：把最窄的边补宽、把最宽的边收窄，向「舒适留白」靠拢。
  /// 舒适留白取内容长边的 4.5%，限制在 12...56pt。
  /// 收窄只切掉纯色像素，视觉上无损。
  static func balancedMargin(_ margins: [CGFloat], contentSize: CGSize) -> CGFloat {
    guard let smallest = margins.min(), let largest = margins.max() else { return 0 }
    let preferred = min(max(max(contentSize.width, contentSize.height) * 0.045, 12), 56)
    return min(largest, max(smallest, preferred))
  }

  // ============================================================
  // MARK: - 像素分析
  // ============================================================

  struct Analysis {
    var edgeColor: RGBAColor
    var left: Int
    var right: Int
    var top: Int
    var bottom: Int
  }

  /// 第一步找底色，第二步从四边向内扫到第一行（列）非底色像素。
  static func analyze(_ bitmap: RGBABitmap) -> Analysis? {
    let width = bitmap.width
    let height = bitmap.height
    guard let edge = dominantEdgeColor(bitmap) else { return nil }

    func matches(_ x: Int, _ y: Int) -> Bool {
      bitmap.pixel(x, y).isClose(to: edge, tolerance: colorTolerance)
    }

    // 四条边都必须是纯色，否则内容贴边，没有可平衡的留白。
    let sides: [[(Int, Int)]] = [
      (0 ..< width).map { ($0, 0) },
      (0 ..< width).map { ($0, height - 1) },
      (0 ..< height).map { (0, $0) },
      (0 ..< height).map { (width - 1, $0) },
    ]
    for side in sides {
      let agreeing = side.reduce(0) { $0 + (matches($1.0, $1.1) ? 1 : 0) }
      guard Double(agreeing) / Double(side.count) >= minimumEdgeAgreement else { return nil }
    }

    // 一行（列）里少量杂点不算内容：上限为边长的 0.25%，至少 2 个。
    let rowNoise = max(2, width / 400)
    let columnNoise = max(2, height / 400)

    func rowIsEmpty(_ y: Int) -> Bool {
      var misses = 0
      for x in 0 ..< width where !matches(x, y) {
        misses += 1
        if misses > rowNoise { return false }
      }
      return true
    }

    var top = 0
    while top < height, rowIsEmpty(top) { top += 1 }
    guard top < height else { return nil } // 整张都是底色。
    var bottom = 0
    while bottom < height - top, rowIsEmpty(height - 1 - bottom) { bottom += 1 }

    let contentRows = top ..< (height - bottom)
    func columnIsEmpty(_ x: Int) -> Bool {
      var misses = 0
      for y in contentRows where !matches(x, y) {
        misses += 1
        if misses > columnNoise { return false }
      }
      return true
    }

    var left = 0
    while left < width, columnIsEmpty(left) { left += 1 }
    guard left < width else { return nil }
    var right = 0
    while right < width - left, columnIsEmpty(width - 1 - right) { right += 1 }

    return Analysis(
      edgeColor: edge.unpremultiplied,
      left: left,
      right: right,
      top: top,
      bottom: bottom
    )
  }

  /// 四边像素按 5 位量化分桶，取最多的一桶的平均色。
  private static func dominantEdgeColor(_ bitmap: RGBABitmap) -> RGBAPixel? {
    var buckets: [UInt32: (count: Int, sum: (Int, Int, Int, Int))] = [:]
    func add(_ pixel: RGBAPixel) {
      let key = UInt32(pixel.r >> 3) << 15 | UInt32(pixel.g >> 3) << 10 | UInt32(pixel.b >> 3) << 5 | UInt32(pixel.a >> 3)
      var entry = buckets[key] ?? (0, (0, 0, 0, 0))
      entry.count += 1
      entry.sum = (entry.sum.0 + Int(pixel.r), entry.sum.1 + Int(pixel.g), entry.sum.2 + Int(pixel.b), entry.sum.3 + Int(pixel.a))
      buckets[key] = entry
    }
    for x in 0 ..< bitmap.width {
      add(bitmap.pixel(x, 0))
      add(bitmap.pixel(x, bitmap.height - 1))
    }
    for y in 1 ..< max(bitmap.height - 1, 1) {
      add(bitmap.pixel(0, y))
      add(bitmap.pixel(bitmap.width - 1, y))
    }
    guard let best = buckets.values.max(by: { $0.count < $1.count }), best.count > 0 else { return nil }
    return RGBAPixel(
      r: UInt8(best.sum.0 / best.count),
      g: UInt8(best.sum.1 / best.count),
      b: UInt8(best.sum.2 / best.count),
      a: UInt8(best.sum.3 / best.count)
    )
  }

  private static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
    guard scale > 0 else { return rect }
    let minX = (rect.minX * scale).rounded() / scale
    let minY = (rect.minY * scale).rounded() / scale
    let maxX = (rect.maxX * scale).rounded() / scale
    let maxY = (rect.maxY * scale).rounded() / scale
    return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }
}

// ============================================================
// MARK: - 位图
// ============================================================

/// 预乘 alpha 的 sRGB 像素。
nonisolated struct RGBAPixel: Equatable, Sendable {
  var r: UInt8
  var g: UInt8
  var b: UInt8
  var a: UInt8

  func isClose(to other: RGBAPixel, tolerance: Int) -> Bool {
    abs(Int(r) - Int(other.r)) <= tolerance
      && abs(Int(g) - Int(other.g)) <= tolerance
      && abs(Int(b) - Int(other.b)) <= tolerance
      && abs(Int(a) - Int(other.a)) <= tolerance
  }

  var unpremultiplied: RGBAColor {
    let alpha = Double(a) / 255
    guard alpha > 0 else { return RGBAColor(red: 0, green: 0, blue: 0, alpha: 0) }
    return RGBAColor(
      red: Double(r) / 255 / alpha,
      green: Double(g) / 255 / alpha,
      blue: Double(b) / 255 / alpha,
      alpha: alpha
    )
  }
}

/// 把 CGImage 画进 RGBA8 缓冲区。第 0 行是图片顶部。
nonisolated struct RGBABitmap {
  let width: Int
  let height: Int
  private let bytes: [UInt8]

  init?(image: CGImage) {
    let width = image.width
    let height = image.height
    guard width > 0, height > 0 else { return nil }
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let drew: Bool = bytes.withUnsafeMutableBytes { buffer in
      guard let context = CGContext(
        data: buffer.baseAddress,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drew else { return nil }
    self.width = width
    self.height = height
    self.bytes = bytes
  }

  /// 测试用：直接给像素。
  init(width: Int, height: Int, pixels: [RGBAPixel]) {
    self.width = width
    self.height = height
    bytes = pixels.flatMap { [$0.r, $0.g, $0.b, $0.a] }
  }

  @inline(__always)
  func pixel(_ x: Int, _ y: Int) -> RGBAPixel {
    let offset = (y * width + x) * 4
    return RGBAPixel(r: bytes[offset], g: bytes[offset + 1], b: bytes[offset + 2], a: bytes[offset + 3])
  }
}
