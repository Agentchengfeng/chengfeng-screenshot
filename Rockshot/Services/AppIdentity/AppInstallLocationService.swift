//
//  AppInstallLocationService.swift
//  Rockshot
//
//  [INPUT]: Bundle.main 的位置；Security 私有符号 SecTranslocateIsTranslocatedURL /
//           SecTranslocateCreateOriginalPathForURL（dlsym，找回被“应用转移”前的真实路径）；
//           /usr/bin/ditto、/usr/bin/osascript、/usr/bin/hdiutil；L10n.RockshotSetup.install*
//  [OUTPUT]: AppInstallLocationService.moveToApplicationsIfNeeded()
//  [POS]: 启动的第一道关（AppDelegate.applicationDidFinishLaunching 最先调用，早于数据迁移、引导与权限）。
//         从安装盘或「下载」直接打开时，一键移到 /Applications 并自动重开新副本。
//         原因：不在「应用程序」里时 macOS 会把 app 转移到随机只读路径，权限授予和 Sparkle 更新都会失效。
//         Debug 构建与 XCTest 不触发。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit

@MainActor
enum AppInstallLocationService {

  private static let suppressKey = "installLocation.moveToApplicationsSuppressed"

  // ============================================================
  // MARK: - 入口
  // ============================================================

  /// 不在「应用程序」里时询问并移动。移动成功后本进程退出，由新副本接手。
  static func moveToApplicationsIfNeeded() {
    #if DEBUG
    return
    #else
    let runningURL = Bundle.main.bundleURL.standardizedFileURL
    guard !isInApplicationsFolder(runningURL) else { return }
    guard !UserDefaults.standard.bool(forKey: suppressKey) else { return }

    let sourceURL = originalURL(for: runningURL)
    guard !isInApplicationsFolder(sourceURL) else { return }

    guard ask() else { return }

    let destination = URL(fileURLWithPath: "/Applications").appendingPathComponent(runningURL.lastPathComponent)
    do {
      try install(from: runningURL, to: destination)
    } catch {
      DiagnosticLogger.shared.log(.error, .lifecycle, "Move to Applications failed: \(error.localizedDescription)")
      showFailure(sourceURL: sourceURL)
      return
    }

    let diskImageVolume = diskImageVolume(containing: sourceURL)
    if diskImageVolume == nil {
      // 原件在「下载」等可写位置：移进废纸篓，避免用户下次又打开旧副本。
      try? FileManager.default.trashItem(at: sourceURL, resultingItemURL: nil)
    }
    DiagnosticLogger.shared.log(.info, .lifecycle, "Moved to Applications", context: ["from": sourceURL.path])
    relaunch(destination, detaching: diskImageVolume)
    #endif
  }

  // ============================================================
  // MARK: - 判断
  // ============================================================

  static func isInApplicationsFolder(_ url: URL) -> Bool {
    let path = url.resolvingSymlinksInPath().path
    let folders = ["/Applications/", NSHomeDirectory() + "/Applications/"]
    return folders.contains { path.hasPrefix($0) }
  }

  /// 被应用转移时，返回转移前的真实路径（例如 ~/Downloads/Rockshot.app 或 /Volumes/Rockshot/Rockshot.app）。
  private static func originalURL(for url: URL) -> URL {
    typealias IsTranslocated = @convention(c) (CFURL, UnsafeMutablePointer<Bool>, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Bool
    typealias OriginalPath = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?

    guard let handle = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
          let isSym = dlsym(handle, "SecTranslocateIsTranslocatedURL"),
          let origSym = dlsym(handle, "SecTranslocateCreateOriginalPathForURL") else { return url }

    let isTranslocated = unsafeBitCast(isSym, to: IsTranslocated.self)
    let createOriginal = unsafeBitCast(origSym, to: OriginalPath.self)

    var translocated = false
    guard isTranslocated(url as CFURL, &translocated, nil), translocated,
          let original = createOriginal(url as CFURL, nil)?.takeRetainedValue() else { return url }
    return (original as URL).standardizedFileURL
  }

  /// 原件在只读的安装盘里时，返回该卷的挂载点。
  private static func diskImageVolume(containing url: URL) -> URL? {
    guard url.path.hasPrefix("/Volumes/"),
          let values = try? url.resourceValues(forKeys: [.volumeURLKey, .volumeIsReadOnlyKey]),
          values.volumeIsReadOnly == true else { return nil }
    return values.volume
  }

  // ============================================================
  // MARK: - 界面
  // ============================================================

  private static func ask() -> Bool {
    // 菜单栏 app 启动时不在最前：先升成普通 app 并抢到前台，弹窗再置顶，避免压在 Finder 或其他窗口后面。
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    NSRunningApplication.current.activate(options: [.activateAllWindows])

    let alert = NSAlert()
    alert.messageText = L10n.RockshotSetup.installMoveTitle
    alert.informativeText = L10n.RockshotSetup.installMoveBody
    alert.addButton(withTitle: L10n.RockshotSetup.installMoveConfirm)
    alert.addButton(withTitle: L10n.RockshotSetup.installMoveLater)
    alert.showsSuppressionButton = true
    alert.suppressionButton?.title = L10n.RockshotSetup.installMoveDontAsk
    alert.layout()
    alert.window.level = .floating
    alert.window.center()

    let response = alert.runModal()
    if alert.suppressionButton?.state == .on {
      UserDefaults.standard.set(true, forKey: suppressKey)
    }
    NSApp.setActivationPolicy(.accessory)
    return response == .alertFirstButtonReturn
  }

  private static func showFailure(sourceURL: URL) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = L10n.RockshotSetup.installMoveFailedTitle
    alert.informativeText = L10n.RockshotSetup.installMoveFailedBody
    alert.addButton(withTitle: L10n.RockshotSetup.installMoveShowInFinder)
    alert.addButton(withTitle: L10n.Common.ok)
    if alert.runModal() == .alertFirstButtonReturn {
      NSWorkspace.shared.activateFileViewerSelecting([sourceURL])
      NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
    }
  }

  // ============================================================
  // MARK: - 安装与重开
  // ============================================================

  enum InstallError: LocalizedError {
    case copyFailed(String)
    var errorDescription: String? {
      switch self { case .copyFailed(let detail): return detail }
    }
  }

  private static func install(from source: URL, to destination: URL) throws {
    terminateOtherInstances(at: destination)

    let parent = destination.deletingLastPathComponent().path
    if FileManager.default.isWritableFile(atPath: parent) {
      if FileManager.default.fileExists(atPath: destination.path) {
        try FileManager.default.trashItem(at: destination, resultingItemURL: nil)
      }
      try run("/usr/bin/ditto", [source.path, destination.path])
    } else {
      // /Applications 不可写（标准用户）：交给 macOS 自己的管理员密码框。
      let script = "rm -rf \(shellQuote(destination.path)) && /usr/bin/ditto \(shellQuote(source.path)) \(shellQuote(destination.path))"
      let apple = "do shell script \"\(script.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"
      try run("/usr/bin/osascript", ["-e", apple])
    }

    let executable = destination.appendingPathComponent("Contents/MacOS").appendingPathComponent(
      Bundle.main.executableURL?.lastPathComponent ?? "Rockshot"
    )
    guard FileManager.default.isExecutableFile(atPath: executable.path) else {
      throw InstallError.copyFailed("Copied app is incomplete")
    }
  }

  /// 「应用程序」里的旧版正在运行时先请它退出，否则替换会失败、快捷键也会被它占着。
  private static func terminateOtherInstances(at destination: URL) {
    let me = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
      .filter { $0.processIdentifier != me }
    guard !others.isEmpty else { return }
    others.forEach { $0.terminate() }
    let deadline = Date().addingTimeInterval(4)
    while others.contains(where: { !$0.isTerminated }) && Date() < deadline {
      RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    others.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
  }

  /// 等本进程退出后打开新副本；原件在安装盘里时顺手推出安装盘。
  private static func relaunch(_ destination: URL, detaching volume: URL?) {
    let pid = ProcessInfo.processInfo.processIdentifier
    var script = "while /bin/kill -0 \(pid) >/dev/null 2>&1; do /bin/sleep 0.1; done; /usr/bin/open \(shellQuote(destination.path))"
    if let volume {
      script += "; /bin/sleep 1; /usr/bin/hdiutil detach \(shellQuote(volume.path)) -quiet || true"
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/bin/sh")
    process.arguments = ["-c", script]
    try? process.run()
    exit(0)
  }

  private static func run(_ tool: String, _ arguments: [String]) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    let errorPipe = Pipe()
    process.standardError = errorPipe
    process.standardOutput = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
      let detail = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
      throw InstallError.copyFailed("\(tool) exited \(process.terminationStatus): \(detail)")
    }
  }

  private static func shellQuote(_ value: String) -> String {
    "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
}
