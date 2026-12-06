//
//  RecordingMutedMicGuard.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on CoreMedia, Combine, and RecordingMicLevelMath.
 * [OUTPUT]: Exports RecordingMutedMicGuard for detecting dead/muted microphones during the first 5.0s of active recording and auto-hiding above -48 dBFS.
 * [POS]: Real-time anti-silent-recording guard observed by RecordingStatusBarView and fed by ScreenRecordingManager's microphone delegate.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Combine
import CoreMedia
import Foundation

@MainActor
final class RecordingMutedMicGuard: ObservableObject {
  static let initialMonitoringWindowSeconds: TimeInterval = 5.0
  static let deadMicThresholdDBFS: Float = -58.0
  static let voiceRecoveryThresholdDBFS: Float = -48.0

  @Published private(set) var isWarningVisible: Bool = false

  private var isMonitoringActive = false
  private var isPaused = false
  private var activeSegmentStartTime: TimeInterval?
  private var accumulatedActiveDuration: TimeInterval = 0
  private var detectedSignalAboveDeadThreshold = false
  private var wasManuallyDismissed = false

  func startMonitoring(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    isMonitoringActive = true
    isPaused = false
    activeSegmentStartTime = now
    accumulatedActiveDuration = 0
    detectedSignalAboveDeadThreshold = false
    wasManuallyDismissed = false
    isWarningVisible = false
  }

  func pause(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    guard isMonitoringActive, !isPaused else { return }
    if let start = activeSegmentStartTime {
      accumulatedActiveDuration += max(0, now - start)
    }
    activeSegmentStartTime = nil
    isPaused = true
  }

  func resume(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    guard isMonitoringActive, isPaused else { return }
    activeSegmentStartTime = now
    isPaused = false
  }

  func reset() {
    isMonitoringActive = false
    isPaused = false
    activeSegmentStartTime = nil
    accumulatedActiveDuration = 0
    detectedSignalAboveDeadThreshold = false
    wasManuallyDismissed = false
    if isWarningVisible {
      isWarningVisible = false
    }
  }

  func dismiss() {
    wasManuallyDismissed = true
    if isWarningVisible {
      isWarningVisible = false
    }
  }

  func currentActiveDuration(now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval {
    guard isMonitoringActive else { return 0 }
    if isPaused {
      return accumulatedActiveDuration
    }
    guard let start = activeSegmentStartTime else { return accumulatedActiveDuration }
    return accumulatedActiveDuration + max(0, now - start)
  }

  /// Evaluates elapsed active recording time even if zero microphone buffers arrived.
  func evaluateElapsed(now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
    guard isMonitoringActive, !isPaused, !wasManuallyDismissed else { return }
    let elapsed = currentActiveDuration(now: now)
    if elapsed >= Self.initialMonitoringWindowSeconds,
       !detectedSignalAboveDeadThreshold,
       !isWarningVisible {
      isWarningVisible = true
    }
  }

  /// Evaluates an incoming microphone dBFS reading at timestamp `now`.
  func recordMicrophoneLevel(
    dbFS: Float,
    now: TimeInterval = ProcessInfo.processInfo.systemUptime
  ) {
    guard isMonitoringActive, !isPaused else { return }

    // Immediate recovery: if the warning is showing and voice energy exceeds -48 dBFS, hide at once!
    if isWarningVisible, dbFS > Self.voiceRecoveryThresholdDBFS {
      detectedSignalAboveDeadThreshold = true
      isWarningVisible = false
      return
    }

    let elapsed = currentActiveDuration(now: now)
    if elapsed <= Self.initialMonitoringWindowSeconds, dbFS >= Self.deadMicThresholdDBFS {
      detectedSignalAboveDeadThreshold = true
      return
    }

    if dbFS > Self.voiceRecoveryThresholdDBFS {
      detectedSignalAboveDeadThreshold = true
      if isWarningVisible {
        isWarningVisible = false
      }
      return
    }

    if elapsed >= Self.initialMonitoringWindowSeconds,
       !detectedSignalAboveDeadThreshold,
       !wasManuallyDismissed,
       !isWarningVisible {
      isWarningVisible = true
    }
  }

  /// Safe to call from `nonisolated` microphone capture queue; computes dBFS off-main.
  nonisolated func ingest(_ sampleBuffer: CMSampleBuffer) {
    guard let metrics = RecordingMicLevelMath.rmsAndDBFS(from: sampleBuffer) else { return }
    let decibels = metrics.dbFS
    Task { @MainActor [weak self] in
      self?.recordMicrophoneLevel(dbFS: decibels)
    }
  }
}
