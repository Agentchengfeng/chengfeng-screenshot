//
//  L10n+CleanShotCompat.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift；键前缀 "preferences-advanced." 映射至 Settings.xcstrings。
 * [OUTPUT]: 提供 L10n.CleanShotCompat（CleanShot X URL Scheme 兼容设置、安全拦截提示与速查表本地化文案）。
 * [POS]: App / PreferencesAdvanced 共享的 CleanShot URL 兼容本地化文案入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum CleanShotCompat {
    static var compatTitle: String {
      L10n.string(
        "preferences-advanced.cleanshot-compat-title",
        defaultValue: "CleanShot X URL Compatibility",
        comment: "Setting row title for CleanShot X URL command compatibility"
      )
    }
    static var compatDescription: String {
      L10n.string(
        "preferences-advanced.cleanshot-compat-description",
        defaultValue: "Migrate Raycast, Alfred, or BetterTouchTool workflows by replacing cleanshot:// with rockshot://.",
        comment: "Setting row description for CleanShot X URL command compatibility"
      )
    }
    static var allowFilePathTitle: String {
      L10n.string(
        "preferences-advanced.url-allow-filepath-title",
        defaultValue: "Allow URL Local File Paths (filepath)",
        comment: "Security setting title allowing filepath query parameter in URL commands"
      )
    }
    static var allowFilePathDescription: String {
      L10n.string(
        "preferences-advanced.url-allow-filepath-description",
        defaultValue: "Off by default for security. Enable only if local scripts call rockshot://pin?filepath=… or open-annotate?filepath=….",
        comment: "Security setting description for URL filepath parameter"
      )
    }
    static var cheatsheetToggleTitle: String {
      L10n.string(
        "preferences-advanced.cleanshot-cheatsheet-title",
        defaultValue: "Compatible URL Commands Reference",
        comment: "Disclosure title showing copyable CleanShot-compatible URL commands"
      )
    }
    static var filePathBlockedToast: String {
      L10n.string(
        "preferences-advanced.url-filepath-blocked-toast",
        defaultValue: "Blocked filepath parameter — enable it in Settings ▸ Advanced",
        comment: "Warning toast when a URL command passes filepath while disabled"
      )
    }
    static var clipboardNoImageToast: String {
      L10n.string(
        "preferences-advanced.url-clipboard-no-image",
        defaultValue: "No image found in clipboard",
        comment: "Warning toast when open-from-clipboard finds no image"
      )
    }
    static var restoreHistoryEmptyToast: String {
      L10n.string(
        "preferences-advanced.url-restore-history-empty",
        defaultValue: "No recent capture available to restore",
        comment: "Warning toast when restore-recently-closed finds no recent capture"
      )
    }
    static var desktopIconsHiddenToast: String {
      L10n.string(
        "preferences-advanced.url-desktop-icons-hidden",
        defaultValue: "Desktop icons hidden in captures",
        comment: "Toast confirming desktop icons hidden preference enabled"
      )
    }
    static var desktopIconsShownToast: String {
      L10n.string(
        "preferences-advanced.url-desktop-icons-shown",
        defaultValue: "Desktop icons shown in captures",
        comment: "Toast confirming desktop icons hidden preference disabled"
      )
    }
  }
}
