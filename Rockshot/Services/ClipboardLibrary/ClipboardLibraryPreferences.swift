//
//  ClipboardLibraryPreferences.swift
//  Rockshot
//
//  [INPUT]: PreferencesKeys 中的 clipboardLibrary.* 键；UserDefaults
//  [OUTPUT]: ClipboardLibraryPreferences（默认值注册与类型化读写）、ClipPanelLayout
//  [POS]: ClipboardLibrary 服务的设置入口。监听器、存储、面板和偏好页都只经由它读设置，
//         不直接拼 UserDefaults 键。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

enum ClipPanelLayout: String, CaseIterable {
  case grid
  case list
}

enum ClipboardLibraryPreferences {
  static let defaultMaxCount = 1000
  static let defaultRetentionDays = 30

  /// 默认排除的密码管理器与钥匙串。它们大多已标记 Concealed 类型，这里是第二道防线。
  static let defaultExcludedBundleIDs = [
    "com.1password.1password",
    "com.agilebits.onepassword7",
    "com.bitwarden.desktop",
    "org.keepassxc.keepassxc",
    "com.dashlane.Dashlane",
    "in.sinew.Enpass-Desktop",
    "com.apple.keychainaccess",
    "com.apple.Passwords",
  ]

  /// 在启动时调用一次：只为缺失的键写默认值。
  static func registerDefaults(_ defaults: UserDefaults = .standard) {
    let values: [String: Any] = [
      PreferencesKeys.clipboardLibraryEnabled: true,
      PreferencesKeys.clipboardLibraryMaxCount: defaultMaxCount,
      PreferencesKeys.clipboardLibraryRetentionDays: defaultRetentionDays,
      PreferencesKeys.clipboardLibraryPasteOnSelect: true,
      PreferencesKeys.clipboardLibraryRecognizeImageText: true,
      PreferencesKeys.clipboardLibraryIncludeCaptures: true,
      PreferencesKeys.clipboardLibraryPanelLayout: ClipPanelLayout.grid.rawValue,
    ]
    for (key, value) in values where defaults.object(forKey: key) == nil {
      defaults.set(value, forKey: key)
    }
    if defaults.object(forKey: PreferencesKeys.clipboardLibraryExcludedBundleIDs) == nil {
      setExcludedBundleIDs(defaultExcludedBundleIDs, defaults: defaults)
    }
  }

  static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: PreferencesKeys.clipboardLibraryEnabled)
  }

  static func maxCount(_ defaults: UserDefaults = .standard) -> Int {
    max(0, defaults.integer(forKey: PreferencesKeys.clipboardLibraryMaxCount))
  }

  static func retentionDays(_ defaults: UserDefaults = .standard) -> Int {
    max(0, defaults.integer(forKey: PreferencesKeys.clipboardLibraryRetentionDays))
  }

  static func pasteOnSelect(_ defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: PreferencesKeys.clipboardLibraryPasteOnSelect)
  }

  static func recognizeImageText(_ defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: PreferencesKeys.clipboardLibraryRecognizeImageText)
  }

  static func includeCaptures(_ defaults: UserDefaults = .standard) -> Bool {
    defaults.bool(forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)
  }

  static func excludedBundleIDs(_ defaults: UserDefaults = .standard) -> [String] {
    guard let data = defaults.data(forKey: PreferencesKeys.clipboardLibraryExcludedBundleIDs),
          let ids = try? JSONDecoder().decode([String].self, from: data)
    else { return defaultExcludedBundleIDs }
    return ids
  }

  static func setExcludedBundleIDs(_ ids: [String], defaults: UserDefaults = .standard) {
    let unique = Array(NSOrderedSet(array: ids)) as? [String] ?? ids
    if let data = try? JSONEncoder().encode(unique) {
      defaults.set(data, forKey: PreferencesKeys.clipboardLibraryExcludedBundleIDs)
    }
  }
}
