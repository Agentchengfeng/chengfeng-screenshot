//
//  NSApplication+Activation.swift
//  Rockshot
//
//  Coordinated activation policy changes for multi-window management.
//

import AppKit

extension NSApplication {
  /// 判断窗口是否为需要保留 Dock 图标与菜单栏的常规业务主窗（含聚焦/置顶态下层级升至 .floating + 1 的编辑器窗口）。
  @MainActor
  static func isRegularAppWindow(_ window: NSWindow) -> Bool {
    guard window.className != "NSStatusBarWindow" else { return false }
    if window is AnnotateWindow || window is VideoEditorWindow {
      return true
    }
    return !(window is NSPanel) && window.level == .normal
  }

  /// Revert activation policy to .accessory if no visible normal windows remain
  @MainActor
  func revertActivationPolicyToAccessoryIfNeeded(excluding closingWindow: NSWindow? = nil) {
    let visibleWindows = windows.filter { window in
      window.isVisible &&
      window !== closingWindow &&
      Self.isRegularAppWindow(window)
    }

    if visibleWindows.isEmpty && activationPolicy() != .accessory {
      PerfSignpost.measure("policyRevert") {
        _ = setActivationPolicy(.accessory)
      }
      DiagnosticLogger.shared.log(.debug, .ui, "Activation policy restored to accessory coordinates")
    }
  }
}
