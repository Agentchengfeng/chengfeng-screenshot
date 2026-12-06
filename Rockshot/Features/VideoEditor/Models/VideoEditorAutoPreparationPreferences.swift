/**
 * [INPUT]: depends on PreferencesKeys and SmartAutoZoomStyle
 * [OUTPUT]: provides VideoEditorAutoPreparationPreferences for reading/writing auto-zoom and auto-caption defaults
 * [POS]: preference accessor model inside Features/VideoEditor/Models, consumed by VideoEditorState, RecordingToolbar, and Preferences
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import Foundation

nonisolated enum VideoEditorAutoPreparationPreferences {
  static let defaultAutoZoomEnabled = true
  static let defaultAutoCaptionsEnabled = true
  static let defaultAutoZoomStyle: SmartAutoZoomStyle = .balanced

  static func isAutoZoomEnabled(defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: PreferencesKeys.videoEditorAutoZoomEnabled) as? Bool
      ?? defaultAutoZoomEnabled
  }

  static func setAutoZoomEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
    defaults.set(enabled, forKey: PreferencesKeys.videoEditorAutoZoomEnabled)
  }

  static func autoZoomStyle(defaults: UserDefaults = .standard) -> SmartAutoZoomStyle {
    guard let raw = defaults.string(forKey: PreferencesKeys.videoEditorAutoZoomStyle),
          let style = SmartAutoZoomStyle(rawValue: raw)
    else {
      return defaultAutoZoomStyle
    }
    return style
  }

  static func setAutoZoomStyle(_ style: SmartAutoZoomStyle, defaults: UserDefaults = .standard) {
    defaults.set(style.rawValue, forKey: PreferencesKeys.videoEditorAutoZoomStyle)
  }

  static func isAutoCaptionsEnabled(defaults: UserDefaults = .standard) -> Bool {
    defaults.object(forKey: PreferencesKeys.videoEditorAutoCaptionsEnabled) as? Bool
      ?? defaultAutoCaptionsEnabled
  }

  static func setAutoCaptionsEnabled(_ enabled: Bool, defaults: UserDefaults = .standard) {
    defaults.set(enabled, forKey: PreferencesKeys.videoEditorAutoCaptionsEnabled)
  }
}
