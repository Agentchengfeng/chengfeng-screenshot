//
//  ComposerWindowController.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState 与 ComposerMainView；依赖 AppKit 的 NSWindow / NSHostingView；依赖 DiagnosticLogger。
 * [OUTPUT]: 提供 ComposerWindowController.shared 及公开入口 openSlicer(imageURL:)、openBento(imageURLs:)、show(mode:)。
 * [POS]: 切片与拼图工作室的唯一入口与窗口生命周期管理者。菜单栏、QuickAccess、deep link、CombineImagesCoordinator
 *        都只调这三个方法。单窗口复用：已开则换内容并前置；关窗时取消后台任务并释放状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

/// Esc 关窗。
private final class ComposerWindow: NSWindow {
  override func cancelOperation(_ sender: Any?) {
    performClose(sender)
  }
}

@MainActor
final class ComposerWindowController: NSObject, NSWindowDelegate {
  static let shared = ComposerWindowController()

  private var window: NSWindow?
  private var state: ComposerState?

  private override init() { super.init() }

  // ============================================================
  // MARK: - 公开入口
  // ============================================================

  /// 打开长图切片，载入一张图。
  func openSlicer(imageURL: URL) {
    let state = presentWindow(mode: .slicer)
    state.loadSlicerImage(at: imageURL)
  }

  /// 打开拼图 / 前后对比。传入 2 到 5 张；超过 5 张只取前 5 张。
  func openBento(imageURLs: [URL]) {
    let state = presentWindow(mode: .bento)
    state.setBentoImages(urls: imageURLs)
  }

  /// 不带图片打开，窗口显示空状态等用户选图。
  func show(mode: ComposerState.Mode) {
    _ = presentWindow(mode: mode)
  }

  // ============================================================
  // MARK: - 窗口
  // ============================================================

  private func presentWindow(mode: ComposerState.Mode) -> ComposerState {
    let state = self.state ?? ComposerState()
    self.state = state
    state.mode = mode

    if let window {
      window.makeKeyAndOrderFront(nil)
      NSApp.activate(ignoringOtherApps: true)
      return state
    }

    let window = ComposerWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1160, height: 760),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = L10n.Composer.windowTitle
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = false
    window.isReleasedWhenClosed = false
    window.backgroundColor = NSColor.windowBackgroundColor
    window.minSize = NSSize(width: 920, height: 620)
    window.delegate = self
    window.contentView = NSHostingView(rootView: ComposerMainView(state: state))
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    self.window = window
    DiagnosticLogger.shared.log(.info, .ui, "Composer window opened", context: ["mode": mode.rawValue])
    return state
  }

  func windowWillClose(_ notification: Notification) {
    state?.cancelAllTasks()
    window?.contentView = nil
    window = nil
    state = nil
  }
}
