/**
 * [INPUT]: 依赖 QuickAccessPinWindow 与 QuickAccessPinWindowState；依赖 QuickAccessSuperPinModels 的布局与命令；
 *          依赖 QuickAccessPinEdgeTabWindow 承载贴边折叠条；依赖 QuickAccessPinTextRecognizer 与 ClipboardHelper 完成即时 OCR。
 * [OUTPUT]: 提供 QuickAccessSuperPinController：统一调度单个钉图的穿透切换、透明度步进、
 *           拖拽贴边磁吸折叠 / 悬停探出 / 点击展开，以及 Vision 即时文字识别。
 * [POS]: 超级钉图的协调层。由 QuickAccessPinWindowController 一对一持有，把窗口事件翻译成状态迁移与边缘面板动作。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit

@MainActor
final class QuickAccessSuperPinController {
  /// 拖拽位移超过这个距离才算真正移动过窗口，避免贴边单击误触发折叠。
  private static let minimumDragDistanceForSnap: CGFloat = 6

  private weak var window: QuickAccessPinWindow?
  private weak var state: QuickAccessPinWindowState?
  private let onBeforeGeometryChange: () -> Void

  private var edgeTabWindow: QuickAccessPinEdgeTabWindow?
  private var collapsedEdge: QuickAccessPinEdge?
  private var collapsedPinFrame: NSRect?
  private var isPeeking = false

  private var dragInitialOrigin: NSPoint?
  private var dragWatchTimer: Timer?
  private var localHoverMonitor: Any?
  private var globalHoverMonitor: Any?
  private var ocrTask: Task<Void, Never>?

  init(
    window: QuickAccessPinWindow,
    state: QuickAccessPinWindowState,
    onBeforeGeometryChange: @escaping () -> Void
  ) {
    self.window = window
    self.state = state
    self.onBeforeGeometryChange = onBeforeGeometryChange
  }

  nonisolated deinit {}

  // ==========================================================================
  // MARK: - 命令分发
  // ==========================================================================

  @discardableResult
  func perform(_ command: QuickAccessPinKeyCommand) -> Bool {
    guard let state, let window else { return false }
    switch command {
    case .toggleGhost:
      state.toggleGhost()
      window.updateMousePassthrough()
      return true
    case .opacityDown:
      state.adjustOpacity(by: -QuickAccessPinOpacity.step)
      return true
    case .opacityUp:
      state.adjustOpacity(by: QuickAccessPinOpacity.step)
      return true
    case .collapse:
      collapseToNearestEdge()
      return true
    case .recognizeText:
      recognizeAndCopyText()
      return true
    case .toggleLiveText:
      let prefEnabled = UserDefaults.standard.object(forKey: PreferencesKeys.quickAccessPinLiveTextEnabled) as? Bool ?? true
      if !prefEnabled {
        recognizeAndCopyText()
        return true
      }
      state.isQuickAnnotating = false
      state.isLiveTextActive.toggle()
      window.isMovableByWindowBackground = !state.isLiveTextInteractive && !state.isQuickAnnotating
      if state.isLiveTextActive {
        state.flashHUD(.liveTextActive)
      }
      return true
    case .toggleQuickAnnotate:
      state.isLiveTextActive = false
      state.isQuickAnnotating.toggle()
      window.isMovableByWindowBackground = !state.isLiveTextInteractive && !state.isQuickAnnotating
      return true
    }
  }

  // ==========================================================================
  // MARK: - 拖拽贴边检测
  // ==========================================================================

  /// WindowServer 接管系统拖拽后不会再把最终的 leftMouseUp 发回应用，
  /// 所以拖拽期间用一个短周期定时器观察鼠标左键松开时刻，松手即停，平时零开销。
  func beginTrackingBackgroundDrag() {
    guard let window, let state, !state.isCollapsed, !state.isLocked, !window.isInFlight else { return }
    stopDragWatch()
    dragInitialOrigin = window.frame.origin
    let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.pollDragReleaseIfNeeded()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    dragWatchTimer = timer
  }

  private func pollDragReleaseIfNeeded() {
    guard NSEvent.pressedMouseButtons & 0x1 == 0 else { return }
    let startOrigin = dragInitialOrigin
    stopDragWatch()
    guard let startOrigin, let window, let state, !state.isCollapsed else { return }

    let currentFrame = window.frame
    let moved = hypot(currentFrame.origin.x - startOrigin.x, currentFrame.origin.y - startOrigin.y)
    guard moved >= Self.minimumDragDistanceForSnap else { return }

    let screen = ScreenUtility.screen(containing: currentFrame) ?? window.screen ?? ScreenUtility.activeScreen()
    let otherScreens = NSScreen.screens.filter { $0 !== screen }.map(\.frame)
    guard let edge = QuickAccessPinEdgeLayout.collapseEdge(
      for: currentFrame,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame,
      otherScreenFrames: otherScreens,
      pointer: NSEvent.mouseLocation
    ) else { return }

    collapse(to: edge, on: screen)
  }

  private func stopDragWatch() {
    dragWatchTimer?.invalidate()
    dragWatchTimer = nil
    dragInitialOrigin = nil
  }

  // ==========================================================================
  // MARK: - 边缘折叠与展开
  // ==========================================================================

  func collapseToNearestEdge() {
    guard let window, let state, !state.isCollapsed else { return }
    onBeforeGeometryChange()
    let screen = ScreenUtility.screen(containing: window.frame) ?? window.screen ?? ScreenUtility.activeScreen()
    let edge = QuickAccessPinEdgeLayout.nearestEdge(for: window.frame, visibleFrame: screen.visibleFrame)
    collapse(to: edge, on: screen)
  }

  func collapse(to edge: QuickAccessPinEdge, on screen: NSScreen) {
    guard let window, let state, !state.isCollapsed else { return }
    onBeforeGeometryChange()
    stopDragWatch()

    if state.isGhost { state.setGhost(false) }
    collapsedPinFrame = window.frame
    collapsedEdge = edge
    isPeeking = false
    state.isCollapsed = true
    state.isMouseInside = false

    let restingSize = QuickAccessPinEdgeLayout.restingTabSize(for: edge)
    let tabRect = QuickAccessPinEdgeLayout.tabFrame(
      edge: edge,
      size: restingSize,
      anchoredTo: window.frame,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )

    let tab = QuickAccessPinEdgeTabWindow(edge: edge, thumbnail: state.thumbnail)
    tab.onActivate = { [weak self] in self?.expand() }
    tab.apply(frame: tabRect, isPeeking: false, animated: false)
    tab.orderFrontRegardless()
    edgeTabWindow = tab
    installCollapseHoverMonitors()

    window.ignoresMouseEvents = true
    if RockshotMotionPreferences.shared.reduceMotion {
      window.alphaValue = 0
      window.orderOut(nil)
    } else {
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.14
        context.timingFunction = CAMediaTimingFunction(name: .easeIn)
        window.animator().alphaValue = 0
      }, completionHandler: { [weak self] in
        MainActor.assumeIsolated {
          guard let self, self.state?.isCollapsed == true else { return }
          self.window?.orderOut(nil)
        }
      })
    }
  }

  func expand() {
    guard let window, let state, state.isCollapsed, let edge = collapsedEdge else { return }
    closeEdgeTab()

    let referenceFrame = collapsedPinFrame ?? window.frame
    let screen = ScreenUtility.screen(containing: referenceFrame) ?? window.screen ?? ScreenUtility.activeScreen()
    let restored = QuickAccessPinEdgeLayout.restoredFrame(
      referenceFrame,
      from: edge,
      visibleFrame: screen.visibleFrame
    )
    collapsedEdge = nil
    collapsedPinFrame = nil
    isPeeking = false
    state.isCollapsed = false

    window.setFrame(restored, display: true)
    if RockshotMotionPreferences.shared.reduceMotion {
      window.alphaValue = 1
      window.orderFrontRegardless()
      window.updateMousePassthrough()
    } else {
      window.alphaValue = 0
      window.orderFrontRegardless()
      window.updateMousePassthrough()
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.16
        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
        window.animator().alphaValue = 1
      }
    }
  }

  private func updateEdgeTabPeek(at mouseLocation: NSPoint) {
    guard let tab = edgeTabWindow, let edge = collapsedEdge, let state,
          let anchorFrame = collapsedPinFrame
    else { return }

    let screen = ScreenUtility.screen(containing: tab.frame) ?? tab.screen ?? ScreenUtility.activeScreen()
    let restingFrame = QuickAccessPinEdgeLayout.tabFrame(
      edge: edge,
      size: QuickAccessPinEdgeLayout.restingTabSize(for: edge),
      anchoredTo: anchorFrame,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
    let peekFrame = QuickAccessPinEdgeLayout.tabFrame(
      edge: edge,
      size: QuickAccessPinEdgeLayout.peekTabSize(for: edge, imageSize: state.image.size),
      anchoredTo: anchorFrame,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )

    // 进入看细条，退出看探出框并留 8pt 迟滞，避免边界抖动。
    let shouldPeek = isPeeking
      ? peekFrame.insetBy(dx: -8, dy: -8).contains(mouseLocation)
      : restingFrame.insetBy(dx: -2, dy: -2).contains(mouseLocation)

    guard shouldPeek != isPeeking else { return }
    isPeeking = shouldPeek
    tab.apply(frame: shouldPeek ? peekFrame : restingFrame, isPeeking: shouldPeek, animated: true)
    if shouldPeek { tab.orderFrontRegardless() }
  }

  private func installCollapseHoverMonitors() {
    removeCollapseHoverMonitors()
    let mask: NSEvent.EventTypeMask = [.mouseMoved]
    localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
      MainActor.assumeIsolated {
        self?.updateEdgeTabPeek(at: NSEvent.mouseLocation)
      }
      return event
    }
    globalHoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
      Task { @MainActor in
        self?.updateEdgeTabPeek(at: NSEvent.mouseLocation)
      }
    }
  }

  private func removeCollapseHoverMonitors() {
    if let localHoverMonitor {
      NSEvent.removeMonitor(localHoverMonitor)
      self.localHoverMonitor = nil
    }
    if let globalHoverMonitor {
      NSEvent.removeMonitor(globalHoverMonitor)
      self.globalHoverMonitor = nil
    }
  }

  private func closeEdgeTab() {
    removeCollapseHoverMonitors()
    edgeTabWindow?.onActivate = nil
    edgeTabWindow?.close()
    edgeTabWindow = nil
  }

  // ==========================================================================
  // MARK: - 即时 OCR
  // ==========================================================================

  private func recognizeAndCopyText() {
    guard let state else { return }
    ocrTask?.cancel()
    let image = state.image
    state.flashHUD(.recognizing)
    ocrTask = Task { @MainActor [weak self] in
      let result = await QuickAccessPinTextRecognizer.recognize(image: image)
      guard !Task.isCancelled, let state = self?.state else { return }
      if result.isEmpty {
        state.flashHUD(.noText)
      } else {
        ClipboardHelper.copyText(result.text)
        state.flashHUD(.copiedText(lineCount: result.lineCount))
      }
    }
  }

  // ==========================================================================
  // MARK: - 清理
  // ==========================================================================

  func teardown() {
    ocrTask?.cancel()
    ocrTask = nil
    stopDragWatch()
    closeEdgeTab()
  }
}
