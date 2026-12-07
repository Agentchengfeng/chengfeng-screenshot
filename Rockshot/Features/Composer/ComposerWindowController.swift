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

/// Esc 关窗 + 工作室常用快捷键（⌘C / ⌘S / ⌘V / ⌘W / ← → 翻页）。
private final class ComposerWindow: NSWindow {
  weak var composerState: ComposerState?

  private var isTextInputActive: Bool {
    guard let responder = firstResponder else { return false }
    return responder is NSTextView || responder is NSTextField
  }

  override func cancelOperation(_ sender: Any?) {
    performClose(sender)
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    guard event.type == .keyDown, attachedSheet == nil else {
      return super.performKeyEquivalent(with: event)
    }
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])

    // ⌘W — Close window
    if event.keyCode == 13 && flags == .command {
      performClose(nil)
      return true
    }

    guard !isTextInputActive, let state = composerState else {
      return super.performKeyEquivalent(with: event)
    }

    // ⌘C — Copy output
    if event.keyCode == 8 && flags == .command {
      switch state.mode {
      case .slicer:
        if !state.pages.isEmpty { state.copyCurrentPage() }
      case .bento:
        if state.bentoPreview != nil { state.copyBento() }
      }
      return true
    }

    // ⌘S — Save / Export
    if event.keyCode == 1 && flags == .command {
      switch state.mode {
      case .slicer:
        if !state.pages.isEmpty { state.exportAllPages() }
      case .bento:
        if state.bentoPreview != nil { state.saveBentoPNG() }
      }
      return true
    }

    // ⌘V — Paste clipboard image
    if event.keyCode == 9 && flags == .command {
      return state.pasteImageFromClipboard()
    }

    return super.performKeyEquivalent(with: event)
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown,
       attachedSheet == nil,
       !isTextInputActive,
       let state = composerState,
       state.mode == .slicer,
       !state.pages.isEmpty {
      let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
      if flags.isEmpty {
        if event.keyCode == 123 { // ← previous slice page
          state.selectedPageIndex = max(0, state.selectedPageIndex - 1)
          return
        }
        if event.keyCode == 124 { // → next slice page
          state.selectedPageIndex = min(state.pages.count - 1, state.selectedPageIndex + 1)
          return
        }
      }
    }
    super.sendEvent(event)
  }
}

@MainActor
final class ComposerWindowController: NSObject, NSWindowDelegate {
  static let shared = ComposerWindowController()

  private var window: ComposerWindow?
  private var state: ComposerState?
  private var didElevateActivationPolicy = false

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

    if !didElevateActivationPolicy || NSApp.activationPolicy() != .regular {
      NSApp.setActivationPolicy(.regular)
      didElevateActivationPolicy = true
      DiagnosticLogger.shared.log(.debug, .ui, "Activation policy elevated for composer window")
    }

    if let window {
      window.composerState = state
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
    window.composerState = state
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
    NSApp.revertActivationPolicyToAccessoryIfNeeded(excluding: window)
    if NSApp.activationPolicy() == .accessory {
      didElevateActivationPolicy = false
      DiagnosticLogger.shared.log(.debug, .ui, "Activation policy restored to accessory after composer closed")
    }
    state?.cancelAllTasks()
    window?.composerState = nil
    window?.contentView = nil
    window = nil
    state = nil
  }
}
