//
//  PostCaptureRouting.swift
//  Rockshot
//
//  Who decides what happens after a screenshot is saved: the global
//  after-capture matrix, or an automation run started by a trigger.
//

import Foundation

nonisolated enum PostCaptureRouting: Equatable, Sendable {
  /// Global `AfterCaptureAction` matrix.
  case standard
  /// Capture directly into a desktop Super Pin window (skipping Quick Access card & editor).
  case pinToScreen
  /// The automation run registered under `runID` in `AutomationRunner`.
  case automation(runID: UUID)

  var logValue: String {
    switch self {
    case .standard: "standard"
    case .pinToScreen: "pinToScreen"
    case .automation(let runID): "automation:\(runID.uuidString.prefix(8))"
    }
  }
}

/// Emitted by `ScreenCaptureManager` for every saved interactive screenshot.
nonisolated struct CaptureCompletionEvent: Sendable {
  let url: URL
  let routing: PostCaptureRouting
}
