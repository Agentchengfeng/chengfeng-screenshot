//
//  QuickAccessPinZoomMode.swift
//  Rockshot
//

import Combine
import Foundation

enum QuickAccessPinZoomMode: String, CaseIterable, Identifiable {
  case windowFollowsImage
  case fixedViewport

  nonisolated static let defaultMode: Self = .windowFollowsImage

  var id: String { rawValue }
}

@MainActor
final class QuickAccessPinZoomModeStore: ObservableObject {
  static let shared = QuickAccessPinZoomModeStore()

  @Published private(set) var mode: QuickAccessPinZoomMode
  private(set) var didMigrateLegacyDefault = false
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    let migrated = defaults.bool(forKey: PreferencesKeys.quickAccessPinZoomModeMigratedToWindowFollows)
    if let rawValue = defaults.string(forKey: PreferencesKeys.quickAccessPinZoomMode),
       let stored = QuickAccessPinZoomMode(rawValue: rawValue) {
      if !migrated && stored == .fixedViewport {
        // v2.5.0 及更早版本曾以 fixedViewport 为默认值；升级后一次性迁回窗口随图缩放，
        // 避免老用户滚轮缩放钉图时出现“只缩图不缩窗”的体验割裂。
        mode = .windowFollowsImage
        didMigrateLegacyDefault = true
        defaults.set(QuickAccessPinZoomMode.windowFollowsImage.rawValue, forKey: PreferencesKeys.quickAccessPinZoomMode)
      } else {
        mode = stored
      }
    } else {
      mode = .defaultMode
    }
    if !migrated {
      defaults.set(true, forKey: PreferencesKeys.quickAccessPinZoomModeMigratedToWindowFollows)
    }
  }

  func setMode(_ value: QuickAccessPinZoomMode) {
    defaults.set(true, forKey: PreferencesKeys.quickAccessPinZoomModeMigratedToWindowFollows)
    guard mode != value else { return }
    mode = value
    defaults.set(value.rawValue, forKey: PreferencesKeys.quickAccessPinZoomMode)
  }
}
