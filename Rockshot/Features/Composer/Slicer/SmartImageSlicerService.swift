//
//  SmartImageSlicerService.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 SmartSliceModels 的 SliceConfiguration / SlicePlan；依赖 CoreGraphics 把位图转为灰度行。
 * [OUTPUT]: 提供 SmartImageSlicerService：rowEnergy（逐行边缘能量）、targetPageHeight、plan（零断行切线）、crop。
 * [POS]: 长图切片的算法核心，纯函数、nonisolated、可在后台线程运行，无任何界面依赖。
 *        算法：先按目标页高把长图等分为 N 页，再在每条理想切线 ±searchBand 内找「安静行」连续带（行间空白谷），
 *        优先选更宽的谷，取谷的中心；没有干净谷时退回最安静的行。SlicePageRenderer 与测试读它的结果。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum SmartImageSlicerService {
  // ============================================================
  // MARK: - 常量
  // ============================================================

  /// 分析时横向最多保留的像素数。只缩宽度，行号与原图一一对应。
  static let maxAnalysisWidth = 1024
  /// 相邻像素亮度差低于它视为噪点（JPEG 块、柔和阴影）。
  static let noiseFloor: Float = 6
  /// 行能量不高于它即为「安静行」。
  static let quietThreshold: Float = 0.75
  /// 单页最短高度占理想页高的比例，防止两条切线挤到一起。
  static let minPageFraction: CGFloat = 0.4

  // ============================================================
  // MARK: - 目标页高
  // ============================================================

  /// 单页「内容槽」的目标高度（像素，原图尺度）。
  /// 有背景框时，整页宽 = 图宽 + 2·留白，整页高 = 整页宽 / 比例，内容槽 = 整页高 − 2·留白。
  static func targetPageHeight(imageWidth: Int, configuration: SliceConfiguration) -> CGFloat {
    let width = CGFloat(max(imageWidth, 1))
    let padding = (configuration.framing?.paddingFraction ?? 0) * width
    let pageWidth = width + 2 * padding
    let slot = pageWidth / configuration.aspect.ratio - 2 * padding
    return max(slot, width * 0.2)
  }

  // ============================================================
  // MARK: - 行能量
  // ============================================================

  /// 每行的「忙碌度」。0 = 纯色空白；文字、按钮边缘、照片越多越大。
  /// 能量 = 水平边缘均值（去噪后） + 0.35 × 行亮度标准差（去噪后）。
  static func rowEnergy(of image: CGImage) -> [Float] {
    let analysisWidth = min(image.width, maxAnalysisWidth)
    let height = image.height
    guard analysisWidth > 1, height > 0 else { return [Float](repeating: 0, count: max(height, 0)) }

    var luma = [UInt8](repeating: 255, count: analysisWidth * height)
    let drawn = luma.withUnsafeMutableBytes { buffer -> Bool in
      guard let context = CGContext(
        data: buffer.baseAddress,
        width: analysisWidth,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: analysisWidth,
        space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGImageAlphaInfo.none.rawValue
      ) else { return false }
      context.setFillColor(gray: 1, alpha: 1)
      context.fill(CGRect(x: 0, y: 0, width: analysisWidth, height: height))
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: analysisWidth, height: height))
      return true
    }
    guard drawn else { return [Float](repeating: 0, count: height) }
    return rowEnergy(luma: luma, width: analysisWidth, height: height)
  }

  /// 灰度缓冲版本。`luma` 自顶向下，每行 `width` 字节。测试直接喂合成位图。
  static func rowEnergy(luma: [UInt8], width: Int, height: Int) -> [Float] {
    guard width > 1, height > 0, luma.count >= width * height else {
      return [Float](repeating: 0, count: max(height, 0))
    }
    var energy = [Float](repeating: 0, count: height)
    luma.withUnsafeBufferPointer { pixels in
      for row in 0 ..< height {
        let base = row * width
        var gradientSum: Float = 0
        var sum = 0
        var sumSquares = 0
        var previous = Int(pixels[base])
        sum += previous
        sumSquares += previous * previous
        for column in 1 ..< width {
          let value = Int(pixels[base + column])
          let delta = Float(abs(value - previous))
          if delta > noiseFloor { gradientSum += delta - noiseFloor }
          sum += value
          sumSquares += value * value
          previous = value
        }
        // 整数累加保证纯色行的方差精确为 0，浮点相减会留下噪声。
        let varianceNumerator = sumSquares * width - sum * sum
        let deviation = (Float(max(0, varianceNumerator)) / Float(width * width)).squareRoot()
        let spread = max(0, deviation - noiseFloor)
        energy[row] = gradientSum / Float(width - 1) + 0.35 * spread
      }
    }
    return energy
  }

  // ============================================================
  // MARK: - 规划
  // ============================================================

  static func plan(for image: CGImage, configuration: SliceConfiguration) -> SlicePlan {
    plan(
      rowEnergy: rowEnergy(of: image),
      imageWidth: image.width,
      configuration: configuration
    )
  }

  /// 在行能量上规划切线。`rowEnergy.count` 即图高。
  static func plan(rowEnergy energy: [Float], imageWidth: Int, configuration: SliceConfiguration) -> SlicePlan {
    let height = energy.count
    let target = targetPageHeight(imageWidth: imageWidth, configuration: configuration)
    guard height > 0 else { return SlicePlan(imageHeight: 0, targetPageHeight: target, cuts: []) }

    let pageCount = bestPageCount(imageHeight: height, target: target)
    guard pageCount > 1 else { return SlicePlan(imageHeight: height, targetPageHeight: target, cuts: []) }

    let pageHeight = CGFloat(height) / CGFloat(pageCount)
    let band = Int((configuration.searchBand * target).rounded())
    let minPage = max(1, Int((pageHeight * minPageFraction).rounded()))
    let runs = quietRuns(in: energy)
    let smoothRadius = max(2, min(12, imageWidth / 250))
    let smoothed = boxAverage(energy, radius: smoothRadius)
    let minGap = max(3, smoothRadius)
    let gapCap = max(24, Int(CGFloat(imageWidth) * 0.07))

    var cuts: [Int] = []
    var previous = 0
    for index in 1 ..< pageCount {
      let ideal = Int((CGFloat(index) * pageHeight).rounded())
      let remainingPages = pageCount - index
      let low = max(previous + minPage, ideal - band)
      let high = min(height - remainingPages * minPage, ideal + band)
      let cut: Int
      if low > high {
        cut = min(max(ideal, previous + 1), height - remainingPages)
      } else {
        cut = chooseCut(
          ideal: ideal, low: low, high: high, band: max(band, 1),
          runs: runs, minGap: minGap, gapCap: gapCap, smoothed: smoothed
        )
      }
      cuts.append(cut)
      previous = cut
    }
    return SlicePlan(imageHeight: height, targetPageHeight: target, cuts: cuts)
  }

  // ============================================================
  // MARK: - 裁切
  // ============================================================

  /// 按切线裁出各页（原图像素，不缩放）。
  static func crop(_ image: CGImage, plan: SlicePlan) -> [CGImage] {
    plan.ranges.compactMap { range in
      image.cropping(to: CGRect(x: 0, y: range.lowerBound, width: image.width, height: range.count))
    }
  }

  // ============================================================
  // MARK: - 内部：页数与选线
  // ============================================================

  /// 在 floor 与 ceil 之间选与目标页高对数距离更小的页数。
  static func bestPageCount(imageHeight: Int, target: CGFloat) -> Int {
    guard target > 0 else { return 1 }
    let ratio = CGFloat(imageHeight) / target
    let lower = max(1, Int(ratio.rounded(.down)))
    let upper = max(1, Int(ratio.rounded(.up)))
    func distance(_ count: Int) -> CGFloat {
      abs(log((CGFloat(imageHeight) / CGFloat(count)) / target))
    }
    return distance(lower) <= distance(upper) ? lower : upper
  }

  /// 连续安静行区间（闭区间）。
  static func quietRuns(in energy: [Float]) -> [ClosedRange<Int>] {
    var runs: [ClosedRange<Int>] = []
    var start: Int?
    for (row, value) in energy.enumerated() {
      if value <= quietThreshold {
        if start == nil { start = row }
      } else if let begin = start {
        runs.append(begin ... row - 1)
        start = nil
      }
    }
    if let begin = start { runs.append(begin ... energy.count - 1) }
    return runs
  }

  private static func chooseCut(
    ideal: Int, low: Int, high: Int, band: Int,
    runs: [ClosedRange<Int>], minGap: Int, gapCap: Int, smoothed: [Float]
  ) -> Int {
    var best: (cut: Int, score: Double)?
    for run in runs where run.count >= minGap && run.upperBound >= low && run.lowerBound <= high {
      // 切点离谷边至少留 inset 行，避免紧贴文字。谷太窄放不下 inset 时退回整条谷。
      let inset = min(run.count / 4, gapCap / 2)
      var windowLow = max(run.lowerBound + inset, low)
      var windowHigh = min(run.upperBound - inset, high)
      if windowLow > windowHigh {
        windowLow = max(run.lowerBound, low)
        windowHigh = min(run.upperBound, high)
      }
      // 窄谷与段落谷取中心；整片大空白（远宽于段落间距）取最贴近理想线的位置。
      let preferred = run.count <= 6 * gapCap ? (run.lowerBound + run.upperBound) / 2 : ideal
      let cut = min(max(preferred, windowLow), windowHigh)
      let width = Double(min(run.count, gapCap)) / Double(gapCap)
      let distance = Double(abs(cut - ideal)) / Double(band)
      // 段落间的宽谷比行间的窄谷更值得切，但不值得偏离理想线太远。
      let score = width - 0.3 * distance
      if best == nil || score > best!.score { best = (cut, score) }
    }
    if let best { return best.cut }

    // 没有干净的谷：取平滑能量最低的行，距离只作平局裁决。
    var fallback = (cut: min(max(ideal, low), high), cost: Double.greatestFiniteMagnitude)
    for row in low ... high {
      let cost = Double(smoothed[row]) + 0.001 * Double(abs(row - ideal))
      if cost < fallback.cost { fallback = (row, cost) }
    }
    return fallback.cut
  }

  private static func boxAverage(_ values: [Float], radius: Int) -> [Float] {
    guard !values.isEmpty else { return [] }
    var prefix = [Float](repeating: 0, count: values.count + 1)
    for (index, value) in values.enumerated() { prefix[index + 1] = prefix[index] + value }
    return (0 ..< values.count).map { index in
      let lower = max(0, index - radius)
      let upper = min(values.count - 1, index + radius)
      return (prefix[upper + 1] - prefix[lower]) / Float(upper - lower + 1)
    }
  }
}
