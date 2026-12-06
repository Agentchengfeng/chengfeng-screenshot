//
//  PreferencesUpdateStatus.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 UpdaterManager（Sparkle）的静默检查与委托回调
 * [OUTPUT]: 对外提供 PreferencesUpdateStatus（检查状态、最新版本号）
 * [POS]: 设置窗口的「在线更新」状态源。UpdaterManager 的委托回调写入它；
 *        侧栏「关于」小点和关于页的状态行读取它。安装仍由 Sparkle 自己的窗口完成。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Combine
import Foundation
import Sparkle

@MainActor
final class PreferencesUpdateStatus: ObservableObject {
  static let shared = PreferencesUpdateStatus()

  enum State: Equatable {
    case idle
    case checking
    case upToDate
    case available(version: String)
    case failed
  }

  @Published private(set) var state: State = .idle
  @Published private(set) var checkedAt: Date?

  var hasUpdate: Bool {
    if case .available = state { return true }
    return false
  }

  /// 成峰截图：不启动 Sparkle，所以不做任何在线检查。
  private static let updatesDisabled = true

  /// 静默检查的最短间隔。打开关于页时用它避免每次都请求 appcast。
  private static let silentInterval: TimeInterval = 60 * 30

  /// 后台查 appcast，不弹 Sparkle 窗口。结果经 UpdaterManager 的委托回调写回。
  func checkSilentlyIfStale() {
    // 成峰截图：自动更新关掉了，不查 appcast。
    if Self.updatesDisabled { return }
    if state == .checking { return }
    if let checkedAt, Date().timeIntervalSince(checkedAt) < Self.silentInterval { return }
    state = .checking
    UpdaterManager.shared.updater.checkForUpdateInformation()
  }

  /// 用户点「检查更新」：交给 Sparkle 的标准界面，它会显示结果并负责下载安装。
  func checkInteractively() {
    UpdaterManager.shared.checkForUpdates()
  }

  // MARK: - UpdaterManager 回调

  func didFind(version: String) {
    state = .available(version: version)
    checkedAt = Date()
  }

  func didNotFind(isError: Bool) {
    state = isError ? .failed : .upToDate
    checkedAt = Date()
  }
}
