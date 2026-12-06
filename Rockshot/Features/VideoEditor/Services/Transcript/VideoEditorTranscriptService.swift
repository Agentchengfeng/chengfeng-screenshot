//
//  VideoEditorTranscriptService.swift
//  Rockshot
//
//  The one place that turns a recording into words. Picks the first engine that handles
//  the locale (SpeechAnalyzer → SFSpeech on-device → remote, only with `allowRemote`),
//  prefers the microphone track, and caches per file + modification date + engine + locale.
//

import AVFoundation
import Foundation

actor VideoEditorTranscriptService {
  static let shared = VideoEditorTranscriptService()

  struct CacheKey: Equatable {
    let url: URL
    let modified: Date?
    let engine: TranscriptEngineID
    let variant: String
    let locale: String
  }

  private let engines: [any TranscriptEngine]
  private var remote: (any TranscriptEngine)?
  private var cache: [(key: CacheKey, result: TranscriptResult)] = []
  private var running: (any TranscriptEngine)?

  /// `engines` in order of preference, on-device ones.
  init(engines: [any TranscriptEngine]? = nil, remote: (any TranscriptEngine)? = nil) {
    self.engines = engines ?? Self.defaultEngines()
    self.remote = remote
  }

  nonisolated static func defaultEngines() -> [any TranscriptEngine] {
    var engines: [any TranscriptEngine] = []
    if #available(macOS 26.0, *) { engines.append(SpeechAnalyzerEngine()) }
    engines.append(SFSpeechChunkedEngine())
    return engines
  }

  /// Sets the engine used for opt-in remote transcription (from Settings → AI).
  func setRemote(_ engine: (any TranscriptEngine)?) {
    remote = engine
  }

  /// The engine `transcribe` would use, and whether it first needs a model download.
  func plan(locale: Locale, allowRemote: Bool = false) async -> (engine: any TranscriptEngine, availability: TranscriptEngineAvailability)? {
    for engine in engines {
      let availability = await engine.availability(for: locale)
      if availability != .unsupported { return (engine, availability) }
    }
    if allowRemote, let remote, await remote.availability(for: locale) != .unsupported {
      return (remote, .available)
    }
    return nil
  }

  func transcribe(
    asset: AVAsset,
    roles: [VideoEditorAudioTrackRole],
    locale: Locale,
    contextualStrings: [String] = [],
    allowRemote: Bool = false,
    progress: (@Sendable (TranscriptProgress) -> Void)? = nil
  ) async throws -> TranscriptResult {
    let all = try await asset.loadTracks(withMediaType: .audio)
    guard !all.isEmpty else { throw VideoEditorTranscriptError.noAudio }
    let microphone = zip(all, roles).filter { $0.1 == .microphone }.map(\.0)
    let tracks = microphone.isEmpty ? all : microphone

    guard let (engine, _) = await plan(locale: locale, allowRemote: allowRemote) else {
      throw VideoEditorTranscriptError.unsupported(locale.identifier)
    }
    let key = Self.key(asset: asset, engine: engine.id, locale: locale)
    if let key, let hit = cache.first(where: { $0.key == key }) { return hit.result }

    return try await runAndCache(
      engine: engine,
      cacheKey: key,
      asset: asset,
      tracks: tracks,
      locale: locale,
      contextualStrings: contextualStrings,
      progress: progress
    )
  }

  /// Transcribes using the user's selected recognizer in Settings › AI (or Automatic: Qwen3-ASR 0.6B when
  /// installed on disk, otherwise Apple SpeechAnalyzer / SFSpeech).
  func transcribeWithSelectedRecognizer(
    asset: AVAsset,
    roles: [VideoEditorAudioTrackRole],
    locale: Locale,
    contextualStrings: [String] = [],
    selectionOverride: CaptionRecognizerSelection? = nil,
    defaults: UserDefaults = .standard,
    progress: (@Sendable (TranscriptProgress) -> Void)? = nil
  ) async throws -> TranscriptResult {
    let all = try await asset.loadTracks(withMediaType: .audio)
    guard !all.isEmpty else { throw VideoEditorTranscriptError.noAudio }
    let microphone = zip(all, roles).filter { $0.1 == .microphone }.map(\.0)
    let tracks = microphone.isEmpty ? all : microphone

    let selection = selectionOverride
      ?? CaptionRecognizerSelection(persistedValue: defaults.string(forKey: PreferencesKeys.videoEditorCaptionRecognizer))

    switch selection {
    case .automatic:
      let qwen = Qwen3ASREngine(modelID: "qwen3-asr")
      if await qwen.availability(for: locale) == .available {
        let key = Self.key(asset: asset, engine: .localASR, variant: "qwen3-asr", locale: locale)
        if let key, let hit = cache.first(where: { $0.key == key }) { return hit.result }
        do {
          return try await runAndCache(
            engine: qwen,
            cacheKey: key,
            asset: asset,
            tracks: tracks,
            locale: locale,
            contextualStrings: contextualStrings,
            progress: progress
          )
        } catch is CancellationError {
          throw CancellationError()
        } catch {
          // Graceful fallback to Apple on-device speech if local binary invocation fails unexpectedly.
        }
      }
      return try await transcribe(
        asset: asset,
        roles: roles,
        locale: locale,
        contextualStrings: contextualStrings,
        allowRemote: false,
        progress: progress
      )

    case .appleSpeech:
      return try await transcribe(
        asset: asset,
        roles: roles,
        locale: locale,
        contextualStrings: contextualStrings,
        allowRemote: false,
        progress: progress
      )

    case .localModel(let modelID):
      let engine = Qwen3ASREngine(modelID: modelID)
      let key = Self.key(asset: asset, engine: .localASR, variant: modelID, locale: locale)
      if let key, let hit = cache.first(where: { $0.key == key }) { return hit.result }
      return try await runAndCache(
        engine: engine,
        cacheKey: key,
        asset: asset,
        tracks: tracks,
        locale: locale,
        contextualStrings: contextualStrings,
        progress: progress
      )

    case .cloudProvider(let providerID):
      let engine = CloudASREngine(providerID: providerID, defaults: defaults)
      let key = Self.key(asset: asset, engine: .cloudASR, variant: providerID, locale: locale)
      if let key, let hit = cache.first(where: { $0.key == key }) { return hit.result }
      return try await runAndCache(
        engine: engine,
        cacheKey: key,
        asset: asset,
        tracks: tracks,
        locale: locale,
        contextualStrings: contextualStrings,
        progress: progress
      )

    case .customEndpoint(let modelUUID):
      guard let data = defaults.data(forKey: PreferencesKeys.ocrCustomModels),
            let models = try? JSONDecoder().decode([CustomOCRModel].self, from: data),
            let model = models.first(where: { $0.id == modelUUID })
      else {
        throw VideoEditorTranscriptError.failed("Selected transcription endpoint was not found")
      }
      let engine = RemoteTranscriptionEngine(model: model, userOptedIn: true)
      let key = Self.key(asset: asset, engine: .remote, variant: modelUUID.uuidString, locale: locale)
      if let key, let hit = cache.first(where: { $0.key == key }) { return hit.result }
      return try await runAndCache(
        engine: engine,
        cacheKey: key,
        asset: asset,
        tracks: tracks,
        locale: locale,
        contextualStrings: contextualStrings,
        progress: progress
      )
    }
  }

  private func runAndCache(
    engine: any TranscriptEngine,
    cacheKey: CacheKey?,
    asset: AVAsset,
    tracks: [AVAssetTrack],
    locale: Locale,
    contextualStrings: [String],
    progress: (@Sendable (TranscriptProgress) -> Void)?
  ) async throws -> TranscriptResult {
    running = engine
    defer { running = nil }
    let result = try await withTaskCancellationHandler {
      try await engine.transcribe(
        asset: asset, tracks: tracks, locale: locale, contextualStrings: contextualStrings, progress: progress
      )
    } onCancel: {
      engine.cancel()
    }
    if let cacheKey {
      cache.append((cacheKey, result))
      if cache.count > 6 { cache.removeFirst() }
    }
    return result
  }

  /// Stops the transcription in flight, if any.
  func cancel() {
    running?.cancel()
  }

  nonisolated static func key(
    asset: AVAsset,
    engine: TranscriptEngineID,
    variant: String = "",
    locale: Locale
  ) -> CacheKey? {
    guard let url = (asset as? AVURLAsset)?.url else { return nil }
    let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    return CacheKey(url: url, modified: modified, engine: engine, variant: variant, locale: locale.identifier)
  }

  /// Adapter for the video-editor agent: words only, on-device engines only.
  nonisolated static func agentWords(
    asset: AVAsset,
    roles: [VideoEditorAudioTrackRole],
    locale: Locale
  ) async throws -> [VideoEditorTranscriptWord] {
    try await shared.transcribe(asset: asset, roles: roles, locale: locale).words
  }
}
