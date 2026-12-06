//
//  SystemSymbolicHotKeys.swift
//  Rockshot
//
//  [INPUT]: CoreGraphics 私有符号 CGSSetSymbolicHotKeyEnabled / CGSIsSymbolicHotKeyEnabled（dlsym 取得）；
//           CFPreferences 域 com.apple.symbolichotkeys；SystemAdministration 的 activateSettings 工具
//  [OUTPUT]: SystemSymbolicHotKeys（读写 macOS 自带截图快捷键 28/29/30/31/184 的开关）
//  [POS]: SystemScreenshotShortcutManager 的底层桥。只做“开/关某个系统快捷键”，不判断冲突。
//         运行时开关立刻生效；写回偏好让系统设置的勾选框同步，并在注销后保持。
//         私有符号缺失时 setEnabled 返回 false，调用方回落到“打开系统设置”。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

nonisolated enum SystemSymbolicHotKeys {

  // ============================================================
  // MARK: - 截图快捷键默认值（偏好里缺条目时用来补全）
  // ============================================================

  /// parameters = (字符码, 虚拟键码, 修饰键位)。⌘⇧ = 0x120000，⌃⌘⇧ = 0x160000。
  static let screenshotDefaults: [Int: [Int]] = [
    28: [51, 20, 0x120000],  // ⌘⇧3 整屏存文件
    29: [51, 20, 0x160000],  // ⌃⌘⇧3 整屏拷贝
    30: [52, 21, 0x120000],  // ⌘⇧4 选区存文件
    31: [52, 21, 0x160000],  // ⌃⌘⇧4 选区拷贝
    184: [53, 23, 0x120000],  // ⌘⇧5
  ]

  static let screenshotIDs: [Int] = [28, 29, 30, 31, 184]

  private static let domain = "com.apple.symbolichotkeys" as CFString
  private static let key = "AppleSymbolicHotKeys" as CFString
  private static let activateSettingsPath =
    "/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

  // ============================================================
  // MARK: - 私有符号
  // ============================================================

  private typealias SetFn = @convention(c) (Int32, Bool) -> Int32
  private typealias GetFn = @convention(c) (Int32) -> Bool

  private static let handle = dlopen(
    "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_NOW
  )

  private static let setFn: SetFn? = {
    guard let handle, let symbol = dlsym(handle, "CGSSetSymbolicHotKeyEnabled") else { return nil }
    return unsafeBitCast(symbol, to: SetFn.self)
  }()

  private static let getFn: GetFn? = {
    guard let handle, let symbol = dlsym(handle, "CGSIsSymbolicHotKeyEnabled") else { return nil }
    return unsafeBitCast(symbol, to: GetFn.self)
  }()

  /// 本机能否一键开关系统快捷键。
  static var isAvailable: Bool { setFn != nil && getFn != nil }

  // ============================================================
  // MARK: - 读
  // ============================================================

  /// 窗口服务器当前的实际状态；读不到时返回 nil。
  static func isEnabled(_ id: Int) -> Bool? {
    getFn?(Int32(id))
  }

  /// 仍在生效的系统截图快捷键 ID。
  static func enabledScreenshotIDs() -> [Int] {
    screenshotIDs.filter { isEnabled($0) == true }
  }

  // ============================================================
  // MARK: - 写
  // ============================================================

  /// 开关一组系统快捷键：先改运行时，再写回偏好并通知系统设置刷新。
  /// 任一 ID 运行时开关失败即返回 false。
  @discardableResult
  static func setEnabled(_ enabled: Bool, ids: [Int]) -> Bool {
    guard let setFn else { return false }

    var allApplied = true
    for id in ids where setFn(Int32(id), enabled) != 0 {
      allApplied = false
    }

    persist(enabled, ids: ids)
    reloadSettings()

    return allApplied && ids.allSatisfy { isEnabled($0) == enabled }
  }

  /// 写回 com.apple.symbolichotkeys。保留用户自定义过的键位，只改 enabled。
  private static func persist(_ enabled: Bool, ids: [Int]) {
    var hotkeys = (CFPreferencesCopyAppValue(key, domain) as? [String: Any]) ?? [:]
    for id in ids {
      var entry = (hotkeys[String(id)] as? [String: Any]) ?? [:]
      if entry["value"] == nil, let params = screenshotDefaults[id] {
        entry["value"] = ["parameters": params, "type": "standard"]
      }
      entry["enabled"] = enabled
      hotkeys[String(id)] = entry
    }
    CFPreferencesSetAppValue(key, hotkeys as CFDictionary, domain)
    CFPreferencesAppSynchronize(domain)
  }

  /// 让系统设置立刻读到新值；工具不存在时静默跳过（运行时开关已生效）。
  private static func reloadSettings() {
    guard FileManager.default.isExecutableFile(atPath: activateSettingsPath) else { return }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: activateSettingsPath)
    process.arguments = ["-u"]
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try? process.run()
  }
}
