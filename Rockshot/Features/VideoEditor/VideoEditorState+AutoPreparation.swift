/**
 * [INPUT]: depends on VideoEditorAutoPreparationPreferences and VideoEditorState metadata/zoom/caption APIs
 * [OUTPUT]: provides runInitialAutoPreparationIfNeeded on VideoEditorState for Capwise-style automatic zoom & caption setup
 * [POS]: initial post-load automation coordinator inside Features/VideoEditor, invoked once per fresh editor session
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AVFoundation
import Foundation

extension VideoEditorState {
  /// Maximum duration (30 minutes) for automatic caption recognition on non-Rockshot external videos.
  private static let maxExternalAutoCaptionDuration: TimeInterval = 30 * 60

  /// Runs automatic Smart Auto-Zoom and non-blocking background caption recognition once
  /// when opening an unsaved video session, respecting user preferences.
  func runInitialAutoPreparationIfNeeded(
    defaults: UserDefaults = .standard,
    captionTranscriber: CaptionTranscribeClosure? = nil
  ) {
    guard !didRunInitialAutoPreparation else { return }
    didRunInitialAutoPreparation = true

    // Never re-run automatic generation on GIFs or already-saved/restored editor sessions.
    guard !isGIF, !hasRestoredSession else { return }

    let totalSeconds = CMTimeGetSeconds(duration)
    guard totalSeconds.isFinite, totalSeconds > 0 else { return }

    // 1. Automatic Smart Auto-Zoom (requires recorded cursor/click metadata and an empty zoom lane)
    if VideoEditorAutoPreparationPreferences.isAutoZoomEnabled(defaults: defaults),
       recordingMetadata != nil,
       zoomSegments.isEmpty {
      let preferredStyle = VideoEditorAutoPreparationPreferences.autoZoomStyle(defaults: defaults)
      generateSmartAutoZoom(style: preferredStyle, policy: .fillGaps, automatic: true)
    }

    // 2. Non-blocking Automatic Captions (any Rockshot recording with audio, or short external videos)
    let isEligibleVideo = recordingMetadata != nil || totalSeconds <= Self.maxExternalAutoCaptionDuration
    if VideoEditorAutoPreparationPreferences.isAutoCaptionsEnabled(defaults: defaults),
       isEligibleVideo,
       canGenerateCaptions,
       captions.isEmpty {
      generateCaptions(inBackground: true, automatic: true, transcriber: captionTranscriber)
    }
  }

  /// True when this editor instance was initialized with a saved `VideoEditorSessionData`.
  var hasRestoredSession: Bool {
    hasRestoredSessionSnapshot
  }
}
