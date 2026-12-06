//
//  PathShotService.swift
//  Rockshot（成峰截图）
//
//  路径截图：截图存成文件，剪贴板里只放路径文字，方便贴给终端里的 Agent。
//  - 框选：内置自动化「路径截图」（AutomationPreset.pathShot），默认快捷键 ⌃⌥⇧A，
//    也在菜单栏 ▸ 自动化 里。URL：cfshot://path/area
//  - 不出声截主屏：cfshot://path/full（给 Agent、脚本用）。走 HeadlessCaptureService：
//    没有选区、没有快门声、不弹预览、不进历史。
//  文件存 ~/Pictures/截图/年-月-日_时-分-秒.png，和原来的「路径截图」应用同一个目录、同一种文件名。
//

import AppKit
import Carbon.HIToolbox

@MainActor
enum PathShotService {
  /// 和原「路径截图」应用同一个目录。
  static var folderURL: URL {
    FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Pictures", isDirectory: true)
      .appendingPathComponent("截图", isDirectory: true)
  }

  /// ⌃⌥⇧A。原「路径截图」占着 ⌥⇧A，用户试过说好再挪过来。
  static let defaultHotkey = ShortcutConfig(
    keyCode: UInt32(kVK_ANSI_A),
    modifiers: UInt32(controlKey | optionKey | shiftKey)
  )

  /// 年-月-日_时-分-秒（CaptureOutputNaming 的 {datetime}）。
  static let nameTemplate = "{datetime}"

  /// 「复制文本」步骤的模板：只放存好的文件路径。
  static let pathTemplate = "{saved.path}"

  /// 建好目录，登记给「存到文件夹」步骤用。
  static func registeredFolder() -> (ref: AutomationFolderRef, path: String) {
    let url = folderURL
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    let id = AutomationFolderAccessStore.shared.register(url)
    return (.bookmark(id), url.standardizedFileURL.path)
  }

  // MARK: - 框选

  /// 跑内置自动化「路径截图」：框选 → 存文件 → 剪贴板放路径。
  static func captureArea() {
    guard let automation = AutomationStore.shared.automations.first(where: {
      $0.presetID == AutomationPreset.pathShot.rawValue
    }) else {
      DiagnosticLogger.shared.log(.warning, .capture, "Path shot automation missing")
      AppToastManager.shared.show(
        message: "没找到「路径截图」自动化：到 设置 → 自动化 → 模板库 加回来",
        style: .warning
      )
      return
    }
    Task { @MainActor in
      _ = await AutomationLauncher.shared.launch(.id(automation.id), invocation: .menuBar)
    }
  }

  // MARK: - 不出声截主屏

  /// 截主屏，存进 ~/Pictures/截图，剪贴板放路径。不出声、不弹预览。
  static func captureMainDisplaySilently() {
    Task { @MainActor in
      do {
        let result = try await HeadlessCaptureService.shared.capture(
          HeadlessCaptureRequest(target: .screen(.main))
        )
        guard let staged = result.files.first?.url else {
          throw HeadlessCaptureError.captureFailed("No file was captured")
        }
        let saved = try moveIntoFolder(staged)
        _ = ClipboardHelper.copyText(saved.path)
        DiagnosticLogger.shared.log(.info, .capture, "Path shot full screen saved", context: ["path": saved.path])
      } catch {
        DiagnosticLogger.shared.log(
          .warning,
          .capture,
          "Path shot full screen failed",
          context: ["error": String(describing: error)]
        )
        AppToastManager.shared.show(message: "路径截图（整屏）没截成：\(error)", style: .warning)
      }
    }
  }

  /// 挪进截图目录，名字照原「路径截图」：年-月-日_时-分-秒.png，重名加 _2、_3。
  static func moveIntoFolder(_ staged: URL, date: Date = Date()) throws -> URL {
    let folder = folderURL
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let base = timestamp(date)
    let ext = staged.pathExtension.isEmpty ? "png" : staged.pathExtension
    var target = folder.appendingPathComponent("\(base).\(ext)")
    var index = 2
    while FileManager.default.fileExists(atPath: target.path) {
      target = folder.appendingPathComponent("\(base)_\(index).\(ext)")
      index += 1
    }
    try FileManager.default.moveItem(at: staged, to: target)
    return target
  }

  static func timestamp(_ date: Date) -> String {
    let formatter = DateFormatter()
    formatter.calendar = Calendar(identifier: .gregorian)
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    return formatter.string(from: date)
  }
}
