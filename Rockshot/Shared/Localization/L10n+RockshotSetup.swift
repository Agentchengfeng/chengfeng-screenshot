//
//  L10n+RockshotSetup.swift
//  Rockshot
//
//  [INPUT]: L10n.string / L10n.format；Resources/Localization/Features/RockshotSetup.xcstrings
//  [OUTPUT]: L10n.RockshotSetup（权限清单、拖拽授权浮窗、引导快捷键卡片、剪贴板授权提示、移到应用程序、系统截图快捷键接管）
//  [POS]: 引导与授权文案入口；与 xcstrings 由同一生成脚本产出，只含 en / zh-Hans / zh-Hant，其他语言回落英文。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

extension L10n {
  nonisolated enum RockshotSetup {
    static var checklistTitle: String { string("rockshot-setup.checklist.title", defaultValue: "Set up Rockshot", comment: "Permissions checklist title") }
    static var checklistLede: String { string("rockshot-setup.checklist.lede", defaultValue: "macOS needs a few permissions. It takes a minute.", comment: "Permissions checklist lede") }
    static var statusAllowed: String { string("rockshot-setup.status.allowed", defaultValue: "Allowed", comment: "Row status") }
    static var statusRequired: String { string("rockshot-setup.status.required", defaultValue: "Required", comment: "Row status") }
    static var statusRecommended: String { string("rockshot-setup.status.recommended", defaultValue: "Recommended", comment: "Row status") }
    static var statusOptional: String { string("rockshot-setup.status.optional", defaultValue: "Optional", comment: "Row status") }
    static var statusSkipped: String { string("rockshot-setup.status.skipped", defaultValue: "Skipped for now", comment: "Row status") }
    static var statusOff: String { string("rockshot-setup.status.off", defaultValue: "Turned off in System Settings", comment: "Row status") }
    static var statusWaiting: String { string("rockshot-setup.status.waiting", defaultValue: "Waiting for System Settings", comment: "Row status") }
    static var nameScreen: String { string("rockshot-setup.name.screen", defaultValue: "Screen Recording", comment: "Permission name") }
    static var nameClipboard: String { string("rockshot-setup.name.clipboard", defaultValue: "Clipboard", comment: "Permission name") }
    static var nameAccessibility: String { string("rockshot-setup.name.accessibility", defaultValue: "Accessibility", comment: "Permission name") }
    static var nameNotifications: String { string("rockshot-setup.name.notifications", defaultValue: "Notifications", comment: "Permission name") }
    static var screenTitle: String { string("rockshot-setup.screen.title", defaultValue: "Let Rockshot see your screen", comment: "Stage title") }
    static var screenBody: String { string("rockshot-setup.screen.body", defaultValue: "Screenshots and recordings need it.", comment: "Stage body") }
    static var screenAllow: String { string("rockshot-setup.screen.allow", defaultValue: "Allow Screen Recording", comment: "Button") }
    static var screenDoneTitle: String { string("rockshot-setup.screen.done-title", defaultValue: "Screen Recording is on", comment: "Stage title") }
    static var screenDoneBody: String { string("rockshot-setup.screen.done-body", defaultValue: "You can capture and record now.", comment: "Stage body") }
    static var screenRelaunchBody: String { string("rockshot-setup.screen.relaunch-body", defaultValue: "Rockshot restarts once when you finish, so it takes effect.", comment: "Stage body") }
    static var clipboardTitle: String { string("rockshot-setup.clipboard.title", defaultValue: "Remember everything you copy", comment: "Stage title") }
    static var clipboardBody: String { string("rockshot-setup.clipboard.body", defaultValue: "Set Rockshot to Always Allow, or macOS asks on every copy.", comment: "Stage body") }
    static var clipboardAllow: String { string("rockshot-setup.clipboard.allow", defaultValue: "Allow Clipboard Access", comment: "Button") }
    static var clipboardDoneTitle: String { string("rockshot-setup.clipboard.done-title", defaultValue: "Clipboard history is on", comment: "Stage title") }
    static func clipboardDoneBody(_ value: String) -> String {
      format("rockshot-setup.clipboard.done-body", defaultValue: "Press %@ to find anything you copied.", comment: "Stage body; argument is the shortcut", value)
    }
    static var clipboardHint: String { string("rockshot-setup.clipboard.hint", defaultValue: "In the list, set Rockshot to Always Allow.", comment: "Waiting hint") }
    static var accessibilityTitle: String { string("rockshot-setup.accessibility.title", defaultValue: "Paste with one pick", comment: "Stage title") }
    static var accessibilityBody: String { string("rockshot-setup.accessibility.body", defaultValue: "Pick a clip and it pastes into the app you're using.", comment: "Stage body") }
    static var accessibilityAllow: String { string("rockshot-setup.accessibility.allow", defaultValue: "Allow Accessibility", comment: "Button") }
    static var accessibilityDoneTitle: String { string("rockshot-setup.accessibility.done-title", defaultValue: "Accessibility is on", comment: "Stage title") }
    static var accessibilityDoneBody: String { string("rockshot-setup.accessibility.done-body", defaultValue: "Picking a clip now pastes it.", comment: "Stage body") }
    static var notificationsTitle: String { string("rockshot-setup.notifications.title", defaultValue: "Hear when it's done", comment: "Stage title") }
    static var notificationsBody: String { string("rockshot-setup.notifications.body", defaultValue: "Get a notice when text recognition or an automation finishes.", comment: "Stage body") }
    static var notificationsAllow: String { string("rockshot-setup.notifications.allow", defaultValue: "Allow Notifications", comment: "Button") }
    static var notificationsDoneTitle: String { string("rockshot-setup.notifications.done-title", defaultValue: "Notifications are on", comment: "Stage title") }
    static var notificationsDoneBody: String { string("rockshot-setup.notifications.done-body", defaultValue: "Rockshot will let you know.", comment: "Stage body") }
    static var switchOnTitle: String { string("rockshot-setup.waiting.title", defaultValue: "Turn on Rockshot in System Settings", comment: "Stage title while waiting") }
    static var hintDrag: String { string("rockshot-setup.waiting.hint-drag", defaultValue: "Drag Rockshot from the panel below into the list. Already there? Just switch it on.", comment: "Waiting hint") }
    static var hintFind: String { string("rockshot-setup.waiting.hint-find", defaultValue: "Find Rockshot in the list and switch it on.", comment: "Waiting hint") }
    static var hintOff: String { string("rockshot-setup.waiting.hint-off", defaultValue: "It was turned off. Switch Rockshot on in System Settings.", comment: "Hint for a denied permission") }
    static var openAgain: String { string("rockshot-setup.waiting.open-again", defaultValue: "Open System Settings Again", comment: "Button") }
    static var openSettings: String { string("rockshot-setup.waiting.open-settings", defaultValue: "Open System Settings", comment: "Button") }
    static var skip: String { string("rockshot-setup.action.skip", defaultValue: "Skip for Now", comment: "Button") }
    static var allSetTitle: String { string("rockshot-setup.all-set.title", defaultValue: "All set", comment: "Stage title") }
    static var allSetBody: String { string("rockshot-setup.all-set.body", defaultValue: "Rockshot has everything it needs.", comment: "Stage body") }
    static var guideTitle: String { string("rockshot-setup.guide.title", defaultValue: "Drag Rockshot into the list", comment: "Drag guide title") }
    static var guideScreenBody: String { string("rockshot-setup.guide.screen-body", defaultValue: "Drop it into Screen Recording above, then switch it on.", comment: "Drag guide body") }
    static var guideAccessibilityBody: String { string("rockshot-setup.guide.accessibility-body", defaultValue: "Drop it into Accessibility above, then switch it on.", comment: "Drag guide body") }
    static var shortcutsTitle: String { string("rockshot-setup.shortcuts.title", defaultValue: "Your shortcuts", comment: "Card title") }
    static var shortcutsHint: String { string("rockshot-setup.shortcuts.hint", defaultValue: "Click one, then press new keys.", comment: "Card hint") }
    static var clipboardShortcutNote: String { string("rockshot-setup.shortcuts.clipboard-note", defaultValue: "Takes over Paste and Match Style in some apps.", comment: "Note under the clipboard shortcut") }
    static var bannerNeedsAccess: String { string("rockshot-setup.banner.needs-access", defaultValue: "Clipboard history is paused until you allow clipboard access.", comment: "Clipboard panel banner") }
    static var bannerAction: String { string("rockshot-setup.banner.action", defaultValue: "Allow…", comment: "Banner button") }
    static var prefsAccessAllowed: String { string("rockshot-setup.prefs.access-allowed", defaultValue: "Always allowed", comment: "Preferences status") }

    // 安装位置（AppInstallLocationService）与系统截图快捷键接管
    static var installMoveTitle: String { string("rockshot-setup.install.move-title", defaultValue: "Move Rockshot to the Applications folder?", comment: "Alert title") }
    static var installMoveBody: String { string("rockshot-setup.install.move-body", defaultValue: "Rockshot is running from the installer or Downloads. Move it once so permissions and updates keep working. Rockshot reopens by itself.", comment: "Alert body") }
    static var installMoveConfirm: String { string("rockshot-setup.install.move-confirm", defaultValue: "Move to Applications", comment: "Button") }
    static var installMoveLater: String { string("rockshot-setup.install.move-later", defaultValue: "Not Now", comment: "Button") }
    static var installMoveDontAsk: String { string("rockshot-setup.install.move-dont-ask", defaultValue: "Don't ask again", comment: "Checkbox") }
    static var installMoveFailedTitle: String { string("rockshot-setup.install.move-failed-title", defaultValue: "Couldn't move Rockshot", comment: "Alert title") }
    static var installMoveFailedBody: String { string("rockshot-setup.install.move-failed-body", defaultValue: "Drag Rockshot into the Applications folder, then open it from there.", comment: "Alert body") }
    static var installMoveShowInFinder: String { string("rockshot-setup.install.move-show-in-finder", defaultValue: "Show in Finder", comment: "Button") }
    static var takeoverAction: String { string("rockshot-setup.takeover.action", defaultValue: "Hand Them to Rockshot", comment: "Button") }
    static var takeoverOverline: String { string("rockshot-setup.takeover.overline", defaultValue: "One-click fix · changes System Settings", comment: "Overline of the step 3 prompt card") }
    static var takeoverRestore: String { string("rockshot-setup.takeover.restore", defaultValue: "Restore macOS Shortcuts", comment: "Button") }
  }
}
