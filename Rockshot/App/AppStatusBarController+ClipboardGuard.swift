//
//  AppStatusBarController+ClipboardGuard.swift
//  Rockshot
//
//  [INPUT]: AppStatusBarController；ClipboardMonitor；ClipboardLibraryPreferences；PreferencesWindowController
//  [OUTPUT]: makeClipboardGuardMenuItem 及菜单栏剪贴板暂停/模式切换动作
//  [POS]: 菜单栏「剪贴板收录控制」子菜单扩展，支持一键暂停、暂停 30 分钟、忽略下一次复制与切换收录模式，
//         独立成文件以保持 AppStatusBarController 改动最小化，避免并行分支冲突。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit

extension AppStatusBarController {
  func makeClipboardGuardMenuItem() -> NSMenuItem {
    let monitor = ClipboardMonitor.shared
    let title: String
    if monitor.isPaused {
      let badge = monitor.remainingPauseMinutes.map(L10n.ClipboardLibrary.guardPausedMinutes) ?? L10n.ClipboardLibrary.paused
      title = "\(L10n.ClipboardLibrary.guardMenuControlTitle)（\(badge)）"
    } else {
      title = L10n.ClipboardLibrary.guardMenuControlTitle
    }

    let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
    item.image = MenuBarItemImage.symbol(monitor.isPaused ? "pause.circle" : "slider.horizontal.3")
    item.isEnabled = true

    let submenu = NSMenu()
    submenu.autoenablesItems = false

    let toggleItem = NSMenuItem(
      title: monitor.isPaused ? L10n.ClipboardLibrary.resume : L10n.ClipboardLibrary.pause,
      action: #selector(toggleClipboardPauseFromMenuAction),
      keyEquivalent: ""
    )
    toggleItem.target = self
    toggleItem.isEnabled = true
    submenu.addItem(toggleItem)

    if !monitor.isPaused {
      let pause30Item = NSMenuItem(
        title: L10n.ClipboardLibrary.guardPause30m,
        action: #selector(pauseClipboard30mFromMenuAction),
        keyEquivalent: ""
      )
      pause30Item.target = self
      pause30Item.isEnabled = true
      submenu.addItem(pause30Item)
    }

    let ignoreNextItem = NSMenuItem(
      title: L10n.ClipboardLibrary.guardIgnoreNext,
      action: #selector(ignoreNextClipboardCopyFromMenuAction),
      keyEquivalent: ""
    )
    ignoreNextItem.target = self
    ignoreNextItem.isEnabled = true
    submenu.addItem(ignoreNextItem)

    submenu.addItem(.separator())

    let currentMode = ClipboardLibraryPreferences.captureMode()
    let modes: [(ClipboardCaptureMode, String)] = [
      (.all, L10n.ClipboardLibrary.guardModeAll),
      (.light, L10n.ClipboardLibrary.guardModeLight),
      (.collectOnly, L10n.ClipboardLibrary.guardModeCollectOnly),
    ]
    for (mode, label) in modes {
      let modeItem = NSMenuItem(
        title: label,
        action: #selector(selectClipboardCaptureModeFromMenuAction(_:)),
        keyEquivalent: ""
      )
      modeItem.target = self
      modeItem.representedObject = mode.rawValue
      modeItem.state = (currentMode == mode) ? .on : .off
      modeItem.isEnabled = true
      submenu.addItem(modeItem)
    }

    submenu.addItem(.separator())

    let settingsItem = NSMenuItem(
      title: L10n.ClipboardLibrary.settings,
      action: #selector(openClipboardSettingsFromMenuAction),
      keyEquivalent: ""
    )
    settingsItem.target = self
    settingsItem.isEnabled = true
    submenu.addItem(settingsItem)

    item.submenu = submenu
    return item
  }

  @objc private func toggleClipboardPauseFromMenuAction() {
    if ClipboardMonitor.shared.isPaused {
      ClipboardMonitor.shared.resume()
    } else {
      ClipboardMonitor.shared.isPaused = true
    }
  }

  @objc private func pauseClipboard30mFromMenuAction() {
    ClipboardMonitor.shared.pause(for: ClipboardMonitor.timedPauseInterval)
  }

  @objc private func ignoreNextClipboardCopyFromMenuAction() {
    ClipboardMonitor.shared.ignoreNextCopy()
  }

  @objc private func selectClipboardCaptureModeFromMenuAction(_ sender: NSMenuItem) {
    guard let raw = sender.representedObject as? String,
          let mode = ClipboardCaptureMode(rawValue: raw)
    else { return }
    ClipboardLibraryPreferences.setCaptureMode(mode)
  }

  @objc private func openClipboardSettingsFromMenuAction() {
    PreferencesWindowController.shared.show(tab: .clipboard)
  }
}
