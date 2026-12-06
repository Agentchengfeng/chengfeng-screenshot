//
//  AnnotateTypographyAnalyzer.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Accelerate、CoreGraphics 与 Foundation。
 * [OUTPUT]: 提供 AnnotateTypographyAnalyzer、AnnotateTypographyFeatures 与 AnnotateNormalizedInkMask
 *           （Accelerate vDSP 加速提取 p98 归一化像素墨迹掩码，高速测量笔触粗细/墨迹密度、斜体倾角、横竖笔触比、书法离轴梯度与等宽节距）。
 * [POS]: 「原位改字」字形像素特征分析子模块，为 AnnotateVisualFontMatcher 提供目标与候选模板特征度量。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Accelerate
import CoreGraphics
import Foundation

nonisolated struct AnnotateTypographyFeatures: Sendable, Equatable {
  let inkDensity: CGFloat
  let strokeThicknessRatio: CGFloat
  let slantAngleDegrees: CGFloat
  let hvStrokeRatio: CGFloat
  let offAxisGradientRatio: CGFloat
  let serifTerminalRatio: CGFloat
  let monospaceRegularity: CGFloat
  let aspectRatio: CGFloat
}

nonisolated struct AnnotateNormalizedInkMask: Sendable {
  let width: Int
  let height: Int
  let values: [Float]
  let binaryInkCount: Int
  let isLightBackground: Bool
}

nonisolated enum AnnotateTypographyAnalyzer {
  static func extractTargetInkMask(
    cgImage: CGImage,
    imageSize: CGSize,
    glyphBounds: CGRect,
    cleanPlateCGImage: CGImage?,
    patchBounds: CGRect?
  ) -> AnnotateNormalizedInkMask? {
    let scaleX = CGFloat(cgImage.width) / imageSize.width
    let scaleY = CGFloat(cgImage.height) / imageSize.height
    guard scaleX > 0, scaleY > 0 else { return nil }

    let imagePixelBounds = CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
    let expandedGlyph = glyphBounds.standardized.insetBy(dx: -2, dy: -2)
    let glyphPixelRect = CGRect(
      x: floor(expandedGlyph.minX * scaleX),
      y: floor((imageSize.height - expandedGlyph.maxY) * scaleY),
      width: ceil(expandedGlyph.width * scaleX),
      height: ceil(expandedGlyph.height * scaleY)
    ).intersection(imagePixelBounds).integral

    guard !glyphPixelRect.isNull, glyphPixelRect.width >= 4, glyphPixelRect.height >= 5 else {
      return nil
    }

    let ringPx = 3
    let sampleRect = glyphPixelRect
      .insetBy(dx: -CGFloat(ringPx), dy: -CGFloat(ringPx))
      .intersection(imagePixelBounds)
      .integral
    guard let sampleCrop = cgImage.cropping(to: sampleRect) else { return nil }

    let sampleW = Int(sampleRect.width)
    let sampleH = Int(sampleRect.height)
    guard let srcRGBA = rasterizeRGBA(sampleCrop, width: sampleW, height: sampleH) else {
      return nil
    }

    let offsetX = Int(glyphPixelRect.minX - sampleRect.minX)
    let offsetY = Int(glyphPixelRect.minY - sampleRect.minY)
    let cropW = Int(glyphPixelRect.width)
    let cropH = Int(glyphPixelRect.height)

    var plateRGBA: [UInt8]?
    var plateW = 0
    var plateH = 0
    var plateOffsetX = 0
    var plateOffsetY = 0

    if let cleanPlateCGImage, let patchBounds, patchBounds.width > 0, patchBounds.height > 0 {
      let patchPixelRect = CGRect(
        x: (patchBounds.minX * scaleX).rounded(),
        y: ((imageSize.height - patchBounds.maxY) * scaleY).rounded(),
        width: max(1, (patchBounds.width * scaleX).rounded()),
        height: max(1, (patchBounds.height * scaleY).rounded())
      )
      plateW = cleanPlateCGImage.width
      plateH = cleanPlateCGImage.height
      if plateW >= 2, plateH >= 2,
         let bytes = rasterizeRGBA(cleanPlateCGImage, width: plateW, height: plateH) {
        plateRGBA = bytes
        plateOffsetX = Int(glyphPixelRect.minX - patchPixelRect.minX)
        plateOffsetY = Int(glyphPixelRect.minY - patchPixelRect.minY)
      }
    }

    let fallbackBg = estimatePerimeterCorners(srcRGBA: srcRGBA, sampleW: sampleW, sampleH: sampleH)
    let meanBgLum = (fallbackBg.tl.1 + fallbackBg.tr.1 + fallbackBg.bl.1 + fallbackBg.br.1) * 0.25
    let isLightBg = meanBgLum >= 0.48
    let inv255: Float = 1.0 / 255.0

    var rawContrast = [Float](repeating: 0, count: cropW * cropH)
    srcRGBA.withUnsafeBufferPointer { srcBuf in
      rawContrast.withUnsafeMutableBufferPointer { dstBuf in
        guard let sBase = srcBuf.baseAddress, let dBase = dstBuf.baseAddress else { return }
        if let plateRGBA {
          plateRGBA.withUnsafeBufferPointer { pBuf in
            guard let pBase = pBuf.baseAddress else { return }
            for y in 0 ..< cropH {
              let sy = min(max(offsetY + y, 0), sampleH - 1)
              let py = min(max(plateOffsetY + y, 0), plateH - 1)
              let sRow = sBase.advanced(by: sy * sampleW * 4)
              let pRow = pBase.advanced(by: py * plateW * 4)
              let dRow = dBase.advanced(by: y * cropW)
              for x in 0 ..< cropW {
                let sx = min(max(offsetX + x, 0), sampleW - 1) * 4
                let px = min(max(plateOffsetX + x, 0), plateW - 1) * 4
                let dr = Float(Int(sRow[sx]) - Int(pRow[px])) * inv255
                let dg = Float(Int(sRow[sx + 1]) - Int(pRow[px + 1])) * inv255
                let db = Float(Int(sRow[sx + 2]) - Int(pRow[px + 2])) * inv255
                dRow[x] = sqrt((dr * dr + dg * dg + db * db) * 0.33333334)
              }
            }
          }
        } else {
          for y in 0 ..< cropH {
            let sy = min(max(offsetY + y, 0), sampleH - 1)
            let v = cropH > 1 ? Float(y) / Float(cropH - 1) : 0.5
            let sRow = sBase.advanced(by: sy * sampleW * 4)
            let dRow = dBase.advanced(by: y * cropW)
            let lR = (1 - v) * fallbackBg.tl.0 + v * fallbackBg.bl.0
            let rR = (1 - v) * fallbackBg.tr.0 + v * fallbackBg.br.0
            let lG = (1 - v) * fallbackBg.tl.1 + v * fallbackBg.bl.1
            let rG = (1 - v) * fallbackBg.tr.1 + v * fallbackBg.br.1
            let lB = (1 - v) * fallbackBg.tl.2 + v * fallbackBg.bl.2
            let rB = (1 - v) * fallbackBg.tr.2 + v * fallbackBg.br.2
            let invW = cropW > 1 ? 1.0 / Float(cropW - 1) : 0
            for x in 0 ..< cropW {
              let u = Float(x) * invW
              let sx = min(max(offsetX + x, 0), sampleW - 1) * 4
              let dr = Float(sRow[sx]) * inv255 - (lR + u * (rR - lR))
              let dg = Float(sRow[sx + 1]) * inv255 - (lG + u * (rG - lG))
              let db = Float(sRow[sx + 2]) * inv255 - (lB + u * (rB - lB))
              dRow[x] = sqrt((dr * dr + dg * dg + db * db) * 0.33333334)
            }
          }
        }
      }
    }

    return normalizeAndTrimMask(rawContrast, width: cropW, height: cropH, isLightBackground: isLightBg)
  }

  /// Fast vDSP peak normalization & tight-bounds extraction.
  static func normalizeAndTrimMask(
    _ raw: [Float],
    width: Int,
    height: Int,
    isLightBackground: Bool
  ) -> AnnotateNormalizedInkMask? {
    let count = width * height
    guard count >= 12, raw.count >= count else { return nil }

    var maxVal: Float = 0
    vDSP_maxv(raw, 1, &maxVal, vDSP_Length(count))
    guard maxVal > 0.12 else { return nil }

    let peakRef = maxVal * 0.96
    let floorVal = max(0.04, peakRef * 0.12)
    var scale: Float = 1.0 / max(peakRef - floorVal, 0.05)
    var negFloorScaled: Float = -floorVal * scale
    var zero: Float = 0.0
    var one: Float = 1.0

    var normalized = [Float](repeating: 0, count: count)
    vDSP_vsmsa(raw, 1, &scale, &negFloorScaled, &normalized, 1, vDSP_Length(count))
    vDSP_vclip(normalized, 1, &zero, &one, &normalized, 1, vDSP_Length(count))

    // Row and column ink sums via vDSP_sve locate tight ink bounds in O(W + H) SIMD calls!
    var minY = height
    var maxY = -1
    var minX = width
    var maxX = -1

    normalized.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return }
      var y = 0
      while y < height {
        var rowSum: Float = 0
        vDSP_sve(base.advanced(by: y * width), 1, &rowSum, vDSP_Length(width))
        if rowSum >= 0.25 {
          if y < minY { minY = y }
          if y > maxY { maxY = y }
        }
        y += 1
      }
      guard maxY >= minY else { return }
      let activeRows = vDSP_Length(maxY - minY + 1)
      let topRowBase = base.advanced(by: minY * width)
      var x = 0
      while x < width {
        var colSum: Float = 0
        vDSP_sve(topRowBase.advanced(by: x), vDSP_Stride(width), &colSum, activeRows)
        if colSum >= 0.25 {
          if x < minX { minX = x }
          if x > maxX { maxX = x }
        }
        x += 1
      }
    }

    guard maxX >= minX, maxY >= minY else { return nil }
    let tw = maxX - minX + 1
    let th = maxY - minY + 1
    guard tw >= 3, th >= 4 else { return nil }

    var trimmed = [Float](repeating: 0, count: tw * th)
    normalized.withUnsafeBufferPointer { src in
      trimmed.withUnsafeMutableBufferPointer { dst in
        guard let sBase = src.baseAddress, let dBase = dst.baseAddress else { return }
        var y = 0
        while y < th {
          memcpy(
            dBase.advanced(by: y * tw),
            sBase.advanced(by: (minY + y) * width + minX),
            tw * MemoryLayout<Float>.stride
          )
          y += 1
        }
      }
    }

    var totalInk: Float = 0
    vDSP_sve(trimmed, 1, &totalInk, vDSP_Length(tw * th))
    let approxBinary = Int(totalInk.rounded())

    return AnnotateNormalizedInkMask(
      width: tw,
      height: th,
      values: trimmed,
      binaryInkCount: max(approxBinary, 1),
      isLightBackground: isLightBackground
    )
  }

  static func measureFeatures(of mask: AnnotateNormalizedInkMask, fullAnalysis: Bool) -> AnnotateTypographyFeatures {
    let w = mask.width
    let h = mask.height
    let n = w * h
    guard n > 0 else {
      return AnnotateTypographyFeatures(
        inkDensity: 0, strokeThicknessRatio: 0, slantAngleDegrees: 0,
        hvStrokeRatio: 1, offAxisGradientRatio: 0, serifTerminalRatio: 0,
        monospaceRegularity: 0.5, aspectRatio: 1
      )
    }

    var inkSum: Float = 0
    vDSP_sve(mask.values, 1, &inkSum, vDSP_Length(n))
    let inkDensity = CGFloat(inkSum) / CGFloat(n)

    // SIMD edge transition energy along X and Y:
    // |M(x+1, y) - M(x, y)| sums to ~2 * numVerticalStems * stemHeight!
    // |M(x, y+1) - M(x, y)| sums to ~2 * numHorizontalStrokes * strokeLength!
    var horizDiffSum: Float = 0
    var vertDiffSum: Float = 0
    var offAxisCount = 0
    var edgeCount = 0

    mask.values.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return }
      if w > 1 {
        var rowDiff = [Float](repeating: 0, count: w - 1)
        rowDiff.withUnsafeMutableBufferPointer { dBuf in
          guard let dPtr = dBuf.baseAddress else { return }
          var y = 0
          while y < h {
            let row = base.advanced(by: y * w)
            vDSP_vsub(row, 1, row.advanced(by: 1), 1, dPtr, 1, vDSP_Length(w - 1))
            vDSP_vabs(dPtr, 1, dPtr, 1, vDSP_Length(w - 1))
            var rs: Float = 0
            vDSP_sve(dPtr, 1, &rs, vDSP_Length(w - 1))
            horizDiffSum += rs
            y += 1
          }
        }
      }
      if h > 1 {
        let len = (h - 1) * w
        var colDiff = [Float](repeating: 0, count: len)
        colDiff.withUnsafeMutableBufferPointer { dBuf in
          guard let dPtr = dBuf.baseAddress else { return }
          vDSP_vsub(base, 1, base.advanced(by: w), 1, dPtr, 1, vDSP_Length(len))
          vDSP_vabs(dPtr, 1, dPtr, 1, vDSP_Length(len))
          vDSP_sve(dPtr, 1, &vertDiffSum, vDSP_Length(len))
        }
      }

      if w >= 4, h >= 4 {
        let step = 2
        var y = 1
        while y < h - 1 {
          let r0 = base.advanced(by: (y - 1) * w)
          let r2 = base.advanced(by: (y + 1) * w)
          let r1 = base.advanced(by: y * w)
          var x = 1
          while x < w - 1 {
            let gx = abs(r1[x + 1] - r1[x - 1])
            let gy = abs(r2[x] - r0[x])
            let hi = max(gx, gy)
            if hi > 0.18 {
              edgeCount += 1
              if min(gx, gy) > hi * 0.35 {
                offAxisCount += 1
              }
            }
            x += step
          }
          y += step
        }
      }
    }

    let halfPerim = max(CGFloat(horizDiffSum + vertDiffSum) * 0.5, 1.0)
    let meanStrokePx = CGFloat(inkSum) / halfPerim
    let strokeThicknessRatio = meanStrokePx / CGFloat(max(h, 1))
    // Songti/Serif has many thin horizontal strokes -> high vertDiffSum relative to horizDiffSum -> lower hvRatio.
    let hvStrokeRatio = min(max(CGFloat(horizDiffSum / max(vertDiffSum, 1.0)), 0.25), 2.5)
    let offAxisGradientRatio = edgeCount > 0 ? CGFloat(offAxisCount) / CGFloat(edgeCount) : 0

    let slantAngleDegrees = fullAnalysis ? estimateSlantAngleFast(mask: mask) : 0
    let monospaceRegularity = fullAnalysis ? estimateMonospaceRegularityFast(mask: mask) : 0.5

    return AnnotateTypographyFeatures(
      inkDensity: inkDensity,
      strokeThicknessRatio: strokeThicknessRatio,
      slantAngleDegrees: slantAngleDegrees,
      hvStrokeRatio: hvStrokeRatio,
      offAxisGradientRatio: offAxisGradientRatio,
      serifTerminalRatio: 0,
      monospaceRegularity: monospaceRegularity,
      aspectRatio: CGFloat(w) / CGFloat(max(h, 1))
    )
  }

  static func cropLeftPrefix(_ mask: AnnotateNormalizedInkMask, width: Int) -> AnnotateNormalizedInkMask {
    let cw = min(max(width, 1), mask.width)
    guard cw < mask.width else { return mask }
    var cropped = [Float](repeating: 0, count: cw * mask.height)
    mask.values.withUnsafeBufferPointer { src in
      cropped.withUnsafeMutableBufferPointer { dst in
        guard let sBase = src.baseAddress, let dBase = dst.baseAddress else { return }
        var y = 0
        while y < mask.height {
          memcpy(dBase.advanced(by: y * cw), sBase.advanced(by: y * mask.width), cw * MemoryLayout<Float>.stride)
          y += 1
        }
      }
    }
    return AnnotateNormalizedInkMask(
      width: cw,
      height: mask.height,
      values: cropped,
      binaryInkCount: mask.binaryInkCount,
      isLightBackground: mask.isLightBackground
    )
  }

  private static func estimateSlantAngleFast(mask: AnnotateNormalizedInkMask) -> CGFloat {
    let w = mask.width
    let h = mask.height
    guard w >= 6, h >= 8 else { return 0 }

    let midY = Float(h - 1) * 0.5
    let maxPad = Int(ceil(Float(h) * 0.34)) + 2
    let histLen = w + maxPad * 2
    var colHist = [Float](repeating: 0, count: histLen)
    let testAngles: [Double] = [-3, 0, 3, 6, 9, 12, 15]
    var energies = [CGFloat](repeating: 0, count: testAngles.count)

    mask.values.withUnsafeBufferPointer { src in
      colHist.withUnsafeMutableBufferPointer { hist in
        guard let sPtr = src.baseAddress, let hPtr = hist.baseAddress else { return }
        var aIdx = 0
        while aIdx < testAngles.count {
          let tanTheta = Float(tan(testAngles[aIdx] * .pi / 180.0))
          memset(hPtr, 0, histLen * MemoryLayout<Float>.stride)
          var y = 0
          while y < h {
            let shift = Int((tanTheta * (Float(y) - midY)).rounded()) + maxPad
            let row = sPtr.advanced(by: y * w)
            vDSP_vadd(hPtr.advanced(by: shift), 1, row, 1, hPtr.advanced(by: shift), 1, vDSP_Length(w))
            y += 1
          }
          var energy: Float = 0
          vDSP_svesq(hPtr, 1, &energy, vDSP_Length(histLen))
          energies[aIdx] = CGFloat(energy)
          aIdx += 1
        }
      }
    }

    guard let bestIdx = energies.indices.max(by: { energies[$0] < energies[$1] }) else { return 0 }
    if bestIdx > 0, bestIdx + 1 < energies.count {
      let e0 = energies[bestIdx - 1]
      let e1 = energies[bestIdx]
      let e2 = energies[bestIdx + 1]
      let denom = e0 - 2 * e1 + e2
      if abs(denom) > 1e-5 {
        let delta = 0.5 * (e0 - e2) / denom
        return CGFloat(testAngles[bestIdx]) + min(max(delta, -1), 1) * 3.0
      }
    }
    return CGFloat(testAngles[bestIdx])
  }

  private static func estimateMonospaceRegularityFast(mask: AnnotateNormalizedInkMask) -> CGFloat {
    let w = mask.width
    let h = mask.height
    var colProj = [Float](repeating: 0, count: w)
    mask.values.withUnsafeBufferPointer { buf in
      guard let base = buf.baseAddress else { return }
      var x = 0
      while x < w {
        var cs: Float = 0
        vDSP_sve(base.advanced(by: x), vDSP_Stride(w), &cs, vDSP_Length(h))
        colProj[x] = cs
        x += 1
      }
    }

    let valleyThreshold = Float(h) * 0.04
    var glyphCenters: [CGFloat] = []
    var startX: Int?
    var x = 0
    while x < w {
      let hasInk = colProj[x] > valleyThreshold
      if hasInk, startX == nil {
        startX = x
      } else if !hasInk, let s = startX {
        if x - s >= 2 { glyphCenters.append(CGFloat(s + x - 1) * 0.5) }
        startX = nil
      }
      x += 1
    }
    if let s = startX, w - s >= 2 {
      glyphCenters.append(CGFloat(s + w - 1) * 0.5)
    }

    guard glyphCenters.count >= 5 else { return 0.5 }
    var pitches: [CGFloat] = []
    for i in 1 ..< glyphCenters.count { pitches.append(glyphCenters[i] - glyphCenters[i - 1]) }
    let sortedPitches = pitches.sorted()
    let medianPitch = sortedPitches[sortedPitches.count / 2]
    guard medianPitch > 2 else { return 0.5 }
    let charPitches = pitches.filter { $0 <= medianPitch * 1.65 && $0 >= medianPitch * 0.45 }
    guard charPitches.count >= 4 else { return 0.5 }

    let mean = charPitches.reduce(0, +) / CGFloat(charPitches.count)
    let variance = charPitches.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / CGFloat(charPitches.count)
    return min(max(1.0 - (sqrt(variance) / max(mean, 1)) * 3.0, 0), 1)
  }

  private static func rasterizeRGBA(_ image: CGImage, width: Int, height: Int) -> [UInt8]? {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ok = bytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let ctx = CGContext(
        data: ptr.baseAddress,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return ok ? bytes : nil
  }

  private static func estimatePerimeterCorners(
    srcRGBA: [UInt8],
    sampleW: Int,
    sampleH: Int
  ) -> (tl: (Float, Float, Float), tr: (Float, Float, Float), bl: (Float, Float, Float), br: (Float, Float, Float)) {
    func patchMedian(xRange: Range<Int>, yRange: Range<Int>) -> (Float, Float, Float) {
      var rs: [Float] = [], gs: [Float] = [], bs: [Float] = []
      for y in yRange {
        for x in xRange {
          let idx = (y * sampleW + x) * 4
          rs.append(Float(srcRGBA[idx]) / 255.0)
          gs.append(Float(srcRGBA[idx + 1]) / 255.0)
          bs.append(Float(srcRGBA[idx + 2]) / 255.0)
        }
      }
      rs.sort(); gs.sort(); bs.sort()
      let mid = max(rs.count / 2, 0)
      guard !rs.isEmpty else { return (1, 1, 1) }
      return (rs[mid], gs[mid], bs[mid])
    }
    let rx = min(4, sampleW)
    let ry = min(4, sampleH)
    return (
      tl: patchMedian(xRange: 0 ..< rx, yRange: 0 ..< ry),
      tr: patchMedian(xRange: (sampleW - rx) ..< sampleW, yRange: 0 ..< ry),
      bl: patchMedian(xRange: 0 ..< rx, yRange: (sampleH - ry) ..< sampleH),
      br: patchMedian(xRange: (sampleW - rx) ..< sampleW, yRange: (sampleH - ry) ..< sampleH)
    )
  }
}
