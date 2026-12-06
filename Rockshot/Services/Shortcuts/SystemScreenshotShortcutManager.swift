//
//  SystemScreenshotShortcutManager.swift
//  Rockshot
//
//  [INPUT]: KeyboardShortcutManager（Rockshot 当前全局快捷键）；SystemSymbolicHotKeys（开关系统快捷键）；
//           com.apple.symbolichotkeys 偏好（读冲突）
//  [OUTPUT]: SystemScreenshotShortcutControlling 协议；SystemScreenshotShortcutManager（冲突检测 Conflicts、按类开关、一键接管、一键还原、打开系统设置）
//  [POS]: 引导第 3 步演示窗与偏好设置 ▸ 快捷键共用的唯一入口。接管只关与 Rockshot 撞键的那几个系统快捷键，
//         并记住关了哪些，还原时只打开这些。私有接口不可用时回落到打开系统设置。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Carbon.HIToolbox
import Foundation

/// 引导第 3 步依赖的最小接口（DIP）：测试注入假实现，真机用 SystemScreenshotShortcutManager。
@MainActor
protocol SystemScreenshotShortcutControlling: AnyObject {
  func currentConflicts() -> SystemScreenshotShortcutManager.Conflicts
  @discardableResult func setSystemShortcutsEnabled(_ enabled: Bool, for kind: GlobalShortcutKind) -> Bool
  @discardableResult func takeOverConflictingSystemShortcuts() -> Bool
  func openSystemScreenshotSettings()
}

extension SystemScreenshotShortcutManager: SystemScreenshotShortcutControlling {}

/// Manages detection and resolution of conflicts between active Rockshot shortcuts
/// and macOS built-in screenshot shortcuts.
///
/// Requires entitlement:
///   com.apple.security.temporary-exception.shared-preference.read-only
///   → com.apple.symbolichotkeys
@MainActor
final class SystemScreenshotShortcutManager {

  static let shared = SystemScreenshotShortcutManager()

  // MARK: - Symbolic Hotkey IDs

  /// macOS symbolic hotkey IDs for screenshot shortcuts
  /// Reference: ~/Library/Preferences/com.apple.symbolichotkeys.plist
  private enum SystemHotkeyID: Int, CaseIterable {
    // 实测 macOS 27 偏好：28/29 是整屏（⌘⇧3），30/31 是选区（⌘⇧4）。
    case saveScreenToFile = 28      // ⌘⇧3 — Save picture of screen as file
    case copyScreenToClipboard = 29 // ⌃⌘⇧3 — Copy picture of screen to clipboard
    case saveAreaToFile = 30        // ⌘⇧4 — Save picture of selected area as file
    case copyAreaToClipboard = 31   // ⌃⌘⇧4 — Copy picture of selected area to clipboard
    case screenshotOptions = 184    // ⌘⇧5 — Screenshot and recording options

    var fallbackShortcut: ShortcutConfig {
      switch self {
      case .saveAreaToFile:
        return .defaultArea
      case .copyAreaToClipboard:
        return ShortcutConfig(
          keyCode: UInt32(kVK_ANSI_4),
          modifiers: UInt32(cmdKey | shiftKey | controlKey)
        )
      case .saveScreenToFile:
        return .defaultFullscreen
      case .copyScreenToClipboard:
        return ShortcutConfig(
          keyCode: UInt32(kVK_ANSI_3),
          modifiers: UInt32(cmdKey | shiftKey | controlKey)
        )
      case .screenshotOptions:
        return .defaultRecording
      }
    }

    var displayName: String {
      switch self {
      case .saveAreaToFile:
        return L10n.SystemShortcuts.macOSCaptureArea
      case .copyAreaToClipboard:
        return L10n.SystemShortcuts.macOSCopyArea
      case .saveScreenToFile:
        return L10n.SystemShortcuts.macOSCaptureFullscreen
      case .copyScreenToClipboard:
        return L10n.SystemShortcuts.macOSCopyFullscreen
      case .screenshotOptions:
        return L10n.SystemShortcuts.macOSScreenshotOptions
      }
    }
  }

  // MARK: - UserDefaults Keys

  private let promptSeenKey = "systemShortcutsDisablePromptSeen"

  // MARK: - Public API

  /// Whether the user has already been prompted to disable system shortcuts
  var hasSeenDisablePrompt: Bool {
    get { UserDefaults.standard.bool(forKey: promptSeenKey) }
    set { UserDefaults.standard.set(newValue, forKey: promptSeenKey) }
  }

  /// Check if any enabled macOS screenshot shortcuts conflict with the
  /// currently-enabled Rockshot fullscreen/area/recording shortcuts.
  ///
  /// Reads `com.apple.symbolichotkeys` via UserDefaults(suiteName:),
  /// which requires the shared-preference.read-only entitlement in sandbox.
  /// Async conflict check: reads `com.apple.symbolichotkeys` off the main thread so
  /// opening the Shortcuts preferences pane never stalls first paint.
  func checkHasConflictingSystemShortcuts() async -> Bool {
    let activeShortcuts: [(kind: GlobalShortcutKind, config: ShortcutConfig)] = GlobalShortcutKind.allCases
      .filter(\.isSystemConflictRelevant)
      .compactMap { kind in
        guard KeyboardShortcutManager.shared.isShortcutEnabled(for: kind),
              let config = KeyboardShortcutManager.shared.shortcut(for: kind) else { return nil }
        return (kind, config)
      }
    guard !activeShortcuts.isEmpty else { return false }

    let snapshots = await Task.detached(priority: .utility) {
      Self.readSymbolicHotkeySnapshots()
    }.value

    guard let snapshots else { return false }

    for (kind, rockshotShortcut) in activeShortcuts {
      let relevantIDs = relevantSystemHotkeys(for: kind)
      for hotkeyID in relevantIDs {
        guard let snapshot = snapshots[hotkeyID.rawValue], snapshot.enabled else { continue }
        let systemShortcut = snapshot.parsedConfig ?? hotkeyID.fallbackShortcut
        if systemShortcut == rockshotShortcut {
          return true
        }
      }
    }
    return false
  }

  func hasConflictingSystemShortcuts() -> Bool {
    guard let hotkeys = readHotkeys() else {
      // Can't read — assume NO conflicts (don't nag user if we can't verify)
      DiagnosticLogger.shared.log(
        .warning, .action,
        "Cannot read com.apple.symbolichotkeys — assuming no conflicts"
      )
      return false
    }

    for kind in GlobalShortcutKind.allCases where kind.isSystemConflictRelevant {
      guard KeyboardShortcutManager.shared.isShortcutEnabled(for: kind) else { continue }
      guard let rockshotShortcut = KeyboardShortcutManager.shared.shortcut(for: kind) else { continue }

      if !matchingSystemHotkeys(for: kind, shortcut: rockshotShortcut, in: hotkeys).isEmpty {
        return true
      }
    }

    DiagnosticLogger.shared.log(
      .info, .action,
      "No conflicting system screenshot shortcuts detected"
    )
    return false
  }

  /// Return human-readable system shortcut names that currently conflict with a proposed Rockshot shortcut.
  func conflictDescriptions(for kind: GlobalShortcutKind, shortcut: ShortcutConfig) -> [String] {
    guard kind.isSystemConflictRelevant, let hotkeys = readHotkeys() else { return [] }
    return matchingSystemHotkeys(for: kind, shortcut: shortcut, in: hotkeys)
      .map(\.displayName)
  }

  func hasConflict(for kind: GlobalShortcutKind, shortcut: ShortcutConfig) -> Bool {
    !conflictDescriptions(for: kind, shortcut: shortcut).isEmpty
  }

  // ============================================================
  // MARK: - 一键接管 / 还原
  // ============================================================

  private let takenOverIDsKey = "systemShortcutsTakenOverIDs"

  /// 本机能否一键接管（私有接口可用）。不可用时界面只给“打开系统设置”。
  var canTakeOver: Bool { SystemSymbolicHotKeys.isAvailable }

  /// 被 Rockshot 关掉、可以还原的系统快捷键。
  var hasTakenOver: Bool {
    !(UserDefaults.standard.array(forKey: takenOverIDsKey) as? [Int] ?? []).isEmpty
  }

  /// 三类截图各自是否仍被系统快捷键抢走。引导第 3 步的演示窗按它回显真实状态。
  struct Conflicts: Equatable {
    var fullscreen: Bool
    var area: Bool
    var recording: Bool
    var any: Bool { fullscreen || area || recording }
  }

  func currentConflicts() -> Conflicts {
    guard let hotkeys = readHotkeys() else { return Conflicts(fullscreen: false, area: false, recording: false) }
    func conflict(_ kind: GlobalShortcutKind) -> Bool {
      guard KeyboardShortcutManager.shared.isShortcutEnabled(for: kind),
            let shortcut = KeyboardShortcutManager.shared.shortcut(for: kind) else { return false }
      return !matchingSystemHotkeys(for: kind, shortcut: shortcut, in: hotkeys).isEmpty
    }
    return Conflicts(fullscreen: conflict(.fullscreen), area: conflict(.area), recording: conflict(.recording))
  }

  /// 关掉与 Rockshot 当前快捷键撞键的全部系统截图快捷键。之后无冲突返回 true。
  @discardableResult
  func takeOverConflictingSystemShortcuts() -> Bool {
    for kind in GlobalShortcutKind.allCases where kind.isSystemConflictRelevant {
      setSystemShortcutsEnabled(false, for: kind)
    }
    hasSeenDisablePrompt = true
    return !currentConflicts().any
  }

  /// 开关某一类截图对应的系统快捷键。
  /// 关：只关与 Rockshot 撞键的那几个，并记进可还原清单。开：打开这一类的系统快捷键，移出清单。
  @discardableResult
  func setSystemShortcutsEnabled(_ enabled: Bool, for kind: GlobalShortcutKind) -> Bool {
    guard let shortcut = KeyboardShortcutManager.shared.shortcut(for: kind),
          let hotkeys = readHotkeys() else { return true }
    let ids: [Int]
    if enabled {
      // 打开：键位与这一类相同的系统快捷键，不管它现在开没开
      ids = relevantSystemHotkeys(for: kind)
        .filter { shortcutConfig(for: $0, in: hotkeys) == shortcut }
        .map(\.rawValue)
    } else {
      guard KeyboardShortcutManager.shared.isShortcutEnabled(for: kind) else { return true }
      ids = matchingSystemHotkeys(for: kind, shortcut: shortcut, in: hotkeys).map(\.rawValue)
    }
    guard !ids.isEmpty else { return true }

    let ok = SystemSymbolicHotKeys.setEnabled(enabled, ids: ids)
    var takenOver = Set(UserDefaults.standard.array(forKey: takenOverIDsKey) as? [Int] ?? [])
    if enabled { takenOver.subtract(ids) } else { takenOver.formUnion(ids) }
    UserDefaults.standard.set(takenOver.sorted(), forKey: takenOverIDsKey)
    DiagnosticLogger.shared.log(
      ok ? .info : .warning, .action,
      enabled ? "Enabled system screenshot shortcuts" : "Took over system screenshot shortcuts",
      context: ["ids": ids.map(String.init).joined(separator: ","), "kind": kind.rawValue, "ok": "\(ok)"]
    )
    return ok
  }

  /// 打开之前被 Rockshot 关掉的系统截图快捷键。
  func restoreSystemShortcuts() {
    let ids = UserDefaults.standard.array(forKey: takenOverIDsKey) as? [Int] ?? []
    guard !ids.isEmpty else { return }
    SystemSymbolicHotKeys.setEnabled(true, ids: ids)
    UserDefaults.standard.removeObject(forKey: takenOverIDsKey)
    DiagnosticLogger.shared.log(
      .info, .action, "Restored system screenshot shortcuts",
      context: ["ids": ids.map(String.init).joined(separator: ",")]
    )
  }

  /// Open System Settings to the Keyboard Shortcuts → Screenshots pane
  func openSystemScreenshotSettings() {
    // Mark prompt as seen
    hasSeenDisablePrompt = true

    // Deep link to Keyboard Settings — Screenshots section
    // Works on macOS 13+ (Ventura and later)
    let urls = [
      "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Screenshots",
      "x-apple.systempreferences:com.apple.preference.keyboard?Shortcuts",
    ]

    for urlString in urls {
      if let url = URL(string: urlString) {
        NSWorkspace.shared.open(url)
        DiagnosticLogger.shared.log(
          .info, .action,
          "Opened System Settings: \(urlString)"
        )
        return
      }
    }

    // Fallback: open general Keyboard settings
    if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
      NSWorkspace.shared.open(url)
    }
  }

  // MARK: - Private

  private struct SymbolicHotkeySnapshot: Sendable {
    let enabled: Bool
    let keyCode: Int?
    let systemFlags: UInt64?

    @MainActor
    var parsedConfig: ShortcutConfig? {
      guard let keyCode, let systemFlags else { return nil }
      var modifiers: UInt32 = 0
      if systemFlags & UInt64(NSEvent.ModifierFlags.command.rawValue) != 0 { modifiers |= UInt32(cmdKey) }
      if systemFlags & UInt64(NSEvent.ModifierFlags.shift.rawValue) != 0 { modifiers |= UInt32(shiftKey) }
      if systemFlags & UInt64(NSEvent.ModifierFlags.option.rawValue) != 0 { modifiers |= UInt32(optionKey) }
      if systemFlags & UInt64(NSEvent.ModifierFlags.control.rawValue) != 0 { modifiers |= UInt32(controlKey) }
      return ShortcutConfig(keyCode: UInt32(keyCode), modifiers: modifiers)
    }
  }

  nonisolated private static func readSymbolicHotkeySnapshots() -> [Int: SymbolicHotkeySnapshot]? {
    let rawHotkeys: [String: Any]?
    if let prefs = UserDefaults(suiteName: "com.apple.symbolichotkeys"),
       let dict = prefs.dictionary(forKey: "AppleSymbolicHotKeys") {
      rawHotkeys = dict
    } else if let value = CFPreferencesCopyAppValue(
      "AppleSymbolicHotKeys" as CFString,
      "com.apple.symbolichotkeys" as CFString
    ) as? [String: Any] {
      rawHotkeys = value
    } else {
      rawHotkeys = nil
    }
    guard let rawHotkeys else { return nil }

    let ids = [28, 29, 30, 31, 184]
    var result: [Int: SymbolicHotkeySnapshot] = [:]
    for id in ids {
      guard let entry = rawHotkeys[String(id)] as? [String: Any] else { continue }
      let enabled: Bool
      if let boolVal = entry["enabled"] as? Bool {
        enabled = boolVal
      } else if let numVal = entry["enabled"] as? NSNumber {
        enabled = numVal.boolValue
      } else {
        enabled = true
      }

      var extractedKeyCode: Int?
      var extractedFlags: UInt64?
      if let value = entry["value"] as? [String: Any],
         let parameters = value["parameters"] as? [Any],
         parameters.count >= 3 {
        if let n1 = parameters[1] as? NSNumber { extractedKeyCode = n1.intValue }
        else if let i1 = parameters[1] as? Int { extractedKeyCode = i1 }
        if let n2 = parameters[2] as? NSNumber { extractedFlags = n2.uint64Value }
        else if let i2 = parameters[2] as? Int { extractedFlags = UInt64(i2) }
      }
      result[id] = SymbolicHotkeySnapshot(
        enabled: enabled,
        keyCode: extractedKeyCode,
        systemFlags: extractedFlags
      )
    }
    return result
  }

  /// Read the AppleSymbolicHotKeys dictionary from the system preferences domain.
  private func readHotkeys() -> [String: Any]? {
    // Method 1: UserDefaults(suiteName:) — works with shared-preference entitlement
    if let prefs = UserDefaults(suiteName: "com.apple.symbolichotkeys"),
      let hotkeys = prefs.dictionary(forKey: "AppleSymbolicHotKeys")
    {
      DiagnosticLogger.shared.log(
        .info, .action,
        "Read \(hotkeys.count) symbolic hotkeys via UserDefaults"
      )
      return hotkeys
    }

    // Method 2: CFPreferences API — lower level, may work where UserDefaults doesn't
    if let value = CFPreferencesCopyAppValue(
      "AppleSymbolicHotKeys" as CFString,
      "com.apple.symbolichotkeys" as CFString
    ) {
      if let hotkeys = value as? [String: Any] {
        DiagnosticLogger.shared.log(
          .info, .action,
          "Read \(hotkeys.count) symbolic hotkeys via CFPreferences"
        )
        return hotkeys
      }
    }

    DiagnosticLogger.shared.log(
      .warning, .action,
      "All methods failed to read com.apple.symbolichotkeys"
    )
    return nil
  }

  /// Check if a specific symbolic hotkey is enabled
  private func isHotkeyEnabled(id: Int, in hotkeys: [String: Any]) -> Bool {
    guard let entry = hotkeys[String(id)] as? [String: Any] else {
      // Entry missing — shortcut may not exist on this macOS version
      return false
    }

    // The "enabled" key — try Bool first, then NSNumber
    if let enabled = entry["enabled"] as? Bool {
      return enabled
    }
    if let enabled = entry["enabled"] as? NSNumber {
      return enabled.boolValue
    }

    // If no "enabled" key, assume enabled by default (macOS default behavior)
    return true
  }

  private func shortcutConfig(for id: SystemHotkeyID, in hotkeys: [String: Any]) -> ShortcutConfig? {
    guard let entry = hotkeys[String(id.rawValue)] as? [String: Any] else {
      return id.fallbackShortcut
    }
    return parseShortcutConfig(from: entry) ?? id.fallbackShortcut
  }

  private func parseShortcutConfig(from entry: [String: Any]) -> ShortcutConfig? {
    guard let value = entry["value"] as? [String: Any],
          let parameters = value["parameters"] as? [Any],
          parameters.count >= 3,
          let keyCode = integerValue(parameters[1]),
          let flags = integerValue(parameters[2]) else {
      return nil
    }

    return ShortcutConfig(
      keyCode: UInt32(keyCode),
      modifiers: carbonModifiers(fromSystemFlags: UInt64(flags))
    )
  }

  private func integerValue(_ value: Any) -> Int? {
    switch value {
    case let number as NSNumber:
      return number.intValue
    case let int as Int:
      return int
    case let int32 as Int32:
      return Int(int32)
    case let uint as UInt32:
      return Int(uint)
    case let uint as UInt64:
      return Int(uint)
    default:
      return nil
    }
  }

  private func carbonModifiers(fromSystemFlags flags: UInt64) -> UInt32 {
    var modifiers: UInt32 = 0

    if flags & UInt64(NSEvent.ModifierFlags.command.rawValue) != 0 {
      modifiers |= UInt32(cmdKey)
    }
    if flags & UInt64(NSEvent.ModifierFlags.shift.rawValue) != 0 {
      modifiers |= UInt32(shiftKey)
    }
    if flags & UInt64(NSEvent.ModifierFlags.option.rawValue) != 0 {
      modifiers |= UInt32(optionKey)
    }
    if flags & UInt64(NSEvent.ModifierFlags.control.rawValue) != 0 {
      modifiers |= UInt32(controlKey)
    }

    return modifiers
  }

  private func matchingSystemHotkeys(
    for kind: GlobalShortcutKind,
    shortcut: ShortcutConfig,
    in hotkeys: [String: Any]
  ) -> [SystemHotkeyID] {
    relevantSystemHotkeys(for: kind).filter { hotkeyID in
      guard isHotkeyEnabled(id: hotkeyID.rawValue, in: hotkeys),
            let systemShortcut = shortcutConfig(for: hotkeyID, in: hotkeys) else {
        return false
      }

      let matches = systemShortcut == shortcut
      if matches {
        DiagnosticLogger.shared.log(
          .info, .action,
          "System screenshot hotkey \(hotkeyID.rawValue) matches Rockshot \(kind.rawValue) shortcut"
        )
      }
      return matches
    }
  }

  /// 按真实键位比对，不按 ID 归类：用户在系统里改过截图键位时也能认出撞键。
  private func relevantSystemHotkeys(for kind: GlobalShortcutKind) -> [SystemHotkeyID] {
    kind.isSystemConflictRelevant ? SystemHotkeyID.allCases : []
  }


  private init() {}
}
