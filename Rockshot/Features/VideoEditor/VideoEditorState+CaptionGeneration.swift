/**
 * [INPUT]: depends on VideoEditorTranscriptService, VideoEditorCaptionSegmenter, and VideoEditorState
 * [OUTPUT]: provides modal and non-blocking background caption generation + cancellation on VideoEditorState
 * [POS]: speech-to-caption orchestration extension of VideoEditorState, shared by UI panel, auto-open pipeline, and AI agent
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AVFoundation
import Foundation

extension VideoEditorState {
  typealias CaptionTranscribeClosure = @Sendable (
    _ asset: AVAsset,
    _ roles: [VideoEditorAudioTrackRole],
    _ locale: Locale,
    _ options: VideoEditorCaptionSegmenterOptions,
    _ progress: (@Sendable (TranscriptProgress) -> Void)?
  ) async throws -> (segments: [CaptionSegment], unrecognized: Int)

  // MARK: - Generate

  /// Transcribes the primary recording and replaces captions (one undo step).
  /// - Parameters:
  ///   - inBackground: When true, keeps playback and timeline editing live instead of showing the modal export overlay.
  ///   - automatic: When true, skips overwriting user-added captions and stays silent on empty/no-speech audio.
  ///   - transcriber: Injectable transcription closure for deterministic unit tests.
  func generateCaptions(
    inBackground: Bool = false,
    automatic: Bool = false,
    transcriber: CaptionTranscribeClosure? = nil
  ) {
    guard canGenerateCaptions, captionTask == nil, !isExporting else { return }
    captionNotice = nil
    if inBackground {
      setBackgroundCaptionProgress(0)
    } else {
      pause()
      setCaptionProgress(.transcribing(fraction: 0))
      isExporting = true
    }

    let asset = asset
    let roles = audioTrackRoles
    let locale = captionLocale
    let options = captions.settings.segmenterOptions
    let runTranscriber = transcriber ?? { asset, roles, locale, options, progress in
      try await Self.transcribeCaptions(asset: asset, roles: roles, locale: locale, options: options, progress: progress)
    }

    captionTask = Task { @MainActor [weak self] in
      do {
        let result = try await runTranscriber(asset, roles, locale, options) { progress in
          Task { @MainActor [weak self] in
            guard let self else { return }
            if inBackground {
              let value: Double = switch progress {
              case .downloadingModel(let fraction): fraction * 0.3
              case .transcribing(let fraction): fraction
              }
              self.setBackgroundCaptionProgress(value)
            } else {
              self.setCaptionProgress(progress)
            }
          }
        }
        try Task.checkCancellation()
        self?.finishCaptionGeneration(result: result, inBackground: inBackground, automatic: automatic)
      } catch is CancellationError {
        self?.endCaptionGeneration(inBackground: inBackground)
      } catch {
        if !automatic {
          self?.captionNotice = Self.captionErrorMessage(error, locale: locale)
        } else {
          DiagnosticLogger.shared.log(.info, .editor, "Automatic caption recognition skipped on error", context: [
            "error": error.localizedDescription,
          ])
        }
        self?.endCaptionGeneration(inBackground: inBackground)
      }
    }
  }

  func cancelCaptionGeneration() {
    guard let task = captionTask else { return }
    task.cancel()
    Task { await VideoEditorTranscriptService.shared.cancel() }
    endCaptionGeneration(inBackground: backgroundCaptionProgress != nil)
  }

  /// Speech → caption segments (source time) plus how many stretches failed.
  nonisolated static func transcribeCaptions(
    asset: AVAsset,
    roles: [VideoEditorAudioTrackRole],
    locale: Locale,
    options: VideoEditorCaptionSegmenterOptions,
    progress: (@Sendable (TranscriptProgress) -> Void)? = nil
  ) async throws -> (segments: [CaptionSegment], unrecognized: Int) {
    let result = try await VideoEditorTranscriptService.shared.transcribeWithSelectedRecognizer(
      asset: asset, roles: roles, locale: locale, progress: progress
    )
    return (VideoEditorCaptionSegmenter.segment(result.words, options: options), result.unrecognizedSpans.count)
  }

  /// Replaces the captions with generated ones (one undo step) and shows them.
  func applyGeneratedCaptions(_ segments: [CaptionSegment], showOnVideo: Bool = true) {
    var value = captions
    value.segments = segments
    value.settings.isEnabled = showOnVideo
    setCaptions(value)
  }

  private func finishCaptionGeneration(
    result: (segments: [CaptionSegment], unrecognized: Int),
    inBackground: Bool,
    automatic: Bool
  ) {
    guard captionTask != nil else { return }
    let segments = result.segments
    if automatic, !captions.isEmpty {
      // Never clobber captions the user authored while background recognition ran.
      endCaptionGeneration(inBackground: inBackground)
      return
    }
    if segments.isEmpty {
      if !automatic {
        captionNotice = L10n.VideoEditor.captionsNoSpeech
      }
    } else {
      applyGeneratedCaptions(segments)
      if result.unrecognized > 0 {
        captionNotice = L10n.VideoEditor.captionsPartial(result.unrecognized)
      }
    }
    endCaptionGeneration(inBackground: inBackground)
  }

  private func endCaptionGeneration(inBackground: Bool) {
    captionTask = nil
    if backgroundCaptionProgress != nil {
      backgroundCaptionProgress = nil
    }
    if !inBackground, progressOperation.isCaptionWork {
      isExporting = false
    }
  }

  private func setBackgroundCaptionProgress(_ fraction: Double) {
    guard captionTask != nil || backgroundCaptionProgress != nil else { return }
    let quantized = (min(max(fraction, 0), 1) * 100).rounded(.down) / 100
    if backgroundCaptionProgress != quantized {
      backgroundCaptionProgress = quantized
    }
  }

  private func setCaptionProgress(_ progress: TranscriptProgress) {
    guard captionTask != nil || !isExporting else { return }
    let operation: VideoEditorProgressOperation
    let fraction: Double
    switch progress {
    case .downloadingModel(let value):
      operation = .downloadSpeechModel
      fraction = value
    case .transcribing(let value):
      operation = .generateCaptions
      fraction = value
    }
    if progressOperation != operation {
      progressOperation = operation
      exportStatusMessage = operation.initialStatusMessage
    }
    // The recognizer reports per audio buffer (thousands per run). Each write re-renders
    // every view observing the editor, so publish only visible 0.5% steps.
    let quantized = Float((min(max(fraction, 0), 1) * 200).rounded(.down) / 200)
    if exportProgress != quantized { exportProgress = quantized }
  }

  nonisolated static func captionErrorMessage(_ error: Error, locale: Locale) -> String {
    switch error as? VideoEditorTranscriptError {
    case .noAudio:
      return L10n.VideoEditor.captionsErrorNoAudio
    case .denied:
      return L10n.VideoEditor.captionsErrorDenied
    case .unsupported:
      let name = Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
      return L10n.VideoEditor.captionsErrorUnsupported(name)
    case .failed(let detail) where !detail.isEmpty:
      return detail
    default:
      return L10n.VideoEditor.captionsErrorFailed
    }
  }
}
