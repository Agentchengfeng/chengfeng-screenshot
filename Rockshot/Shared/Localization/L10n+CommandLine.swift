//
//  L10n+CommandLine.swift
//  Rockshot
//
//  [INPUT]: L10n 基础格式化与 CommandLine.xcstrings 多语言分片
//  [OUTPUT]: L10n.CommandLine（rockshot 命令行授权弹窗、PATH 提示、设置页文案与安装错误）
//  [POS]: Shared/Localization 的命令行文案入口，供 PreferencesCommandLineSettingsView 与 CLI 授权层调用
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

extension L10n {
  nonisolated enum CommandLine {
    static var promptAlwaysAllow: String {
      string(
        "command-line.prompt-always-allow",
        defaultValue: "Always Allow",
        comment: "Alert button: always allow this app to use the rockshot command"
      )
    }
    static var promptAllowOnce: String {
      string(
        "command-line.prompt-allow-once",
        defaultValue: "Allow Once",
        comment: "Alert button: allow this app to use the rockshot command for this run only"
      )
    }
    static var promptDontAllow: String {
      string(
        "command-line.prompt-dont-allow",
        defaultValue: "Don’t Allow",
        comment: "Alert button: deny this app the rockshot command"
      )
    }
    static var unknownApp: String {
      string(
        "command-line.unknown-app",
        defaultValue: "An unknown app",
        comment: "Name used when the app behind a rockshot command is unknown"
      )
    }
    static var accessTitle: String {
      string(
        "command-line.access-title",
        defaultValue: "Command line access",
        comment: "Settings row title: enable the rockshot command"
      )
    }
    static var accessDescription: String {
      string(
        "command-line.access-description",
        defaultValue: "Let apps and AI agents capture with the rockshot command",
        comment: "Settings row description for the rockshot command toggle"
      )
    }
    static var heroSubtitle: String {
      string(
        "command-line.hero-subtitle",
        defaultValue: "Let apps and AI agents capture with the rockshot command, and choose who may use it.",
        comment: "Command Line settings page subtitle"
      )
    }
    static var installExplanation: String {
      string(
        "command-line.install-explanation",
        defaultValue: "Installing adds rockshot to your PATH so you can type it in any Terminal or AI agent. Rockshot keeps working without it.",
        comment: "Popover text explaining what installing the rockshot command does; keep rockshot verbatim"
      )
    }
    static var toolTitle: String {
      string(
        "command-line.tool-title",
        defaultValue: "rockshot command",
        comment: "Settings row title for installing the rockshot command; keep rockshot verbatim"
      )
    }
    static var toolNotInstalled: String {
      string(
        "command-line.tool-not-installed",
        defaultValue: "Not on PATH yet. Apps can still run it from Rockshot.app/Contents/Helpers",
        comment: "rockshot command state when it is not on PATH"
      )
    }
    static var installButton: String {
      string(
        "command-line.install-button",
        defaultValue: "Install",
        comment: "Button: install the rockshot command on PATH"
      )
    }
    static var uninstallButton: String {
      string(
        "command-line.uninstall-button",
        defaultValue: "Uninstall",
        comment: "Button: remove the rockshot command link from PATH"
      )
    }
    static var copyCommandButton: String {
      string(
        "command-line.copy-command-button",
        defaultValue: "Copy Command",
        comment: "Button: copy the Homebrew command that adds the rockshot command"
      )
    }
    static var installFailedTitle: String {
      string(
        "command-line.install-failed-title",
        defaultValue: "Couldn’t update the rockshot command",
        comment: "Alert title when installing or removing the rockshot command failed"
      )
    }
    static var allowedAppsTitle: String {
      string(
        "command-line.allowed-apps-title",
        defaultValue: "Allowed apps",
        comment: "Settings row title: apps allowed to use the rockshot command"
      )
    }
    static var allowedAppsDescription: String {
      string(
        "command-line.allowed-apps-description",
        defaultValue: "Apps that asked to use the rockshot command",
        comment: "Settings row description for the allowed apps list"
      )
    }
    static var allowedAppsEmpty: String {
      string(
        "command-line.allowed-apps-empty",
        defaultValue: "No app has asked yet",
        comment: "Shown when no app has asked to use the rockshot command"
      )
    }
    static var statusAllowed: String {
      string(
        "command-line.status-allowed",
        defaultValue: "Allowed",
        comment: "Status of an app in the allowed apps list"
      )
    }
    static var statusDenied: String {
      string(
        "command-line.status-denied",
        defaultValue: "Denied",
        comment: "Status of an app in the allowed apps list"
      )
    }
    static var removeAppButton: String {
      string(
        "command-line.remove-app-button",
        defaultValue: "Remove",
        comment: "Button: forget one app's rockshot command decision"
      )
    }
    static var removeAllButton: String {
      string(
        "command-line.remove-all-button",
        defaultValue: "Remove All",
        comment: "Button: forget all rockshot command decisions"
      )
    }
    static var errorHelperMissing: String {
      string(
        "command-line.error-helper-missing",
        defaultValue: "This copy of Rockshot doesn’t include the rockshot command.",
        comment: "Error: this Rockshot build has no rockshot command"
      )
    }
    static var errorTemporaryLocation: String {
      string(
        "command-line.error-temporary-location",
        defaultValue: "Move Rockshot to the Applications folder first. It is running from a temporary location.",
        comment: "Error: Rockshot runs from a disk image or quarantine location"
      )
    }
    static var errorCancelled: String {
      string(
        "command-line.error-cancelled",
        defaultValue: "The change was cancelled.",
        comment: "Error: the administrator password prompt was cancelled"
      )
    }

    static func promptTitle(_ appName: String) -> String {
      format(
        "command-line.prompt-title",
        defaultValue: "“%@” wants to capture your screen with Rockshot",
        comment: "Title of the alert asking whether an app may use the rockshot command; %@ is the app name",
        appName
      )
    }

    static func promptMessage(command: String) -> String {
      format(
        "command-line.prompt-message",
        defaultValue: "It ran “rockshot %@”. If you allow it, this app and anything it runs can capture your displays and windows through Rockshot. You can change this later in Settings → Command Line.",
        comment: "Body of the rockshot command permission alert; %@ is the command, e.g. capture window",
        command
      )
    }

    static func captureToast(_ appName: String) -> String {
      format(
        "command-line.capture-toast",
        defaultValue: "%@ captured the screen with the rockshot command",
        comment: "Toast when another app captured the screen via the rockshot command; %@ is the app name",
        appName
      )
    }

    static func pathHint(_ exportLine: String) -> String {
      format(
        "command-line.path-hint",
        defaultValue: "If Terminal can’t find rockshot, add this line to ~/.zshrc: %@",
        comment: "Popover hint for putting ~/.local/bin on PATH; %@ is the shell line, keep it verbatim",
        exportLine
      )
    }

    static func toolInstalled(_ path: String) -> String {
      format(
        "command-line.tool-installed",
        defaultValue: "Installed at %@",
        comment: "rockshot command state; %@ is the link path",
        path
      )
    }

    static func toolPointsElsewhere(_ destination: String) -> String {
      format(
        "command-line.tool-points-elsewhere",
        defaultValue: "Linked to another copy: %@",
        comment: "rockshot command state when the link points to another copy; %@ is the link target",
        destination
      )
    }

    static func toolBlocked(_ path: String) -> String {
      format(
        "command-line.tool-blocked",
        defaultValue: "%@ is a file, not a link",
        comment: "rockshot command state when a regular file occupies the link path; %@ is the path",
        path
      )
    }

    static func errorBlocked(_ path: String) -> String {
      format(
        "command-line.error-blocked",
        defaultValue: "%@ already exists and isn’t a link. Remove it, then try again.",
        comment: "Error: a regular file occupies the link path; %@ is the path",
        path
      )
    }

    static func errorOccupied(path: String, destination: String) -> String {
      format(
        "command-line.error-occupied",
        defaultValue: "%1$@ already links to %2$@. Remove that link, then try again.",
        comment: "Error: another tool's link occupies the path; %1$@ is the path, %2$@ the link target",
        path,
        destination
      )
    }

    static func promptUnverified(path: String) -> String {
      format(
        "command-line.prompt-unverified",
        defaultValue: "Rockshot couldn’t verify who made this app. Only allow it if you trust the app at %@.",
        comment: "Extra line in the rockshot permission alert when the app's signature cannot be verified; %@ is its path",
        path
      )
    }

    static func toolHomebrew(_ path: String) -> String {
      format(
        "command-line.tool-homebrew",
        defaultValue: "Installed by Homebrew at %@",
        comment: "rockshot command state when Homebrew manages the link; %@ is the link path",
        path
      )
    }

    static func toolHomebrewLinkMissing(_ command: String) -> String {
      format(
        "command-line.tool-homebrew-link-missing",
        defaultValue: "Installed with Homebrew. Run %@ in Terminal to put it on PATH",
        comment: "rockshot command state when the Homebrew cask has not linked it yet; %@ is the brew command",
        command
      )
    }

    static func errorHomebrewLinkMissing(_ command: String) -> String {
      format(
        "command-line.error-homebrew-link-missing",
        defaultValue: "Rockshot was installed with Homebrew, which adds the rockshot command. Run %@ in Terminal.",
        comment: "Error: Homebrew should link the rockshot command, not Rockshot; %@ is the brew command",
        command
      )
    }
  }
}
