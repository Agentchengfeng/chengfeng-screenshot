//
//  VideoEditorCaption.swift
//  Rockshot
//
//  A caption in SOURCE time of the primary recording (like the transcript it comes
//  from), so cutting, reordering or re-speeding the timeline never needs a regenerate.
//

import Foundation

nonisolated enum CaptionDisplayMode: String, Codable, CaseIterable, Hashable, Sendable {
  case original
  case bilingual
  case translation

  var title: String {
    switch self {
    case .original: L10n.VideoEditor.captionDisplayOriginal
    case .bilingual: L10n.VideoEditor.captionDisplayBilingual
    case .translation: L10n.VideoEditor.captionDisplayTranslation
    }
  }
}

nonisolated struct CaptionSegment: Identifiable, Equatable, Sendable, Codable {
  var id: UUID = UUID()
  var sourceRange: ClosedRange<TimeInterval>
  var text: String
  /// Optional translated line populated by 1-click Bilingual Translation in Captions panel.
  var translatedText: String?
  /// The words the segment was built from, when known (for re-timing after a text edit).
  var words: [VideoEditorTranscriptWord]?

  var start: TimeInterval { sourceRange.lowerBound }
  var end: TimeInterval { sourceRange.upperBound }

  func renderedText(for mode: CaptionDisplayMode) -> String {
    let trimmedTranslation = translatedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    switch mode {
    case .original:
      return text
    case .bilingual:
      guard !trimmedTranslation.isEmpty, trimmedTranslation != text else { return text }
      return "\(text)\n\(trimmedTranslation)"
    case .translation:
      return trimmedTranslation.isEmpty ? text : trimmedTranslation
    }
  }
}

/// Shape limits for generated captions.
nonisolated struct VideoEditorCaptionSegmenterOptions: Equatable, Sendable {
  var maxCharsPerLine = 42
  var maxLines = 2
  var minDuration: TimeInterval = 1
  var maxDuration: TimeInterval = 6
  /// A silence longer than this always starts a new caption.
  var pauseBreak: TimeInterval = 0.6

  var maxCharacters: Int { max(maxCharsPerLine * maxLines, 1) }
}
