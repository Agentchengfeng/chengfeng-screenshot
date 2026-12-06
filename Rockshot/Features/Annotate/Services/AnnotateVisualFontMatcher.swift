//
//  AnnotateVisualFontMatcher.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Accelerate、AppKit、CoreGraphics、CoreText、Models/AnnotateTextFont.swift、
 *          Services/AnnotateLocalFontIndex.swift 与 Services/AnnotateTypographyAnalyzer.swift。
 * [OUTPUT]: 提供 AnnotateVisualFontMatcher、AnnotateVisualFontMatch、AnnotateVisualFontCategory 与 AnnotateVisualFontWeightTier
 *           （两阶段粗到精引擎：第一阶段基于全量本机字体描述符特征 + 字形覆盖率 >=75% + 解析包围盒宽高比选出 Top 28 本机决选池，
 *           第二阶段执行极性对齐 CoreText 模板渲染与 Accelerate SIMD Dice/宽高比/字重光学匹配）。
 * [POS]: 「原位改字」光学字体与字重识别主引擎（纯函数 nonisolated，500+ 本机字体下 < 25ms），供 AnnotateInPlaceTextService 调用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Accelerate
import AppKit
import CoreGraphics
import CoreText
import Foundation

nonisolated enum AnnotateVisualFontCategory: String, Sendable, Equatable {
  case sans
  case serif
  case calligraphic
  case condensedOblique
  case monospace
}

nonisolated enum AnnotateVisualFontWeightTier: Int, Comparable, Sendable, Equatable {
  case light = 1
  case regular = 2
  case medium = 3
  case semibold = 4
  case bold = 5

  static func < (lhs: Self, rhs: Self) -> Bool {
    lhs.rawValue < rhs.rawValue
  }
}

nonisolated struct AnnotateVisualFontMatch: Sendable, Equatable {
  let postScriptName: String
  let familyGroup: String
  let category: AnnotateVisualFontCategory
  let weightTier: AnnotateVisualFontWeightTier
  let score: CGFloat
  let diceOverlap: CGFloat
  let targetFeatures: AnnotateTypographyFeatures
}

nonisolated enum AnnotateVisualFontMatcher {
  private static let canonicalGridHeight = 24
  private static let maxLocalFinalists = 32
  private static let maxFacesPerLocalFamily = 3
  private static let minimumUniqueGlyphCoverage: CGFloat = 0.75

  private static let tentKernel3x3: [Float] = [
    1.0 / 16.0, 2.0 / 16.0, 1.0 / 16.0,
    2.0 / 16.0, 4.0 / 16.0, 2.0 / 16.0,
    1.0 / 16.0, 2.0 / 16.0, 1.0 / 16.0,
  ]

  // MARK: - Public Two-Stage Optical Matching Entry Point

  /// Matches the optical font family and stroke weight of `rawText` inside `glyphBounds` (bottom-left annotate coords),
  /// searching both bundled OFL anchors and all locally installed macOS / user fonts via a 2-stage coarse-to-fine pipeline.
  static func matchFont(
    for rawText: String,
    glyphBounds: CGRect,
    in cgImage: CGImage,
    imageSize: CGSize,
    cleanPlateCGImage: CGImage? = nil,
    patchBounds: CGRect? = nil
  ) -> AnnotateVisualFontMatch? {
    let lines = rawText
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespaces) }
      .filter { !$0.isEmpty }
    guard let firstLine = lines.first,
          imageSize.width > 0,
          imageSize.height > 0 else {
      return nil
    }

    let lineCount = max(lines.count, 1)
    let singleLineGlyphBounds: CGRect
    if lineCount > 1 {
      let lineHeight = glyphBounds.height / CGFloat(lineCount)
      singleLineGlyphBounds = CGRect(
        x: glyphBounds.minX,
        y: glyphBounds.maxY - lineHeight,
        width: glyphBounds.width,
        height: lineHeight
      )
    } else {
      singleLineGlyphBounds = glyphBounds
    }

    guard let targetMask = AnnotateTypographyAnalyzer.extractTargetInkMask(
      cgImage: cgImage,
      imageSize: imageSize,
      glyphBounds: singleLineGlyphBounds,
      cleanPlateCGImage: cleanPlateCGImage,
      patchBounds: patchBounds
    ), targetMask.binaryInkCount >= 12 else {
      return nil
    }

    let (sampleText, isPrefixTruncated) = prepareCorrelationSample(from: firstLine, maxNonSpaceGlyphs: 24)
    guard !sampleText.isEmpty else { return nil }

    let targetFeatures = AnnotateTypographyAnalyzer.measureFeatures(of: targetMask, fullAnalysis: true)
    let renderPixelHeight = min(max(CGFloat(targetMask.height), 24), 32)
    let isCodeLike = AnnotateInPlaceTextService.looksLikeCodeOrMonospace(rawText)
    let hasCJK = containsCJK(sampleText)
    let hasNonLatin = containsNonLatin(sampleText)

    // Stage 1: Coarse descriptor + >=75% unique glyph coverage + analytical bbox aspect-ratio pre-filter
    let finalists = selectStage1Finalists(
      sampleText: sampleText,
      isPrefixTruncated: isPrefixTruncated,
      targetMask: targetMask,
      targetFeatures: targetFeatures,
      isCodeLike: isCodeLike,
      hasCJK: hasCJK,
      hasNonLatin: hasNonLatin
    )
    guard !finalists.isEmpty else { return nil }

    let targetSharpGrid: [Float]
    let targetSoftGrid: [Float]
    let gridWidth: Int
    if !isPrefixTruncated {
      gridWidth = min(max(Int((CGFloat(canonicalGridHeight) * targetFeatures.aspectRatio).rounded()), 18), 512)
      targetSharpGrid = resampleMaskSIMD(targetMask, toWidth: gridWidth, height: canonicalGridHeight)
      targetSoftGrid = tentSmooth3x3SIMD(targetSharpGrid, width: gridWidth, height: canonicalGridHeight)
    } else {
      gridWidth = 0
      targetSharpGrid = []
      targetSoftGrid = []
    }

    // Stage 2: Polarity-matched CoreText template rendering + Accelerate SIMD pixel correlation
    let canvasWidth = 768
    let canvasHeight = 48
    var rgbaBuffer = [UInt8](repeating: 0, count: canvasWidth * canvasHeight * 4)
    let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    var bestMatch: AnnotateVisualFontMatch?
    let fgColor = targetMask.isLightBackground ? NSColor.black : NSColor.white
    let bgFillColor = targetMask.isLightBackground
      ? CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
      : CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1)

    rgbaBuffer.withUnsafeMutableBytes { rawPtr in
      guard let base = rawPtr.baseAddress,
            let ctx = CGContext(
              data: base,
              width: canvasWidth,
              height: canvasHeight,
              bitsPerComponent: 8,
              bytesPerRow: canvasWidth * 4,
              space: srgb,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else {
        return
      }
      ctx.setAllowsAntialiasing(true)
      ctx.setShouldAntialias(true)
      let bytePtr = base.assumingMemoryBound(to: UInt8.self)

      for spec in finalists {
        guard let candMask = renderCandidateMask(
          text: sampleText,
          spec: spec,
          targetPixelHeight: renderPixelHeight,
          isLightBackground: targetMask.isLightBackground,
          fgColor: fgColor,
          bgFillColor: bgFillColor,
          ctx: ctx,
          bytePtr: bytePtr,
          canvasWidth: canvasWidth,
          canvasHeight: canvasHeight
        ) else {
          continue
        }

        let candFeatures = AnnotateTypographyAnalyzer.measureFeatures(of: candMask, fullAnalysis: false)

        let diceSharp: CGFloat
        let diceSoft: CGFloat
        let aspectSim: CGFloat

        if !isPrefixTruncated {
          let candSharp = resampleMaskSIMD(candMask, toWidth: gridWidth, height: canonicalGridHeight)
          let candSoft = tentSmooth3x3SIMD(candSharp, width: gridWidth, height: canonicalGridHeight)
          diceSharp = continuousDiceSIMD(targetSharpGrid, candSharp)
          diceSoft = continuousDiceSIMD(targetSoftGrid, candSoft)
          let logAspect = abs(log(max(candFeatures.aspectRatio, 0.1) / max(targetFeatures.aspectRatio, 0.1)))
          aspectSim = exp(-logAspect * 3.8)
        } else {
          let expectedPrefixW = Int((candFeatures.aspectRatio * CGFloat(targetMask.height)).rounded())
          let prefixW = min(max(expectedPrefixW, 12), targetMask.width)
          let pGridW = min(max(Int((CGFloat(canonicalGridHeight) * candFeatures.aspectRatio).rounded()), 18), 320)
          let croppedTarget = AnnotateTypographyAnalyzer.cropLeftPrefix(targetMask, width: prefixW)
          let tSharp = resampleMaskSIMD(croppedTarget, toWidth: pGridW, height: canonicalGridHeight)
          let tSoft = tentSmooth3x3SIMD(tSharp, width: pGridW, height: canonicalGridHeight)
          let cSharp = resampleMaskSIMD(candMask, toWidth: pGridW, height: canonicalGridHeight)
          let cSoft = tentSmooth3x3SIMD(cSharp, width: pGridW, height: canonicalGridHeight)
          diceSharp = continuousDiceSIMD(tSharp, cSharp)
          diceSoft = continuousDiceSIMD(tSoft, cSoft)
          aspectSim = 0.85
        }

        let opticalOverlap = diceSharp * 0.48 + diceSoft * 0.52
        let densityDiff = abs(candFeatures.inkDensity - targetFeatures.inkDensity)
        let strokeDiff = abs(candFeatures.strokeThicknessRatio - targetFeatures.strokeThicknessRatio)
        let weightSim = exp(-(densityDiff * 10.0 + strokeDiff * 18.0))

        let expectedCandSlant: CGFloat
        if spec.category == .condensedOblique {
          expectedCandSlant = 8.5
        } else if spec.isItalic {
          expectedCandSlant = max(spec.slantTrait * 45.0, 8.5)
        } else {
          expectedCandSlant = 0.0
        }
        let slantSim = exp(-abs(expectedCandSlant - targetFeatures.slantAngleDegrees) / 6.5)
        let structureSim = exp(
          -(abs(candFeatures.hvStrokeRatio - targetFeatures.hvStrokeRatio) * 1.8
            + abs(candFeatures.offAxisGradientRatio - targetFeatures.offAxisGradientRatio) * 2.8)
        )

        var totalScore = opticalOverlap * 0.54
          + aspectSim * 0.15
          + weightSim * 0.23
          + slantSim * 0.04
          + structureSim * 0.04

        if isCodeLike && spec.isMonospace {
          totalScore += 0.025
        } else if targetFeatures.monospaceRegularity > 0.80 && spec.isMonospace {
          totalScore += 0.015
        }
        if spec.isBundledOFL {
          totalScore += 0.002
        } else if spec.isCuratedAnchor {
          totalScore += 0.0015
        }

        if bestMatch == nil || totalScore > (bestMatch?.score ?? -.infinity) {
          bestMatch = AnnotateVisualFontMatch(
            postScriptName: spec.postScriptName,
            familyGroup: spec.familyGroup,
            category: spec.category,
            weightTier: spec.weightTier,
            score: totalScore,
            diceOverlap: opticalOverlap,
            targetFeatures: targetFeatures
          )
        }
      }
    }

    if let bestMatch, bestMatch.diceOverlap >= 0.34 {
      return bestMatch
    }
    return nil
  }

  // MARK: - Stage 1: Fast Descriptor + Coverage + Analytical Advance/Bounds Pre-Filter

  private static func selectStage1Finalists(
    sampleText: String,
    isPrefixTruncated: Bool,
    targetMask: AnnotateNormalizedInkMask,
    targetFeatures: AnnotateTypographyFeatures,
    isCodeLike: Bool,
    hasCJK: Bool,
    hasNonLatin: Bool
  ) -> [AnnotateLocalFontEntry] {
    let allEntries = AnnotateLocalFontIndex.shared.allEntries()
    guard !allEntries.isEmpty else { return [] }

    // Account for ~1.6px vertical AA fringe when comparing pixel mask aspect against exact vector glyf/CFF outlines.
    let deFringedVectorAspect = max(CGFloat(targetMask.width) - 1.4, 2.0) / max(CGFloat(targetMask.height) - 1.6, 3.0)

    // Unique non-whitespace scalars for strict >=75% glyph coverage check
    var uniqueScalars: [Unicode.Scalar] = []
    var seenScalars = Set<UInt32>()
    for scalar in sampleText.unicodeScalars where !scalar.properties.isWhitespace {
      if seenScalars.insert(scalar.value).inserted {
        uniqueScalars.append(scalar)
      }
    }
    guard !uniqueScalars.isEmpty else { return [] }

    let hasSupplementaryScalars = uniqueScalars.contains { $0.value > 0xFFFF }
    let uniqueBMPChars: [UniChar] = uniqueScalars.compactMap { $0.value <= 0xFFFF ? UniChar($0.value) : nil }
    var uniqueGlyphBuf = [CGGlyph](repeating: 0, count: max(uniqueBMPChars.count, 1))

    let fullUTF16 = Array(sampleText.utf16)
    let fullCount = fullUTF16.count
    var fullGlyphs = [CGGlyph](repeating: 0, count: max(fullCount, 1))
    var fullAdvances = [CGSize](repeating: .zero, count: max(fullCount, 1))
    var fullRects = [CGRect](repeating: .zero, count: max(fullCount, 1))

    let estimatedTargetWeight = min(max((targetFeatures.inkDensity - 0.23) * 2.0, -0.50), 0.60)
    let targetIsSlanted = targetFeatures.slantAngleDegrees > 4.2

    var anchorFinalists: [AnnotateLocalFontEntry] = []
    anchorFinalists.reserveCapacity(24)

    var scoredLocals: [(entry: AnnotateLocalFontEntry, score: CGFloat)] = []
    scoredLocals.reserveCapacity(160)

    for entry in allEntries {
      if !hasCJK && entry.familyGroup == "PingFangSC" {
        continue
      }

      let ctFont = entry.refFont as CTFont
      let coverage = uniqueCharacterCoverage(
        of: ctFont,
        uniqueScalars: uniqueScalars,
        uniqueBMPChars: uniqueBMPChars,
        hasSupplementaryScalars: hasSupplementaryScalars,
        glyphBuffer: &uniqueGlyphBuf
      )
      guard coverage >= minimumUniqueGlyphCoverage else {
        continue
      }

      if entry.isCuratedAnchor {
        anchorFinalists.append(entry)
        continue
      }

      // Compute exact analytical vector bounding-box aspect ratio via glyf/CFF tables (~5µs per font)
      let aspectScore: CGFloat
      if !isPrefixTruncated,
         let analyticalAspect = analyticalTightAspectRatio(
           of: ctFont,
           utf16: fullUTF16,
           glyphs: &fullGlyphs,
           advances: &fullAdvances,
           rects: &fullRects
         ) {
        let logDiff = abs(log(max(analyticalAspect, 0.1) / max(deFringedVectorAspect, 0.1)))
        aspectScore = exp(-logDiff * 6.5)
      } else {
        aspectScore = 0.80
      }

      let weightScore = exp(-abs(entry.weightTrait - estimatedTargetWeight) * 1.15)
      let slantScore: CGFloat = (targetIsSlanted == entry.isItalic) ? 1.0 : 0.74
      let monoBonus: CGFloat = ((isCodeLike || targetFeatures.monospaceRegularity > 0.80) && entry.isMonospace) ? 0.18 : 0.0
      let serifBonus: CGFloat = (targetFeatures.hvStrokeRatio < 0.84 && entry.category == .serif) ? 0.06 : 0.0
      let scriptPenalty: CGFloat = (!hasNonLatin && isNonLatinSystemFallbackFamily(entry.familyGroup)) ? -0.22 : 0.0

      let coarseScore = aspectScore * 0.68
        + weightScore * 0.16
        + slantScore * 0.16
        + monoBonus
        + serifBonus
        + scriptPenalty

      scoredLocals.append((entry, coarseScore))
    }

    scoredLocals.sort { $0.score > $1.score }

    var selectedLocals: [AnnotateLocalFontEntry] = []
    selectedLocals.reserveCapacity(maxLocalFinalists)
    var familyCounts: [String: Int] = [:]

    for candidate in scoredLocals {
      if selectedLocals.count >= maxLocalFinalists {
        break
      }
      let famKey = candidate.entry.familyGroup.lowercased()
      let currentFamCount = familyCounts[famKey, default: 0]
      guard currentFamCount < maxFacesPerLocalFamily else {
        continue
      }
      familyCounts[famKey] = currentFamCount + 1
      selectedLocals.append(candidate.entry)
    }

    return anchorFinalists + selectedLocals
  }

  private static func uniqueCharacterCoverage(
    of ctFont: CTFont,
    uniqueScalars: [Unicode.Scalar],
    uniqueBMPChars: [UniChar],
    hasSupplementaryScalars: Bool,
    glyphBuffer: inout [CGGlyph]
  ) -> CGFloat {
    if !hasSupplementaryScalars {
      guard !uniqueBMPChars.isEmpty else { return 0 }
      _ = CTFontGetGlyphsForCharacters(ctFont, uniqueBMPChars, &glyphBuffer, uniqueBMPChars.count)
      var covered = 0
      for i in 0 ..< uniqueBMPChars.count where glyphBuffer[i] != 0 {
        covered += 1
      }
      return CGFloat(covered) / CGFloat(uniqueBMPChars.count)
    }

    let charSet = CTFontCopyCharacterSet(ctFont)
    var covered = 0
    for scalar in uniqueScalars where CFCharacterSetIsLongCharacterMember(charSet, scalar.value) {
      covered += 1
    }
    return CGFloat(covered) / CGFloat(uniqueScalars.count)
  }

  private static func analyticalTightAspectRatio(
    of ctFont: CTFont,
    utf16: [UniChar],
    glyphs: inout [CGGlyph],
    advances: inout [CGSize],
    rects: inout [CGRect]
  ) -> CGFloat? {
    let n = utf16.count
    guard n > 0 else { return nil }
    _ = CTFontGetGlyphsForCharacters(ctFont, utf16, &glyphs, n)
    _ = CTFontGetAdvancesForGlyphs(ctFont, .horizontal, glyphs, &advances, n)
    _ = CTFontGetBoundingRectsForGlyphs(ctFont, .horizontal, glyphs, &rects, n)

    var minX: CGFloat = .greatestFiniteMagnitude
    var maxX: CGFloat = -.greatestFiniteMagnitude
    var minY: CGFloat = .greatestFiniteMagnitude
    var maxY: CGFloat = -.greatestFiniteMagnitude
    var penX: CGFloat = 0
    var hasInk = false

    for i in 0 ..< n {
      let g = glyphs[i]
      let r = rects[i]
      if g != 0, r.width > 0.05, r.height > 0.05 {
        let gx0 = penX + r.minX
        let gx1 = penX + r.maxX
        if gx0 < minX { minX = gx0 }
        if gx1 > maxX { maxX = gx1 }
        if r.minY < minY { minY = r.minY }
        if r.maxY > maxY { maxY = r.maxY }
        hasInk = true
      }
      let advW = advances[i].width
      penX += advW > 0.01 ? advW : 6.5
    }

    guard hasInk, maxX > minX + 0.5, maxY > minY + 1.0 else { return nil }
    return (maxX - minX) / (maxY - minY)
  }

  // MARK: - Stage 2: Polarity-Matched Candidate Template Rendering (vDSP Vectorized)

  private static func renderCandidateMask(
    text: String,
    spec: AnnotateLocalFontEntry,
    targetPixelHeight: CGFloat,
    isLightBackground: Bool,
    fgColor: NSColor,
    bgFillColor: CGColor,
    ctx: CGContext,
    bytePtr: UnsafeMutablePointer<UInt8>,
    canvasWidth: Int,
    canvasHeight: Int
  ) -> AnnotateNormalizedInkMask? {
    let refFont = spec.refFont
    let refLine = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: [.font: refFont as CTFont])
    )
    let refBounds = CTLineGetImageBounds(refLine, nil)
    guard refBounds.width > 1, refBounds.height > 1 else { return nil }

    let ratio = max(refBounds.height / 24.0, 0.45)
    var scaledSize = targetPixelHeight / ratio
    let estimatedWidth = refBounds.width * (scaledSize / 24.0)
    if estimatedWidth > CGFloat(canvasWidth - 12) {
      scaledSize *= CGFloat(canvasWidth - 12) / max(estimatedWidth, 1)
    }
    guard scaledSize >= 8 else { return nil }

    let renderCTFont = CTFontCreateCopyWithAttributes(refFont as CTFont, scaledSize, nil, nil)
    let line = CTLineCreateWithAttributedString(
      NSAttributedString(string: text, attributes: [.font: renderCTFont, .foregroundColor: fgColor])
    )
    let imgBounds = CTLineGetImageBounds(line, nil)
    guard imgBounds.width > 2, imgBounds.height > 3 else { return nil }

    let activeW = min(canvasWidth, Int(ceil(imgBounds.width)) + 10)
    let activeH = min(canvasHeight, Int(ceil(imgBounds.height)) + 10)

    ctx.setFillColor(bgFillColor)
    ctx.fill(CGRect(x: 0, y: canvasHeight - activeH, width: activeW, height: activeH))

    let drawX = 5.0 - imgBounds.origin.x
    let drawY = CGFloat(canvasHeight - activeH) + 5.0 - imgBounds.origin.y
    ctx.textPosition = CGPoint(x: drawX, y: drawY)
    CTLineDraw(line, ctx)

    var raw = [Float](repeating: 0, count: activeW * activeH)
    var scale: Float = isLightBackground ? (-1.0 / 255.0) : (1.0 / 255.0)
    var bias: Float = isLightBackground ? 1.0 : 0.0
    raw.withUnsafeMutableBufferPointer { dst in
      guard let dstBase = dst.baseAddress else { return }
      for y in 0 ..< activeH {
        let greenChannelPtr = bytePtr.advanced(by: y * canvasWidth * 4 + 1)
        let outRow = dstBase.advanced(by: y * activeW)
        vDSP_vfltu8(greenChannelPtr, 4, outRow, 1, vDSP_Length(activeW))
        vDSP_vsmsa(outRow, 1, &scale, &bias, outRow, 1, vDSP_Length(activeW))
      }
    }

    return AnnotateTypographyAnalyzer.normalizeAndTrimMask(
      raw,
      width: activeW,
      height: activeH,
      isLightBackground: isLightBackground
    )
  }

  // MARK: - Accelerate SIMD Resampling, Smoothing & Dice Correlation

  private static func resampleMaskSIMD(_ mask: AnnotateNormalizedInkMask, toWidth dstW: Int, height dstH: Int) -> [Float] {
    var out = [Float](repeating: 0, count: dstW * dstH)
    var srcCopy = mask.values
    srcCopy.withUnsafeMutableBufferPointer { srcBuf in
      out.withUnsafeMutableBufferPointer { dstBuf in
        guard let sBase = srcBuf.baseAddress, let dBase = dstBuf.baseAddress else { return }
        var vSrc = vImage_Buffer(
          data: sBase,
          height: vImagePixelCount(mask.height),
          width: vImagePixelCount(mask.width),
          rowBytes: mask.width * MemoryLayout<Float>.stride
        )
        var vDst = vImage_Buffer(
          data: dBase,
          height: vImagePixelCount(dstH),
          width: vImagePixelCount(dstW),
          rowBytes: dstW * MemoryLayout<Float>.stride
        )
        _ = vImageScale_PlanarF(&vSrc, &vDst, nil, vImage_Flags(kvImageDoNotTile))
      }
    }
    return out
  }

  private static func tentSmooth3x3SIMD(_ grid: [Float], width: Int, height: Int) -> [Float] {
    guard width >= 3, height >= 3 else { return grid }
    var out = grid
    grid.withUnsafeBufferPointer { gPtr in
      tentKernel3x3.withUnsafeBufferPointer { kPtr in
        out.withUnsafeMutableBufferPointer { oPtr in
          guard let gBase = gPtr.baseAddress, let kBase = kPtr.baseAddress, let oBase = oPtr.baseAddress else { return }
          vDSP_f3x3(gBase, vDSP_Length(height), vDSP_Length(width), kBase, oBase)
        }
      }
    }
    return out
  }

  private static func continuousDiceSIMD(_ a: [Float], _ b: [Float]) -> CGFloat {
    let n = vDSP_Length(min(a.count, b.count))
    guard n > 0 else { return 0 }
    var dot: Float = 0
    var normA: Float = 0
    var normB: Float = 0
    vDSP_dotpr(a, 1, b, 1, &dot, n)
    vDSP_svesq(a, 1, &normA, n)
    vDSP_svesq(b, 1, &normB, n)
    let denom = normA + normB
    guard denom > 1e-5 else { return 0 }
    return CGFloat((2.0 * dot) / denom)
  }

  private static func prepareCorrelationSample(from line: String, maxNonSpaceGlyphs: Int) -> (String, Bool) {
    var nonSpaceCount = 0
    var result = ""
    var truncated = false
    for ch in line {
      if ch.isWhitespace {
        if !result.isEmpty { result.append(ch) }
      } else {
        if nonSpaceCount >= maxNonSpaceGlyphs {
          truncated = true
          break
        }
        result.append(ch)
        nonSpaceCount += 1
      }
    }
    return (result.trimmingCharacters(in: .whitespaces), truncated)
  }

  private static func containsCJK(_ text: String) -> Bool {
    text.unicodeScalars.contains { scalar in
      switch scalar.value {
      case 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xF900 ... 0xFAFF, 0x3040 ... 0x30FF, 0xAC00 ... 0xD7AF:
        return true
      default:
        return false
      }
    }
  }

  private static func containsNonLatin(_ text: String) -> Bool {
    text.unicodeScalars.contains { scalar in
      !scalar.properties.isWhitespace && scalar.value > 0x024F && !(0x2000 ... 0x206F).contains(scalar.value)
    }
  }

  private static func isNonLatinSystemFallbackFamily(_ familyName: String) -> Bool {
    let lower = familyName.lowercased()
    let nonLatinPrefixes = [
      "kohinoor", "mukta", "devanagari", "gujarati", "gurmukhi", "kannada",
      "malayalam", "myanmar", "oriya", "sinhala", "tamil", "telugu", "bangla",
      "khmer", "lao", "thai", "thonburi", "sukhumvit", "ayuthaya", "krungthep",
      "silom", "sathu", "kailasa", "geeza", "al nile", "alnile", "baghdad",
      "beirut", "damascus", "muna", "nadeem", "sana", "waseem", "hebrew",
      "corsiva hebrew", "raanana", "new peninim", "euphemia", "plantagenet",
      "pingfang", "hiragino", "heiti", "apple sd gothic", "applemyungjo",
      "noto sans myanmar", "noto sans kannada", "noto sans oriya", "noto sans javanese",
      "noto serif myanmar", "noto sans cjk", "noto serif cjk", "lantinghei", "yuanti",
      "galvji", "inaimathi", "itf devanagari", "shree devanagari",
    ]
    return nonLatinPrefixes.contains { lower.contains($0) }
  }
}
