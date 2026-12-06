//
//  L10n+WebDAV.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift；键前缀 "cloud-provider." / "cloud-settings." 映射至 Cloud.xcstrings。
 * [OUTPUT]: 提供 L10n.WebDAV（WebDAV 服务商名称、表单字段、常见服务预设与提示文案）。
 * [POS]: Services/Cloud 与 PreferencesCloud 共享的 WebDAV 本地化文案入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum WebDAV {
    static var providerName: String {
      L10n.string("cloud-provider.webdav", defaultValue: "WebDAV", comment: "WebDAV cloud provider display name")
    }
    static var sectionTitle: String {
      L10n.string("cloud-settings.webdav-section", defaultValue: "WebDAV Server", comment: "Preferences section header for WebDAV")
    }
    static var presetLabel: String {
      L10n.string("cloud-settings.webdav-preset", defaultValue: "Quick Preset", comment: "Quick preset row label for WebDAV")
    }
    static var presetCustom: String {
      L10n.string("cloud-settings.webdav-preset-custom", defaultValue: "Custom", comment: "WebDAV custom preset")
    }
    static var presetJianguoyun: String {
      L10n.string("cloud-settings.webdav-preset-jianguoyun", defaultValue: "Nutstore", comment: "WebDAV Jianguoyun / Nutstore preset")
    }
    static var presetSynology: String {
      L10n.string("cloud-settings.webdav-preset-synology", defaultValue: "Synology NAS", comment: "WebDAV Synology NAS preset")
    }
    static var serverURL: String {
      L10n.string("cloud-settings.webdav-server-url", defaultValue: "Server URL", comment: "WebDAV server URL label")
    }
    static var remoteDirectory: String {
      L10n.string("cloud-settings.webdav-remote-dir", defaultValue: "Remote Directory", comment: "WebDAV remote directory label")
    }
    static var username: String {
      L10n.string("cloud-settings.webdav-username", defaultValue: "Username", comment: "WebDAV username label")
    }
    static var password: String {
      L10n.string("cloud-settings.webdav-password", defaultValue: "Password / App Password", comment: "WebDAV password label")
    }
    static var publicBaseURL: String {
      L10n.string("cloud-settings.webdav-public-url", defaultValue: "Public Base URL (Optional)", comment: "WebDAV optional public download base URL label")
    }
    static var publicBaseURLTooltip: String {
      L10n.string(
        "cloud-settings.webdav-public-url-tooltip",
        defaultValue: "Optional public domain for share links (e.g. Alist or NAS reverse proxy). Leave empty to use the WebDAV file URL.",
        comment: "Tooltip explaining optional WebDAV public base URL"
      )
    }
  }
}
