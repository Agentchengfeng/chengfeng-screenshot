//
//  PasteQueuePanelController.swift
//  Rockshot
//
//  [INPUT]: PasteQueueManager（isActive 的两个来源 pending / isCollecting）；PasteQueuePillView；AppKit 的 NSPanel / NSHostingView
//  [OUTPUT]: PasteQueuePanelController（activate 绑定一次；队列活跃时显示胶囊，空闲时收起）
//  [POS]: 粘贴栈 HUD 的窗口层。非激活浮动面板，永不抢前台 App 的焦点，所以「粘贴下一项」发出的 ⌘V 落在用户正在用的 App。
//         层级 .popUpMenu - 3：高于标注窗与钉图窗，低于剪贴板面板（.popUpMenu - 2），右键菜单仍在最上。
//         默认落在鼠标所在屏幕底部居中；用户可拖背景移动，位置由 frame autosave 记住，失效（离开所有屏幕）时回到默认位置。
//         由 ClipboardPanelViewModel 的入栈 / 连续收集动作首次调用 activate()，粘贴栈不启用时不占任何资源。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine
import SwiftUI

@MainActor
final class PasteQueuePanelController {
  static let shared = PasteQueuePanelController()

  nonisolated deinit {}

  private static let autosaveName = "RockshotPasteQueuePill"
  private static let bottomMargin: CGFloat = 40
  private static let fadeDuration: TimeInterval = 0.18

  private let manager: PasteQueueManager
  private var panel: NSPanel?
  private var cancellables: Set<AnyCancellable> = []
  private var isBound = false
  private var hideToken = UUID()

  init(manager: PasteQueueManager? = nil) {
    self.manager = manager ?? .shared
  }

  var isVisible: Bool { panel?.isVisible == true }

  /// 首次调用时订阅队列活跃状态，之后是空操作。
  func activate() {
    guard !isBound else { return }
    isBound = true
    Publishers.CombineLatest(manager.$pending, manager.$isCollecting)
      .map { pending, collecting in !pending.isEmpty || collecting }
      .removeDuplicates()
      .sink { [weak self] isActive in
        // @Published 在 willSet 时发出：推迟一拍，让面板读到新状态。
        DispatchQueue.main.async { isActive ? self?.show() : self?.hide() }
      }
      .store(in: &cancellables)
  }

  // ============================================================
  // MARK: - Show / hide
  // ============================================================

  private func show() {
    guard manager.isActive else { return }
    hideToken = UUID()
    let panel = panel ?? makePanel()
    self.panel = panel
    guard !panel.isVisible else { panel.alphaValue = 1; return }
    panel.alphaValue = 0
    panel.orderFrontRegardless()
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.fadeDuration
      panel.animator().alphaValue = 1
    }
  }

  private func hide() {
    guard !manager.isActive, let panel, panel.isVisible else { return }
    let token = UUID()
    hideToken = token
    NSAnimationContext.runAnimationGroup { context in
      context.duration = Self.fadeDuration
      panel.animator().alphaValue = 0
    } completionHandler: { [weak self] in
      MainActor.assumeIsolated {
        // 淡出途中又被唤出：令牌已换，不能收。
        guard let self, self.hideToken == token, !self.manager.isActive else { return }
        panel.orderOut(nil)
      }
    }
  }

  /// 用户点关闭：清空队列、关闭连续收集，面板随活跃状态收起。
  private func close() {
    manager.stop()
  }

  // ============================================================
  // MARK: - Panel
  // ============================================================

  private func makePanel() -> NSPanel {
    let size = NSSize(width: PasteQueuePillView.size.width, height: PasteQueuePillView.size.height)
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: size),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    panel.isReleasedWhenClosed = false
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isFloatingPanel = true
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue - 3)
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    panel.animationBehavior = .none
    panel.isMovableByWindowBackground = true

    let host = NSHostingView(rootView: PasteQueuePillView(manager: manager) { [weak self] in self?.close() })
    host.frame = NSRect(origin: .zero, size: size)
    host.autoresizingMask = [.width, .height]
    host.wantsLayer = true
    host.layer?.backgroundColor = NSColor.clear.cgColor
    panel.contentView = host

    panel.setContentSize(size)
    let restored = panel.setFrameUsingName(Self.autosaveName)
    if !restored || !Self.isOnAnyScreen(panel.frame) {
      panel.setFrameOrigin(Self.defaultOrigin(for: size))
    }
    panel.setFrameAutosaveName(Self.autosaveName)
    return panel
  }

  /// 鼠标所在屏幕底部居中，离 Dock / 屏幕边 40pt。
  static func defaultOrigin(for size: NSSize) -> NSPoint {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
    return NSPoint(
      x: (visible.midX - size.width / 2).rounded(),
      y: visible.minY + bottomMargin
    )
  }

  static func isOnAnyScreen(_ frame: NSRect) -> Bool {
    NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
  }
}
