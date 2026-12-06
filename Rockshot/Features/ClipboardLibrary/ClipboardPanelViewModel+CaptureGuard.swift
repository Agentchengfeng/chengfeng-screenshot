//
//  ClipboardPanelViewModel+CaptureGuard.swift
//  Rockshot
//
//  [INPUT]: ClipboardPanelViewModel（store / monitor / isConfirmingClearImages）；
//           ClipboardLibraryPreferences；AppToastManager
//  [OUTPUT]: 视图模型扩展：来源应用就地拉黑/仅屏蔽图片、收录模式切换、定时暂停 30 分钟、忽略下一次复制、仅清理复制图片
//  [POS]: 面板到剪贴板准入守卫的意图转发层，供右键菜单与面板齿轮菜单共用。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

extension ClipboardPanelViewModel {
  struct ManageableSourceApp {
    let bundleID: String
    let appName: String
  }

  /// 非本应用来源的剪贴记录支持就地配置收录规则。
  func manageableSourceApp(of item: ClipFeedItem) -> ManageableSourceApp? {
    guard case .clip(let record) = item,
          let bundleID = record.sourceAppBundleID,
          !bundleID.isEmpty,
          bundleID != Bundle.main.bundleIdentifier
    else { return nil }
    let name = (record.sourceAppName?.isEmpty == false) ? record.sourceAppName! : bundleID
    return ManageableSourceApp(bundleID: bundleID, appName: name)
  }

  func isSourceAppExcluded(_ bundleID: String) -> Bool {
    ClipboardLibraryPreferences.excludedBundleIDs().contains(bundleID)
  }

  func isSourceAppImageExcluded(_ bundleID: String) -> Bool {
    ClipboardLibraryPreferences.imageExcludedBundleIDs().contains(bundleID)
  }

  func toggleSourceAppExcluded(_ source: ManageableSourceApp) {
    ClipboardLibraryPreferences.toggleExcludedApp(source.bundleID)
    let excluded = isSourceAppExcluded(source.bundleID)
    AppToastManager.shared.show(
      message: excluded
        ? L10n.ClipboardLibrary.guardIgnoreAllFromApp(source.appName)
        : L10n.ClipboardLibrary.guardAllowAllFromApp(source.appName),
      style: .info,
      duration: 1.8,
      variant: .compact
    )
  }

  func toggleSourceAppImageExcluded(_ source: ManageableSourceApp) {
    ClipboardLibraryPreferences.toggleImageExcludedApp(source.bundleID)
    let excluded = isSourceAppImageExcluded(source.bundleID)
    AppToastManager.shared.show(
      message: excluded
        ? L10n.ClipboardLibrary.guardIgnoreImagesFromApp(source.appName)
        : L10n.ClipboardLibrary.guardAllowImagesFromApp(source.appName),
      style: .info,
      duration: 1.8,
      variant: .compact
    )
  }

  func pauseFor30Minutes() {
    monitor.pause(for: ClipboardMonitor.timedPauseInterval)
  }

  func ignoreNextCopy() {
    monitor.ignoreNextCopy()
  }

  func requestClearImages() {
    isConfirmingClearImages = true
  }

  func clearCopiedImages() {
    store.clearImageClips(keepFavorites: true)
    isConfirmingClearImages = false
  }
}
