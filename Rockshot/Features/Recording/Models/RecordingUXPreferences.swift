//
//  RecordingUXPreferences.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on Foundation and Shared PreferencesKeys namespace.
 * [OUTPUT]: Provides RecordingUX PreferencesKeys extensions, RecordingCountdownOption, MicrophoneFallbackReason, and RecordingInlineDiscardGuard.
 * [POS]: Domain policy & preference value types for Recording UX upgrades (countdown, clean-stage desktop shield, mic fallback, and 10s redo-take guard).
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation

nonisolated extension PreferencesKeys {
  static let recordingCountdownSeconds = "recording.countdownSeconds"
  static let recordingHideDesktopIcons = "recording.hideDesktopIcons"
}

nonisolated enum RecordingCountdownOption: Int, CaseIterable, Identifiable, Sendable {
  case immediate = 0
  case threeSeconds = 3

  static let defaultOption: RecordingCountdownOption = .threeSeconds

  var id: Int { rawValue }

  var seconds: Int { rawValue }

  var displayName: String {
    switch self {
    case .immediate:
      return L10n.RecordingUX.countdownOff
    case .threeSeconds:
      return L10n.RecordingUX.countdownThreeSeconds
    }
  }

  static func resolved(_ rawSeconds: Int) -> RecordingCountdownOption {
    RecordingCountdownOption(rawValue: rawSeconds) ?? .defaultOption
  }
}

nonisolated enum MicrophoneFallbackReason: Equatable, Sendable {
  case permissionDenied
  case noInputDevices

  var bannerText: String {
    switch self {
    case .permissionDenied:
      return L10n.RecordingUX.micPermissionFallbackBanner
    case .noInputDevices:
      return L10n.RecordingUX.micNoDeviceFallbackBanner
    }
  }
}

nonisolated enum RecordingDiscardAction: String, Equatable, Sendable {
  case restart
  case delete
}

nonisolated enum RecordingDiscardDecision: Equatable, Sendable {
  case executeImmediately
  case armedConfirmation(RecordingDiscardAction)
  case executeConfirmed
}

/// Pure policy + two-click confirmation state machine replacing blocking modal dialogs during recording.
/// Restart is 1-click instant when `elapsedSeconds <= 10`, and arms a subtle inline confirmation
/// when `elapsedSeconds > 10` so a long take is never lost to a stray click.
nonisolated struct RecordingInlineDiscardGuard: Sendable {
  static let restartConfirmationThresholdSeconds = 10
  static let deleteConfirmationThresholdSeconds = 3
  static let confirmationWindowDuration: TimeInterval = 3.5

  private(set) var armedAction: RecordingDiscardAction?
  private(set) var armedAt: TimeInterval?

  static func requiresConfirmation(
    for action: RecordingDiscardAction,
    elapsedSeconds: Int
  ) -> Bool {
    switch action {
    case .restart:
      return elapsedSeconds > restartConfirmationThresholdSeconds
    case .delete:
      return elapsedSeconds > deleteConfirmationThresholdSeconds
    }
  }

  mutating func registerTap(
    for action: RecordingDiscardAction,
    elapsedSeconds: Int,
    now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) -> RecordingDiscardDecision {
    pruneExpired(now: now)

    guard Self.requiresConfirmation(for: action, elapsedSeconds: elapsedSeconds) else {
      clear()
      return .executeImmediately
    }

    if armedAction == action {
      clear()
      return .executeConfirmed
    }

    armedAction = action
    armedAt = now
    return .armedConfirmation(action)
  }

  mutating func pruneExpired(now: TimeInterval) {
    guard let armedAt else { return }
    if now - armedAt > Self.confirmationWindowDuration {
      clear()
    }
  }

  mutating func clear() {
    armedAction = nil
    armedAt = nil
  }
}
