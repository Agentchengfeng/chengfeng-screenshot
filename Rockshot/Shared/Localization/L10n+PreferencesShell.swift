//
//  L10n+PreferencesShell.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 L10n.string / L10n.format；键归 Settings.xcstrings（前缀 preferences-general.）
 * [OUTPUT]: 对外提供 L10n.PreferencesShell
 * [POS]: 设置窗口外壳的文案：分区名、折叠块说明、关于页的更新状态、二维码与链接。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

extension L10n {
  nonisolated enum PreferencesShell {
    static let captureSection = string(
      "preferences-general.shell.capture-section",
      defaultValue: "Capture",
      comment: "Settings sidebar: capture section"
    )
    static let aiSection = string(
      "preferences-general.shell.ai-section",
      defaultValue: "AI & Translate",
      comment: "Settings sidebar: AI section"
    )
    static let menuBarSummary = string(
      "preferences-general.shell.summary.menubar",
      defaultValue: "Menu bar icon and menu items",
      comment: "Fold block summary"
    )
    static let permissionsSummary = string(
      "preferences-general.shell.summary.permissions",
      defaultValue: "Screen recording, accessibility and folder access",
      comment: "Fold block summary"
    )
    static let quickAccessSummary = string(
      "preferences-general.shell.summary.quick-access",
      defaultValue: "The floating card after each capture",
      comment: "Fold block summary"
    )
    static let annotateSummary = string(
      "preferences-general.shell.summary.annotate",
      defaultValue: "Editor tools, cropping and drag-out",
      comment: "Fold block summary"
    )
    static let historySummary = string(
      "preferences-general.shell.summary.history",
      defaultValue: "Floating history panel, retention and storage",
      comment: "Fold block summary"
    )
    static let translateSummary = string(
      "preferences-general.shell.summary.translate",
      defaultValue: "Target language and translation engine",
      comment: "Fold block summary"
    )
    static let cloudSummary = string(
      "preferences-general.shell.summary.cloud",
      defaultValue: "Upload to S3, R2 or your own server",
      comment: "Fold block summary"
    )
    static let automationsSummary = string(
      "preferences-general.shell.summary.automations",
      defaultValue: "Chain several steps to one shortcut",
      comment: "Fold block summary"
    )
    static let commandLineSummary = string(
      "preferences-general.shell.summary.command-line",
      defaultValue: "The rockshot command for terminals and agents",
      comment: "Fold block summary"
    )
    static let updateAvailable = string(
      "preferences-general.shell.update-available",
      defaultValue: "Update available",
      comment: "Sidebar dot accessibility label"
    )
    static let expanded = string(
      "preferences-general.shell.expanded",
      defaultValue: "Expanded",
      comment: "Fold block accessibility value"
    )
    static let collapsed = string(
      "preferences-general.shell.collapsed",
      defaultValue: "Collapsed",
      comment: "Fold block accessibility value"
    )
    static let aboutTagline = string(
      "preferences-general.shell.about.tagline",
      defaultValue: "Screenshots and clipboard history in one place",
      comment: "About tagline"
    )
    static let updateChecking = string(
      "preferences-general.shell.update.checking",
      defaultValue: "Checking for updates…",
      comment: "About update status"
    )
    static let updateUpToDate = string(
      "preferences-general.shell.update.up-to-date",
      defaultValue: "You're on the latest version",
      comment: "About update status"
    )
    static let updateFailed = string(
      "preferences-general.shell.update.failed",
      defaultValue: "Couldn't check for updates. Try again later.",
      comment: "About update status"
    )
    static let updateNow = string(
      "preferences-general.shell.update.now",
      defaultValue: "Update Now",
      comment: "About button"
    )
    static let followTitle = string(
      "preferences-general.shell.about.follow-title",
      defaultValue: "Follow on WeChat",
      comment: "About QR card title"
    )
    static let followDetail = string(
      "preferences-general.shell.about.follow-detail",
      defaultValue: "Search 向阳乔木推荐看 in WeChat",
      comment: "About QR card detail"
    )
    static let tipTitle = string(
      "preferences-general.shell.about.tip-title",
      defaultValue: "Buy Me a Coffee",
      comment: "About QR card title"
    )
    static let tipDetail = string(
      "preferences-general.shell.about.tip-detail",
      defaultValue: "Scan with WeChat to support future updates",
      comment: "About QR card detail"
    )
    static let linkWebsite = string(
      "preferences-general.shell.about.link-website",
      defaultValue: "Website",
      comment: "About link"
    )
    static let linkBlog = string(
      "preferences-general.shell.about.link-blog",
      defaultValue: "Blog",
      comment: "About link"
    )
    static let linkFeedback = string(
      "preferences-general.shell.about.link-feedback",
      defaultValue: "Feedback",
      comment: "About link"
    )
    static let privacyNote = string(
      "preferences-general.shell.about.privacy",
      defaultValue: "Captures and clipboard history stay on this Mac. Content leaves it only when you turn on cloud upload or AI.",
      comment: "About privacy line"
    )
    static func updateAvailableVersion(_ version: String) -> String {
      format(
        "preferences-general.shell.update.available-version",
        defaultValue: "Version %@ is available",
        comment: "About update status; %@ is the version",
        version
      )
    }
  }
}
