//
//  RockshotConfigurationResult.swift
//  Rockshot
//
//  Import/export result models for TOML configuration.
//

import Foundation

enum RockshotConfigurationIssueSeverity: Sendable {
  case warning
  case error
}

struct RockshotConfigurationIssue: Identifiable, Sendable {
  let id = UUID()
  let severity: RockshotConfigurationIssueSeverity
  let message: String
}

struct RockshotConfigurationImportResult: Sendable {
  let appliedChangeCount: Int
  let issues: [RockshotConfigurationIssue]

  var hasErrors: Bool {
    issues.contains { $0.severity == .error }
  }
}

enum RockshotConfigurationSyncDecision: Equatable, Sendable {
  case alreadyCurrent
  case syncAutomatically
  case askBeforeReplacing
}

enum RockshotConfigurationSyncStatus: Equatable, Sendable {
  case alreadyCurrent
  case synced
  case needsConfirmation
  case permissionRequired
}

struct RockshotConfigurationSyncResult: Sendable {
  let status: RockshotConfigurationSyncStatus
  let fileURL: URL
  let observedFileSignature: String?
  let exportedSettingsSignature: String?

  nonisolated init(
    status: RockshotConfigurationSyncStatus,
    fileURL: URL,
    observedFileSignature: String? = nil,
    exportedSettingsSignature: String? = nil
  ) {
    self.status = status
    self.fileURL = fileURL
    self.observedFileSignature = observedFileSignature
    self.exportedSettingsSignature = exportedSettingsSignature
  }
}

enum RockshotConfigurationSyncError: LocalizedError, Sendable {
  case fileChangedSinceConfirmation

  var errorDescription: String? {
    switch self {
    case .fileChangedSinceConfirmation:
      return "config.toml changed. Review it and try again."
    }
  }
}
