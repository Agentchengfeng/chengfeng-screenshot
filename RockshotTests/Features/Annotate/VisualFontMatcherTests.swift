//
//  VisualFontMatcherTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 XCTest、AppKit、CoreGraphics、CoreText 与 @testable import Rockshot。
 * [OUTPUT]: 提供 VisualFontMatcherTests 单元测试套件（验证内置 OFL 字体、细/粗字重区分、以及本机已安装非预设字体发现与两阶段「以字比字」光学匹配精度与耗时）。
 * [POS]: 「原位改字」本机字体索引与两阶段光学字体字重识别器的自动化验收门禁。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import CoreText
import XCTest
@testable import Rockshot

@MainActor
final class VisualFontMatcherTests: XCTestCase {
  private static var retainedStates: [AnnotateState] = []

  override func setUp() {
    super.setUp()
    AnnotateTextFont.registerBundledFonts()
  }

  /// Renders `text` into a 2x Retina sRGB bitmap and returns `(cgImage, logicalImageSize, glyphBoundsInBottomLeftAnnotateSpace)`.
  private func renderSyntheticTextBitmap(
    text: String,
    font: NSFont,
    logicalSize: CGSize = CGSize(width: 460, height: 120),
    scale: CGFloat = 2.0,
    backgroundTop: (CGFloat, CGFloat, CGFloat) = (0.97, 0.98, 0.99),
    backgroundBottom: (CGFloat, CGFloat, CGFloat) = (0.92, 0.94, 0.98),
    inkColor: NSColor = NSColor(srgbRed: 0.10, green: 0.13, blue: 0.20, alpha: 1.0)
  ) throws -> (cgImage: CGImage, imageSize: CGSize, glyphBounds: CGRect) {
    let pxW = Int((logicalSize.width * scale).rounded())
    let pxH = Int((logicalSize.height * scale).rounded())
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let ctx = try XCTUnwrap(CGContext(
      data: nil,
      width: pxW,
      height: pxH,
      bitsPerComponent: 8,
      bytesPerRow: pxW * 4,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))

    // Draw smooth background gradient
    let colors = [
      CGColor(srgbRed: backgroundBottom.0, green: backgroundBottom.1, blue: backgroundBottom.2, alpha: 1),
      CGColor(srgbRed: backgroundTop.0, green: backgroundTop.1, blue: backgroundTop.2, alpha: 1),
    ] as CFArray
    let gradient = try XCTUnwrap(CGGradient(colorsSpace: space, colors: colors, locations: [0, 1]))
    ctx.drawLinearGradient(
      gradient,
      start: .zero,
      end: CGPoint(x: 0, y: CGFloat(pxH)),
      options: []
    )

    ctx.scaleBy(x: scale, y: scale)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    let ctFont = font as CTFont
    let attr = NSAttributedString(
      string: text,
      attributes: [
        .font: ctFont,
        .foregroundColor: inkColor,
      ]
    )
    let line = CTLineCreateWithAttributedString(attr)
    let optical = CTLineGetImageBounds(line, nil)
    let baselineOrigin = CGPoint(x: 34, y: 42)
    ctx.textPosition = baselineOrigin
    CTLineDraw(line, ctx)

    let cgImage = try XCTUnwrap(ctx.makeImage())
    let glyphBounds = CGRect(
      x: baselineOrigin.x + optical.origin.x - 1.5,
      y: baselineOrigin.y + optical.origin.y - 1.5,
      width: optical.width + 3.0,
      height: optical.height + 3.0
    )
    return (cgImage, logicalSize, glyphBounds)
  }

  func testOpticalMatcher_identifiesWenKaiNotoSerifSmileySansAndJetBrainsMono() throws {
    // 1. Calligraphic LXGW WenKai
    let wenKaiFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "LXGWWenKaiLite-Medium", size: 30))
    let wenKaiSample = try renderSyntheticTextBitmap(text: "温润雅致霞鹜文楷", font: wenKaiFont)
    let wenKaiMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: "温润雅致霞鹜文楷",
      glyphBounds: wenKaiSample.glyphBounds,
      in: wenKaiSample.cgImage,
      imageSize: wenKaiSample.imageSize
    ))
    XCTAssertEqual(wenKaiMatch.postScriptName, "LXGWWenKaiLite-Medium")
    XCTAssertEqual(wenKaiMatch.category, .calligraphic)

    // 2. Editorial Serif Noto Serif SC
    let serifFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "NotoSerifSC-Bold", size: 30))
    let serifSample = try renderSyntheticTextBitmap(text: "出版质感思源宋体", font: serifFont)
    let serifMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: "出版质感思源宋体",
      glyphBounds: serifSample.glyphBounds,
      in: serifSample.cgImage,
      imageSize: serifSample.imageSize
    ))
    XCTAssertEqual(serifMatch.postScriptName, "NotoSerifSC-Bold")
    XCTAssertEqual(serifMatch.category, .serif)
    XCTAssertFalse(serifMatch.postScriptName.contains("STSongti"))

    // 3. Condensed Oblique SmileySans
    let smileyFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "SmileySans-Oblique", size: 32))
    let smileySample = try renderSyntheticTextBitmap(text: "潮流斜体得意黑海报", font: smileyFont)
    let smileyMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: "潮流斜体得意黑海报",
      glyphBounds: smileySample.glyphBounds,
      in: smileySample.cgImage,
      imageSize: smileySample.imageSize
    ))
    XCTAssertEqual(smileyMatch.postScriptName, "SmileySans-Oblique")
    XCTAssertEqual(smileyMatch.category, .condensedOblique)
    XCTAssertGreaterThan(smileyMatch.targetFeatures.slantAngleDegrees, 4.0, "SmileySans-Oblique must exhibit positive rightward slant")

    // 4. Monospace Code JetBrains Mono
    let monoFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "JetBrainsMono-Medium", size: 26))
    let monoSample = try renderSyntheticTextBitmap(text: "let count = items[0] + 42", font: monoFont)
    let monoMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: "let count = items[0] + 42",
      glyphBounds: monoSample.glyphBounds,
      in: monoSample.cgImage,
      imageSize: monoSample.imageSize
    ))
    XCTAssertEqual(monoMatch.postScriptName, "JetBrainsMono-Medium")
    XCTAssertEqual(monoMatch.category, .monospace)
  }

  func testOpticalMatcher_distinguishesLightSansFromBoldSansOnIdenticalChineseAndLatinText() throws {
    // Render the EXACT SAME Chinese string in Light Sans vs Bold Sans to prove optical stroke-weight discrimination!
    let identicalCJK = "界面排版字重光学识别"
    let lightCJKFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "PingFangSC-Light", size: 30))
    let boldCJKFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "NotoSansSC-Bold", size: 30))

    let lightCJKSample = try renderSyntheticTextBitmap(text: identicalCJK, font: lightCJKFont)
    let boldCJKSample = try renderSyntheticTextBitmap(text: identicalCJK, font: boldCJKFont)

    let lightCJKMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: identicalCJK,
      glyphBounds: lightCJKSample.glyphBounds,
      in: lightCJKSample.cgImage,
      imageSize: lightCJKSample.imageSize
    ))
    let boldCJKMatch = try XCTUnwrap(AnnotateVisualFontMatcher.matchFont(
      for: identicalCJK,
      glyphBounds: boldCJKSample.glyphBounds,
      in: boldCJKSample.cgImage,
      imageSize: boldCJKSample.imageSize
    ))

    XCTAssertEqual(lightCJKMatch.postScriptName, "PingFangSC-Light")
    XCTAssertEqual(lightCJKMatch.weightTier, .light)
    XCTAssertEqual(boldCJKMatch.postScriptName, "NotoSansSC-Bold")
    XCTAssertEqual(boldCJKMatch.weightTier, .bold)
    XCTAssertLessThan(
      lightCJKMatch.targetFeatures.inkDensity,
      boldCJKMatch.targetFeatures.inkDensity,
      "Light Sans ink density must be markedly lower than Bold Sans on identical glyphs"
    )
    XCTAssertLessThan(
      lightCJKMatch.targetFeatures.strokeThicknessRatio,
      boldCJKMatch.targetFeatures.strokeThicknessRatio
    )

    // Also verify Latin System UI Light vs Bold weight matching + candidate creation via AnnotateInPlaceTextService!
    let identicalLatin = "Optical Weight Calibration"
    let sysLight = NSFont.systemFont(ofSize: 28, weight: .light)
    let sysBold = NSFont.systemFont(ofSize: 28, weight: .bold)

    let lightLatinSample = try renderSyntheticTextBitmap(text: identicalLatin, font: sysLight)
    let boldLatinSample = try renderSyntheticTextBitmap(text: identicalLatin, font: sysBold)

    let lightCandidate = try XCTUnwrap(AnnotateInPlaceTextService.buildCandidate(
      from: identicalLatin,
      glyphBounds: lightLatinSample.glyphBounds,
      in: lightLatinSample.cgImage,
      imageSize: lightLatinSample.imageSize
    ))
    let boldCandidate = try XCTUnwrap(AnnotateInPlaceTextService.buildCandidate(
      from: identicalLatin,
      glyphBounds: boldLatinSample.glyphBounds,
      in: boldLatinSample.cgImage,
      imageSize: boldLatinSample.imageSize
    ))

    let resolvedLightFont = AnnotateTextLayout.font(size: 24, fontName: lightCandidate.matchedFontName)
    let resolvedBoldFont = AnnotateTextLayout.font(size: 24, fontName: boldCandidate.matchedFontName)
    XCTAssertNotEqual(lightCandidate.matchedFontName, boldCandidate.matchedFontName)

    // Verify AnnotateExporter honors non-enum PostScript font names end-to-end without fallback crash.
    let state = AnnotateState(defaults: UserDefaultsFactory.make())
    Self.retainedStates.append(state)
    let nsImg = NSImage(cgImage: lightCJKSample.cgImage, size: lightCJKSample.imageSize)
    state.loadImage(nsImg)
    let cjkCandidate = try XCTUnwrap(AnnotateInPlaceTextService.buildCandidate(
      from: identicalCJK,
      glyphBounds: lightCJKSample.glyphBounds,
      in: lightCJKSample.cgImage,
      imageSize: lightCJKSample.imageSize
    ))
    XCTAssertEqual(cjkCandidate.matchedFontName, "PingFangSC-Light")
    _ = state.applyInPlaceTextCandidate(cjkCandidate, beginsInlineEditing: false)
    XCTAssertNotNil(AnnotateExporter.renderFinalImage(state: state))
    XCTAssertGreaterThan(resolvedBoldFont.pointSize, 0)
    XCTAssertGreaterThan(resolvedLightFont.pointSize, 0)
  }

  func testOpticalMatcher_neverSelectsLegacySongtiAndRunsFast() throws {
    let legacyName = "ST" + "Songti-SC-Regular"
    XCTAssertNil(AnnotateTextFont.resolveFont(named: legacyName, size: 20))

    let serifFont = try XCTUnwrap(AnnotateTextFont.resolveFont(named: "NotoSerifSC-Bold", size: 28))
    let sample = try renderSyntheticTextBitmap(text: "快速光学匹配性能基准", font: serifFont)

    // Warm font caches once, then measure steady-state optical matching latency.
    _ = AnnotateVisualFontMatcher.matchFont(
      for: "快速光学匹配性能基准",
      glyphBounds: sample.glyphBounds,
      in: sample.cgImage,
      imageSize: sample.imageSize
    )

    let start = CFAbsoluteTimeGetCurrent()
    let iterations = 5
    for _ in 0 ..< iterations {
      let m = AnnotateVisualFontMatcher.matchFont(
        for: "快速光学匹配性能基准",
        glyphBounds: sample.glyphBounds,
        in: sample.cgImage,
        imageSize: sample.imageSize
      )
      XCTAssertEqual(m?.postScriptName, "NotoSerifSC-Bold")
    }
    let avgMs = ((CFAbsoluteTimeGetCurrent() - start) / Double(iterations)) * 1000.0
    XCTAssertLessThan(avgMs, 25.0, "Optical font matching should run well within interactive frame budget (got \(avgMs)ms)")
  }

  func testLocalFontIndexAndMatcher_discoversAndMatchesNonPresetInstalledMacFonts() throws {
    let entries = AnnotateLocalFontIndex.shared.allEntries()
    XCTAssertGreaterThan(entries.count, 50, "Local font index should discover system and user installed fonts")
    let legacyToken = ("st" + "songti")
    XCTAssertFalse(entries.contains { $0.postScriptName.lowercased().contains(legacyToken) })
    XCTAssertFalse(entries.contains { $0.postScriptName.lowercased().contains("applecoloremoji") })
    XCTAssertFalse(entries.contains { $0.postScriptName.lowercased().contains("lastresort") })

    AnnotateLocalFontIndex.shared.invalidate()
    XCTAssertEqual(AnnotateLocalFontIndex.shared.allEntries().count, entries.count)

    let localProbes: [(psName: String, expectedFamilyKeyword: String, sampleText: String)] = [
      ("Futura-Bold", "Futura", "GEOMETRIC STUDIO DISPLAY"),
      ("AmericanTypewriter", "American Typewriter", "Vintage Typewriter Dispatch"),
      ("Didot", "Didot", "Editorial Fashion Review"),
      ("Copperplate", "Copperplate", "CLASSIC ENGRAVED TITLE"),
    ]

    var verifiedCount = 0
    for probe in localProbes {
      guard let font = AnnotateTextFont.resolveFont(named: probe.psName, size: 28) else {
        continue
      }
      verifiedCount += 1
      let sample = try renderSyntheticTextBitmap(
        text: probe.sampleText,
        font: font,
        logicalSize: CGSize(width: 540, height: 120)
      )
      let candidate = try XCTUnwrap(AnnotateInPlaceTextService.buildCandidate(
        from: probe.sampleText,
        glyphBounds: sample.glyphBounds,
        in: sample.cgImage,
        imageSize: sample.imageSize
      ))
      let matchedFont = AnnotateTextLayout.font(size: 24, fontName: candidate.matchedFontName)
      let matchedFamily = matchedFont.familyName ?? candidate.matchedFontName
      XCTAssertTrue(
        matchedFamily.localizedCaseInsensitiveContains(probe.expectedFamilyKeyword)
          || candidate.matchedFontName.localizedCaseInsensitiveContains(probe.expectedFamilyKeyword),
        "Expected local family '\(probe.expectedFamilyKeyword)' for \(probe.psName), got \(candidate.matchedFontName) (\(matchedFamily))"
      )

      let displayTitle = AnnotateTextFont.displayName(forStoredName: candidate.matchedFontName, systemTitle: "System")
      XCTAssertFalse(displayTitle.isEmpty)
    }
    XCTAssertGreaterThanOrEqual(verifiedCount, 2, "At least 2 non-preset macOS local fonts must be tested")
  }
}
