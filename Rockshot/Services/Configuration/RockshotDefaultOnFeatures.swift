//
//  RockshotDefaultOnFeatures.swift
//  Rockshot
//
//  [INPUT]: PreferencesKeys（onboardingCompleted、recommendedDefaultsProfileVersion、cliEnabled）；
//           LoginItemManager（SMAppService）；CLIToolInstaller；AppInstallLocationService.isInApplicationsFolder
//  [OUTPUT]: RockshotDefaultOnFeatures（开机启动与 rockshot 命令的“默认开启”一次性落地）
//  [POS]: AppCoordinator 启动序列调用，位于 RockshotRecommendedDefaults 之后。
//         两项都不是 UserDefaults 值，register(defaults:) 管不到，所以由这里在合适的时机真正执行一次。
//         规则：
//         - 开机启动：只给新装用户。老用户的 SMAppService 状态分不清“没开过”和“手动关掉”，一律不动。
//           已有 config.toml 视为老数据，按文件里的 start_at_login 走。
//           不在「应用程序」里时只记下待办，移入后的那次启动再注册（注册的是当时的 app 路径）。
//         - rockshot 命令：新老用户都链到 ~/.local/bin 一次。cliEnabled 被显式关掉、或在设置里卸载过
//           （cli.linkOptOut）时不装。只装一次，之后用户删掉链接也不再补。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

@MainActor
enum RockshotDefaultOnFeatures {

  // ============================================================
  // MARK: - 键
  // ============================================================

  enum Keys {
    /// 新装时写 true；注册开机启动后清掉。
    static let loginItemPending = "defaults.defaultOn.loginItemPending"
    /// rockshot 命令的默认安装已决定过（装了或决定不装）。
    static let cliLinkApplied = "defaults.defaultOn.cliLinkApplied"
    /// 用户在设置里卸载过 rockshot 命令。
    static let cliLinkOptOut = "cli.linkOptOut"
  }

  // ============================================================
  // MARK: - 纯决策（可测）
  // ============================================================

  /// 新装 = 引导从没完成过，推荐默认值也从没落过地。须在 RockshotRecommendedDefaults.bootstrap 之前判断。
  static func isFreshInstall(_ defaults: UserDefaults) -> Bool {
    defaults.object(forKey: PreferencesKeys.onboardingCompleted) == nil
      && defaults.integer(forKey: PreferencesKeys.recommendedDefaultsProfileVersion) == 0
  }

  nonisolated enum CLIDecision: Equatable {
    /// 装链接并记为已决定。
    case install
    /// 不装，记为已决定。
    case skip
    /// 这次不决定（app 还在安装盘或转移路径里），下次启动再看。
    case later
  }

  nonisolated static func cliDecision(
    alreadyApplied: Bool,
    cliExplicitlyOff: Bool,
    optedOut: Bool,
    isTemporaryLocation: Bool,
    state: CLIToolInstaller.State
  ) -> CLIDecision {
    if alreadyApplied { return .skip }
    if cliExplicitlyOff || optedOut { return .skip }
    if isTemporaryLocation { return .later }
    return state == .notInstalled ? .install : .skip
  }

  // ============================================================
  // MARK: - 启动入口
  // ============================================================

  /// 新装时记下“待注册开机启动”。在读取 config.toml 与 bootstrap 之前调用。
  static func noteFreshInstall(hasUserConfigFile: Bool, defaults: UserDefaults = .standard) {
    guard isFreshInstall(defaults), !hasUserConfigFile else { return }
    defaults.set(true, forKey: Keys.loginItemPending)
  }

  static func applyIfNeeded(defaults: UserDefaults = .standard) {
    applyLoginItemIfNeeded(defaults: defaults)
    applyCLILinkIfNeeded(defaults: defaults)
  }

  private static func applyLoginItemIfNeeded(defaults: UserDefaults) {
    guard defaults.bool(forKey: Keys.loginItemPending) else { return }
    guard AppInstallLocationService.isInApplicationsFolder(Bundle.main.bundleURL) else { return }
    defaults.removeObject(forKey: Keys.loginItemPending)
    guard !LoginItemManager.isEnabled else { return }
    LoginItemManager.setEnabled(true)
  }

  private static func applyCLILinkIfNeeded(defaults: UserDefaults) {
    let decision = cliDecision(
      alreadyApplied: defaults.bool(forKey: Keys.cliLinkApplied),
      cliExplicitlyOff: defaults.object(forKey: PreferencesKeys.cliEnabled) as? Bool == false,
      optedOut: defaults.bool(forKey: Keys.cliLinkOptOut),
      isTemporaryLocation: CLIToolInstaller.isTemporaryLocation(Bundle.main.bundleURL),
      state: CLIToolInstaller.currentState()
    )
    switch decision {
    case .later:
      return
    case .skip:
      defaults.set(true, forKey: Keys.cliLinkApplied)
    case .install:
      defaults.set(true, forKey: Keys.cliLinkApplied)
      Task {
        do {
          try await CLIToolInstaller.install()
        } catch {
          DiagnosticLogger.shared.logError(.cli, error, "Default rockshot command link failed")
        }
      }
    }
  }
}
