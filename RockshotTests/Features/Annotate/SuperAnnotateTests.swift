//
//  SuperAnnotateTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 XCTest、AppKit 与 @testable import Rockshot（Annotate 四大增强能力全链路模型与渲染器）。
 * [OUTPUT]: 提供 SuperAnnotateTests 单元测试套件（覆盖焦点放大卡片、磨砂骨架屏脱敏与敏感信息检测、原位改字与无损单步撤销、干净窗口顶栏边框）。
 * [POS]: Annotate Pillar 1A + 2A 的自动化回归与像素级验收门禁，确保预览与导出管线一致且无损可逆。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import XCTest
@testable import Rockshot

@MainActor
final class SuperAnnotateTests: XCTestCase {
  /// Retain `AnnotateState` instances across test teardown to avoid macOS 15.4+ isolated deinit trap.
  private static var retainedStates: [AnnotateState] = []

  private func makeState() -> AnnotateState {
    let state = AnnotateState(defaults: UserDefaultsFactory.make())
    Self.retainedStates.append(state)
    return state
  }

  private func pixel(_ image: NSImage, topLeftX x: Int, topLeftY y: Int) throws -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
    let cgImage = try XCTUnwrap(AnnotateExporter.bestCGImage(from: image))
    let rep = NSBitmapImageRep(cgImage: cgImage)
    let color = try XCTUnwrap(rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
    return (color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent)
  }

  private func splitRedBlueCheckerImage() -> NSImage {
    let cgImage = ColorPickerTestImages.image(width: 240, height: 140, colorSpace: ColorPickerTestImages.sRGB) { x, y in
      // High-frequency black/white checkerboard inside x: 160...199, y: 50...79 (top-left).
      if (160 ... 199).contains(x), (50 ... 79).contains(y) {
        return (x + y).isMultiple(of: 2) ? (0, 0, 0) : (255, 255, 255)
      }
      return x < 120 ? (255, 40, 40) : (30, 90, 255)
    }
    return NSImage(cgImage: cgImage, size: CGSize(width: 240, height: 140))
  }

  // MARK: - 1. Editorial Callout Card (Magnifier)

  func testCalloutCard_zoomClampingConcentricCornersAndPersistence() throws {
    let clampedLow = MagnifierGeometry(sourceCenter: .zero, zoom: 1.2, shape: .calloutCard)
    let clampedHigh = MagnifierGeometry(sourceCenter: .zero, zoom: 5.0, shape: .calloutCard)
    XCTAssertEqual(clampedLow.zoom, 1.8, accuracy: 0.001)
    XCTAssertEqual(clampedHigh.zoom, 2.5, accuracy: 0.001)

    XCTAssertEqual(MagnifierGeometry.steppedZoom(from: 1.8, up: true, for: .calloutCard), 2.0, accuracy: 0.001)
    XCTAssertEqual(MagnifierGeometry.steppedZoom(from: 2.0, up: true, for: .calloutCard), 2.2, accuracy: 0.001)
    XCTAssertEqual(MagnifierGeometry.steppedZoom(from: 2.2, up: true, for: .calloutCard), 2.5, accuracy: 0.001)
    XCTAssertEqual(MagnifierGeometry.steppedZoom(from: 2.5, up: true, for: .calloutCard), 2.5, accuracy: 0.001)

    let cardBounds = CGRect(x: 20, y: 20, width: 180, height: 120)
    let outerR = MagnifierGeometry.calloutCardCornerRadius(forCard: cardBounds, inset: 0)
    let innerR = MagnifierGeometry.calloutCardCornerRadius(forCard: cardBounds, inset: 0.75)
    XCTAssertEqual(outerR - innerR, 0.75, accuracy: 0.0001, "Inner specular border must be concentric with outer card")

    // Drag creation with showsConnector == false centers the Callout Card directly over the target region.
    var style = MagnifierStyle(zoom: 2.0, shape: .calloutCard, showsConnector: false, showsShadow: true, dimsCanvas: true)
    let created = MagnifierGeometry.creation(
      from: CGPoint(x: 80, y: 40),
      to: CGPoint(x: 160, y: 90),
      isDrag: true,
      style: style,
      canvas: CGRect(x: 0, y: 0, width: 400, height: 300)
    )
    XCTAssertEqual(created.lens.midX, 120, accuracy: 0.001)
    XCTAssertEqual(created.lens.midY, 65, accuracy: 0.001)
    XCTAssertEqual(created.geometry.zoom, 2.0, accuracy: 0.001)

    // Sidecar persistence round-trips shape == .calloutCard and dimsCanvas == false.
    style.dimsCanvas = false
    let item = AnnotationItem(
      type: .magnifier(MagnifierGeometry(sourceCenter: CGPoint(x: 100, y: 60), style: style)),
      bounds: cardBounds,
      properties: AnnotationProperties()
    )
    let encoded = try JSONEncoder().encode(PersistedAnnotationItem(item: item))
    let decoded = try XCTUnwrap(try JSONDecoder().decode(PersistedAnnotationItem.self, from: encoded).annotationItem)
    XCTAssertEqual(decoded.type.magnifierGeometry?.shape, .calloutCard)
    XCTAssertEqual(decoded.type.magnifierGeometry?.dimsCanvas, false)
  }

  func testCalloutCard_exportRendersUntintedZoomedInteriorAndAmbientCanvasDimOutside() throws {
    let state = makeState()
    state.loadImage(splitRedBlueCheckerImage())

    // Place Callout Card on left (x: 20...100, y: 30...110), magnifying blue right side (150, 100).
    let cardGeometry = MagnifierGeometry(
      sourceCenter: CGPoint(x: 150, y: 100),
      zoom: 2.0,
      shape: .calloutCard,
      showsConnector: false,
      showsShadow: true,
      dimsCanvas: true
    )
    var props = AnnotationProperties()
    props.strokeWidth = 1
    state.annotations = [
      AnnotationItem(
        type: .magnifier(cardGeometry),
        bounds: CGRect(x: 20, y: 30, width: 80, height: 80),
        properties: props
      )
    ]

    let dimmedExport = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
    // Center of card (x: 60, topLeftY: 140 - 70 = 70) must show bright blue magnified pixels (not dimmed!).
    let insideCard = try pixel(dimmedExport, topLeftX: 60, topLeftY: 70)
    XCTAssertGreaterThan(insideCard.b, 0.92)
    XCTAssertLessThan(insideCard.r, 0.20)

    // Far red corner outside card & shadow (x: 5, topLeftY: 10) must be dimmed (~0.78 * 1.0).
    let outsideDimmed = try pixel(dimmedExport, topLeftX: 5, topLeftY: 10)
    XCTAssertLessThan(outsideDimmed.r, 0.86)
    XCTAssertGreaterThan(outsideDimmed.r, 0.65)

    // Turning off dimsCanvas restores full un-dimmed brightness outside the card.
    state.setSelectedAnnotationIds([state.annotations[0].id])
    state.updateMagnifierStyle { $0.dimsCanvas = false }
    let undimmedExport = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
    let outsideBright = try pixel(undimmedExport, topLeftX: 5, topLeftY: 10)
    XCTAssertGreaterThan(outsideBright.r, 0.95)
  }

  // MARK: - 2. Frosted Skeleton Redaction & Upgraded Privacy Shield

  func testSkeletonAndSecureRedact_irreversiblyDestroyUnderlyingCheckerboardPixels() throws {
    let state = makeState()
    state.loadImage(splitRedBlueCheckerImage())

    // Checkerboard sits at top-left x: 160...199, y: 50...79 -> bottom-left y: 60...90.
    let secretRect = CGRect(x: 158, y: 58, width: 44, height: 34)
    for style in [BlurType.skeleton, BlurType.secureRedact] {
      state.annotations = [
        AnnotationItem(type: .blur(style), bounds: secretRect, properties: AnnotationProperties())
      ]
      let rendered = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
      var luminances: [CGFloat] = []
      for x in stride(from: 164, through: 194, by: 1) {
        let px = try pixel(rendered, topLeftX: x, topLeftY: 65)
        luminances.append(0.2126 * px.r + 0.7152 * px.g + 0.0722 * px.b)
      }
      // Raw checkerboard alternates 0.0 and 1.0 every single pixel; irreversible redaction destroys all 1px alternation!
      let adjacentJumps = zip(luminances, luminances.dropFirst()).map { abs($0 - $1) }
      XCTAssertLessThan(adjacentJumps.max() ?? 1, 0.35, "\(style.rawValue) must never leak raw 1px secret pattern")
    }
  }

  func testSensitiveDataDetector_detectsAPIKeysPhonesBankCardsIDsEmailsAndIPv4() {
    let detector = AnnotateSensitiveDataDetector()
    let corpus = """
    OpenAI: sk-proj-AbCdEfGhIjKlMnOpQrStUvWxYz123456
    GitHub: ghp_abcdefghijklmnopqrstuvwxyz123456
    AWS: AKIAIOSFODNN7EXAMPLE
    Auth: Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIn0.dozjgNryP4J3jVmNHl0w5N_XgL0n3I9PlFUP0THsR8U
    CN Phone: +86 138 0013 8000
    US Phone: +1 415-555-2671
    UnionPay: 6222 0212 3456 7890
    PRC ID: 11010519491231002X
    Contact: security@qiaomu.ai
    Internal Host: 192.168.1.42:8080
    """

    let matches = detector.detect(in: corpus)
    let kinds = Set(matches.map(\.kind))
    let subtypes = Set(matches.map(\.subtype))

    XCTAssertTrue(kinds.contains(.accessToken))
    XCTAssertTrue(kinds.contains(.phoneNumber))
    XCTAssertTrue(kinds.contains(.creditCard))
    XCTAssertTrue(kinds.contains(.credential))
    XCTAssertTrue(kinds.contains(.email))
    XCTAssertTrue(kinds.contains(.url))
    XCTAssertTrue(subtypes.contains(.cnMobile))
    XCTAssertTrue(subtypes.contains(.nationalID))
    XCTAssertTrue(subtypes.contains(.ipAddress))
    XCTAssertGreaterThanOrEqual(matches.filter { $0.kind == .accessToken }.count, 4)
    XCTAssertGreaterThanOrEqual(matches.filter { $0.kind == .phoneNumber }.count, 2)

    // Negative controls: invalid PRC ID checksum, version strings, and plain build numbers must not trigger.
    let benign = "Version v1.2.3.4 build 4532310099991048 date 2026-06-07 fakeID 110105194912310021"
    XCTAssertTrue(detector.detect(in: benign).isEmpty)
  }

  func testPrivacyShieldBatch_appliesSkeletonInSingleUndoStep() throws {
    let state = makeState()
    state.loadImage(splitRedBlueCheckerImage())

    let inserted = state.applySensitiveRedactionRegions([
      AnnotateSensitiveRedactionRegion(kind: .accessToken, bounds: CGRect(x: 20, y: 20, width: 90, height: 22), confidence: 0.99),
      AnnotateSensitiveRedactionRegion(kind: .phoneNumber, bounds: CGRect(x: 20, y: 60, width: 80, height: 20), confidence: 0.95),
    ], preferredBlurType: .skeleton)

    XCTAssertEqual(inserted, 2)
    XCTAssertEqual(state.annotations.count, 2)
    for item in state.annotations {
      XCTAssertEqual(item.type, .blur(.skeleton))
    }

    state.undo()
    XCTAssertTrue(state.annotations.isEmpty, "Entire Privacy Shield batch must revert in 1 undo step")
  }

  // MARK: - 3. In-Place Magic Text Surgery

  func testInPlaceTextService_synthesizesGradientCleanPlateAndMatchesBundledFonts() throws {
    // Build a 300x120 smooth vertical gradient card with dark navy ink drawn inside (60...220, 44...76).
    let width = 300
    let height = 120
    let cgImage = ColorPickerTestImages.image(width: width, height: height, colorSpace: ColorPickerTestImages.sRGB) { x, y in
      if (80 ... 190).contains(x), (48 ... 72).contains(y), (x % 5) < 3 {
        // Dark navy ink strokes
        return (18, 32, 96)
      }
      // Smooth vertical light-blue gradient
      let t = Double(y) / Double(height - 1)
      let r = UInt8((245.0 - 30.0 * t).rounded())
      let g = UInt8((247.0 - 25.0 * t).rounded())
      let b = UInt8((252.0 - 12.0 * t).rounded())
      return (r, g, b)
    }

    let glyphBounds = CGRect(x: 80, y: 48, width: 110, height: 24)
    let candidate = try XCTUnwrap(
      AnnotateInPlaceTextService.buildCandidate(
        from: "原位无损改字",
        glyphBounds: glyphBounds,
        in: cgImage,
        imageSize: CGSize(width: width, height: height)
      )
    )

    // Verify foreground color recovered the dark navy ink (blue > red, low luminance).
    XCTAssertLessThan(candidate.foregroundColor.luminance, 0.15)
    XCTAssertGreaterThan(candidate.foregroundColor.blue, candidate.foregroundColor.red)

    // Verify clean plate erased dark navy ink completely across its center.
    let plateCenter = try pixel(
      candidate.cleanPlateImage,
      topLeftX: Int(candidate.cleanPlateImage.size.width / 2),
      topLeftY: Int(candidate.cleanPlateImage.size.height / 2)
    )
    XCTAssertGreaterThan(plateCenter.r, 0.80, "Clean plate must reconstruct light gradient, erasing dark ink")
    XCTAssertGreaterThan(plateCenter.b, 0.88)

    // Font matching rules: strictly selects bundled open-source CJK / monospace / system UI fonts.
    let cjkUI = AnnotateInPlaceTextService.matchFontName(for: "原位无损改字")
    let cjkProse = AnnotateInPlaceTextService.matchFontName(for: "《庄子·逍遥游》——北冥有鱼，其名为鲲")
    let monoCode = AnnotateInPlaceTextService.matchFontName(for: "let token = sk-proj-12345")
    let latinUI = AnnotateInPlaceTextService.matchFontName(for: "Save Changes")

    XCTAssertEqual(cjkUI, "NotoSansSC-Bold")
    XCTAssertEqual(cjkProse, "LXGWWenKaiLite-Medium")
    XCTAssertEqual(monoCode, "JetBrainsMono-Medium")
    XCTAssertEqual(latinUI, AnnotateTextFont.systemFontName)
    let sanctionedFonts: Set<String> = [
      "NotoSansSC-Bold",
      "LXGWWenKaiLite-Medium",
      "JetBrainsMono-Medium",
      AnnotateTextFont.systemFontName,
    ]
    for fontName in [cjkUI, cjkProse, monoCode, latinUI] {
      XCTAssertTrue(sanctionedFonts.contains(fontName))
    }
  }

  func testInPlaceTextSurgery_visionOCREndToEndAndSingleStepNonDestructiveUndo() async throws {
    // Render crisp vector text onto a white 320x120 bitmap for deterministic Vision OCR.
    let size = CGSize(width: 320, height: 120)
    let rep = try XCTUnwrap(NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: 640,
      pixelsHigh: 240,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ))
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(srgbRed: 0.97, green: 0.97, blue: 0.99, alpha: 1).setFill()
    NSBezierPath(rect: CGRect(origin: .zero, size: size)).fill()
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 28, weight: .bold),
      .foregroundColor: NSColor(srgbRed: 0.12, green: 0.20, blue: 0.75, alpha: 1),
    ]
    ("Release 2026" as NSString).draw(at: CGPoint(x: 48, y: 44), withAttributes: attrs)
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: size)
    image.addRepresentation(rep)

    let candidate = try await AnnotateInPlaceTextService.performSurgery(
      in: image,
      hitPoint: CGPoint(x: 110, y: 58),
      preferredLanguageIdentifier: "en-US"
    )
    XCTAssertTrue(candidate.text.lowercased().contains("release"))

    let state = makeState()
    state.loadImage(image)
    let textID = state.applyInPlaceTextCandidate(candidate, beginsInlineEditing: true)

    XCTAssertEqual(state.annotations.count, 2, "Expected .embeddedImage clean plate + .text annotation")
    XCTAssertEqual(state.editingTextAnnotationId, textID)
    XCTAssertEqual(state.embeddedImageAssets.count, 1)

    // User edits the replacement text in-place and commits.
    state.updateAnnotationText(id: textID, text: "Shipped 2027")
    state.commitTextEditing()
    XCTAssertNotNil(AnnotateExporter.renderFinalImage(state: state))

    // ONE single undo step reverts both the edited text AND the clean-plate patch!
    state.undo()
    XCTAssertTrue(state.annotations.isEmpty)
    state.pruneUnusedEmbeddedAssets()
    XCTAssertTrue(state.embeddedImageAssets.isEmpty)
  }

  // MARK: - 4. Clean Window Chrome Frames

  func testCleanWindowChromeFrames_preserveFullScreenshotContentAndRenderTrafficLights() throws {
    let state = makeState()
    let screenshot = splitRedBlueCheckerImage() // 240 x 140
    state.loadImage(screenshot)
    state.backgroundStyle = .none
    state.padding = 0

    for style in [CanvasFrameStyle.macosLight, .macosDark, .arcMinimal] {
      state.frameStyle = style
      let outsets = style.outsets(for: screenshot.size)
      XCTAssertGreaterThan(outsets.top, 24, "\(style.rawValue) must add a clean top window bar above screenshot")

      let exported = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
      XCTAssertEqual(exported.size.width, screenshot.size.width + outsets.horizontal, accuracy: 0.5)
      XCTAssertEqual(exported.size.height, screenshot.size.height + outsets.vertical, accuracy: 0.5)

      // Top-most screenshot row (just below top bar) must still contain original red/blue pixels (zero cropping!).
      let contentRowY = Int(outsets.top) + 4
      let leftContent = try pixel(exported, topLeftX: Int(outsets.leading) + 20, topLeftY: contentRowY)
      XCTAssertGreaterThan(leftContent.r, 0.90, "\(style.rawValue) must not cover top screenshot pixels")

      // Preview layer helper produces matching window dimensions.
      let previewUnderlay = try XCTUnwrap(
        AnnotateCanvasFrameRenderer.renderPreviewLayerImage(
          style,
          imageSize: screenshot.size,
          cornerRadius: 12,
          isOverlay: false
        )
      )
      XCTAssertEqual(previewUnderlay.size.width, exported.size.width, accuracy: 0.5)
      XCTAssertEqual(previewUnderlay.size.height, exported.size.height, accuracy: 0.5)
    }

    // Verify macOS Light vs Dark header luminance contrast.
    state.frameStyle = .macosLight
    let lightImg = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
    let lightHeader = try pixel(lightImg, topLeftX: 120, topLeftY: 6)

    state.frameStyle = .macosDark
    let darkImg = try XCTUnwrap(AnnotateExporter.renderFinalImage(state: state))
    let darkHeader = try pixel(darkImg, topLeftX: 120, topLeftY: 6)

    XCTAssertGreaterThan(lightHeader.r, 0.85)
    XCTAssertLessThan(darkHeader.r, 0.30)
  }
}
