/**
 * [INPUT]: 依赖 QuickAccessPinShelfModels、QuickAccessPinShelfView、AnnotateManager、
 *          ComposerWindowController、AnnotateExporter 与 TempCaptureManager。
 * [OUTPUT]: 提供 QuickAccessPinShelfController.shared（右侧边统一堆叠收纳浮窗总管）。
 * [POS]: 右侧磁吸画廊暂存架窗口控制器。透明 NSPanel 保持固定包络画布，展开/收起完全由
 *        SwiftUI 临界阻尼弹簧平滑滑出与收回，并带防误触进入延迟与离开迟滞，杜绝窗口突变闪烁。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Combine
import SwiftUI

@MainActor
final class QuickAccessPinShelfWindow: NSPanel {
  private static let shelfLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 3)

  init(contentRect: NSRect) {
    super.init(
      contentRect: contentRect,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    isFloatingPanel = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    isReleasedWhenClosed = false
    level = Self.shelfLevel
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isMovableByWindowBackground = false
    becomesKeyOnlyIfNeeded = true
    acceptsMouseMovedEvents = true
    CaptureChromeWindowRegistry.configureAppWindow(self)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}

/// 透明包络容器的宿主视图：首击即响应，并将透明留白区的命中事件透传给下层应用窗口。
private final class QuickAccessPinShelfHostingView<Content: View>: NSHostingView<Content> {
  var visibleLocalHitRect: (() -> CGRect)?

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  override func hitTest(_ point: NSPoint) -> NSView? {
    if let rect = visibleLocalHitRect?(), !rect.contains(point) {
      return nil
    }
    return super.hitTest(point)
  }
}

@MainActor
final class QuickAccessPinShelfController {
  static let shared = QuickAccessPinShelfController()

  let store = QuickAccessPinShelfStore()

  private struct Callbacks {
    let onRestore: () -> Void
    let onClose: () -> Void
  }

  private var callbacksByID: [UUID: Callbacks] = [:]
  private var panel: QuickAccessPinShelfWindow?
  private var anchorScreen: NSScreen?
  private var anchorY: CGFloat?

  private var localHoverMonitor: Any?
  private var globalHoverMonitor: Any?
  private var expandIntentTimer: Timer?
  private var collapseTimer: Timer?
  private var cancellables: Set<AnyCancellable> = []

  private init() {
    store.$items
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in
        self?.syncEnvelopeGeometry()
      }
      .store(in: &cancellables)
  }

  // ==========================================================================
  // MARK: - 公开操作
  // ==========================================================================

  func tuck(
    item: QuickAccessPinShelfItem,
    on screen: NSScreen,
    anchorY: CGFloat?,
    onRestore: @escaping () -> Void,
    onClose: @escaping () -> Void
  ) {
    anchorScreen = screen
    if self.anchorY == nil {
      self.anchorY = anchorY ?? screen.visibleFrame.midY
    }
    callbacksByID[item.id] = Callbacks(onRestore: onRestore, onClose: onClose)
    store.upsert(item)
    ensurePanelVisible()
    syncEnvelopeGeometry()
    installHoverMonitors()
  }

  func updateItem(_ item: QuickAccessPinShelfItem) {
    guard callbacksByID[item.id] != nil else { return }
    store.upsert(item)
  }

  func remove(id: UUID) {
    callbacksByID.removeValue(forKey: id)
    store.remove(id: id)
    if store.isEmpty {
      teardownPanel()
    } else {
      syncEnvelopeGeometry()
    }
  }

  func expandDrawer() {
    guard !store.isEmpty else { return }
    cancelExpandIntentTimer()
    cancelCollapseTimer()
    guard !store.isExpanded else { return }
    store.isExpanded = true
    panel?.orderFrontRegardless()
  }

  func collapseDrawer() {
    cancelExpandIntentTimer()
    cancelCollapseTimer()
    guard store.isExpanded, !store.isPinnedOpen, !store.isDraggingOut else { return }
    store.isExpanded = false
  }

  func restoreItem(id: UUID) {
    let callbacks = callbacksByID.removeValue(forKey: id)
    store.remove(id: id)
    if store.isEmpty {
      teardownPanel()
    } else {
      syncEnvelopeGeometry()
    }
    callbacks?.onRestore()
  }

  func restoreAll() {
    let ids = store.items.map(\.id)
    let callbacksList = ids.compactMap { callbacksByID.removeValue(forKey: $0) }
    store.removeAll()
    teardownPanel()
    for cb in callbacksList {
      cb.onRestore()
    }
  }

  func closeItem(id: UUID) {
    let callbacks = callbacksByID.removeValue(forKey: id)
    store.remove(id: id)
    if store.isEmpty {
      teardownPanel()
    } else {
      syncEnvelopeGeometry()
    }
    callbacks?.onClose()
  }

  // ==========================================================================
  // MARK: - 导出 / 打开多图画布 / Bento
  // ==========================================================================

  func openInCanvas(items: [QuickAccessPinShelfItem]) {
    guard !items.isEmpty else { return }
    if items.count == 1 {
      let urls = writeTemporaryFiles(for: items, useCleanImage: false)
      guard let url = urls.first else { return }
      AnnotateManager.shared.openAnnotation(url: url)
      return
    }
    // 多图合并进同一画布时使用干净原图，交由大画布统一套背景，避免双层渐变边框。
    let urls = writeTemporaryFiles(for: items, useCleanImage: true)
    guard urls.count >= 2 else { return }
    AnnotateManager.shared.openCombineImages(urls: urls)
  }

  func openInBento(items: [QuickAccessPinShelfItem]) {
    guard CombineImagesLayout.composerImageCountRange.contains(items.count) else { return }
    let urls = writeTemporaryFiles(for: items, useCleanImage: true)
    guard urls.count >= 2 else { return }
    ComposerWindowController.shared.openBento(imageURLs: urls)
  }

  func prepareDragURLs(for items: [QuickAccessPinShelfItem]) -> [URL] {
    writeTemporaryFiles(for: items, useCleanImage: false)
  }

  private func writeTemporaryFiles(for items: [QuickAccessPinShelfItem], useCleanImage: Bool) -> [URL] {
    let directory = TempCaptureManager.shared.tempCaptureDirectory
      .appendingPathComponent("PinShelfExports", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    var result: [URL] = []
    for item in items {
      let image = useCleanImage ? item.cleanImage : item.displayImage
      let ext = preferredExtension(for: item.url)
      let baseName = item.url.deletingPathExtension().lastPathComponent
      let suffix = useCleanImage ? "-clean" : (item.isBeautifyEnabled ? "-beautified" : "-pin")
      let targetURL = CaptureOutputNaming.makeUniqueFileURL(
        in: directory,
        baseName: "\(baseName)\(suffix)",
        fileExtension: ext
      )
      guard let data = AnnotateExporter.imageData(from: image, for: ext) else { continue }
      do {
        try data.write(to: targetURL, options: .atomic)
        result.append(targetURL)
      } catch {
        DiagnosticLogger.shared.logError(
          .fileAccess,
          error,
          "Pin shelf export write failed",
          context: ["fileName": item.url.lastPathComponent]
        )
      }
    }
    return result
  }

  private func preferredExtension(for url: URL) -> String {
    let ext = url.pathExtension.lowercased()
    return ext.isEmpty ? "png" : ext
  }

  // ==========================================================================
  // MARK: - 固定包络透明浮窗与物理悬停调度
  // ==========================================================================

  private func currentScreen() -> NSScreen {
    if let anchorScreen, NSScreen.screens.contains(where: { $0 === anchorScreen }) {
      return anchorScreen
    }
    return ScreenUtility.activeScreen()
  }

  private func ensurePanelVisible() {
    guard panel == nil else {
      panel?.orderFrontRegardless()
      return
    }
    let screen = currentScreen()
    let frame = updateLayoutMetrics(for: screen)
    let window = QuickAccessPinShelfWindow(contentRect: frame)
    let rootView = QuickAccessPinShelfView(
      store: store,
      onExpandDrawer: { [weak self] in self?.expandDrawer() },
      onRestoreItem: { [weak self] id in self?.restoreItem(id: id) },
      onRestoreAll: { [weak self] in self?.restoreAll() },
      onCloseItem: { [weak self] id in self?.closeItem(id: id) },
      onOpenInCanvas: { [weak self] items in self?.openInCanvas(items: items) },
      onOpenInBento: { [weak self] items in self?.openInBento(items: items) },
      onPrepareDragURLs: { [weak self] items in self?.prepareDragURLs(for: items) ?? [] }
    )
    let hosting = QuickAccessPinShelfHostingView(rootView: rootView)
    hosting.visibleLocalHitRect = { [weak self, weak window] in
      guard let self, let window else { return .zero }
      let screenRect = self.visibleShelfRect(isExpanded: self.store.isExpanded)
      let localOrigin = CGPoint(
        x: screenRect.minX - window.frame.minX,
        y: screenRect.minY - window.frame.minY
      )
      return CGRect(origin: localOrigin, size: screenRect.size)
    }
    hosting.sizingOptions = []
    hosting.frame = NSRect(origin: .zero, size: frame.size)
    hosting.autoresizingMask = [.width, .height]
    window.contentView = hosting
    window.orderFrontRegardless()
    panel = window
  }

  /// 仅在条目数变化时更新透明包络画布；展开与收起不改窗口尺寸，彻底消除跳闪。
  private func syncEnvelopeGeometry() {
    guard let panel, !store.isEmpty else { return }
    let screen = currentScreen()
    let nextFrame = updateLayoutMetrics(for: screen)
    guard panel.frame != nextFrame else { return }
    panel.setFrame(nextFrame, display: true)
  }

  private func updateLayoutMetrics(for screen: NSScreen) -> CGRect {
    let collapsed = QuickAccessPinShelfLayout.panelFrame(
      itemCount: store.count,
      isExpanded: false,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
    let expanded = QuickAccessPinShelfLayout.panelFrame(
      itemCount: store.count,
      isExpanded: true,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
    let envelope = QuickAccessPinShelfLayout.envelopeFrame(
      itemCount: store.count,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
    store.expandedHeight = expanded.height
    store.collapsedOffsetY = QuickAccessPinShelfLayout.swiftUIVerticalOffset(for: collapsed, in: envelope)
    store.expandedOffsetY = QuickAccessPinShelfLayout.swiftUIVerticalOffset(for: expanded, in: envelope)
    return envelope
  }

  private func visibleShelfRect(isExpanded: Bool) -> CGRect {
    let screen = currentScreen()
    return QuickAccessPinShelfLayout.panelFrame(
      itemCount: store.count,
      isExpanded: isExpanded,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
  }

  private func handlePointerMove(at mouseLocation: NSPoint) {
    guard panel != nil, !store.isEmpty else { return }
    if store.isDraggingOut || store.isPinnedOpen {
      cancelCollapseTimer()
      return
    }
    if store.isExpanded {
      let activeRect = visibleShelfRect(isExpanded: true)
      let stayRect = activeRect.insetBy(
        dx: -QuickAccessPinShelfLayout.hoverExitHysteresis,
        dy: -QuickAccessPinShelfLayout.hoverExitHysteresis
      )
      // 同时覆盖右侧贴边通道，避免滑向屏幕最右缘时抖动收回。
      let screenMaxX = currentScreen().frame.maxX
      let expandedZone = CGRect(
        x: stayRect.minX,
        y: stayRect.minY,
        width: max(stayRect.width, screenMaxX - stayRect.minX + 4),
        height: stayRect.height
      )
      if expandedZone.contains(mouseLocation) {
        cancelCollapseTimer()
      } else {
        scheduleCollapseIfNeeded()
      }
    } else {
      let collapsedRect = visibleShelfRect(isExpanded: false).insetBy(dx: -4, dy: -4)
      if collapsedRect.contains(mouseLocation) {
        scheduleExpandIntentIfNeeded()
      } else {
        cancelExpandIntentTimer()
      }
    }
  }

  /// 轻柔的 75ms 悬停意图确认，避免路过右缘滚动条时误触弹出。
  private func scheduleExpandIntentIfNeeded() {
    guard expandIntentTimer == nil else { return }
    let timer = Timer(timeInterval: 0.075, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.expandIntentTimer = nil
        self?.expandDrawer()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    expandIntentTimer = timer
  }

  private func cancelExpandIntentTimer() {
    expandIntentTimer?.invalidate()
    expandIntentTimer = nil
  }

  private func scheduleCollapseIfNeeded() {
    guard collapseTimer == nil else { return }
    let timer = Timer(timeInterval: 0.26, repeats: false) { [weak self] _ in
      MainActor.assumeIsolated {
        self?.collapseTimer = nil
        self?.collapseDrawer()
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    collapseTimer = timer
  }

  private func cancelCollapseTimer() {
    collapseTimer?.invalidate()
    collapseTimer = nil
  }

  private func installHoverMonitors() {
    guard localHoverMonitor == nil else { return }
    let mask: NSEvent.EventTypeMask = [.mouseMoved]
    localHoverMonitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
      MainActor.assumeIsolated {
        self?.handlePointerMove(at: NSEvent.mouseLocation)
      }
      return event
    }
    globalHoverMonitor = NSEvent.addGlobalMonitorForEvents(matching: mask) { [weak self] _ in
      Task { @MainActor in
        self?.handlePointerMove(at: NSEvent.mouseLocation)
      }
    }
  }

  private func removeHoverMonitors() {
    if let localHoverMonitor {
      NSEvent.removeMonitor(localHoverMonitor)
      self.localHoverMonitor = nil
    }
    if let globalHoverMonitor {
      NSEvent.removeMonitor(globalHoverMonitor)
      self.globalHoverMonitor = nil
    }
  }

  private func teardownPanel() {
    cancelExpandIntentTimer()
    cancelCollapseTimer()
    removeHoverMonitors()
    panel?.close()
    panel = nil
    anchorY = nil
  }
}
