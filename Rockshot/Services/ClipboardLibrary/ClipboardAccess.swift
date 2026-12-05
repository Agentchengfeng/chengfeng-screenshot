//
//  ClipboardAccess.swift
//  Rockshot
//
//  [INPUT]: NSPasteboard.accessBehavior（macOS 15.4+ 剪贴板隐私）；NSWorkspace 打开系统设置
//  [OUTPUT]: ClipboardReadAccess（四种授权状态）、ClipboardAccess（读状态、触发首次询问、打开设置）
//  [POS]: ClipboardLibrary 服务的授权边界。ClipboardMonitor 只在 .allowed 时读取内容；
//         引导页、剪贴板面板横幅和偏好设置都从这里取同一份状态。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit

/// Rockshot 能否在后台读取通用剪贴板。
///
/// macOS 15.4 起，程序化读取通用剪贴板会触发系统询问。
/// 剪贴板历史需要「始终允许」，否则每次复制都会弹一次询问。
enum ClipboardReadAccess: Equatable {
  /// 系统从未询问过；Rockshot 还不在系统设置的列表里。
  case notDetermined
  /// 每次读取都询问。对后台采集等于不可用。
  case ask
  /// 始终允许；剪贴板历史正常工作。
  case allowed
  /// 始终拒绝。
  case denied

  var canCapture: Bool { self == .allowed }
}

@MainActor
enum ClipboardAccess {
  static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Pasteboard")!

  /// 读取 accessBehavior 不会触发询问。
  static func current(_ pasteboard: NSPasteboard = .general) -> ClipboardReadAccess {
    guard #available(macOS 15.4, *) else { return .allowed }
    switch pasteboard.accessBehavior {
    case .alwaysAllow: return .allowed
    case .alwaysDeny: return .denied
    case .ask: return .ask
    case .default: return .notDetermined
    @unknown default: return .ask
    }
  }

  /// 用户点按后的下一步：从未询问时读一次，让系统弹出询问并把 Rockshot 列进设置；
  /// 其余情况直接打开「粘贴」隐私设置，让用户改成始终允许。
  static func requestOrOpenSettings() {
    switch current() {
    case .notDetermined:
      _ = NSPasteboard.general.string(forType: .string)
      if current() == .notDetermined { openSettings() }
    case .ask, .denied:
      openSettings()
    case .allowed:
      break
    }
  }

  static func openSettings() {
    NSWorkspace.shared.open(settingsURL)
  }
}
