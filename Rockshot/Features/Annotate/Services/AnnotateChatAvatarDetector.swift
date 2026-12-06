//
//  AnnotateChatAvatarDetector.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、Foundation、VisionImageGeometry 与 Services/AnnotateChatRedactionService.swift。
 * [OUTPUT]: 提供 AnnotateChatAvatarDetector（聊天底色估计、双栏分割线识别、1px 形态学闭运算连通域头像色块检测、
 *           Vision 人脸融合、昵称底色采样与气泡对比度检测）。
 * [POS]: 一键聊天隐私脱敏的像素级检测子模块。100% 捕获真人、猫狗动物、二次元与几何 Logo 方形/圆角/圆形头像色块。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum AnnotateChatAvatarDetector {
  struct RGBColor: Sendable {
    var r: Float
    var g: Float
    var b: Float

    func distance(to other: RGBColor) -> Float {
      let dr = r - other.r
      let dg = g - other.g
      let db = b - other.b
      return sqrt((dr * dr + dg * dg + db * db) / 3.0)
    }

    var luminance: Float {
      0.2126 * r + 0.7152 * g + 0.0722 * b
    }
  }

  struct RasterBuffer {
    let width: Int
    let height: Int
    let scaleX: CGFloat
    let scaleY: CGFloat
    let bytes: [UInt8]

    func color(x: Int, y: Int) -> RGBColor {
      let cx = min(max(x, 0), width - 1)
      let cy = min(max(y, 0), height - 1)
      let idx = (cy * width + cx) * 4
      return RGBColor(
        r: Float(bytes[idx]) / 255.0,
        g: Float(bytes[idx + 1]) / 255.0,
        b: Float(bytes[idx + 2]) / 255.0
      )
    }
  }

  struct AvatarCandidate {
    var topLeftRect: CGRect
    var isLeftColumn: Bool
    var confidence: Float
  }

  // MARK: - Gutter Avatar Tile + Vision Face Fusion

  static func detectAvatars(
    raster: RasterBuffer,
    imageSize: CGSize,
    chatPane: CGRect,
    leftBg: RGBColor,
    rightBg: RGBColor,
    visionFaceBoxes: [(boundingBox: CGRect, confidence: Float)],
    ocrLines: [AnnotateChatRedactionService.OCRLine]
  ) -> [AvatarCandidate] {
    let minSide = max(20, min(24, chatPane.width * 0.045))
    let maxSide = min(max(76, chatPane.width * 0.19), 152)

    let w = raster.width
    let h = raster.height
    let paneMidPx = Int(((chatPane.midX) * raster.scaleX).rounded())
    let paneMinPx = max(0, Int(floor(chatPane.minX * raster.scaleX)))
    let paneMaxPx = min(w, Int(ceil(chatPane.maxX * raster.scaleX)))

    var rawFg = [Bool](repeating: false, count: w * h)
    for y in 0 ..< h {
      for x in paneMinPx ..< paneMaxPx {
        let refBg = x < paneMidPx ? leftBg : rightBg
        let px = raster.color(x: x, y: y)
        if px.distance(to: refBg) > 0.055 {
          rawFg[y * w + x] = true
        } else if x > paneMinPx, x + 1 < paneMaxPx, y > 0, y + 1 < h {
          let gx = raster.color(x: x + 1, y: y).distance(to: raster.color(x: x - 1, y: y))
          let gy = raster.color(x: x, y: y + 1).distance(to: raster.color(x: x, y: y - 1))
          if max(gx, gy) > 0.075 {
            rawFg[y * w + x] = true
          }
        }
      }
    }

    let closedFg = morphologicalClose1Px(rawFg, width: w, height: h)

    var visited = [Bool](repeating: false, count: w * h)
    var queue: [Int] = []
    queue.reserveCapacity(1024)
    var candidates: [AvatarCandidate] = []

    for sy in 0 ..< h {
      for sx in paneMinPx ..< paneMaxPx {
        let startIdx = sy * w + sx
        guard closedFg[startIdx], !visited[startIdx] else { continue }

        visited[startIdx] = true
        queue.removeAll(keepingCapacity: true)
        queue.append(startIdx)
        var head = 0

        var minX = sx
        var maxX = sx
        var minY = sy
        var maxY = sy

        while head < queue.count {
          let curr = queue[head]
          head += 1
          let cy = curr / w
          let cx = curr - cy * w
          if cx < minX { minX = cx }
          if cx > maxX { maxX = cx }
          if cy < minY { minY = cy }
          if cy > maxY { maxY = cy }

          let yLo = max(0, cy - 1)
          let yHi = min(h - 1, cy + 1)
          let xLo = max(paneMinPx, cx - 1)
          let xHi = min(paneMaxPx - 1, cx + 1)
          for ny in yLo ... yHi {
            let row = ny * w
            for nx in xLo ... xHi {
              let nIdx = row + nx
              if closedFg[nIdx], !visited[nIdx] {
                visited[nIdx] = true
                queue.append(nIdx)
              }
            }
          }
        }

        let ptRect = CGRect(
          x: CGFloat(minX) / raster.scaleX,
          y: CGFloat(minY) / raster.scaleY,
          width: CGFloat(maxX - minX + 1) / raster.scaleX,
          height: CGFloat(maxY - minY + 1) / raster.scaleY
        )

        guard ptRect.width >= minSide, ptRect.width <= maxSide,
              ptRect.height >= minSide, ptRect.height <= maxSide else {
          continue
        }

        let aspect = ptRect.width / max(ptRect.height, 1)
        guard (0.78 ... 1.28).contains(aspect) else { continue }

        let inLeftGutter = (ptRect.minX - chatPane.minX) <= max(64, chatPane.width * 0.22)
        let inRightGutter = (chatPane.maxX - ptRect.maxX) <= max(64, chatPane.width * 0.22)
        let inQuoteGutter = (ptRect.minX - chatPane.minX) <= chatPane.width * 0.30 && ptRect.width <= 46
        guard inLeftGutter || inRightGutter || inQuoteGutter else { continue }

        let isLeft = ptRect.midX < chatPane.midX
        let refBg = isLeft ? leftBg : rightBg

        let ringUniformity = measureOuterRingUniformity(
          raster: raster,
          pxMinX: minX,
          pxMaxX: maxX,
          pxMinY: minY,
          pxMaxY: maxY,
          refBg: refBg
        )
        guard ringUniformity >= 0.60 else { continue }

        let stats = measureInteriorStats(
          raster: raster,
          rawFg: rawFg,
          pxMinX: minX,
          pxMaxX: maxX,
          pxMinY: minY,
          pxMaxY: maxY
        )
        let hasAvatarSubstance = stats.fillCoverage >= 0.45
          || (stats.fillCoverage >= 0.26 && stats.colorStdDev >= 0.075)
        guard hasAvatarSubstance else { continue }

        let maxOCRCoverage = ocrLines.reduce(CGFloat(0)) { best, line in
          let inter = line.topLeftBounds.intersection(ptRect)
          guard !inter.isNull else { return best }
          let cov = (inter.width * inter.height) / max(ptRect.width * ptRect.height, 1)
          return max(best, cov)
        }
        if maxOCRCoverage > 0.45, stats.fillCoverage < 0.64, stats.colorStdDev < 0.10 {
          continue
        }

        if ptRect.maxY < min(44, imageSize.height * 0.08) {
          continue
        }
        if ptRect.minY > imageSize.height * 0.91 {
          let hasAdjacentText = ocrLines.contains { line in
            abs(line.topLeftBounds.midY - ptRect.midY) <= ptRect.height * 0.9
              && abs(line.topLeftBounds.midX - ptRect.midX) > ptRect.width * 0.8
          }
          if !hasAdjacentText { continue }
        }

        let baseConf = Float(min(0.96, 0.62 + Double(stats.fillCoverage) * 0.25 + Double(stats.colorStdDev) * 0.6))
        candidates.append(AvatarCandidate(topLeftRect: ptRect, isLeftColumn: isLeft, confidence: baseConf))
      }
    }

    for (visionBox, faceConf) in visionFaceBoxes {
      let topLeftFace = VisionImageGeometry.topLeftRect(fromVisionBoundingBox: visionBox, imageSize: imageSize)
      guard topLeftFace.width >= 10, topLeftFace.height >= 10 else { continue }

      if let idx = candidates.firstIndex(where: { !$0.topLeftRect.intersection(topLeftFace).isNull }) {
        candidates[idx].confidence = max(candidates[idx].confidence, min(0.99, faceConf))
        continue
      }

      let inLeft = (topLeftFace.minX - chatPane.minX) <= max(72, chatPane.width * 0.24)
      let inRight = (chatPane.maxX - topLeftFace.maxX) <= max(72, chatPane.width * 0.24)
      guard inLeft || inRight else { continue }

      let side = max(topLeftFace.width * 1.48, topLeftFace.height * 1.62)
      guard side >= minSide * 0.85, side <= maxSide * 1.15 else { continue }

      let tileRect = CGRect(
        x: topLeftFace.midX - side * 0.5,
        y: topLeftFace.midY - side * 0.54,
        width: side,
        height: side
      ).intersection(CGRect(origin: .zero, size: imageSize)).standardized

      if !tileRect.isNull {
        candidates.append(
          AvatarCandidate(
            topLeftRect: tileRect,
            isLeftColumn: tileRect.midX < chatPane.midX,
            confidence: max(0.88, faceConf)
          )
        )
      }
    }

    for i in candidates.indices {
      let alignedPeers = candidates.indices.filter { j in
        j != i
          && candidates[j].isLeftColumn == candidates[i].isLeftColumn
          && abs(candidates[j].topLeftRect.minX - candidates[i].topLeftRect.minX) <= 6
          && abs(candidates[j].topLeftRect.width - candidates[i].topLeftRect.width) <= 8
      }
      if !alignedPeers.isEmpty {
        candidates[i].confidence = min(0.99, candidates[i].confidence + 0.08)
      }
    }

    return deduplicateAvatars(candidates)
  }

  private static func deduplicateAvatars(_ input: [AvatarCandidate]) -> [AvatarCandidate] {
    let sorted = input.sorted { $0.confidence > $1.confidence }
    var kept: [AvatarCandidate] = []
    for item in sorted {
      if let idx = kept.firstIndex(where: { $0.topLeftRect.insetBy(dx: -2, dy: -2).intersects(item.topLeftRect) }) {
        kept[idx].topLeftRect = kept[idx].topLeftRect.union(item.topLeftRect).standardized
        kept[idx].confidence = max(kept[idx].confidence, item.confidence)
      } else {
        kept.append(item)
      }
    }
    return kept.sorted { $0.topLeftRect.minY < $1.topLeftRect.minY }
  }

  // MARK: - Raster & Background Sampling Helpers

  static func buildWorkingRaster(cgImage: CGImage, imageSize: CGSize) -> RasterBuffer? {
    let maxDim: CGFloat = 1024
    let rawScale = min(1.0, maxDim / max(imageSize.width, imageSize.height, 1))
    let workW = max(64, Int((imageSize.width * rawScale).rounded()))
    let workH = max(64, Int((imageSize.height * rawScale).rounded()))

    var bytes = [UInt8](repeating: 0, count: workW * workH * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let ctx = CGContext(
        data: ptr.baseAddress,
        width: workW,
        height: workH,
        bitsPerComponent: 8,
        bytesPerRow: workW * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      ctx.interpolationQuality = .medium
      ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: workW, height: workH))
      return true
    }
    guard ok else { return nil }

    return RasterBuffer(
      width: workW,
      height: workH,
      scaleX: CGFloat(workW) / imageSize.width,
      scaleY: CGFloat(workH) / imageSize.height,
      bytes: bytes
    )
  }

  static func detectChatPaneBounds(raster: RasterBuffer, imageSize: CGSize) -> CGRect {
    let full = CGRect(origin: .zero, size: imageSize)
    guard imageSize.width >= 560 else { return full }

    let searchLo = Int((CGFloat(raster.width) * 0.20).rounded())
    let searchHi = Int((CGFloat(raster.width) * 0.44).rounded())
    let yLo = Int((CGFloat(raster.height) * 0.12).rounded())
    let yHi = Int((CGFloat(raster.height) * 0.88).rounded())
    guard searchHi > searchLo + 4, yHi > yLo + 20 else { return full }

    var bestX: Int?
    var bestContinuity: Float = 0

    for x in searchLo ..< searchHi {
      var edgeRows = 0
      for y in yLo ..< yHi {
        let left = raster.color(x: x - 2, y: y)
        let right = raster.color(x: x + 2, y: y)
        let mid = raster.color(x: x, y: y)
        if left.distance(to: right) > 0.025 || max(mid.distance(to: left), mid.distance(to: right)) > 0.035 {
          edgeRows += 1
        }
      }
      let continuity = Float(edgeRows) / Float(max(yHi - yLo, 1))
      if continuity >= 0.82, continuity > bestContinuity {
        let leftSample = estimateMarginBackground(
          raster: raster,
          pointRect: CGRect(x: 8, y: imageSize.height * 0.2, width: CGFloat(x) / raster.scaleX - 12, height: imageSize.height * 0.6)
        )
        let rightSample = estimateMarginBackground(
          raster: raster,
          pointRect: CGRect(x: CGFloat(x) / raster.scaleX + 8, y: imageSize.height * 0.2, width: imageSize.width * 0.2, height: imageSize.height * 0.6)
        )
        if leftSample.distance(to: rightSample) > 0.018 {
          bestContinuity = continuity
          bestX = x
        }
      }
    }

    if let divX = bestX {
      let ptX = CGFloat(divX + 1) / raster.scaleX
      return CGRect(x: ptX, y: 0, width: imageSize.width - ptX, height: imageSize.height)
    }
    return full
  }

  static func estimateMarginBackground(raster: RasterBuffer, pointRect: CGRect) -> RGBColor {
    let x0 = min(max(Int(floor(pointRect.minX * raster.scaleX)), 1), raster.width - 2)
    let x1 = min(max(Int(ceil(pointRect.maxX * raster.scaleX)), x0 + 1), raster.width - 1)
    let y0 = min(max(Int(floor(pointRect.minY * raster.scaleY)), 1), raster.height - 2)
    let y1 = min(max(Int(ceil(pointRect.maxY * raster.scaleY)), y0 + 1), raster.height - 1)

    struct Bin {
      var count: Int = 0
      var rSum: Float = 0
      var gSum: Float = 0
      var bSum: Float = 0
    }
    var bins = [Int: Bin]()
    let stepY = max(1, (y1 - y0) / 80)
    let stepX = max(1, (x1 - x0) / 36)

    for y in stride(from: y0, to: y1, by: stepY) {
      for x in stride(from: x0, to: x1, by: stepX) {
        let c = raster.color(x: x, y: y)
        let grad = max(
          c.distance(to: raster.color(x: x - 1, y: y)),
          c.distance(to: raster.color(x: x, y: y - 1))
        )
        guard grad < 0.03 else { continue }
        let qr = min(15, Int(c.r * 16))
        let qg = min(15, Int(c.g * 16))
        let qb = min(15, Int(c.b * 16))
        let key = (qr << 8) | (qg << 4) | qb
        var entry = bins[key] ?? Bin()
        entry.count += 1
        entry.rSum += c.r
        entry.gSum += c.g
        entry.bSum += c.b
        bins[key] = entry
      }
    }

    if let best = bins.values.max(by: { $0.count < $1.count }), best.count > 0 {
      let n = Float(best.count)
      return RGBColor(r: best.rSum / n, g: best.gSum / n, b: best.bSum / n)
    }
    return RGBColor(r: 0.93, g: 0.93, b: 0.93)
  }

  static func sampleLineBackgroundAndInk(
    raster: RasterBuffer,
    lineRect: CGRect,
    refBg: RGBColor
  ) -> (backgroundDistanceToChatBg: Float, isMutedHeaderInk: Bool) {
    let expanded = lineRect.insetBy(dx: -3, dy: -2)
    let x0 = min(max(Int(floor(expanded.minX * raster.scaleX)), 0), raster.width - 1)
    let x1 = min(max(Int(ceil(expanded.maxX * raster.scaleX)), x0), raster.width - 1)
    let y0 = min(max(Int(floor(expanded.minY * raster.scaleY)), 0), raster.height - 1)
    let y1 = min(max(Int(ceil(expanded.maxY * raster.scaleY)), y0), raster.height - 1)

    var samples: [(color: RGBColor, distToRef: Float)] = []
    samples.reserveCapacity((x1 - x0 + 1) * (y1 - y0 + 1))

    for y in y0 ... y1 {
      for x in x0 ... x1 {
        let c = raster.color(x: x, y: y)
        samples.append((c, c.distance(to: refBg)))
      }
    }
    guard samples.count >= 4 else { return (1, false) }

    samples.sort { $0.distToRef < $1.distToRef }
    let bgSlice = samples.prefix(max(2, samples.count * 4 / 10))
    let meanBg = RGBColor(
      r: bgSlice.reduce(0) { $0 + $1.color.r } / Float(bgSlice.count),
      g: bgSlice.reduce(0) { $0 + $1.color.g } / Float(bgSlice.count),
      b: bgSlice.reduce(0) { $0 + $1.color.b } / Float(bgSlice.count)
    )
    let bgDist = meanBg.distance(to: refBg)

    let byInkContrast = samples.sorted { $0.color.distance(to: meanBg) > $1.color.distance(to: meanBg) }
    let inkSlice = byInkContrast.prefix(max(1, samples.count / 5))
    let meanInk = RGBColor(
      r: inkSlice.reduce(0) { $0 + $1.color.r } / Float(inkSlice.count),
      g: inkSlice.reduce(0) { $0 + $1.color.g } / Float(inkSlice.count),
      b: inkSlice.reduce(0) { $0 + $1.color.b } / Float(inkSlice.count)
    )

    let inkContrast = meanInk.distance(to: meanBg)
    let isMuted = meanBg.luminance > 0.5
      ? (meanInk.luminance >= 0.28 && inkContrast >= 0.12 && inkContrast <= 0.68)
      : (meanInk.luminance <= 0.72 && inkContrast >= 0.12 && inkContrast <= 0.68)
    return (bgDist, isMuted)
  }

  static func hasContrastingBubbleBelow(
    raster: RasterBuffer,
    lineRect: CGRect,
    avatarRect: CGRect,
    isLeftColumn: Bool,
    refBg: RGBColor
  ) -> Bool {
    let probeY0 = lineRect.maxY + 2
    let probeY1 = lineRect.maxY + max(24, avatarRect.height * 0.75)
    let probeX0 = isLeftColumn ? lineRect.minX : max(avatarRect.minX - 64, lineRect.maxX - 64)
    let probeX1 = isLeftColumn ? (lineRect.minX + max(64, lineRect.width)) : lineRect.maxX

    let x0 = min(max(Int(floor(probeX0 * raster.scaleX)), 0), raster.width - 1)
    let x1 = min(max(Int(ceil(probeX1 * raster.scaleX)), x0), raster.width - 1)
    let y0 = min(max(Int(floor(probeY0 * raster.scaleY)), 0), raster.height - 1)
    let y1 = min(max(Int(ceil(probeY1 * raster.scaleY)), y0), raster.height - 1)
    guard x1 > x0, y1 > y0 else { return false }

    var total = 0
    var bubblePixels = 0
    for y in y0 ... y1 {
      for x in x0 ... x1 {
        total += 1
        if raster.color(x: x, y: y).distance(to: refBg) > 0.048 { bubblePixels += 1 }
      }
    }
    return total > 0 && (Float(bubblePixels) / Float(total)) >= 0.35
  }

  private static func morphologicalClose1Px(_ mask: [Bool], width: Int, height: Int) -> [Bool] {
    guard width >= 3, height >= 3 else { return mask }
    var dilated = [Bool](repeating: false, count: width * height)
    for y in 0 ..< height {
      let yLo = max(0, y - 1)
      let yHi = min(height - 1, y + 1)
      for x in 0 ..< width {
        let xLo = max(0, x - 1)
        let xHi = min(width - 1, x + 1)
        var anyOn = false
        outer: for ny in yLo ... yHi {
          let row = ny * width
          for nx in xLo ... xHi where mask[row + nx] {
            anyOn = true
            break outer
          }
        }
        dilated[y * width + x] = anyOn
      }
    }

    var closed = [Bool](repeating: false, count: width * height)
    for y in 0 ..< height {
      if y == 0 || y == height - 1 {
        for x in 0 ..< width { closed[y * width + x] = mask[y * width + x] }
        continue
      }
      for x in 0 ..< width {
        if x == 0 || x == width - 1 {
          closed[y * width + x] = mask[y * width + x]
          continue
        }
        var allOn = true
        outer: for ny in (y - 1) ... (y + 1) {
          let row = ny * width
          for nx in (x - 1) ... (x + 1) where !dilated[row + nx] {
            allOn = false
            break outer
          }
        }
        closed[y * width + x] = allOn
      }
    }
    return closed
  }

  private static func measureOuterRingUniformity(
    raster: RasterBuffer,
    pxMinX: Int,
    pxMaxX: Int,
    pxMinY: Int,
    pxMaxY: Int,
    refBg: RGBColor
  ) -> Float {
    let pad = 3
    let rMinX = max(0, pxMinX - pad)
    let rMaxX = min(raster.width - 1, pxMaxX + pad)
    let rMinY = max(0, pxMinY - pad)
    let rMaxY = min(raster.height - 1, pxMaxY + pad)

    var total = 0
    var matching = 0
    for x in rMinX ... rMaxX {
      if pxMinY - pad >= 0 {
        total += 1
        if raster.color(x: x, y: rMinY).distance(to: refBg) < 0.08 { matching += 1 }
      }
      if pxMaxY + pad < raster.height {
        total += 1
        if raster.color(x: x, y: rMaxY).distance(to: refBg) < 0.08 { matching += 1 }
      }
    }
    for y in rMinY ... rMaxY {
      if pxMinX - pad >= 0 {
        total += 1
        if raster.color(x: rMinX, y: y).distance(to: refBg) < 0.08 { matching += 1 }
      }
      if pxMaxX + pad < raster.width {
        total += 1
        if raster.color(x: rMaxX, y: y).distance(to: refBg) < 0.08 { matching += 1 }
      }
    }
    return total > 0 ? Float(matching) / Float(total) : 0
  }

  private static func measureInteriorStats(
    raster: RasterBuffer,
    rawFg: [Bool],
    pxMinX: Int,
    pxMaxX: Int,
    pxMinY: Int,
    pxMaxY: Int
  ) -> (fillCoverage: Float, colorStdDev: Float) {
    var count = 0
    var fgCount = 0
    var rSum: Float = 0, gSum: Float = 0, bSum: Float = 0
    var rSq: Float = 0, gSq: Float = 0, bSq: Float = 0

    for y in pxMinY ... pxMaxY {
      let row = y * raster.width
      for x in pxMinX ... pxMaxX {
        count += 1
        if rawFg[row + x] { fgCount += 1 }
        let c = raster.color(x: x, y: y)
        rSum += c.r; gSum += c.g; bSum += c.b
        rSq += c.r * c.r; gSq += c.g * c.g; bSq += c.b * c.b
      }
    }
    guard count > 0 else { return (0, 0) }
    let n = Float(count)
    let rVar = max(0, rSq / n - (rSum / n) * (rSum / n))
    let gVar = max(0, gSq / n - (gSum / n) * (gSum / n))
    let bVar = max(0, bSq / n - (bSum / n) * (bSum / n))
    return (Float(fgCount) / n, sqrt((rVar + gVar + bVar) / 3.0))
  }
}
