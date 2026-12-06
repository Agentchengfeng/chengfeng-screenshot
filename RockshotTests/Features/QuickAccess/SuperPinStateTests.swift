/**
 * [INPUT]: 依赖 XCTest、AppKit 与 @testable import Rockshot 的超级钉图模型、状态、窗口、视口与 OCR 识别器。
 * [OUTPUT]: 提供 SuperPinStateTests：覆盖穿透临摹、滚轮缩放与透明度、像素放大镜网格、边缘磁吸折叠布局与钉图即时 OCR。
 * [POS]: 超级钉图能力的单元测试集，锁定纯规则层与窗口鼠标放行 / 滚轮分发契约。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import XCTest
@testable import Rockshot

@MainActor
final class SuperPinStateTests: XCTestCase {
  // ==========================================================================
  // MARK: - 穿透临摹模式
  // ==========================================================================

  func testGhostOverlay_dropsFullOpacityToFiftyPercentAndRestoresOnExit() {
    let state = makeState()
    XCTAssertEqual(state.opacity, 1, accuracy: 0.001)
    XCTAssertFalse(state.isGhost)

    state.toggleGhost()
    XCTAssertTrue(state.isGhost)
    XCTAssertEqual(state.opacity, 0.5, accuracy: 0.001)
    XCTAssertEqual(state.hud, .opacity(percent: 50, isGhost: true))

    // 在穿透期间手动把透明度调到 35%，退出穿透后仍归还进入前的 100%。
    state.adjustOpacity(by: -0.15)
    XCTAssertEqual(state.opacity, 0.35, accuracy: 0.001)
    XCTAssertEqual(state.hud, .opacity(percent: 35, isGhost: true))

    state.toggleGhost()
    XCTAssertFalse(state.isGhost)
    XCTAssertEqual(state.opacity, 1, accuracy: 0.001)
    XCTAssertEqual(state.hud, .opacity(percent: 100, isGhost: false))
  }

  func testGhostOverlay_preservesCustomTranslucentOpacityWhenEnteringAndExiting() {
    let state = makeState()
    state.adjustOpacity(by: -0.35)
    XCTAssertEqual(state.opacity, 0.65, accuracy: 0.001)

    state.setGhost(true)
    XCTAssertTrue(state.isGhost)
    XCTAssertEqual(state.opacity, 0.65, accuracy: 0.001)
    XCTAssertEqual(state.hud, .opacity(percent: 65, isGhost: true))

    state.setGhost(false)
    XCTAssertFalse(state.isGhost)
    XCTAssertEqual(state.opacity, 0.65, accuracy: 0.001)
  }

  func testGhostWindowPassthrough_ignoresBodyButKeepsCornerUnlockPillClickable() {
    let state = makeState(baseSize: CGSize(width: 320, height: 220))
    let frame = NSRect(x: 200, y: 200, width: 320, height: 220)
    let window = QuickAccessPinWindow(contentRect: frame, state: state)
    defer { window.close() }

    state.setGhost(true)

    // 图像主体内：完全放行给下方应用。
    window.updateMousePassthrough(at: NSPoint(x: 320, y: 280))
    XCTAssertTrue(window.ignoresMouseEvents)

    // 右上角解锁药丸热区内：不放行，用户随时能一键退出穿透。
    let pillPoint = NSPoint(x: frame.maxX - 20, y: frame.maxY - 16)
    window.updateMousePassthrough(at: pillPoint)
    XCTAssertFalse(window.ignoresMouseEvents)
  }

  func testCollapsedWindowPassthrough_ignoresOldFrameAndClearsHoverAndGhostReveal() {
    let state = makeState(baseSize: CGSize(width: 320, height: 220))
    let frame = NSRect(x: 200, y: 200, width: 320, height: 220)
    let window = QuickAccessPinWindow(contentRect: frame, state: state)
    defer { window.close() }

    // 折叠前指针在窗内，窗口不放行鼠标且标记 isMouseInside = true。
    let insidePoint = NSPoint(x: 320, y: 280)
    window.updateMousePassthrough(at: insidePoint)
    XCTAssertTrue(state.isMouseInside)
    XCTAssertFalse(window.ignoresMouseEvents)

    // 折叠期间或折叠后指针再次掠过旧窗口框：不得恢复鼠标拦截、不得亮出悬停或抢 key。
    state.isGhostRevealed = true
    state.isCollapsed = true
    window.updateMousePassthrough(at: insidePoint)
    XCTAssertTrue(window.ignoresMouseEvents)
    XCTAssertFalse(state.isMouseInside)
    XCTAssertFalse(state.isGhostRevealed)
  }

  // ==========================================================================
  // MARK: - 滚轮缩放（25%–400%）、像素网格（>=300%）与 ⌥+滚轮透明度（15%–100%）
  // ==========================================================================

  func testZoomBoundsAndPixelLoupeThreshold() {
    let state = makeState()
    XCTAssertEqual(QuickAccessPinWindowState.minimumZoomFactor, 0.25)
    XCTAssertEqual(QuickAccessPinWindowState.maximumZoomFactor, 4.0)

    state.setZoomPercent(10)
    XCTAssertEqual(state.zoomPercent, 25)
    XCTAssertFalse(state.isPixelMode)

    state.setZoomPercent(299)
    XCTAssertFalse(state.isPixelMode)

    state.setZoomPercent(300)
    XCTAssertTrue(state.isPixelMode)
    XCTAssertTrue(
      QuickAccessPinLoupe.showsGrid(
        zoomFactor: state.zoomFactor,
        cellPoints: QuickAccessPinLoupe.cellPoints(
          documentWidth: 300,
          pixelWidth: 150,
          magnification: state.zoomFactor
        )
      )
    )
    // 超高密度图在 300% 时每像素仍不足 5pt，不画网格防止摩尔纹。
    XCTAssertFalse(
      QuickAccessPinLoupe.showsGrid(
        zoomFactor: state.zoomFactor,
        cellPoints: QuickAccessPinLoupe.cellPoints(
          documentWidth: 300,
          pixelWidth: 600,
          magnification: state.zoomFactor
        )
      )
    )

    state.setZoomPercent(600)
    XCTAssertEqual(state.zoomPercent, 400)
    XCTAssertTrue(state.isPixelMode)
  }

  func testScrollWheelZoomAndOptionScrollOpacity() {
    let state = makeState(baseSize: CGSize(width: 300, height: 200))
    let scrollView = QuickAccessPinImageScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
    scrollView.isLockedProvider = { state.isLocked }
    scrollView.onViewportChange = { mag, pan in
      state.updateViewport(magnification: mag, panOffset: pan)
    }
    scrollView.onOpacityScroll = { delta in
      state.adjustOpacity(by: delta)
    }
    scrollView.update(
      image: state.image,
      viewportSize: state.displaySize,
      imageSize: state.baseSize,
      zoomMode: .fixedViewport,
      magnification: 1,
      panOffset: .zero
    )

    // 鼠标滚轮对数对称缩放：放大一格再缩小一格精确回到 100%。
    let zoomIn = SuperPinMockScrollEvent(deltaY: -1, modifierFlags: [], precise: false)
    let zoomOut = SuperPinMockScrollEvent(deltaY: 1, modifierFlags: [], precise: false)
    XCTAssertEqual(scrollView.scrollAction(for: zoomIn), .magnify)
    scrollView.scrollWheel(with: zoomIn)
    XCTAssertGreaterThan(state.zoomFactor, 1.1)
    scrollView.scrollWheel(with: zoomOut)
    XCTAssertEqual(state.zoomFactor, 1, accuracy: 0.001)

    // ⌥ + 滚轮调节透明度，并严格夹在 15%..100%。
    state.setGhost(true) // 50%
    let opacityUp = SuperPinMockScrollEvent(deltaY: 30, modifierFlags: [.option], precise: true)
    XCTAssertEqual(scrollView.scrollAction(for: opacityUp), .adjustOpacity)
    scrollView.scrollWheel(with: opacityUp)
    XCTAssertEqual(state.opacity, 0.65, accuracy: 0.001)
    XCTAssertEqual(state.hud, .opacity(percent: 65, isGhost: true))

    for _ in 0..<30 {
      state.adjustOpacity(by: -QuickAccessPinOpacity.step)
    }
    XCTAssertEqual(state.opacity, 0.15, accuracy: 0.001)

    for _ in 0..<30 {
      state.adjustOpacity(by: QuickAccessPinOpacity.step)
    }
    XCTAssertEqual(state.opacity, 1.0, accuracy: 0.001)
  }

  // ==========================================================================
  // MARK: - 边缘磁吸折叠与快捷键解析
  // ==========================================================================

  func testEdgeCollapseLayout_snapsFlushEdgesIgnoresDisplaySeamsAndSizesTab() {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let visible = CGRect(x: 0, y: 40, width: 1440, height: 835)

    // 左边缘贴齐 -> 折叠到左边，静止条 8×72。
    let leftPin = CGRect(x: 2, y: 300, width: 320, height: 220)
    XCTAssertEqual(
      QuickAccessPinEdgeLayout.collapseEdge(for: leftPin, screenFrame: screen, visibleFrame: visible),
      .left
    )
    let leftTab = QuickAccessPinEdgeLayout.tabFrame(
      edge: .left,
      size: QuickAccessPinEdgeLayout.restingTabSize(for: .left),
      anchoredTo: leftPin,
      screenFrame: screen,
      visibleFrame: visible
    )
    XCTAssertEqual(leftTab.size, CGSize(width: 8, height: 72))
    XCTAssertEqual(leftTab.minX, 0)

    // 右侧紧挨副屏时不把跨屏拖拽误判成边缘折叠。
    let secondDisplay = CGRect(x: 1440, y: 0, width: 1440, height: 900)
    let rightPin = CGRect(x: 1122, y: 300, width: 320, height: 220)
    XCTAssertNil(
      QuickAccessPinEdgeLayout.collapseEdge(
        for: rightPin,
        screenFrame: screen,
        visibleFrame: visible,
        otherScreenFrames: [secondDisplay]
      )
    )
    XCTAssertEqual(
      QuickAccessPinEdgeLayout.collapseEdge(for: rightPin, screenFrame: screen, visibleFrame: visible),
      .right
    )

    // 顶边要求窗口贴近可见区顶部且指针推到顶部，避免普通摆放误折叠。
    let topPin = CGRect(x: 500, y: visible.maxY - 220, width: 320, height: 220)
    XCTAssertNil(
      QuickAccessPinEdgeLayout.collapseEdge(
        for: topPin,
        screenFrame: screen,
        visibleFrame: visible,
        pointer: CGPoint(x: 660, y: visible.maxY - 80)
      )
    )
    XCTAssertEqual(
      QuickAccessPinEdgeLayout.collapseEdge(
        for: topPin,
        screenFrame: screen,
        visibleFrame: visible,
        pointer: CGPoint(x: 660, y: visible.maxY - 2)
      ),
      .top
    )
    XCTAssertEqual(QuickAccessPinEdgeLayout.restingTabSize(for: .top), CGSize(width: 72, height: 8))

    // 展开后退回可见区内部 16pt，不会松手立即再次折叠。
    let restored = QuickAccessPinEdgeLayout.restoredFrame(leftPin, from: .left, visibleFrame: visible)
    XCTAssertEqual(restored.minX, visible.minX + QuickAccessPinEdgeLayout.restoreInset)
    XCTAssertNil(
      QuickAccessPinEdgeLayout.collapseEdge(for: restored, screenFrame: screen, visibleFrame: visible)
    )
  }

  func testKeyCommandResolution_matchesShortcutsAndGuardsGlobalMonitor() {
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "t", modifiers: []), .toggleGhost)
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "T", modifiers: [.command, .shift]), .toggleGhost)
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "[", modifiers: []), .opacityDown)
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "]", modifiers: []), .opacityUp)
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "e", modifiers: []), .collapse)
    XCTAssertEqual(QuickAccessPinKeyCommand.resolve(characters: "o", modifiers: []), .recognizeText)

    XCTAssertNil(QuickAccessPinKeyCommand.resolve(characters: "o", modifiers: [.command]))
    XCTAssertNil(QuickAccessPinKeyCommand.resolve(characters: "t", modifiers: [.control]))
    XCTAssertTrue(QuickAccessPinKeyCommand.toggleGhost.isSafeFromGlobalMonitor)
    XCTAssertFalse(QuickAccessPinKeyCommand.recognizeText.isSafeFromGlobalMonitor)
  }

  // ==========================================================================
  // MARK: - 钉图即时 OCR
  // ==========================================================================

  func testTextRecognizer_ordersFragmentsInReadingOrderAndRecognizesRenderedText() async {
    let fragments = [
      QuickAccessPinTextRecognizer.Fragment(text: "World", box: CGRect(x: 0.42, y: 0.72, width: 0.25, height: 0.12)),
      QuickAccessPinTextRecognizer.Fragment(text: "Second line", box: CGRect(x: 0.10, y: 0.30, width: 0.50, height: 0.12)),
      QuickAccessPinTextRecognizer.Fragment(text: "Hello", box: CGRect(x: 0.10, y: 0.73, width: 0.25, height: 0.12)),
    ]
    let ordered = QuickAccessPinTextRecognizer.orderedText(from: fragments)
    XCTAssertEqual(ordered.text, "Hello World\nSecond line")
    XCTAssertEqual(ordered.lineCount, 2)

    let textImage = makeRenderedTextImage(text: "ROCKSHOT 2026")
    let recognized = await QuickAccessPinTextRecognizer.recognize(image: textImage)
    XCTAssertTrue(
      recognized.text.uppercased().contains("ROCKSHOT"),
      "Expected Vision OCR to recognize rendered text, got: \(recognized.text)"
    )
    XCTAssertGreaterThanOrEqual(recognized.lineCount, 1)
  }

  // ==========================================================================
  // MARK: - Helpers
  // ==========================================================================

  private func makeState(baseSize: CGSize = CGSize(width: 300, height: 200)) -> QuickAccessPinWindowState {
    let image = NSImage(size: baseSize)
    return QuickAccessPinWindowState(
      id: UUID(),
      url: URL(fileURLWithPath: "/tmp/super-pin-test.png"),
      image: image,
      thumbnail: image,
      baseSize: baseSize,
      zoomMode: .fixedViewport
    )
  }

  private func makeRenderedTextImage(text: String) -> NSImage {
    let size = NSSize(width: 480, height: 140)
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSBezierPath.fill(NSRect(origin: .zero, size: size))
    let attributes: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedSystemFont(ofSize: 42, weight: .bold),
      .foregroundColor: NSColor.black,
    ]
    (text as NSString).draw(at: NSPoint(x: 32, y: 44), withAttributes: attributes)
    image.unlockFocus()
    return image
  }
}

private final class SuperPinMockScrollEvent: NSEvent {
  private let dy: CGFloat
  private let flags: NSEvent.ModifierFlags
  private let precise: Bool

  init(deltaY: CGFloat, modifierFlags: NSEvent.ModifierFlags, precise: Bool) {
    dy = deltaY
    flags = modifierFlags
    self.precise = precise
    super.init()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var type: NSEvent.EventType { .scrollWheel }
  override var scrollingDeltaX: CGFloat { 0 }
  override var scrollingDeltaY: CGFloat { dy }
  override var modifierFlags: NSEvent.ModifierFlags { flags }
  override var hasPreciseScrollingDeltas: Bool { precise }
  override var locationInWindow: NSPoint { NSPoint(x: 150, y: 100) }
  override var phase: NSEvent.Phase { .changed }
}
