//
//  PreferencesClipboardSettingsView.swift
//  Rockshot
//
//  [INPUT]: PreferencesKeys.clipboardLibrary*（@AppStorage）；ClipboardLibraryPreferences（排除列表）；
//           ClipLibraryStore（占用统计、清空）；ClipboardMonitor.readAccess + ClipboardAccess（读取授权）；SettingRow
//  [OUTPUT]: ClipboardSettingsView（偏好设置 ▸ 剪贴板）
//  [POS]: 剪贴板历史的设置页，与 HistorySettingsView 并列；路由见 PreferencesView。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ClipboardSettingsView: View {
  @AppStorage(PreferencesKeys.clipboardLibraryEnabled) private var enabled = true
  @AppStorage(PreferencesKeys.clipboardLibraryMaxCount) private var maxCount = ClipboardLibraryPreferences.defaultMaxCount
  @AppStorage(PreferencesKeys.clipboardLibraryRetentionDays) private var retentionDays = ClipboardLibraryPreferences.defaultRetentionDays
  @AppStorage(PreferencesKeys.clipboardLibraryPasteOnSelect) private var pasteOnSelect = true
  @AppStorage(PreferencesKeys.clipboardLibraryRecognizeImageText) private var recognizeText = true
  @AppStorage(PreferencesKeys.clipboardLibraryIncludeCaptures) private var includeCaptures = true

  @State private var excluded: [String] = ClipboardLibraryPreferences.excludedBundleIDs()
  @State private var excludedAppNames: [String: String] = [:]
  @State private var storageText = L10n.PreferencesGeneral.calculating
  @State private var confirmClear = false
  @ObservedObject private var monitor = ClipboardMonitor.shared

  private static let countOptions = [200, 500, 1000, 2000, 5000, 0]
  private static let dayOptions = [7, 30, 90, 365, 0]

  var body: some View {
    form
      .onAppear { monitor.refreshReadAccess() }
      .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
        monitor.refreshReadAccess()
      }
  }

  private var form: some View {
    PrefForm {
      PrefSection {
        SettingRow(title: L10n.ClipboardLibrary.prefsEnable, description: L10n.ClipboardLibrary.prefsEnableHint) {
          Toggle("", isOn: $enabled).labelsHidden()
        }
        SettingRow(title: L10n.RockshotSetup.nameClipboard, description: L10n.RockshotSetup.clipboardHint) {
          if monitor.readAccess.canCapture {
            Label(L10n.RockshotSetup.prefsAccessAllowed, systemImage: "checkmark.circle.fill")
              .foregroundStyle(.green)
          } else {
            Button(L10n.RockshotSetup.bannerAction) { ClipboardAccess.requestOrOpenSettings() }
          }
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsShortcut, description: L10n.ClipboardLibrary.openActionDescription) {
          Text(KeyboardShortcutManager.shared.shortcut(for: .clipboard)?.displayString ?? "—")
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsPasteOnSelect, description: L10n.ClipboardLibrary.prefsPasteOnSelectHint) {
          Toggle("", isOn: $pasteOnSelect).labelsHidden()
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsOCR, description: L10n.ClipboardLibrary.prefsOCRHint) {
          Toggle("", isOn: $recognizeText).labelsHidden()
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsIncludeCaptures, description: L10n.ClipboardLibrary.openActionDescription) {
          Toggle("", isOn: $includeCaptures).labelsHidden()
        }
      }

      PrefSection {
        SettingRow(title: L10n.ClipboardLibrary.prefsMaxCount, description: nil) {
          Picker("", selection: $maxCount) {
            ForEach(Self.countOptions, id: \.self) { value in
              Text(value == 0 ? L10n.ClipboardLibrary.prefsUnlimited : L10n.ClipboardLibrary.itemCount(value)).tag(value)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .fixedSize()
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsRetention, description: nil) {
          Picker("", selection: $retentionDays) {
            ForEach(Self.dayOptions, id: \.self) { value in
              Text(value == 0 ? L10n.ClipboardLibrary.prefsForever : L10n.ClipboardLibrary.prefsDays(value)).tag(value)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .fixedSize()
        }
        SettingRow(title: L10n.ClipboardLibrary.prefsStorage, description: nil) {
          HStack(spacing: 10) {
            Text(storageText).foregroundStyle(.secondary).monospacedDigit()
            Button(L10n.ClipboardLibrary.clearHistory) { confirmClear = true }
          }
        }
      }

      PrefSection(L10n.ClipboardLibrary.prefsExcluded) {
        Text(L10n.ClipboardLibrary.prefsExcludedHint)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
        ForEach(excluded, id: \.self) { bundleID in
          HStack(spacing: 8) {
            ClipAppIcon(bundleID: bundleID, size: 18)
            Text(excludedAppNames[bundleID] ?? bundleID)
            Text(bundleID).font(.system(size: 10)).foregroundStyle(.tertiary)
            Spacer()
            Button(L10n.ClipboardLibrary.prefsRemove) { remove(bundleID) }
              .controlSize(.small)
          }
        }
        Button(L10n.ClipboardLibrary.prefsAddApp, action: addApp)
      }
    }
    .task(id: excluded) {
      await refreshExcludedAppNames()
    }
    .onAppear(perform: refreshStorage)
    .onChange(of: maxCount) { _ in ClipLibraryStore.shared.enforceMaxCount(); refreshStorage() }
    .onChange(of: retentionDays) { _ in ClipLibraryStore.shared.sweep(); refreshStorage() }
    .alert(L10n.ClipboardLibrary.clearConfirmTitle, isPresented: $confirmClear) {
      Button(L10n.ClipboardLibrary.clearConfirm, role: .destructive) {
        ClipLibraryStore.shared.clearAll(keepFavorites: true)
        refreshStorage()
      }
      Button(L10n.ClipboardLibrary.cancel, role: .cancel) {}
    } message: {
      Text(L10n.ClipboardLibrary.clearConfirmMessage)
    }
  }

  private func refreshExcludedAppNames() async {
    let missing = excluded.filter { excludedAppNames[$0] == nil }
    guard !missing.isEmpty else { return }
    let resolved = await Task.detached(priority: .utility) {
      var names: [String: String] = [:]
      for bundleID in missing {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
          names[bundleID] = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        } else {
          names[bundleID] = bundleID
        }
      }
      return names
    }.value
    excludedAppNames.merge(resolved) { _, new in new }
  }

  private func remove(_ bundleID: String) {
    excluded.removeAll { $0 == bundleID }
    ClipboardLibraryPreferences.setExcludedBundleIDs(excluded)
  }

  private func addApp() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    guard panel.runModal() == .OK else { return }
    let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
    excluded.append(contentsOf: ids.filter { !excluded.contains($0) })
    ClipboardLibraryPreferences.setExcludedBundleIDs(excluded)
  }

  private func refreshStorage() {
    let payloads = ClipLibraryStore.shared.payloads
    DispatchQueue.global(qos: .utility).async {
      let bytes = payloads.diskUsageBytes()
      let text = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
      DispatchQueue.main.async { storageText = text }
    }
  }
}
