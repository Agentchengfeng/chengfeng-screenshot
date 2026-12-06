//
//  PreferencesAdvancedSettingsView.swift
//  Rockshot
//
//  Advanced preferences for portable app configuration and diagnostics.
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AdvancedSettingsView: View {
  @AppStorage(PreferencesKeys.diagnosticsEnabled) private var diagnosticsEnabled = true
  @AppStorage(PreferencesKeys.diagnosticsRetentionDays) private var diagnosticsRetentionDays = LogCleanupScheduler.defaultRetentionDays
  @AppStorage(PreferencesKeys.urlSchemeEnabled) private var urlSchemeEnabled = true
  @AppStorage(PreferencesKeys.urlSchemeCleanShotCompatEnabled) private var cleanShotCompatEnabled = true
  @AppStorage(PreferencesKeys.urlSchemeAllowFilePath) private var allowURLFilePath = false
  @State private var isCleanShotCheatsheetExpanded = false
  @State private var copiedCheatsheetURL: String?

  @State private var needsConfigAccess = RockshotConfigurationService.shared.needsUserSelectedConfigAccess
  @State private var isRestoreConfirmationPresented = false
  @State private var isConfigSyncConfirmationPresented = false
  @State private var pendingConfigSyncURL: URL?
  @State private var pendingConfigSyncSignature: String?
  @State private var logSizeText = L10n.PreferencesAdvanced.calculating
  @ObservedObject private var configSyncCoordinator = RockshotConfigurationSyncCoordinator.shared

  private let service = RockshotConfigurationService.shared
  private let tomlContentType = UTType(filenameExtension: "toml") ?? .plainText

  private var canUseBackupActions: Bool {
    !needsConfigAccess
  }

  var body: some View {
    PrefForm {
      PrefSection(L10n.PreferencesAdvanced.backupSection) {
        if needsConfigAccess {
          AdvancedConfigAccessWarningRow {
            grantConfigAccess(openAfterGrant: false)
          }
        }

        SettingRow(
          title: L10n.PreferencesAdvanced.importTitle,
          description: L10n.PreferencesAdvanced.importDescription
        ) {
          Button(L10n.PreferencesAdvanced.importButton) {
            importConfig()
          }
          .buttonStyle(.borderedProminent)
          .controlSize(.regular)
          .disabled(!canUseBackupActions)
          .tip(disabledBackupActionHelp)
        }

        SettingRow(
          title: L10n.PreferencesAdvanced.exportTitle,
          description: L10n.PreferencesAdvanced.exportDescription
        ) {
          Button(L10n.PreferencesAdvanced.exportButton) {
            exportConfig()
          }
          .buttonStyle(.bordered)
          .controlSize(.regular)
          .disabled(!canUseBackupActions)
          .tip(disabledBackupActionHelp)
        }

        SettingRow(
          title: L10n.PreferencesAdvanced.restoreDefaultsTitle,
          description: L10n.PreferencesAdvanced.restoreDefaultsDescription
        ) {
          Button(L10n.PreferencesAdvanced.restoreDefaultsButton, role: .destructive) {
            requestRestoreDefaults()
          }
          .buttonStyle(.bordered)
          .controlSize(.regular)
          .disabled(!canUseBackupActions)
          .tip(disabledBackupActionHelp)
        }

        SettingRow(
          title: L10n.PreferencesAdvanced.configSyncStatusTitle,
          description: configSyncStatusDescription,
          descriptionStyle: .subtitle
        ) {
          HStack(spacing: 10) {
            StatusBadge(configuration: configSyncBadgeConfiguration)

            Button(L10n.PreferencesAdvanced.syncNowButton) {
              syncConfigNow()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(!canUseBackupActions || isConfigSyncing)
            .tip(disabledBackupActionHelp)
          }
        }

        HStack {
          Spacer()

          Button(L10n.PreferencesAdvanced.openConfigButton) {
            openConfigFile()
          }
          .buttonStyle(.link)
          .controlSize(.regular)
          .disabled(!canUseBackupActions)
          .tip(disabledBackupActionHelp)
        }
      }

      PrefSection(L10n.PreferencesAdvanced.integrationSection) {
        SettingRow(
          title: L10n.PreferencesAdvanced.urlSchemeTitle,
          description: L10n.PreferencesAdvanced.urlSchemeDescription
        ) {
          Toggle("", isOn: $urlSchemeEnabled)
            .labelsHidden()
        }

        if urlSchemeEnabled {
          SettingRow(
            title: L10n.CleanShotCompat.compatTitle,
            description: L10n.CleanShotCompat.compatDescription
          ) {
            Toggle("", isOn: $cleanShotCompatEnabled)
              .labelsHidden()
          }

          if cleanShotCompatEnabled {
            SettingRow(
              title: L10n.CleanShotCompat.allowFilePathTitle,
              description: L10n.CleanShotCompat.allowFilePathDescription
            ) {
              Toggle("", isOn: $allowURLFilePath)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 6) {
              Button {
                withAnimation(.easeInOut(duration: 0.16)) {
                  isCleanShotCheatsheetExpanded.toggle()
                }
              } label: {
                HStack(spacing: 6) {
                  Image(systemName: isCleanShotCheatsheetExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                  Text(L10n.CleanShotCompat.cheatsheetToggleTitle)
                    .font(.callout)
                    .foregroundStyle(.primary)
                  Spacer()
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)

              if isCleanShotCheatsheetExpanded {
                VStack(spacing: 4) {
                  ForEach(Self.cleanShotCheatsheetItems, id: \.url) { item in
                    HStack(spacing: 8) {
                      Text(item.url)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                      Spacer(minLength: 4)
                      Text(item.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                      Button {
                        ClipboardHelper.copyText(item.url)
                        copiedCheatsheetURL = item.url
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                          if copiedCheatsheetURL == item.url {
                            copiedCheatsheetURL = nil
                          }
                        }
                      } label: {
                        Image(systemName: copiedCheatsheetURL == item.url ? "checkmark" : "doc.on.doc")
                          .font(.system(size: 10, weight: .medium))
                          .foregroundStyle(copiedCheatsheetURL == item.url ? .green : .secondary)
                          .frame(width: 20, height: 20)
                      }
                      .buttonStyle(.plain)
                      .tip(L10n.Common.copy)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                      RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.035))
                    )
                  }
                }
              }
            }
            .padding(.vertical, 2)
          }
        }
      }

      PrefSection(L10n.PreferencesAdvanced.diagnosticsSection) {
        SettingRow(
          title: L10n.PreferencesAdvanced.diagnosticLoggingTitle,
          description: L10n.PreferencesAdvanced.diagnosticLoggingDescription
        ) {
          Toggle("", isOn: $diagnosticsEnabled)
            .labelsHidden()
        }

        SettingRow(
          title: L10n.PreferencesAdvanced.logRetentionTitle,
          description: L10n.PreferencesAdvanced.logRetentionDescription(diagnosticsRetentionDays)
        ) {
          HStack(spacing: 8) {
            Text("\(diagnosticsRetentionDays)d")
              .frame(width: 36, alignment: .trailing)
              .monospacedDigit()
              .foregroundColor(.secondary)
            Stepper(
              "",
              value: Binding(
                get: { diagnosticsRetentionDays },
                set: { diagnosticsRetentionDays = $0 }
              ),
              in: LogCleanupScheduler.retentionDaysRange
            )
            .labelsHidden()
          }
          .frame(width: 120, alignment: .trailing)
        }

        SettingRow(title: L10n.PreferencesAdvanced.logFilesTitle, description: logSizeText, descriptionStyle: .subtitle) {
          Button(L10n.PreferencesAdvanced.openFolderButton) {
            revealLogFolder()
          }
          .buttonStyle(.bordered)
          .controlSize(.regular)
        }
      }
    }
    .onAppear {
      refreshConfigAccessState()
      updateLogSize()
    }
    .onChange(of: diagnosticsRetentionDays) { _ in
      LogCleanupScheduler.shared.performCleanupNow()
      updateLogSize()
    }
    .alert(
      L10n.PreferencesAdvanced.restoreDefaultsConfirmationTitle,
      isPresented: $isRestoreConfirmationPresented
    ) {
      Button(L10n.Common.cancel, role: .cancel) {}
      Button(L10n.PreferencesAdvanced.restoreDefaultsConfirmButton, role: .destructive) {
        performRestoreDefaults()
      }
    } message: {
      Text(L10n.PreferencesAdvanced.restoreDefaultsConfirmationMessage)
    }
    .alert(
      L10n.PreferencesAdvanced.configSyncConfirmationTitle,
      isPresented: $isConfigSyncConfirmationPresented
    ) {
      Button(L10n.Common.cancel, role: .cancel) {
        pendingConfigSyncURL = nil
        pendingConfigSyncSignature = nil
      }
      Button(L10n.PreferencesAdvanced.openExistingConfigButton) {
        openPendingConfigWithoutSync()
      }
      Button(L10n.PreferencesAdvanced.syncConfigConfirmButton, role: .destructive) {
        syncPendingConfigAndOpen()
      }
    } message: {
      Text(L10n.PreferencesAdvanced.configSyncConfirmationMessage)
    }
  }

  private var disabledBackupActionHelp: String {
    needsConfigAccess ? L10n.PreferencesAdvanced.configAccessRequiredToast : ""
  }

  private var isConfigSyncing: Bool {
    if case .syncing = effectiveConfigSyncStatus {
      return true
    }
    return false
  }

  private var effectiveConfigSyncStatus: RockshotConfigurationSyncCoordinator.Status {
    needsConfigAccess ? .needsPermission : configSyncCoordinator.status
  }

  private var configSyncStatusDescription: String {
    switch effectiveConfigSyncStatus {
    case .idle:
      return L10n.PreferencesAdvanced.configSyncIdleDescription
    case .scheduled:
      return L10n.PreferencesAdvanced.configSyncQueuedDescription
    case .syncing:
      return L10n.PreferencesAdvanced.configSyncWritingDescription
    case .upToDate(let date):
      return L10n.PreferencesAdvanced.configSyncUpToDateDescription(configSyncTimeText(date))
    case .synced(let date):
      return L10n.PreferencesAdvanced.configSyncSyncedDescription(configSyncTimeText(date))
    case .needsPermission:
      return L10n.PreferencesAdvanced.configAccessRequiredToast
    case .conflict:
      return L10n.PreferencesAdvanced.configSyncNeedsConfirmation
    case .failed(let message):
      return message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ? L10n.PreferencesAdvanced.openConfigUnavailable
        : message
    }
  }

  private var configSyncBadgeConfiguration: StatusBadge.Configuration {
    switch effectiveConfigSyncStatus {
    case .idle, .upToDate, .synced:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeSynced,
        systemImage: "checkmark.circle.fill",
        tint: .green
      )
    case .scheduled:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeQueued,
        systemImage: "clock.fill",
        tint: .blue
      )
    case .syncing:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeSyncing,
        tint: .blue,
        showsProgress: true
      )
    case .needsPermission:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeAccessNeeded,
        systemImage: "lock.fill",
        tint: .orange
      )
    case .conflict:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeReviewNeeded,
        systemImage: "exclamationmark.triangle.fill",
        tint: .orange
      )
    case .failed:
      return StatusBadge.Configuration(
        label: L10n.PreferencesAdvanced.configSyncBadgeFailed,
        systemImage: "xmark.octagon.fill",
        tint: .red
      )
    }
  }

  private func configSyncTimeText(_ date: Date) -> String {
    DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
  }

  private func requestRestoreDefaults() {
    guard backupActionsAreAvailable() else { return }
    isRestoreConfirmationPresented = true
  }

  private func exportConfig() {
    guard backupActionsAreAvailable() else { return }

    let panel = NSSavePanel()
    panel.title = L10n.PreferencesAdvanced.exportPanelTitle
    panel.nameFieldStringValue = "config.toml"
    panel.directoryURL = service.suggestedConfigDirectoryURL
    panel.canCreateDirectories = true
    panel.allowedContentTypes = [tomlContentType]

    guard panel.runModal() == .OK, let url = panel.url else { return }

    do {
      try service.export(to: url)
      if service.isSuggestedConfigFile(url) {
        try? service.rememberConfigFileAccess(url)
      }
      refreshConfigAccessState()
      showNotice(L10n.PreferencesAdvanced.exportSucceeded, style: .success)
    } catch {
      showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.exportFailed, style: .error)
    }
  }

  private func importConfig() {
    guard backupActionsAreAvailable() else { return }

    let panel = NSOpenPanel()
    panel.title = L10n.PreferencesAdvanced.importPanelTitle
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.allowedContentTypes = [tomlContentType]

    guard panel.runModal() == .OK, let url = panel.url else { return }

    do {
      let result = try service.importBackupReplacingManagedConfig(from: url)
      showImportNotice(for: result)
    } catch {
      showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.importFailed, style: .error)
    }
  }

  private func performRestoreDefaults() {
    guard backupActionsAreAvailable() else { return }

    do {
      let result = try service.restoreDefaultsReplacingManagedConfig()
      showRestoreNotice(for: result)
    } catch {
      showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.restoreDefaultsFailed, style: .error)
    }
  }

  private func openConfigFile() {
    guard backupActionsAreAvailable(showNotice: false) else { return }

    do {
      let result = try configSyncCoordinator.syncNow(reason: .openConfig)
      switch result.status {
      case .alreadyCurrent, .synced:
        openConfigFile(at: result.fileURL)
      case .needsConfirmation:
        pendingConfigSyncURL = result.fileURL
        pendingConfigSyncSignature = result.observedFileSignature
        isConfigSyncConfirmationPresented = true
      case .permissionRequired:
        break
      }
    } catch {
      DiagnosticLogger.shared.logError(.preferences, error, "Open config.toml sync failed")
      let fallbackURL = service.resolvedConfigFileURL
      let access = service.beginAccessingConfigFile(fallbackURL)
      var isDirectory: ObjCBool = false
      let canOpenFile = FileManager.default.fileExists(atPath: access.url.path, isDirectory: &isDirectory)
        && !isDirectory.boolValue
      access.stop()

      if canOpenFile {
        openConfigFile(at: fallbackURL, syncError: error)
      } else {
        showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.openConfigUnavailable, style: .error)
      }
    }
  }

  private func syncConfigNow() {
    guard backupActionsAreAvailable(showNotice: false) else { return }

    do {
      let result = try configSyncCoordinator.syncNow(reason: .manual)
      switch result.status {
      case .alreadyCurrent, .synced:
        break
      case .needsConfirmation:
        pendingConfigSyncURL = result.fileURL
        pendingConfigSyncSignature = result.observedFileSignature
        isConfigSyncConfirmationPresented = true
      case .permissionRequired:
        break
      }
    } catch {
      DiagnosticLogger.shared.logError(.preferences, error, "Manual config.toml sync failed")
    }
  }

  private func openConfigFile(at url: URL, syncError: Error? = nil) {
    let access = service.beginAccessingConfigFile(url)
    let configuration = NSWorkspace.OpenConfiguration()
    configuration.promptsUserIfNeeded = false

    NSWorkspace.shared.open(url, configuration: configuration) { _, error in
      access.stop()
      DispatchQueue.main.async {
        if let error {
          self.showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.openConfigUnavailable, style: .error)
          return
        }

        if let syncError {
          self.showNotice(syncError.localizedDescription, fallback: L10n.PreferencesAdvanced.openConfigUnavailable, style: .error)
          return
        }

        self.showNotice(L10n.PreferencesAdvanced.openConfigSucceeded, style: .success)
      }
    }
  }

  private func openPendingConfigWithoutSync() {
    guard let url = pendingConfigSyncURL else { return }
    pendingConfigSyncURL = nil
    pendingConfigSyncSignature = nil
    openConfigFile(at: url)
  }

  private func syncPendingConfigAndOpen() {
    guard let url = pendingConfigSyncURL else { return }
    let expectedSignature = pendingConfigSyncSignature
    pendingConfigSyncURL = nil
    pendingConfigSyncSignature = nil

    do {
      let syncedURL = try configSyncCoordinator.syncCurrentSettingsAfterConfirmation(
        at: url,
        expectedFileSignature: expectedSignature
      )
      openConfigFile(at: syncedURL)
    } catch {
      DiagnosticLogger.shared.logError(.preferences, error, "Confirmed config.toml sync failed")
    }
  }

  private func grantConfigAccess(openAfterGrant: Bool) {
    do {
      guard let grantResult = try RockshotConfigurationAccessGranting.grantSuggestedConfigAccess(service: service) else {
        return
      }

      refreshConfigAccessState()
      showGrantNotice(for: grantResult)

      if openAfterGrant {
        openConfigFile(at: grantResult.configURL)
      }
    } catch {
      showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.openConfigUnavailable, style: .error)
    }
  }

  private func issues(for autoImportResult: RockshotConfigurationAutoImportResult) -> [RockshotConfigurationIssue] {
    if let issues = autoImportResult.importResult?.issues {
      return issues
    }

    if autoImportResult.status == .failed, let errorMessage = autoImportResult.errorMessage {
      return [RockshotConfigurationIssue(severity: .error, message: errorMessage)]
    }

    return []
  }

  @discardableResult
  private func ensureSuggestedConfigExists(reportFailure: Bool) -> URL? {
    ensureConfigExists(at: service.resolvedConfigFileURL, reportFailure: reportFailure)
  }

  @discardableResult
  private func ensureConfigExists(at url: URL, reportFailure: Bool) -> URL? {
    do {
      return try service.ensureConfigExists(at: url)
    } catch {
      if reportFailure {
        showNotice(error.localizedDescription, fallback: L10n.PreferencesAdvanced.openConfigUnavailable, style: .error)
      }
      return nil
    }
  }

  private func refreshConfigAccessState() {
    needsConfigAccess = service.needsUserSelectedConfigAccess
  }

  private func backupActionsAreAvailable(showNotice shouldShowNotice: Bool = true) -> Bool {
    refreshConfigAccessState()

    if needsConfigAccess {
      if shouldShowNotice {
        showNotice(L10n.PreferencesAdvanced.configAccessRequiredToast, style: .warning)
      }
      return false
    }

    return true
  }

  private func revealLogFolder() {
    let logDir = DiagnosticLogger.shared.logDirectoryURL
    let fm = FileManager.default
    if !fm.fileExists(atPath: logDir.path) {
      try? fm.createDirectory(at: logDir, withIntermediateDirectories: true)
    }
    NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: logDir.path)
  }

  private func updateLogSize() {
    let logDir = DiagnosticLogger.shared.logDirectoryURL
    DispatchQueue.global(qos: .utility).async {
      let fm = FileManager.default
      guard let files = try? fm.contentsOfDirectory(atPath: logDir.path) else {
        DispatchQueue.main.async {
          logSizeText = L10n.PreferencesAdvanced.noLogs
        }
        return
      }
      let totalBytes = files.compactMap { file -> Int? in
        let path = logDir.appendingPathComponent(file).path
        return (try? fm.attributesOfItem(atPath: path))?[.size] as? Int
      }.reduce(0, +)

      let formatted = totalBytes == 0
        ? L10n.PreferencesAdvanced.noLogs
        : ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file)
      DispatchQueue.main.async {
        logSizeText = formatted
      }
    }
  }

  private func showGrantNotice(for grantResult: RockshotConfigurationAccessGrantResult) {
    let issues = issues(for: grantResult.autoImportResult)
    let style = noticeStyle(for: issues)
    let message: String

    if let importResult = grantResult.autoImportResult.importResult {
      message = noticeSummary(for: importResult, successMessage: L10n.PreferencesAdvanced.configAccessReady)
    } else if grantResult.autoImportResult.status == .failed {
      message = issues.first?.message ?? L10n.PreferencesAdvanced.openConfigUnavailable
    } else {
      message = L10n.PreferencesAdvanced.configAccessReady
    }

    showNotice(message, style: style)
  }

  private func showImportNotice(for result: RockshotConfigurationImportResult) {
    showNotice(
      noticeSummary(for: result, successMessage: L10n.PreferencesAdvanced.importSucceeded),
      style: noticeStyle(for: result.issues)
    )
  }

  private func showRestoreNotice(for result: RockshotConfigurationImportResult) {
    guard !result.hasErrors else {
      showImportNotice(for: result)
      return
    }

    let style = noticeStyle(for: result.issues)
    let message = result.issues.contains(where: { $0.severity == .warning })
      ? noticeSummary(for: result, successMessage: L10n.PreferencesAdvanced.restoreDefaultsSucceeded)
      : L10n.PreferencesAdvanced.restoreDefaultsSucceeded
    showNotice(message, style: style)
  }

  private func noticeSummary(
    for result: RockshotConfigurationImportResult,
    successMessage: String
  ) -> String {
    if result.hasErrors {
      return L10n.PreferencesAdvanced.importFailedWithErrors(
        result.issues.filter { $0.severity == .error }.count
      )
    }

    let warningCount = result.issues.filter { $0.severity == .warning }.count
    if warningCount > 0 {
      return L10n.PreferencesAdvanced.importedWithWarnings(
        result.appliedChangeCount,
        warningCount
      )
    }

    return successMessage
  }

  private func noticeStyle(for issues: [RockshotConfigurationIssue]) -> AppToastStyle {
    if issues.contains(where: { $0.severity == .error }) {
      return .error
    }

    if issues.contains(where: { $0.severity == .warning }) {
      return .warning
    }

    return .success
  }

  private func showNotice(
    _ message: String,
    fallback: String? = nil,
    style: AppToastStyle
  ) {
    let resolvedMessage = message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? fallback ?? L10n.PreferencesAdvanced.operationFinished
      : message

    AppToastManager.shared.show(
      message: resolvedMessage,
      style: style,
      duration: style == .success ? 2.4 : 4.0
    )
  }

  private struct CleanShotCheatsheetItem {
    let url: String
    let note: String
  }

  private static let cleanShotCheatsheetItems: [CleanShotCheatsheetItem] = [
    .init(url: "rockshot://all-in-one", note: "Area Capture"),
    .init(url: "rockshot://capture-previous-area", note: "Repeat Area"),
    .init(url: "rockshot://capture-window", note: "Window Capture"),
    .init(url: "rockshot://scrolling-capture", note: "Scrolling"),
    .init(url: "rockshot://capture-text", note: "OCR Text"),
    .init(url: "rockshot://record-screen", note: "Screen Record"),
    .init(url: "rockshot://open-from-clipboard", note: "Annotate Clipboard"),
    .init(url: "rockshot://pin", note: "Capture & Pin"),
    .init(url: "rockshot://open-history", note: "Capture History"),
    .init(url: "rockshot://toggle-desktop-icons", note: "Toggle Desktop Icons"),
    .init(url: "rockshot://restore-recently-closed", note: "Restore Recent"),
  ]
}

private struct AdvancedConfigAccessWarningRow: View {
  let onGrant: () -> Void

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "exclamationmark.triangle.fill")
        .font(.system(size: 18, weight: .medium))
        .foregroundStyle(.orange)
        .frame(width: 24)

      VStack(alignment: .leading, spacing: 3) {
        Text(L10n.PreferencesAdvanced.configAccessWarningTitle)
          .font(.subheadline)
          .fontWeight(.semibold)
        Text(L10n.PreferencesAdvanced.configAccessWarningDescription(
          RockshotConfigurationService.shared.suggestedConfigDirectoryURL.path
        ))
        .font(.caption)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }

      Spacer()

      Button(L10n.PreferencesAdvanced.grantConfigAccessButton) {
        onGrant()
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.regular)
    }
    .padding(.vertical, 4)
    .contentShape(Rectangle())
    .onTapGesture {
      onGrant()
    }
  }
}

#Preview {
  AdvancedSettingsView()
    .frame(width: 600, height: 450)
}
