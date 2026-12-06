//
//  AnnotateVisualFontMatcher.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Accelerate、AppKit、CoreGraphics、CoreText、Models/AnnotateTextFont.swift 与 Services/AnnotateTypographyAnalyzer.swift。
 * [OUTPUT]: 提供 AnnotateVisualFontMatcher、AnnotateVisualFontMatch、AnnotateVisualFontCategory 与 AnnotateVisualFontWeightTier
 *           （极性对齐的「以字比字」候选字体模板渲染与 Accelerate SIMD 加速的 Dice/宽高比/字重联合相关度匹配）。
 * [POS]: 「原位改字」光学字体与字重识别主引擎（纯函数 nonisolated，Debug/Release 单次匹配均 < 15ms），供 AnnotateInPlaceTextService 调用。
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
  private struct CandidateSpec: @unchecked Sendable {
    let postScriptName: String
    let familyGroup: String
    let category: AnnotateVisualFontCategory
    let weightTier: AnnotateVisualFontWeightTier
    let isBundledOFL: Bool
    let refFont: NSFont
  }

  private static let canonicalGridHeight = 24
  private static let tentKernel3x3: [Float] = [
    1.0 / 16.0, 2.0 / 16.0, 1.0 / 16.0,
    2.0 / 16.0, 4.0 / 16.0, 2.0 / 16.0,
    1.0 / 16.0, 2.0 / 16.0, 1.0 / 16.0,
  ]

  /// Complete candidate pool combining bundled OFL fonts and macOS system PostScript fonts & weights.
  private static let candidateSpecs: [CandidateSpec] = {
    AnnotateTextFont.registerBundledFonts()
    let sysLight = NSFont.systemFont(ofSize: 24, weight: .light).fontName
    let sysRegular = NSFont.systemFont(ofSize: 24, weight: .regular).fontName
    let sysMedium = NSFont.systemFont(ofSize: 24, weight: .medium).fontName
    let sysSemibold = NSFont.systemFont(ofSize: 24, weight: .semibold).fontName
    let sysBold = NSFont.systemFont(ofSize: 24, weight: .bold).fontName
    let sysMonoRegular = NSFont.monospacedSystemFont(ofSize: 24, weight: .regular).fontName
    let sysMonoBold = NSFont.monospacedSystemFont(ofSize: 24, weight: .bold).fontName

    let rawDefs: [(String, String, AnnotateVisualFontCategory, AnnotateVisualFontWeightTier, Bool)] = [
      // Sans CJK / UI
      ("PingFangSC-Light", "PingFangSC", .sans, .light, false),
      ("PingFangSC-Regular", "PingFangSC", .sans, .regular, false),
      ("PingFangSC-Medium", "PingFangSC", .sans, .medium, false),
      ("PingFangSC-Semibold", "PingFangSC", .sans, .semibold, false),
      ("NotoSansSC-Regular", "NotoSansSC", .sans, .regular, false),
      ("NotoSansSC-Medium", "NotoSansSC", .sans, .medium, false),
      ("NotoSansSC-Bold", "NotoSansSC", .sans, .bold, true),
      (sysLight, "SystemUI", .sans, .light, false),
      (sysRegular, "SystemUI", .sans, .regular, false),
      (sysMedium, "SystemUI", .sans, .medium, false),
      (sysSemibold, "SystemUI", .sans, .semibold, false),
      (sysBold, "SystemUI", .sans, .bold, false),

      // Serif / Editorial
      ("NotoSerifSC-Regular", "NotoSerifSC", .serif, .regular, false),
      ("NotoSerifSC-Bold", "NotoSerifSC", .serif, .bold, true),
      ("Georgia", "Georgia", .serif, .regular, false),
      ("Georgia-Bold", "Georgia", .serif, .bold, false),
      ("TimesNewRomanPSMT", "TimesNewRoman", .serif, .regular, false),
      ("TimesNewRomanPS-BoldMT", "TimesNewRoman", .serif, .bold, false),

      // Calligraphic / Kai
      ("LXGWWenKaiLite-Regular", "WenKai", .calligraphic, .regular, false),
      ("LXGWWenKaiLite-Medium", "WenKai", .calligraphic, .medium, true),
      ("STKaitiSC-Regular", "Kaiti", .calligraphic, .regular, false),
      ("STKaitiSC-Bold", "Kaiti", .calligraphic, .bold, false),
      ("Caveat-Regular", "Caveat", .calligraphic, .regular, true),
      ("CaveatRoman-Bold", "Caveat", .calligraphic, .bold, true),

      // Trendy Condensed Oblique
      ("SmileySans-Oblique", "SmileySans", .condensedOblique, .semibold, true),

      // Monospace Code
      ("JetBrainsMono-Regular", "JetBrainsMono", .monospace, .regular, false),
      ("JetBrainsMono-Medium", "JetBrainsMono", .monospace, .medium, true),
      ("JetBrainsMono-Bold", "JetBrainsMono", .monospace, .bold, false),
      ("Menlo-Regular", "Menlo", .monospace, .regular, false),
      ("Menlo-Bold", "Menlo", .monospace, .bold, false),
      (sysMonoRegular, "SFMono", .monospace, .regular, false),
      (sysMonoBold, "SFMono", .monospace, .bold, false),
    ]

    var seen = Set<String>()
    return rawDefs.compactMap { name, group, cat, weight, bundled in
      guard !name.isEmpty,
            !name.hasPrefix("STSongti"),
            seen.insert(name).inserted,
            let resolved = AnnotateTextFont.resolveFont(named: name, size: 24) else {
        return nil
      }
      return CandidateSpec(
        postScriptName: name,
        familyGroup: group,
        category: cat,
        weightTier: weight,
        isBundledOFL: bundled,
        refFont: resolved
      )
    }
  }()

  // MARK: - Public Optical Matching Entry Point

  /// Matches the optical font family and stroke weight of `rawText` inside `glyphBounds` (bottom-left annotate coords).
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
    let utf16Sample = Array(String(sampleText.filter { !$0.isWhitespace }).utf16)

    let targetSharpGrid: [Float]
    let targetSoftGrid: [Float]
    let gridWidth: Int
    if !isPrefixTruncated {
      gridWidth = min(max(Int((CGFloat(canonicalGridHeight) * targetFeatures.aspectRatio).rounded()), 18), 224)
      targetSharpGrid = resampleMaskSIMD(targetMask, toWidth: gridWidth, height: canonicalGridHeight)
      targetSoftGrid = tentSmooth3x3SIMD(targetSharpGrid, width: gridWidth, height: canonicalGridHeight)
    } else {
      gridWidth = 0
      targetSharpGrid = []
      targetSoftGrid = []
    }

    // Match candidate background polarity (black-on-white vs white-on-black) so CoreText stem darkening matches 1:1!
    let canvasWidth = 512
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

      for spec in candidateSpecs {
        if !hasCJK && spec.familyGroup == "PingFangSC" {
          continue
        }
        if glyphCoverage(of: spec.refFont, utf16Chars: utf16Sample) < 0.55 {
          continue
        }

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
          let pGridW = min(max(Int((CGFloat(canonicalGridHeight) * candFeatures.aspectRatio).rounded()), 18), 224)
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

        let expectedCandSlant: CGFloat = (spec.category == .condensedOblique) ? 8.5 : 0.0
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

        if isCodeLike && spec.category == .monospace {
          totalScore += 0.025
        } else if targetFeatures.monospaceRegularity > 0.80 && spec.category == .monospace {
          totalScore += 0.015
        }
        if spec.isBundledOFL {
          totalScore += 0.005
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

  // MARK: - Polarity-Matched Candidate Template Rendering (vDSP Vectorized)

  private static func renderCandidateMask(
    text: String,
    spec: CandidateSpec,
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
        // Stride-4 UInt8 -> Float + affine scale/bias in two C SIMD calls per row!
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

  private static func glyphCoverage(of font: NSFont, utf16Chars: [UniChar]) -> CGFloat {
    guard !utf16Chars.isEmpty else { return 0 }
    var glyphs = [CGGlyph](repeating: 0, count: utf16Chars.count)
    _ = CTFontGetGlyphsForCharacters(font as CTFont, utf16Chars, &glyphs, utf16Chars.count)
    var covered = 0
    for g in glyphs where g != 0 { covered += 1 }
    return CGFloat(covered) / CGFloat(utf16Chars.count)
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
}
