//
//  SubCastCaptionStyleTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 XCTest、CoreImage、CoreText 与 @testable import Rockshot（VideoEditorCaptionSettings、VideoEditorCaptionLayout、VideoEditorCaptionLayer、AppleTranslationAvailability、VideoEditorCaptionTranslator）
 * [OUTPUT]: 提供 SubCastCaptionStyleTests，覆盖 SubCast 四大视觉预设、开源中文字体与禁用经典宋体守卫、双语主副 100%/66% 层级与上下顺序、0.01...0.45 边距与预览拖拽单步撤销、以及 Apple Translation LanguageAvailability 非阻塞自动降级
 * [POS]: RockshotTests/Features/VideoEditor 下的 SubCast 风格字幕专项单元测试套件
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Combine
import CoreGraphics
import CoreImage
import CoreText
import XCTest
@testable import Rockshot

@MainActor
final class SubCastCaptionStyleTests: XCTestCase {

  // MARK: - 1. SubCast Style Presets & Pixel Parity

  func testSubCastPresetsMatchReferencePaletteAndOutlineRules() throws {
    let cinema = VideoEditorCaptionSettings.preset(.cinema)
    XCTAssertEqual(cinema.stylePreset, .cinema)
    XCTAssertEqual(cinema.textColor, VideoEditorCaptionSettings.whiteColor)
    XCTAssertEqual(cinema.secondaryTextColor, VideoEditorCaptionSettings.subCastSecondaryLight)
    XCTAssertEqual(cinema.backgroundOpacity, 0, accuracy: 0.0001)
    XCTAssertTrue(cinema.usesTextOutline)

    let amber = VideoEditorCaptionSettings.preset(.amber)
    XCTAssertEqual(amber.stylePreset, .amber)
    XCTAssertEqual(amber.textColor.red, 1.0, accuracy: 0.001)
    XCTAssertEqual(amber.textColor.green, 0xD8 / 255.0, accuracy: 0.001)
    XCTAssertEqual(amber.textColor.blue, 0x4D / 255.0, accuracy: 0.001)
    XCTAssertEqual(amber.secondaryTextColor, VideoEditorCaptionSettings.whiteColor)
    XCTAssertEqual(amber.backgroundOpacity, 0, accuracy: 0.0001)
    XCTAssertTrue(amber.usesTextOutline)

    let pill = VideoEditorCaptionSettings.preset(.pill)
    XCTAssertEqual(pill.stylePreset, .pill)
    XCTAssertEqual(pill.backgroundColor.red, 14.0 / 255.0, accuracy: 0.001)
    XCTAssertEqual(pill.backgroundColor.green, 14.0 / 255.0, accuracy: 0.001)
    XCTAssertEqual(pill.backgroundColor.blue, 18.0 / 255.0, accuracy: 0.001)
    XCTAssertEqual(pill.backgroundOpacity, 0.78, accuracy: 0.001)
    XCTAssertFalse(pill.usesTextOutline)

    let paper = VideoEditorCaptionSettings.preset(.paper)
    XCTAssertEqual(paper.stylePreset, .paper)
    XCTAssertEqual(paper.backgroundColor, VideoEditorCaptionSettings.subCastPaperBackground)
    XCTAssertEqual(paper.backgroundOpacity, 0.94, accuracy: 0.001)
    XCTAssertEqual(paper.textColor, VideoEditorCaptionSettings.subCastPaperPrimaryInk)
    XCTAssertEqual(paper.secondaryTextColor, VideoEditorCaptionSettings.subCastPaperSecondaryInk)
    XCTAssertFalse(paper.usesTextOutline)
  }

  func testSubCastPresetsRenderExpectedPixelsInBitmapAndCoreImageExport() throws {
    var seg = CaptionSegment(sourceRange: 0.5 ... 3.0, text: "SubCast captions look sharp")
    seg.translatedText = "SubCast 双语字幕质感清晰"
    let videoSize = CGSize(width: 1280, height: 720)

    // 1. Paper preset renders warm light card background (`rgba(255,255,255,0.94)`)
    var paper = VideoEditorCaptionSettings.preset(.paper)
    paper.displayMode = .bilingual
    let paperLayout = try XCTUnwrap(VideoEditorCaptionLayout.make(segment: seg, settings: paper, videoSize: videoSize))
    let paperImage = try XCTUnwrap(VideoEditorCaptionRenderer.image(paperLayout, settings: paper, scale: 1))
    // Sample inside card padding near left-middle (inside rounded rect, away from centered text)
    let paperPadSample = samplePixel(in: paperImage, x: 14, y: paperImage.height / 2)
    XCTAssertGreaterThan(paperPadSample[0], 220, "Paper card background should be warm white")
    XCTAssertGreaterThan(paperPadSample[1], 220)
    XCTAssertGreaterThan(paperPadSample[2], 220)
    XCTAssertGreaterThan(paperPadSample[3], 200)

    // 2. Amber preset has transparent box background (`alpha == 0` in padding) and warm gold ink (`R > B`)
    var amber = VideoEditorCaptionSettings.preset(.amber)
    amber.displayMode = .bilingual
    let amberLayout = try XCTUnwrap(VideoEditorCaptionLayout.make(segment: seg, settings: amber, videoSize: videoSize))
    let amberImage = try XCTUnwrap(VideoEditorCaptionRenderer.image(amberLayout, settings: amber, scale: 1))
    let amberCornerSample = samplePixel(in: amberImage, x: 2, y: 2)
    XCTAssertEqual(amberCornerSample[3], 0, "Amber outline preset should have transparent background")
    XCTAssertTrue(hasWarmAmberPixel(in: amberImage), "Amber preset must render warm #FFD84D primary glyph pixels")

    // 3. CoreImage export layer composites Paper card cleanly onto dark video frame
    let clips = [TimelineClip(source: .primary, sourceDuration: 5)]
    let map = TimelineSequenceMap(clips: clips, speedSegments: [])
    let layer = VideoEditorCaptionLayer(
      captions: VideoEditorCaptions(segments: [seg], settings: paper),
      mapping: VideoEditorSourceTimeMapping(sequenceMap: map, playbackPlacements: TimelineSequence.playableLayout(clips)),
      sequenceMap: map
    )
    let extent = CGRect(x: 0, y: 0, width: 640, height: 360)
    let darkVideo = CIImage(color: CIColor(red: 0.05, green: 0.05, blue: 0.08)).cropped(to: extent)
    let composited = layer.composite(
      onto: darkVideo,
      context: VideoEditorStudioLayerContext(outputTime: 1.0, extent: extent, auxiliaryFrames: [:])
    )
    let ci = CIContext()
    var pixel = [UInt8](repeating: 0, count: 4)
    // Sample near bottom margin inside the Paper card
    let sampleY = 360 * paper.margin + 6
    ci.render(
      composited,
      toBitmap: &pixel,
      rowBytes: 4,
      bounds: CGRect(x: 320, y: sampleY, width: 1, height: 1),
      format: .RGBA8,
      colorSpace: CGColorSpaceCreateDeviceRGB()
    )
    XCTAssertGreaterThan(pixel[0], 180, "Composited Paper card should brighten dark video at caption bottom")
  }

  // MARK: - 2. Bundled Priority Fonts & Strict STSongti-SC Guard

  func testFontCatalogPriorityOrderBundledResolutionAndSongtiBlock() throws {
    let options = CaptionFontCatalog.priorityOptions
    XCTAssertEqual(options.map(\.postScriptName), [
      "NotoSansSC-Bold",
      "LXGWWenKaiLite-Medium",
      "NotoSerifSC-Bold",
      "SmileySans-Oblique",
      "SF Pro",
      "JetBrainsMono-Medium",
    ])

    for bundledPS in [
      "NotoSansSC-Bold",
      "LXGWWenKaiLite-Medium",
      "NotoSerifSC-Bold",
      "SmileySans-Oblique",
      "JetBrainsMono-Medium",
    ] {
      let ctFont = VideoEditorCaptionLayout.makeFont(size: 42, bold: true, fontPostScriptName: bundledPS)
      let resolvedPS = CTFontCopyPostScriptName(ctFont) as String
      // When running inside the app test bundle, bundled TTFs register to exact PostScript names;
      // either way, it must never resolve to STSongti-SC.
      XCTAssertFalse(CaptionFontCatalog.isForbiddenSongti(resolvedPS))
      if AnnotateTextFont.bundledFontURL(for: AnnotateTextFont.bundled.first { $0.postScriptName == bundledPS }!) != nil {
        XCTAssertEqual(resolvedPS, bundledPS)
      }
    }

    // Strict STSongti-SC block on model setter, sanitizer, system font submenu, and CTFont resolver
    XCTAssertTrue(CaptionFontCatalog.isForbiddenSongti("STSongti-SC-Regular"))
    XCTAssertTrue(CaptionFontCatalog.isForbiddenSongti("Songti SC"))
    XCTAssertTrue(CaptionFontCatalog.isForbiddenSongti("宋体-简"))
    XCTAssertFalse(CaptionFontCatalog.isForbiddenSongti("NotoSerifSC-Bold"))

    var settings = VideoEditorCaptionSettings.default
    settings.fontPostScriptName = "STSongti-SC-Regular"
    XCTAssertEqual(settings.fontPostScriptName, "NotoSerifSC-Bold")

    settings.fontFamily = "Songti SC"
    XCTAssertEqual(settings.fontPostScriptName, "NotoSerifSC-Bold")

    let systemFamilies = CaptionFontCatalog.installedSystemFamilies()
    XCTAssertFalse(
      systemFamilies.contains {
        CaptionFontCatalog.isForbiddenSongti($0.familyName)
          || CaptionFontCatalog.isForbiddenSongti($0.postScriptName)
          || CaptionFontCatalog.isForbiddenSongti($0.displayName)
      },
      "System font submenu must strictly exclude STSongti-SC / Songti SC"
    )

    // Mixed Latin + CJK layout & rendering with JetBrains Mono uses CJK cascade cleanly
    settings.fontPostScriptName = "JetBrainsMono-Medium"
    let mixedLayout = try XCTUnwrap(
      VideoEditorCaptionLayout.make(
        text: "let fps = 60 // 帧率稳定",
        settings: settings,
        videoSize: CGSize(width: 1920, height: 1080)
      )
    )
    XCTAssertNotNil(VideoEditorCaptionRenderer.image(mixedLayout, settings: settings))
  }

  // MARK: - 3. Bilingual Primary (100%) / Secondary (~66%) Hierarchy & Order Toggle

  func testBilingualPrimarySecondaryScaleAndOrderToggle() throws {
    var seg = CaptionSegment(sourceRange: 1.0 ... 4.0, text: "Build software with calm precision")
    seg.translatedText = "以克制而精准的匠心构建软件"

    var settings = VideoEditorCaptionSettings.preset(.amber)
    settings.displayMode = .bilingual
    settings.bilingualOrder = .translationFirst

    let transFirst = try XCTUnwrap(
      VideoEditorCaptionLayout.make(
        segment: seg,
        settings: settings,
        videoSize: CGSize(width: 1920, height: 1080)
      )
    )
    let primaryLine = try XCTUnwrap(transFirst.renderedLines.first)
    let secondaryLine = try XCTUnwrap(transFirst.renderedLines.last)
    XCTAssertEqual(primaryLine.text, "以克制而精准的匠心构建软件")
    XCTAssertEqual(primaryLine.tier, .primary)
    XCTAssertTrue(primaryLine.isBold)
    XCTAssertEqual(secondaryLine.text, "Build software with calm precision")
    XCTAssertEqual(secondaryLine.tier, .secondary)
    XCTAssertFalse(secondaryLine.isBold)
    XCTAssertEqual(secondaryLine.fontSize / primaryLine.fontSize, 0.66, accuracy: 0.02)
    XCTAssertGreaterThan(transFirst.tierGap, 0)

    // Flip to Original First (`原文在上`)
    settings.bilingualOrder = .originalFirst
    let origFirst = try XCTUnwrap(
      VideoEditorCaptionLayout.make(
        segment: seg,
        settings: settings,
        videoSize: CGSize(width: 1920, height: 1080)
      )
    )
    XCTAssertEqual(origFirst.renderedLines.first?.text, "Build software with calm precision")
    XCTAssertEqual(origFirst.renderedLines.first?.tier, .primary)
    XCTAssertEqual(origFirst.renderedLines.last?.text, "以克制而精准的匠心构建软件")
    XCTAssertEqual(origFirst.renderedLines.last?.tier, .secondary)

    // SRT/VTT cue order matches `bilingualOrder`
    let clips = [TimelineClip(source: .primary, sourceDuration: 6)]
    let cuesTransTop = VideoEditorCaptionResolver.outputCues(
      segments: [seg],
      playbackPlacements: TimelineSequence.playableLayout(clips),
      sequenceMap: TimelineSequenceMap(clips: clips, speedSegments: []),
      displayMode: .bilingual,
      bilingualOrder: .translationFirst
    )
    XCTAssertEqual(cuesTransTop.first?.text, "以克制而精准的匠心构建软件\nBuild software with calm precision")
  }

  // MARK: - 4. Vertical Margin (0.01...0.45) & Direct Preview Drag with Single Undo

  func testVerticalMarginRangeAndDirectPreviewDragPlacementAndSingleUndo() async throws {
    XCTAssertEqual(VideoEditorCaptionSettings.marginRange, 0.01 ... 0.45)

    let videoRect = CGRect(x: 0, y: 0, width: 1000, height: 600)
    var settings = VideoEditorCaptionSettings.default
    settings.position = .bottom
    settings.margin = 0.06
    let layout = try XCTUnwrap(
      VideoEditorCaptionLayout.make(text: "Draggable caption", settings: settings, videoSize: videoRect.size)
    )
    let startFrame = layout.frame(in: videoRect, settings: settings)

    // Drag upward by 90pt in the bottom half -> stays `.bottom`, margin increases by `90 / 600 = 0.15` -> `0.21`
    let lifted = VideoEditorCaptionLayout.draggedPlacement(
      startFrame: startFrame,
      translationY: -90,
      in: videoRect
    )
    XCTAssertEqual(lifted.position, .bottom)
    XCTAssertEqual(lifted.margin, 0.21, accuracy: 0.002)

    // Drag upward by 460pt into the upper half -> flips cleanly to `.top` and clamps within `0.01...0.45`
    let flippedTop = VideoEditorCaptionLayout.draggedPlacement(
      startFrame: startFrame,
      translationY: -460,
      in: videoRect
    )
    XCTAssertEqual(flippedTop.position, .top)
    XCTAssertGreaterThanOrEqual(flippedTop.margin, 0.01)
    XCTAssertLessThanOrEqual(flippedTop.margin, 0.45)

    // Drag way past bottom edge -> clamps cleanly at `0.01`
    let clampedBottom = VideoEditorCaptionLayout.draggedPlacement(
      startFrame: startFrame,
      translationY: 300,
      in: videoRect
    )
    XCTAssertEqual(clampedBottom.position, .bottom)
    XCTAssertEqual(clampedBottom.margin, 0.01, accuracy: 0.0001)

    // Verify preview drag sequence commits exactly 1 undo step on `VideoEditorState`
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }
    let videoURL = try await VideoEditorActivityFixture.makeVideoFile(in: tempDir, duration: 3, audio: true)
    let state = VideoEditorState(url: videoURL)
    state.setCaptions(
      VideoEditorCaptions(segments: [CaptionSegment(sourceRange: 0.5 ... 2.5, text: "Drag test")]),
      recordUndo: false
    )

    let dragStartSnapshot = state.captions
    for stepMargin in [CGFloat(0.10), CGFloat(0.18), CGFloat(0.26)] {
      var live = state.captions.settings
      live.margin = stepMargin
      state.setCaptionSettings(live, recordUndo: false)
    }
    state.commitCaptions(from: dragStartSnapshot)
    XCTAssertEqual(state.captions.settings.margin, 0.26, accuracy: 0.0001)

    // One single undo restores the initial pre-drag margin `0.06`!
    state.undo()
    XCTAssertEqual(state.captions.settings.margin, 0.06, accuracy: 0.0001)
  }

  // MARK: - 5. Non-Blocking Apple Translation LanguageAvailability Guard

  func testAppleTranslationSupportedButNotInstalledRoutesToFreeWebWithoutMountingTask() async throws {
    let zhHans = try XCTUnwrap(TranslationLanguage.language(for: "zh-Hans"))

    // Case A: `.supported` (language pack NOT downloaded — would trigger macOS blocking download modal!)
    let supportedRoute = await AppleTranslationAvailability.nonBlockingRoute(
      for: .apple,
      sourceLanguageIdentifier: "en-US",
      sampleText: "Welcome to Rockshot Studio",
      targetLanguageIdentifier: zhHans.identifier,
      checker: { _, _, _ in .supported }
    )
    XCTAssertEqual(
      supportedRoute.route,
      .remote(.freeGoogle),
      "Uninstalled `.supported` language pack must route to FreeWebTranslator instead of mounting `.translationTask`"
    )

    // Case B: `.installed` keeps `.apple` with resolved canonical source locale
    let installedRoute = await AppleTranslationAvailability.nonBlockingRoute(
      for: .apple,
      sourceLanguageIdentifier: "en-US",
      sampleText: "Welcome to Rockshot Studio",
      targetLanguageIdentifier: zhHans.identifier,
      checker: { _, _, _ in .installed }
    )
    XCTAssertEqual(installedRoute.route, .apple)
    XCTAssertEqual(installedRoute.resolvedSourceIdentifier, "en")

    // Case C: `VideoEditorCaptionTranslator.translateNonBlocking` never publishes `translator.request`
    // when availability is `.supported`, routing straight to the non-blocking fallback runner!
    let translator = VideoEditorCaptionTranslator()
    var sawHostRequest = false
    let cancellable = translator.$request.dropFirst().sink { req in
      if req != nil { sawHostRequest = true }
    }
    defer { cancellable.cancel() }

    let (output, effectiveRoute) = try await translator.translateNonBlocking(
      ["Hello SubCast", "Zero modal interruption"],
      sourceLanguage: "en-US",
      target: zhHans,
      route: .apple,
      availabilityChecker: { _, _, _ in .supported },
      remoteFallback: { blocks, _ in
        BlockTranslationOutput(texts: blocks.map { "译：\($0)" }, sourceLanguageIdentifier: "en")
      }
    )

    XCTAssertFalse(sawHostRequest, "translator.request must NEVER become non-nil when offline packs are not `.installed`")
    XCTAssertNil(translator.request)
    XCTAssertEqual(effectiveRoute, .remote(.freeGoogle))
    XCTAssertEqual(output.texts, ["译：Hello SubCast", "译：Zero modal interruption"])
  }

  func testSettingsCodableRoundTripAndLegacyBackwardCompatibility() throws {
    var custom = VideoEditorCaptionSettings.preset(.amber)
    custom.fontPostScriptName = "LXGWWenKaiLite-Medium"
    custom.displayMode = .bilingual
    custom.bilingualOrder = .originalFirst
    custom.margin = 0.28

    let encoded = try JSONEncoder().encode(custom)
    let decoded = try JSONDecoder().decode(VideoEditorCaptionSettings.self, from: encoded)
    XCTAssertEqual(decoded, custom)

    // Legacy JSON without new Round-2 keys decodes cleanly with sensible defaults
    let legacyJSON = Data(#"{"fontSize":0.05,"margin":0.08,"position":"top"}"#.utf8)
    let legacy = try JSONDecoder().decode(VideoEditorCaptionSettings.self, from: legacyJSON)
    XCTAssertEqual(legacy.fontSize, 0.05, accuracy: 0.0001)
    XCTAssertEqual(legacy.margin, 0.08, accuracy: 0.0001)
    XCTAssertEqual(legacy.position, .top)
    XCTAssertEqual(legacy.stylePreset, .pill)
    XCTAssertEqual(legacy.bilingualOrder, .translationFirst)
    XCTAssertFalse(CaptionFontCatalog.isForbiddenSongti(legacy.fontPostScriptName))

    // Legacy outline-only session (`backgroundOpacity < 0.2` without `stylePreset`) infers `.custom`
    // so `usesTextOutline` stays `true` instead of losing its dark stroke under `.pill`
    let legacyOutlineJSON = Data(#"{"backgroundOpacity":0,"fontSize":0.045}"#.utf8)
    let legacyOutline = try JSONDecoder().decode(VideoEditorCaptionSettings.self, from: legacyOutlineJSON)
    XCTAssertEqual(legacyOutline.stylePreset, .custom)
    XCTAssertEqual(legacyOutline.backgroundOpacity, 0, accuracy: 0.0001)
    XCTAssertTrue(legacyOutline.usesTextOutline)
  }

  // MARK: - Helpers

  private func samplePixel(in image: CGImage, x: Int, y: Int) -> [UInt8] {
    var rgba = [UInt8](repeating: 0, count: 4)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
            data: &rgba,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { return rgba }
    ctx.draw(
      image,
      in: CGRect(x: -CGFloat(x), y: -CGFloat(image.height - 1 - y), width: CGFloat(image.width), height: CGFloat(image.height))
    )
    return rgba
  }

  private func hasWarmAmberPixel(in image: CGImage) -> Bool {
    let w = image.width
    let h = image.height
    var buf = [UInt8](repeating: 0, count: w * h * 4)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(
            data: &buf,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: w * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { return false }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    for idx in stride(from: 0, to: buf.count, by: 4) {
      let r = Int(buf[idx])
      let g = Int(buf[idx + 1])
      let b = Int(buf[idx + 2])
      let a = Int(buf[idx + 3])
      if a > 200 && r > 220 && g > 175 && b < 130 {
        return true
      }
    }
    return false
  }
}
