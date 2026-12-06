//
//  CLIToolInstaller.swift
//  Rockshot
//
//  [INPUT]: Contents/Helpers/rockshot；RockshotConfigurationPaths.userHomeDirectory；CommandName
//  [OUTPUT]: CLIToolInstaller（链接状态、install / uninstall、旧位置识别）
//  [POS]: 把内嵌的 rockshot 链到 ~/.local/bin/rockshot（Debug 为 rockshot-debug）。
//         用户目录，不要管理员密码，所以首次启动可以默认安装（RockshotDefaultOnFeatures）。
//         旧版装在 /usr/local/bin 的链接仍算已安装；卸载时一并移除（那里不可写才弹密码）。
//         只建或删符号链接：不替换文件、别的工具的链接，也不用正式版顶掉 Debug 链接。
//         Homebrew cask 安装时链接归 Homebrew，`brew reinstall` 不会撞上它没建过的链接。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation
import RockshotCLIProtocol

enum CLIToolInstaller {
  nonisolated enum State: Equatable, Sendable {
    case notInstalled
    /// The link points at this app's helper.
    case installed
    /// A symlink points somewhere else: another Rockshot copy, a missing app, or another tool.
    case pointsElsewhere(String)
    /// A regular file or directory occupies the link path.
    case blockedByFile
    /// The Homebrew cask's `binary` link (at the associated path) points at this helper.
    case managedByHomebrew(String)
    /// Installed by the Homebrew cask, which has not linked the helper yet
    /// (the cask predates the tool and Rockshot was updated in-app).
    case homebrewLinkMissing
  }

  enum InstallError: LocalizedError, Equatable {
    case helperMissing
    case temporaryLocation
    case blockedByFile
    case occupiedByOtherTool(String)
    case homebrewLinkMissing
    case cancelled
    case failed(String)

    var errorDescription: String? {
      switch self {
      case .helperMissing:
        L10n.CommandLine.errorHelperMissing
      case .temporaryLocation:
        L10n.CommandLine.errorTemporaryLocation
      case .blockedByFile:
        L10n.CommandLine.errorBlocked(CLIToolInstaller.linkPath)
      case .occupiedByOtherTool(let destination):
        L10n.CommandLine.errorOccupied(path: CLIToolInstaller.linkPath, destination: destination)
      case .homebrewLinkMissing:
        L10n.CommandLine.errorHomebrewLinkMissing(CLIToolInstaller.homebrewUpgradeCommand)
      case .cancelled:
        L10n.CommandLine.errorCancelled
      case .failed(let message):
        message
      }
    }
  }

  /// Debug builds (`ai.qiaomu.rockshot.debug`) link `rockshot-debug`, so a
  /// development copy and the installed app can both stay on PATH.
  static let isDebugBuild = CommandName.isDebugBundleID(Bundle.main.bundleIdentifier)
  static let commandName = CommandName.forAppBundleID(Bundle.main.bundleIdentifier)
  /// `~/.local/bin` 是 XDG 用户可执行目录，Claude Code、uv、pipx 都装在这里，多数 shell 已在 PATH 中。
  static let linkDirectory = RockshotConfigurationPaths.userHomeDirectory
    .appendingPathComponent(".local/bin", isDirectory: true).path
  static let linkPath = (linkDirectory as NSString).appendingPathComponent(commandName)
  /// 2.4.1 及以前的位置，要管理员密码。只识别与卸载，不再往这里装。
  static let legacyLinkPath = "/usr/local/bin/" + commandName
  /// 终端找不到命令时，加到 ~/.zshrc 的一行。
  static let pathExportLine = #"export PATH="$HOME/.local/bin:$PATH""#
  static let homebrewUpgradeCommand = "brew reinstall --cask rockshot"

  static func helperURL(appBundleURL: URL = Bundle.main.bundleURL) -> URL {
    appBundleURL.appendingPathComponent("Contents/Helpers/rockshot")
  }

  nonisolated static func state(linkPath: String = linkPath, helperPath: String) -> State {
    var info = stat()
    guard lstat(linkPath, &info) == 0 else { return .notInstalled }
    guard (info.st_mode & S_IFMT) == S_IFLNK else { return .blockedByFile }

    let destination = (try? FileManager.default.destinationOfSymbolicLink(atPath: linkPath)) ?? ""
    // Relative targets are relative to the link's directory, not the working directory.
    let linkDirectory = URL(fileURLWithPath: (linkPath as NSString).deletingLastPathComponent, isDirectory: true)
    let resolvedDestination = URL(fileURLWithPath: destination, relativeTo: linkDirectory)
      .standardizedFileURL.resolvingSymlinksInPath().path
    let resolvedHelper = URL(fileURLWithPath: helperPath).resolvingSymlinksInPath().path
    return resolvedDestination == resolvedHelper ? .installed : .pointsElsewhere(destination)
  }

  /// A link that may be replaced: it is dangling or points at a Rockshot
  /// helper this build may take over. Debug builds replace only Debug links;
  /// release builds replace any Rockshot link, which reclaims a `rockshot` link
  /// left by a Debug build from before Debug had its own name.
  nonisolated static func isReplaceable(_ destination: String, isDebugBuild: Bool = isDebugBuild) -> Bool {
    let pattern = isDebugBuild
      ? #"/Rockshot Debug[^/]*\.app/Contents/Helpers/rockshot$"#
      : #"/Rockshot[^/]*\.app/Contents/Helpers/rockshot$"#
    let isRockshotHelper = destination.range(of: pattern, options: .regularExpression) != nil
    return isRockshotHelper || !FileManager.default.fileExists(atPath: destination)
  }

  /// Linking a helper inside a DMG or an AppTranslocation copy breaks after
  /// eject or reboot.
  nonisolated static func isTemporaryLocation(_ appBundleURL: URL) -> Bool {
    let path = appBundleURL.path
    return path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/")
  }

  /// Where `brew install --cask rockshot` links the helper, and where its cask lives.
  nonisolated static let homebrewLinkPaths = ["/opt/homebrew/bin/rockshot", "/usr/local/bin/rockshot"]
  nonisolated static let homebrewCaskroomPaths = ["/opt/homebrew/Caskroom/rockshot", "/usr/local/Caskroom/rockshot"]

  /// Whether this app came from the Homebrew cask. The cask installs exactly
  /// `Rockshot.app`, so other copies (`Rockshot Debug.app`) never count.
  nonisolated static func isCaskInstalled(
    appBundleURL: URL,
    caskroomPaths: [String] = homebrewCaskroomPaths
  ) -> Bool {
    appBundleURL.lastPathComponent == "Rockshot.app"
      && caskroomPaths.contains { FileManager.default.fileExists(atPath: $0) }
  }

  nonisolated static func state(
    helperPath: String,
    caskInstalled: Bool,
    linkPath: String = linkPath,
    homebrewLinkPaths: [String] = homebrewLinkPaths
  ) -> State {
    if caskInstalled,
       let brewLink = homebrewLinkPaths.first(where: { state(linkPath: $0, helperPath: helperPath) == .installed }) {
      return .managedByHomebrew(brewLink)
    }
    let linkState = state(linkPath: linkPath, helperPath: helperPath)
    // A link made before the cask took over keeps working until the cask's
    // preflight removes it; only offer Homebrew when nothing works yet.
    if caskInstalled, linkState != .installed {
      return .homebrewLinkMissing
    }
    return linkState
  }

  /// 新位置没有链接、旧位置有指向本 app 的链接时，按已安装算。
  nonisolated static func state(
    helperPath: String,
    caskInstalled: Bool,
    linkPath: String,
    legacyLinkPath: String,
    homebrewLinkPaths: [String] = homebrewLinkPaths
  ) -> State {
    let current = state(
      helperPath: helperPath,
      caskInstalled: caskInstalled,
      linkPath: linkPath,
      homebrewLinkPaths: homebrewLinkPaths
    )
    guard current == .notInstalled,
          state(linkPath: legacyLinkPath, helperPath: helperPath) == .installed else { return current }
    return .installed
  }

  static func currentState() -> State {
    state(
      helperPath: helperURL().path,
      caskInstalled: isCaskInstalled(appBundleURL: Bundle.main.bundleURL),
      linkPath: linkPath,
      legacyLinkPath: legacyLinkPath
    )
  }

  /// 真正装着链接的路径（新位置优先），给设置页显示。
  static var installedLinkPath: String {
    state(linkPath: linkPath, helperPath: helperURL().path) == .installed ? linkPath : legacyLinkPath
  }

  static func install() async throws {
    let helper = helperURL().path
    guard !isTemporaryLocation(Bundle.main.bundleURL) else { throw InstallError.temporaryLocation }
    guard FileManager.default.isExecutableFile(atPath: helper) else { throw InstallError.helperMissing }
    switch currentState() {
    case .installed, .managedByHomebrew:
      return
    case .homebrewLinkMissing:
      throw InstallError.homebrewLinkMissing
    case .blockedByFile:
      throw InstallError.blockedByFile
    case .pointsElsewhere(let destination) where !isReplaceable(destination):
      throw InstallError.occupiedByOtherTool(destination)
    case .notInstalled, .pointsElsewhere:
      break
    }

    let directory = linkDirectory
    let command = "mkdir -p \(shellQuoted(directory)) && ln -sfn \(shellQuoted(helper)) \(shellQuoted(linkPath))"
    // ~/.local/bin 不存在时由 mkdir -p 建出，不需要管理员。
    let needsAdministrator = FileManager.default.fileExists(atPath: directory)
      && !FileManager.default.isWritableFile(atPath: directory)
    try await run(command, asAdministrator: needsAdministrator)
    DiagnosticLogger.shared.log(.info, .cli, "rockshot command linked", context: ["link": linkPath])
  }

  /// Removes the links (new and legacy location) that point at this app's helper.
  static func uninstall() async throws {
    let helper = helperURL().path
    for path in [linkPath, legacyLinkPath] where state(linkPath: path, helperPath: helper) == .installed {
      let directory = (path as NSString).deletingLastPathComponent
      try await run(
        "rm -f \(shellQuoted(path))",
        asAdministrator: !FileManager.default.isWritableFile(atPath: directory)
      )
      DiagnosticLogger.shared.log(.info, .cli, "rockshot command unlinked", context: ["link": path])
    }
  }

  /// Single-quotes for /bin/sh, so app paths with spaces ("Rockshot Debug.app") survive.
  nonisolated static func shellQuoted(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }

  /// AppleScript string literal for `do shell script`.
  nonisolated static func appleScriptQuoted(_ value: String) -> String {
    "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }

  /// Runs off the main actor: the password prompt and the shell must not
  /// block or re-enter the UI.
  private static func run(_ command: String, asAdministrator: Bool) async throws {
    let arguments = asAdministrator
      ? ["/usr/bin/osascript", "-e", "do shell script \(appleScriptQuoted(command)) with administrator privileges"]
      : ["/bin/sh", "-c", command]

    let (status, errorOutput) = try await Task.detached(priority: .userInitiated) {
      let process = Process()
      process.executableURL = URL(fileURLWithPath: arguments[0])
      process.arguments = Array(arguments.dropFirst())
      let errorPipe = Pipe()
      process.standardError = errorPipe
      process.standardOutput = FileHandle.nullDevice
      do {
        try process.run()
      } catch {
        throw InstallError.failed(error.localizedDescription)
      }
      let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
      process.waitUntilExit()
      return (process.terminationStatus, String(decoding: errorData, as: UTF8.self))
    }.value

    guard status != 0 else { return }
    // osascript reports a dismissed password prompt as error -128.
    if asAdministrator, errorOutput.contains("(-128)") {
      throw InstallError.cancelled
    }
    let message = errorOutput.trimmingCharacters(in: .whitespacesAndNewlines)
    throw InstallError.failed(message.isEmpty ? "The command failed." : message)
  }
}
