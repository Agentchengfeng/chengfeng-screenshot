//
//  VideoEditorCaption.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation 与 L10n.VideoEditor 本地化文案；依赖转录词时间戳结构 VideoEditorTranscriptWord
 * [OUTPUT]: 提供 CaptionDisplayMode、CaptionBilingualOrder、CaptionSegment 与 VideoEditorCaptionSegmenterOptions
 * [POS]: 视频编辑器字幕领域模型，以主录屏源时间轴保存原文与译文，供排版器、预览覆盖层、导出层与 SRT/VTT 写入器复用
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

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

/// Bilingual primary/secondary stacking order modeled after SubCast's `subOrder`.
nonisolated enum CaptionBilingualOrder: String, Codable, CaseIterable, Hashable, Sendable {
  case translationFirst
  case originalFirst

  var title: String {
    switch self {
    case .translationFirst: L10n.VideoEditor.captionOrderTranslationFirst
    case .originalFirst: L10n.VideoEditor.captionOrderOriginalFirst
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

  func renderedText(
    for mode: CaptionDisplayMode,
    bilingualOrder: CaptionBilingualOrder = .originalFirst
  ) -> String {
    let trimmedTranslation = translatedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    switch mode {
    case .original:
      return text
    case .bilingual:
      guard !trimmedTranslation.isEmpty, trimmedTranslation != text else { return text }
      switch bilingualOrder {
      case .translationFirst:
        return "\(trimmedTranslation)\n\(text)"
      case .originalFirst:
        return "\(text)\n\(trimmedTranslation)"
      }
    case .translation:
      return trimmedTranslation.isEmpty ? text : trimmedTranslation
    }
  }

  /// Resolves the primary (100% scale, bold/semibold) and optional secondary (~66% scale, medium)
  /// text blocks for `mode` and `bilingualOrder`, matching SubCast's `measureCueLayout`.
  func resolvedTiers(
    for mode: CaptionDisplayMode,
    bilingualOrder: CaptionBilingualOrder
  ) -> (primary: String, secondary: String?)? {
    let orig = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let trans = translatedText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

    switch mode {
    case .original:
      guard !orig.isEmpty else { return nil }
      return (orig, nil)
    case .translation:
      let chosen = trans.isEmpty ? orig : trans
      guard !chosen.isEmpty else { return nil }
      return (chosen, nil)
    case .bilingual:
      if trans.isEmpty || trans == orig {
        guard !orig.isEmpty else { return nil }
        return (orig, nil)
      }
      if orig.isEmpty {
        return (trans, nil)
      }
      switch bilingualOrder {
      case .translationFirst:
        return (primary: trans, secondary: orig)
      case .originalFirst:
        return (primary: orig, secondary: trans)
      }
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
