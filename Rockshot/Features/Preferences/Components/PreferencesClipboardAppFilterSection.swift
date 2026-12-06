//
//  PreferencesClipboardAppFilterSection.swift
//  Rockshot
//
//  [INPUT]: PreferencesKeys.clipboardLibraryAppFilterMode（@AppStorage）；ClipboardLibraryPreferences（黑白名单与仅屏蔽图片应用列表）；
//           ClipAppIcon；PreferencesFlowLayout；PrefSection；SettingRow
//  [OUTPUT]: PreferencesClipboardAppFilterSection（偏好设置 ▸ 剪贴板 ▸ 来源应用规则区块）
//  [POS]: 从 PreferencesClipboardSettingsView 拆出的应用黑白名单与「仅不收录图片」管理组件，保持单文件精简。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PreferencesClipboardAppFilterSection: View {
  @AppStorage(PreferencesKeys.clipboardLibraryAppFilterMode)
  private var filterModeRaw = ClipboardAppFilterMode.exclude.rawValue

  @State private var excluded: [String] = ClipboardLibraryPreferences.excludedBundleIDs()
  @State private var allowed: [String] = ClipboardLibraryPreferences.allowedBundleIDs()
  @State private var imageExcluded: [String] = ClipboardLibraryPreferences.imageExcludedBundleIDs()
  @State private var appNames: [String: String] = [:]
  @State private var installedSuggestions: [String] = []

  private var filterMode: ClipboardAppFilterMode {
    ClipboardAppFilterMode(rawValue: filterModeRaw) ?? .exclude
  }

  private var activeList: [String] {
    filterMode == .exclude ? excluded : allowed
  }

  var body: some View {
    Group {
      PrefSection(L10n.ClipboardLibrary.guardSectionApps) {
        SettingRow(title: L10n.ClipboardLibrary.guardAppFilterMode, description: nil) {
          Picker("", selection: $filterModeRaw) {
            Text(L10n.ClipboardLibrary.guardAppFilterExclude).tag(ClipboardAppFilterMode.exclude.rawValue)
            Text(L10n.ClipboardLibrary.guardAppFilterInclude).tag(ClipboardAppFilterMode.include.rawValue)
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .fixedSize()
        }

        Text(filterMode == .exclude ? L10n.ClipboardLibrary.prefsExcludedHint : L10n.ClipboardLibrary.guardAllowedHint)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)

        ForEach(activeList, id: \.self) { bundleID in
          appRow(bundleID: bundleID) {
            removeFromActiveList(bundleID)
          }
        }

        Button(L10n.ClipboardLibrary.prefsAddApp) {
          pickApps { ids in
            if filterMode == .exclude {
              excluded.append(contentsOf: ids.filter { !excluded.contains($0) })
              ClipboardLibraryPreferences.setExcludedBundleIDs(excluded)
            } else {
              allowed.append(contentsOf: ids.filter { !allowed.contains($0) })
              ClipboardLibraryPreferences.setAllowedBundleIDs(allowed)
            }
          }
        }
      }

      PrefSection(L10n.ClipboardLibrary.guardImageExcludedTitle) {
        Text(L10n.ClipboardLibrary.guardImageExcludedHint)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)

        let unaddedSuggestions = installedSuggestions.filter { !imageExcluded.contains($0) }
        if !unaddedSuggestions.isEmpty {
          VStack(alignment: .leading, spacing: 6) {
            Text(L10n.ClipboardLibrary.guardQuickAddSuggestions)
              .font(.system(size: 11, weight: .medium))
              .foregroundStyle(.secondary)
            PreferencesFlowLayout(horizontalSpacing: 6, verticalSpacing: 6, alignment: .leading) {
              ForEach(unaddedSuggestions, id: \.self) { bundleID in
                Button {
                  imageExcluded.append(bundleID)
                  ClipboardLibraryPreferences.setImageExcludedBundleIDs(imageExcluded)
                } label: {
                  HStack(spacing: 5) {
                    ClipAppIcon(bundleID: bundleID, size: 14)
                    Text("+ \(appNames[bundleID] ?? bundleID)")
                      .font(.system(size: 11.5, weight: .medium))
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 4)
                  .background(Color.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
              }
            }
          }
        }

        ForEach(imageExcluded, id: \.self) { bundleID in
          appRow(bundleID: bundleID) {
            imageExcluded.removeAll { $0 == bundleID }
            ClipboardLibraryPreferences.setImageExcludedBundleIDs(imageExcluded)
          }
        }

        Button(L10n.ClipboardLibrary.prefsAddApp) {
          pickApps { ids in
            imageExcluded.append(contentsOf: ids.filter { !imageExcluded.contains($0) })
            ClipboardLibraryPreferences.setImageExcludedBundleIDs(imageExcluded)
          }
        }
      }
    }
    .onAppear { reloadListsFromPreferences() }
    .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
      reloadListsFromPreferences()
    }
    .task(id: excluded + allowed + imageExcluded) {
      await resolveAppMetadata()
    }
  }

  private func appRow(bundleID: String, onRemove: @escaping () -> Void) -> some View {
    HStack(spacing: 8) {
      ClipAppIcon(bundleID: bundleID, size: 18)
      Text(appNames[bundleID] ?? bundleID)
      Text(bundleID).font(.system(size: 10)).foregroundStyle(.tertiary)
      Spacer()
      Button(L10n.ClipboardLibrary.prefsRemove, action: onRemove)
        .controlSize(.small)
    }
  }

  private func reloadListsFromPreferences() {
    let nextExcluded = ClipboardLibraryPreferences.excludedBundleIDs()
    if nextExcluded != excluded { excluded = nextExcluded }
    let nextAllowed = ClipboardLibraryPreferences.allowedBundleIDs()
    if nextAllowed != allowed { allowed = nextAllowed }
    let nextImageExcluded = ClipboardLibraryPreferences.imageExcludedBundleIDs()
    if nextImageExcluded != imageExcluded { imageExcluded = nextImageExcluded }
  }

  private func removeFromActiveList(_ bundleID: String) {
    if filterMode == .exclude {
      excluded.removeAll { $0 == bundleID }
      ClipboardLibraryPreferences.setExcludedBundleIDs(excluded)
    } else {
      allowed.removeAll { $0 == bundleID }
      ClipboardLibraryPreferences.setAllowedBundleIDs(allowed)
    }
  }

  private func pickApps(onSelected: ([String]) -> Void) {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.application]
    panel.allowsMultipleSelection = true
    panel.directoryURL = URL(fileURLWithPath: "/Applications")
    guard panel.runModal() == .OK else { return }
    let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
    onSelected(ids)
  }

  private func resolveAppMetadata() async {
    let candidates = Set(excluded + allowed + imageExcluded + ClipboardLibraryPreferences.suggestedImageNoisyBundleIDs)
    let missing = candidates.filter { appNames[$0] == nil }
    guard !missing.isEmpty || installedSuggestions.isEmpty else { return }

    let (resolvedNames, installed) = await Task.detached(priority: .utility) {
      var names: [String: String] = [:]
      for bundleID in missing {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
          names[bundleID] = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "")
        } else {
          names[bundleID] = bundleID
        }
      }
      let installedNoisy = ClipboardLibraryPreferences.suggestedImageNoisyBundleIDs.filter {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil
      }
      return (names, installedNoisy)
    }.value

    appNames.merge(resolvedNames) { _, new in new }
    installedSuggestions = installed
  }
}
