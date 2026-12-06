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
    static let checklistTitle = string("rockshot-setup.checklist.title", defaultValue: "Set up Rockshot", comment: "Permissions checklist title")
    static let checklistLede = string("rockshot-setup.checklist.lede", defaultValue: "macOS needs a few permissions. It takes a minute.", comment: "Permissions checklist lede")
    static let statusAllowed = string("rockshot-setup.status.allowed", defaultValue: "Allowed", comment: "Row status")
    static let statusRequired = string("rockshot-setup.status.required", defaultValue: "Required", comment: "Row status")
    static let statusRecommended = string("rockshot-setup.status.recommended", defaultValue: "Recommended", comment: "Row status")
    static let statusOptional = string("rockshot-setup.status.optional", defaultValue: "Optional", comment: "Row status")
    static let statusSkipped = string("rockshot-setup.status.skipped", defaultValue: "Skipped for now", comment: "Row status")
    static let statusOff = string("rockshot-setup.status.off", defaultValue: "Turned off in System Settings", comment: "Row status")
    static let statusWaiting = string("rockshot-setup.status.waiting", defaultValue: "Waiting for System Settings", comment: "Row status")
    static let nameScreen = string("rockshot-setup.name.screen", defaultValue: "Screen Recording", comment: "Permission name")
    static let nameClipboard = string("rockshot-setup.name.clipboard", defaultValue: "Clipboard", comment: "Permission name")
    static let nameAccessibility = string("rockshot-setup.name.accessibility", defaultValue: "Accessibility", comment: "Permission name")
    static let nameNotifications = string("rockshot-setup.name.notifications", defaultValue: "Notifications", comment: "Permission name")
    static let screenTitle = string("rockshot-setup.screen.title", defaultValue: "Let Rockshot see your screen", comment: "Stage title")
    static let screenBody = string("rockshot-setup.screen.body", defaultValue: "Screenshots and recordings need it.", comment: "Stage body")
    static let screenAllow = string("rockshot-setup.screen.allow", defaultValue: "Allow Screen Recording", comment: "Button")
    static let screenDoneTitle = string("rockshot-setup.screen.done-title", defaultValue: "Screen Recording is on", comment: "Stage title")
    static let screenDoneBody = string("rockshot-setup.screen.done-body", defaultValue: "You can capture and record now.", comment: "Stage body")
    static let screenRelaunchBody = string("rockshot-setup.screen.relaunch-body", defaultValue: "Rockshot restarts once when you finish, so it takes effect.", comment: "Stage body")
    static let clipboardTitle = string("rockshot-setup.clipboard.title", defaultValue: "Remember everything you copy", comment: "Stage title")
    static let clipboardBody = string("rockshot-setup.clipboard.body", defaultValue: "Set Rockshot to Always Allow, or macOS asks on every copy.", comment: "Stage body")
    static let clipboardAllow = string("rockshot-setup.clipboard.allow", defaultValue: "Allow Clipboard Access", comment: "Button")
    static let clipboardDoneTitle = string("rockshot-setup.clipboard.done-title", defaultValue: "Clipboard history is on", comment: "Stage title")
    static func clipboardDoneBody(_ value: String) -> String {
      format("rockshot-setup.clipboard.done-body", defaultValue: "Press %@ to find anything you copied.", comment: "Stage body; argument is the shortcut", value)
    }
    static let clipboardHint = string("rockshot-setup.clipboard.hint", defaultValue: "In the list, set Rockshot to Always Allow.", comment: "Waiting hint")
    static let accessibilityTitle = string("rockshot-setup.accessibility.title", defaultValue: "Paste with one pick", comment: "Stage title")
    static let accessibilityBody = string("rockshot-setup.accessibility.body", defaultValue: "Pick a clip and it pastes into the app you're using.", comment: "Stage body")
    static let accessibilityAllow = string("rockshot-setup.accessibility.allow", defaultValue: "Allow Accessibility", comment: "Button")
    static let accessibilityDoneTitle = string("rockshot-setup.accessibility.done-title", defaultValue: "Accessibility is on", comment: "Stage title")
    static let accessibilityDoneBody = string("rockshot-setup.accessibility.done-body", defaultValue: "Picking a clip now pastes it.", comment: "Stage body")
    static let notificationsTitle = string("rockshot-setup.notifications.title", defaultValue: "Hear when it's done", comment: "Stage title")
    static let notificationsBody = string("rockshot-setup.notifications.body", defaultValue: "Get a notice when text recognition or an automation finishes.", comment: "Stage body")
    static let notificationsAllow = string("rockshot-setup.notifications.allow", defaultValue: "Allow Notifications", comment: "Button")
    static let notificationsDoneTitle = string("rockshot-setup.notifications.done-title", defaultValue: "Notifications are on", comment: "Stage title")
    static let notificationsDoneBody = string("rockshot-setup.notifications.done-body", defaultValue: "Rockshot will let you know.", comment: "Stage body")
    static let switchOnTitle = string("rockshot-setup.waiting.title", defaultValue: "Turn on Rockshot in System Settings", comment: "Stage title while waiting")
    static let hintDrag = string("rockshot-setup.waiting.hint-drag", defaultValue: "Drag Rockshot from the panel below into the list. Already there? Just switch it on.", comment: "Waiting hint")
    static let hintFind = string("rockshot-setup.waiting.hint-find", defaultValue: "Find Rockshot in the list and switch it on.", comment: "Waiting hint")
    static let hintOff = string("rockshot-setup.waiting.hint-off", defaultValue: "It was turned off. Switch Rockshot on in System Settings.", comment: "Hint for a denied permission")
    static let openAgain = string("rockshot-setup.waiting.open-again", defaultValue: "Open System Settings Again", comment: "Button")
    static let openSettings = string("rockshot-setup.waiting.open-settings", defaultValue: "Open System Settings", comment: "Button")
    static let skip = string("rockshot-setup.action.skip", defaultValue: "Skip for Now", comment: "Button")
    static let allSetTitle = string("rockshot-setup.all-set.title", defaultValue: "All set", comment: "Stage title")
    static let allSetBody = string("rockshot-setup.all-set.body", defaultValue: "Rockshot has everything it needs.", comment: "Stage body")
    static let guideTitle = string("rockshot-setup.guide.title", defaultValue: "Drag Rockshot into the list", comment: "Drag guide title")
    static let guideScreenBody = string("rockshot-setup.guide.screen-body", defaultValue: "Drop it into Screen Recording above, then switch it on.", comment: "Drag guide body")
    static let guideAccessibilityBody = string("rockshot-setup.guide.accessibility-body", defaultValue: "Drop it into Accessibility above, then switch it on.", comment: "Drag guide body")
    static let shortcutsTitle = string("rockshot-setup.shortcuts.title", defaultValue: "Your shortcuts", comment: "Card title")
    static let shortcutsHint = string("rockshot-setup.shortcuts.hint", defaultValue: "Click one, then press new keys.", comment: "Card hint")
    static let clipboardShortcutNote = string("rockshot-setup.shortcuts.clipboard-note", defaultValue: "Takes over Paste and Match Style in some apps.", comment: "Note under the clipboard shortcut")
    static let bannerNeedsAccess = string("rockshot-setup.banner.needs-access", defaultValue: "Clipboard history is paused until you allow clipboard access.", comment: "Clipboard panel banner")
    static let bannerAction = string("rockshot-setup.banner.action", defaultValue: "Allow…", comment: "Banner button")
    static let prefsAccessAllowed = string("rockshot-setup.prefs.access-allowed", defaultValue: "Always allowed", comment: "Preferences status")

    // 安装位置（AppInstallLocationService）与系统截图快捷键接管
    static let installMoveTitle = string("rockshot-setup.install.move-title", defaultValue: "Move Rockshot to the Applications folder?", comment: "Alert title")
    static let installMoveBody = string("rockshot-setup.install.move-body", defaultValue: "Rockshot is running from the installer or Downloads. Move it once so permissions and updates keep working. Rockshot reopens by itself.", comment: "Alert body")
    static let installMoveConfirm = string("rockshot-setup.install.move-confirm", defaultValue: "Move to Applications", comment: "Button")
    static let installMoveLater = string("rockshot-setup.install.move-later", defaultValue: "Not Now", comment: "Button")
    static let installMoveDontAsk = string("rockshot-setup.install.move-dont-ask", defaultValue: "Don't ask again", comment: "Checkbox")
    static let installMoveFailedTitle = string("rockshot-setup.install.move-failed-title", defaultValue: "Couldn't move Rockshot", comment: "Alert title")
    static let installMoveFailedBody = string("rockshot-setup.install.move-failed-body", defaultValue: "Drag Rockshot into the Applications folder, then open it from there.", comment: "Alert body")
    static let installMoveShowInFinder = string("rockshot-setup.install.move-show-in-finder", defaultValue: "Show in Finder", comment: "Button")
    static let takeoverAction = string("rockshot-setup.takeover.action", defaultValue: "Hand Them to Rockshot", comment: "Button")
    static let takeoverOverline = string("rockshot-setup.takeover.overline", defaultValue: "One-click fix · changes System Settings", comment: "Overline of the step 3 prompt card")
    static let takeoverRestore = string("rockshot-setup.takeover.restore", defaultValue: "Restore macOS Shortcuts", comment: "Button")
  }
}
