/**
 * [INPUT]: 依赖 QuickAccessPinShelfModels、QuickAccessPinShelfView、AnnotateManager、
 *          ComposerWindowController、AnnotateExporter 与 TempCaptureManager。
 * [OUTPUT]: 提供 QuickAccessPinShelfController.shared（右侧边统一堆叠收纳浮窗总管）。
 * [POS]: 替代分散在屏幕三边的单条折叠面板。负责管理右侧收纳面板的显隐、悬停展开/收回、
 *        临时多图文件生成，以及与钉图恢复、Annotate 多图画布和 Bento 拼图工作室的桥接。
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
  private var collapseTimer: Timer?
  private var cancellables: Set<AnyCancellable> = []

  private init() {
    store.$items
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in
        self?.syncPanelGeometry(animated: true)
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
    syncPanelGeometry(animated: true)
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
      syncPanelGeometry(animated: true)
    }
  }

  func expandDrawer() {
    guard !store.isEmpty else { return }
    cancelCollapseTimer()
    guard !store.isExpanded else { return }
    store.isExpanded = true
    syncPanelGeometry(animated: true)
    panel?.orderFrontRegardless()
  }

  func collapseDrawer() {
    cancelCollapseTimer()
    guard store.isExpanded, !store.isPinnedOpen, !store.isDraggingOut else { return }
    store.isExpanded = false
    syncPanelGeometry(animated: true)
  }

  func restoreItem(id: UUID) {
    let callbacks = callbacksByID.removeValue(forKey: id)
    store.remove(id: id)
    if store.isEmpty {
      teardownPanel()
    } else {
      syncPanelGeometry(animated: true)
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
      syncPanelGeometry(animated: true)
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
  // MARK: - 浮窗与悬停调度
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
    let frame = QuickAccessPinShelfLayout.panelFrame(
      itemCount: store.count,
      isExpanded: store.isExpanded,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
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
    let hosting = QuickAccessEdgePeekHostingView(rootView: rootView)
    hosting.sizingOptions = []
    hosting.frame = NSRect(origin: .zero, size: frame.size)
    hosting.autoresizingMask = [.width, .height]
    window.contentView = hosting
    window.orderFrontRegardless()
    panel = window
  }

  private func syncPanelGeometry(animated: Bool) {
    guard let panel, !store.isEmpty else { return }
    let screen = currentScreen()
    let nextFrame = QuickAccessPinShelfLayout.panelFrame(
      itemCount: store.count,
      isExpanded: store.isExpanded,
      anchorY: anchorY,
      screenFrame: screen.frame,
      visibleFrame: screen.visibleFrame
    )
    guard panel.frame != nextFrame else { return }
    // 直接落地新尺寸，避免 AppKit 逐帧重分配面板表面同时叠加 SwiftUI 布局过渡造成卡顿。
    panel.setFrame(nextFrame, display: true)
  }

  private func handlePointerMove(at mouseLocation: NSPoint) {
    guard let panel, !store.isEmpty else { return }
    if store.isDraggingOut || store.isPinnedOpen {
      cancelCollapseTimer()
      return
    }
    if store.isExpanded {
      let stayRect = panel.frame.insetBy(
        dx: -QuickAccessPinShelfLayout.hoverExitHysteresis,
        dy: -QuickAccessPinShelfLayout.hoverExitHysteresis
      )
      if stayRect.contains(mouseLocation) {
        cancelCollapseTimer()
      } else {
        scheduleCollapseIfNeeded()
      }
    } else {
      let enterRect = panel.frame.insetBy(dx: -4, dy: -4)
      if enterRect.contains(mouseLocation) {
        expandDrawer()
      }
    }
  }

  private func scheduleCollapseIfNeeded() {
    guard collapseTimer == nil else { return }
    let timer = Timer(timeInterval: 0.28, repeats: false) { [weak self] _ in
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
    cancelCollapseTimer()
    removeHoverMonitors()
    panel?.close()
    panel = nil
    anchorY = nil
  }
}
