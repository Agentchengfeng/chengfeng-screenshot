//
//  VideoEditorState+Captions.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AVFoundation、Foundation、VideoEditorCaptionResolver、VideoEditorSubtitleWriter、TranslationEngineResolver 与 AppleTranslationAvailability
 * [OUTPUT]: 扩展 VideoEditorState，提供字幕增删改查、撤销提交、SRT/VTT 双语顺序导出及无阻塞一键双语翻译
 * [POS]: 视频编辑器状态层的字幕编辑与翻译控制入口，保证 Apple Translation 离线包未就绪时无弹窗切换至 FreeWebTranslator
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AVFoundation
import Foundation

extension VideoEditorState {
  /// Captions need speech: video (not GIF) with at least one audio track.
  var canGenerateCaptions: Bool { !isGIF && !audioTrackRoles.isEmpty }

  var isGeneratingCaptions: Bool { captionTask != nil }

  /// Speech language: the panel's choice, else the remembered caption language, else the
  /// app language (with the Mac's region when they match), else the Mac's locale.
  var captionLocale: Locale {
    if let identifier = captions.settings.languageIdentifier, !identifier.isEmpty {
      return Locale(identifier: identifier)
    }
    return Self.defaultCaptionLocale()
  }

  nonisolated static func defaultCaptionLocale(appLanguage: String? = nil, current: Locale = .current) -> Locale {
    let system = VideoEditorAgentToolbox.speechLocale(nil)
    guard let appLanguage, !appLanguage.isEmpty else { return system }
    let appCode = Locale(identifier: appLanguage).language.languageCode?.identifier
    if appCode == current.language.languageCode?.identifier { return system }
    return Locale(identifier: appLanguage)
  }

  static func defaultCaptionLocale(defaults: UserDefaults = .standard) -> Locale {
    if let saved = defaults.string(forKey: PreferencesKeys.videoEditorCaptionLanguage), !saved.isEmpty {
      return Locale(identifier: saved)
    }
    return defaultCaptionLocale(appLanguage: AppLanguageManager.shared.activeEffectiveLanguageIdentifier)
  }

  /// Remembers the language picked in the captions panel for the next video (`nil` = automatic).
  static func rememberCaptionLanguage(_ identifier: String?, defaults: UserDefaults = .standard) {
    if let identifier, !identifier.isEmpty {
      defaults.set(identifier, forKey: PreferencesKeys.videoEditorCaptionLanguage)
    } else {
      defaults.removeObject(forKey: PreferencesKeys.videoEditorCaptionLanguage)
    }
  }

  // MARK: - Editing

  func setCaptions(_ new: VideoEditorCaptions, recordUndo: Bool = true) {
    let old = captions
    guard new != old else { return }
    applyCaptions(new)
    if recordUndo { recordAction(.updateCaptions(old: old, new: new)) }
  }

  /// One undo step for a slider drag, preview vertical drag, or text field edit that changed `captions` live.
  func commitCaptions(from old: VideoEditorCaptions) {
    guard old != captions else { return }
    recordAction(.updateCaptions(old: old, new: captions))
  }

  func applyCaptions(_ value: VideoEditorCaptions) {
    var value = value
    // Sorting always copies the (shared) storage, which also defeats the identity fast
    // path of every `captions` comparison downstream. Slider and drag ticks already
    // arrive in order, so sort only when needed.
    if !value.segments.isSortedByStart {
      value.segments.sort { $0.start < $1.start }
    }
    captions = value
    updateHasUnsavedChanges()
  }

  func setCaptionSettings(_ settings: VideoEditorCaptionSettings, recordUndo: Bool = true) {
    var value = captions
    value.settings = settings
    setCaptions(value, recordUndo: recordUndo)
  }

  func updateCaptionText(id: UUID, text: String, recordUndo: Bool = true) {
    var value = captions
    guard let index = value.segments.firstIndex(where: { $0.id == id }), value.segments[index].text != text else { return }
    value.segments[index].text = text
    // Word timings no longer match edited text.
    value.segments[index].words = nil
    setCaptions(value, recordUndo: recordUndo)
  }

  /// New source range for a caption, clamped to at least 0.2 s and the recording.
  func updateCaptionRange(id: UUID, range: ClosedRange<TimeInterval>, recordUndo: Bool = true) {
    var value = captions
    guard let index = value.segments.firstIndex(where: { $0.id == id }) else { return }
    let start = max(0, range.lowerBound)
    let total = CMTimeGetSeconds(duration)
    let end = max(start + 0.2, total.isFinite && total > 0 ? min(range.upperBound, max(total, start + 0.2)) : range.upperBound)
    value.segments[index].sourceRange = start ... end
    setCaptions(value, recordUndo: recordUndo)
  }

  func deleteCaption(id: UUID) {
    var value = captions
    value.segments.removeAll { $0.id == id }
    setCaptions(value)
  }

  func clearCaptions() {
    var value = captions
    value.segments = []
    setCaptions(value)
  }

  // MARK: - Lookup

  /// The caption shown at a structural playhead time (preview).
  func captionSegment(atSequence time: TimeInterval) -> CaptionSegment? {
    guard !isGIF, captions.settings.isEnabled, !captions.segments.isEmpty,
          let source = cursorSourceTime(atSequence: time)
    else { return nil }
    let resolver = cachedCaptionResolver ?? VideoEditorCaptionResolver(captions: captions)
    cachedCaptionResolver = resolver
    return resolver.segment(atSource: source, rate: Double(previewSourceRate(atSequence: time)))
  }

  /// SRT or WebVTT text in output time (cuts dropped, speed & bilingual order applied).
  func subtitleText(vtt: Bool) -> String {
    let cues = VideoEditorCaptionResolver.outputCues(
      segments: captions.segments,
      playbackPlacements: playbackPlacements,
      sequenceMap: sequenceMap,
      displayMode: captions.settings.displayMode,
      bilingualOrder: captions.settings.bilingualOrder
    )
    let limit = captions.settings.maxCharsPerLine
    return vtt
      ? VideoEditorSubtitleWriter.vtt(cues, maxCharsPerLine: limit)
      : VideoEditorSubtitleWriter.srt(cues, maxCharsPerLine: limit)
  }

  /// Resolves default target language for 1-click subtitle translation (`en` when captions are Chinese, else `zh-Hans`).
  func resolvedCaptionTranslationLanguage() -> TranslationLanguage {
    if let stored = captions.settings.translationLanguageIdentifier,
       let lang = TranslationLanguage.all.first(where: { $0.identifier == stored }) {
      return lang
    }
    if let global = UserDefaults.standard.string(forKey: PreferencesKeys.translateTargetLanguage),
       !global.isEmpty,
       let lang = TranslationLanguage.all.first(where: { $0.identifier == global }) {
      return lang
    }
    let sample = captions.segments.prefix(6).map(\.text).joined()
    let hasCJK = sample.contains(where: VideoEditorCaptionSegmenter.isCJK)
    let fallbackID = hasCJK ? "en" : "zh-Hans"
    return TranslationLanguage.all.first(where: { $0.identifier == fallbackID }) ?? TranslationLanguage.all[0]
  }

  /// Translates all caption segments in 1 click using the selected translation engine.
  /// Checks `LanguageAvailability` BEFORE mounting `.translationTask` when `.apple` is selected,
  /// seamlessly routing non-installed language pairs to `FreeWebTranslator` with zero system modal.
  func translateAllCaptions(targetOverride: TranslationLanguage? = nil) async {
    guard !captions.segments.isEmpty else { return }
    let target = targetOverride ?? resolvedCaptionTranslationLanguage()
    let texts = captions.segments.map(\.text)
    let initialRoute = TranslationEngineResolver().resolve()

    captionNotice = nil
    do {
      let (output, _) = try await captionTranslator.translateNonBlocking(
        texts,
        sourceLanguage: captions.settings.languageIdentifier,
        target: target,
        route: initialRoute
      )

      var updated = captions
      for index in updated.segments.indices where output.texts.indices.contains(index) {
        if let translated = output.texts[index]?.trimmingCharacters(in: .whitespacesAndNewlines), !translated.isEmpty {
          updated.segments[index].translatedText = translated
        }
      }
      updated.settings.translationLanguageIdentifier = target.identifier
      if updated.settings.displayMode == .original {
        updated.settings.displayMode = .bilingual
      }
      setCaptions(updated, recordUndo: true)
    } catch is CancellationError {
      return
    } catch {
      captionNotice = error.localizedDescription
    }
  }
}

private extension Array where Element == CaptionSegment {
  var isSortedByStart: Bool {
    zip(self, dropFirst()).allSatisfy { $0.start <= $1.start }
  }
}
