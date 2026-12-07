//
//  L10n+InstantReplay.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift；键前缀 "recording." 映射至 Recording.xcstrings。
 * [OUTPUT]: 提供 L10n.InstantReplay（回溯录制的设置页、菜单栏状态、隐私熔断与导出提示文案）。
 * [POS]: Services/Capture/InstantReplay 与 PreferencesCapture 共享的本地化文案入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum InstantReplay {
    static var sectionTitle: String {
      L10n.string("recording.replay.section-title", defaultValue: "Instant Replay", comment: "Preferences section header for retroactive replay buffer")
    }
    static var enableTitle: String {
      L10n.string("recording.replay.enable-title", defaultValue: "Enable Instant Replay", comment: "Master toggle for Instant Replay")
    }
    static var enableDescription: String {
      L10n.string("recording.replay.enable-description", defaultValue: "Keeps a rolling video buffer in memory so you can save the last moments at any time. Never writes to disk until you save.", comment: "Description for Instant Replay master toggle")
    }
    static var durationTitle: String {
      L10n.string("recording.replay.duration-title", defaultValue: "Buffer Duration", comment: "Replay buffer duration setting title")
    }
    static func secondsLabel(_ seconds: Int) -> String {
      L10n.format("recording.replay.seconds-label", defaultValue: "%ds", comment: "Duration pill label in seconds", seconds)
    }
    static var qualityTitle: String {
      L10n.string("recording.replay.quality-title", defaultValue: "Quality Preset", comment: "Replay quality preset title")
    }
    static var qualityEco: String {
      L10n.string("recording.replay.quality-eco", defaultValue: "Power Saver (1080p · 24fps)", comment: "Eco replay quality preset")
    }
    static var qualityBalanced: String {
      L10n.string("recording.replay.quality-balanced", defaultValue: "Balanced (Up to 1440p · 30fps)", comment: "Balanced replay quality preset")
    }
    static func memoryEstimate(_ megabytes: Int) -> String {
      L10n.format("recording.replay.memory-estimate", defaultValue: "Estimated memory: ~%d MB (capped automatically)", comment: "Estimated memory budget caption for replay buffer", megabytes)
    }
    static var privacyClearTitle: String {
      L10n.string("recording.replay.privacy-clear-title", defaultValue: "Auto-Clear in Sensitive Apps", comment: "Toggle to pause and clear replay buffer when password manager or excluded app is active")
    }
    static var privacyClearDescription: String {
      L10n.string("recording.replay.privacy-clear-description", defaultValue: "Automatically pauses and wipes memory when switching to password managers, excluded apps, or locking the screen.", comment: "Description for privacy circuit breaker")
    }
    static var pauseOnBatteryTitle: String {
      L10n.string("recording.replay.pause-battery-title", defaultValue: "Pause on Battery Power", comment: "Toggle to pause replay buffer on battery")
    }
    static var pauseOnBatteryDescription: String {
      L10n.string("recording.replay.pause-battery-description", defaultValue: "Pauses background buffering when your Mac is unplugged.", comment: "Description for pause on battery")
    }
    static func menuSaveReplay(_ seconds: Int) -> String {
      L10n.format("recording.replay.menu-save", defaultValue: "Save Last %ds Replay", comment: "Menu bar action to save instant replay buffer", seconds)
    }
    static var menuPausedPrivacy: String {
      L10n.string("recording.replay.menu-paused-privacy", defaultValue: "Instant Replay Paused (Sensitive App)", comment: "Menu status when paused for privacy")
    }
    static var menuPausedBattery: String {
      L10n.string("recording.replay.menu-paused-battery", defaultValue: "Instant Replay Paused (Battery)", comment: "Menu status when paused on battery")
    }
    static var saveNowButton: String {
      L10n.string("recording.replay.save-now", defaultValue: "Save Replay Now", comment: "Button in settings to save current replay buffer")
    }
    static var savedToast: String {
      L10n.string("recording.replay.saved-toast", defaultValue: "Instant Replay saved", comment: "Success toast after saving replay clip")
    }
    static var emptyBufferToast: String {
      L10n.string("recording.replay.empty-toast", defaultValue: "Replay buffer is still warming up — try again in a moment", comment: "Warning toast when replay buffer has no frames yet")
    }
    static var notEnabledToast: String {
      L10n.string("recording.replay.not-enabled-toast", defaultValue: "Enable Instant Replay in Settings ▸ Capture ▸ Recording first", comment: "Warning toast when saving replay while disabled")
    }

    // MARK: - Studio Post-Recording Behavior

    static var studioAfterCaptureTitle: String {
      L10n.string("recording.studio.after-capture-title", defaultValue: "After Studio Recording", comment: "Setting row title for behavior after Studio recording stops")
    }
    static var studioAfterCaptureDescription: String {
      L10n.string("recording.studio.after-capture-description", defaultValue: "Choose whether to fine-tune in Video Editor or auto-apply smart zoom and export immediately.", comment: "Setting row description for behavior after Studio recording stops")
    }
    static var studioAfterCaptureOpenEditor: String {
      L10n.string("recording.studio.after-capture.open-editor", defaultValue: "Open Video Editor (Default)", comment: "Studio post-recording option: open video editor")
    }
    static var studioAfterCaptureAutoExport: String {
      L10n.string("recording.studio.after-capture.auto-export", defaultValue: "Auto-Apply Zoom & Export", comment: "Studio post-recording option: auto flatten and export")
    }
  }
}
