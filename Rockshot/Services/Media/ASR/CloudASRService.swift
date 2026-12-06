//
//  CloudASRService.swift
//  Rockshot
//
/**
 * [INPUT]: depends on PreferencesKeys, KeychainPasswordStore, URLSessionProtocol, LocalAudioChunker, TranscriptEngine, and VideoEditorTranscriptTypes
 * [OUTPUT]: provides CloudASRProtocol, CloudASRProviderPreset, CloudASRUserConfig, CloudASRConfigurationStore, and CloudASREngine
 * [POS]: cloud speech-to-text configuration and execution layer inside Services/Media/ASR; supports Volcengine Doubao Flash and OpenAI-compatible audio transcription providers (SiliconFlow, Groq, Zhipu GLM, StepFun, OpenAI, and local ASR servers)
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AVFoundation
import Combine
import Foundation

nonisolated enum CloudASRProtocol: String, Codable, Sendable {
  case doubaoFlash
  case openAITranscriptions
}

nonisolated struct CloudASRProviderPreset: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let note: String
  let wireProtocol: CloudASRProtocol
  let defaultBaseURL: String
  let models: [String]
  let apiKeyURL: String?
  let requiresKey: Bool
  let chunkTargetSeconds: Double
  let chunkMaxSeconds: Double

  var defaultModel: String { models.first ?? "" }

  var supportsVerboseSegments: Bool {
    id == "groq"
  }

  static let presets: [CloudASRProviderPreset] = [
    CloudASRProviderPreset(
      id: "doubao",
      name: "Doubao Flash (火山豆包极速版)",
      note: "High-accuracy Chinese & English flash recognition with utterance timestamps.",
      wireProtocol: .doubaoFlash,
      defaultBaseURL: "https://openspeech.bytedance.com/api/v3",
      models: ["bigmodel"],
      apiKeyURL: "https://console.volcengine.com/speech/app",
      requiresKey: true,
      chunkTargetSeconds: 120.0,
      chunkMaxSeconds: 240.0
    ),
    CloudASRProviderPreset(
      id: "siliconflow",
      name: "SiliconFlow (硅基流动)",
      note: "Cloud Qwen3-ASR-1.7B and FunAudioLLM/SenseVoiceSmall.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "https://api.siliconflow.cn/v1",
      models: ["Qwen/Qwen3-ASR-1.7B", "FunAudioLLM/SenseVoiceSmall"],
      apiKeyURL: "https://cloud.siliconflow.cn/account/ak",
      requiresKey: true,
      chunkTargetSeconds: 20.0,
      chunkMaxSeconds: 38.0
    ),
    CloudASRProviderPreset(
      id: "groq",
      name: "Groq Whisper",
      note: "Ultra-low-latency Whisper large-v3-turbo with segment timestamps.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "https://api.groq.com/openai/v1",
      models: ["whisper-large-v3-turbo", "whisper-large-v3"],
      apiKeyURL: "https://console.groq.com/keys",
      requiresKey: true,
      chunkTargetSeconds: 25.0,
      chunkMaxSeconds: 45.0
    ),
    CloudASRProviderPreset(
      id: "glm",
      name: "Zhipu GLM-ASR (智谱)",
      note: "GLM-ASR-2512 Mandarin & bilingual speech model.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "https://open.bigmodel.cn/api/paas/v4",
      models: ["glm-asr-2512"],
      apiKeyURL: "https://open.bigmodel.cn/usercenter/proj-mgmt/apikeys",
      requiresKey: true,
      chunkTargetSeconds: 18.0,
      chunkMaxSeconds: 28.0
    ),
    CloudASRProviderPreset(
      id: "stepfun",
      name: "StepFun (阶跃星辰)",
      note: "StepAudio-2.5-ASR cloud recognition.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "https://api.stepfun.com/v1",
      models: ["stepaudio-2.5-asr", "step-asr"],
      apiKeyURL: "https://platform.stepfun.com/interface-key",
      requiresKey: true,
      chunkTargetSeconds: 20.0,
      chunkMaxSeconds: 38.0
    ),
    CloudASRProviderPreset(
      id: "openai",
      name: "OpenAI Audio",
      note: "GPT-4o-mini-transcribe and Whisper-1.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "https://api.openai.com/v1",
      models: ["gpt-4o-mini-transcribe", "gpt-4o-transcribe", "whisper-1"],
      apiKeyURL: "https://platform.openai.com/api-keys",
      requiresKey: true,
      chunkTargetSeconds: 25.0,
      chunkMaxSeconds: 45.0
    ),
    CloudASRProviderPreset(
      id: "local-server",
      name: "Local ASR Server (127.0.0.1)",
      note: "Self-hosted OpenAI-compatible /v1/audio/transcriptions service.",
      wireProtocol: .openAITranscriptions,
      defaultBaseURL: "http://127.0.0.1:8765/v1",
      models: ["whisper-1", "qwen3-asr"],
      apiKeyURL: nil,
      requiresKey: false,
      chunkTargetSeconds: 25.0,
      chunkMaxSeconds: 45.0
    ),
  ]

  static func preset(for id: String) -> CloudASRProviderPreset? {
    presets.first { $0.id == id }
  }
}

nonisolated struct CloudASRUserConfig: Codable, Equatable, Sendable {
  var baseURL: String
  var model: String
  var isEnabled: Bool
  var hasAPIKey: Bool
}

nonisolated struct CloudASRResolvedEndpoint: Equatable, Sendable {
  let preset: CloudASRProviderPreset
  let baseURL: String
  let model: String
  let apiKey: String?
}

@MainActor
final class CloudASRConfigurationStore: ObservableObject {
  static let shared = CloudASRConfigurationStore()
  nonisolated static let keychainService = "ai.qiaomu.rockshot.asr"

  @Published private(set) var configs: [String: CloudASRUserConfig] = [:]

  private let defaults: UserDefaults
  private let keychain: KeychainPasswordStoring

  init(
    defaults: UserDefaults = .standard,
    keychain: KeychainPasswordStoring = KeychainPasswordStore(service: CloudASRConfigurationStore.keychainService)
  ) {
    self.defaults = defaults
    self.keychain = keychain
    self.configs = Self.loadConfigs(defaults: defaults, keychain: keychain)
  }

  func reload() {
    configs = Self.loadConfigs(defaults: defaults, keychain: keychain)
  }

  func effectiveConfig(for preset: CloudASRProviderPreset) -> CloudASRUserConfig {
    if let stored = configs[preset.id] {
      return stored
    }
    let hasKey = !(keychain.read(account: preset.id) ?? "").isEmpty
    return CloudASRUserConfig(
      baseURL: preset.defaultBaseURL,
      model: preset.defaultModel,
      isEnabled: !preset.requiresKey || hasKey,
      hasAPIKey: hasKey
    )
  }

  func readAPIKey(for providerID: String) -> String {
    keychain.read(account: providerID) ?? ""
  }

  func update(
    providerID: String,
    baseURL: String? = nil,
    model: String? = nil,
    apiKey: String? = nil
  ) throws {
    guard let preset = CloudASRProviderPreset.preset(for: providerID) else { return }
    var next = effectiveConfig(for: preset)
    if let baseURL {
      let trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
      next.baseURL = trimmed.isEmpty ? preset.defaultBaseURL : trimmed
    }
    if let model {
      let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
      next.model = trimmed.isEmpty ? preset.defaultModel : trimmed
    }
    if let apiKey {
      let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
      if trimmed.isEmpty {
        keychain.delete(account: providerID)
        next.hasAPIKey = false
      } else {
        try keychain.save(trimmed, account: providerID)
        next.hasAPIKey = true
      }
    }
    next.isEnabled = !preset.requiresKey || next.hasAPIKey
    configs[providerID] = next
    persist()
  }

  func isReady(_ preset: CloudASRProviderPreset) -> Bool {
    let cfg = effectiveConfig(for: preset)
    return !cfg.baseURL.isEmpty && !cfg.model.isEmpty && (!preset.requiresKey || cfg.hasAPIKey)
  }

  private func persist() {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    if let data = try? encoder.encode(configs) {
      defaults.set(data, forKey: PreferencesKeys.cloudASRConfigurations)
    }
  }

  nonisolated static func loadConfigs(
    defaults: UserDefaults = .standard,
    keychain: KeychainPasswordStoring = KeychainPasswordStore(service: keychainService)
  ) -> [String: CloudASRUserConfig] {
    var decoded: [String: CloudASRUserConfig] = [:]
    if let data = defaults.data(forKey: PreferencesKeys.cloudASRConfigurations),
       let map = try? JSONDecoder().decode([String: CloudASRUserConfig].self, from: data) {
      decoded = map
    }
    for preset in CloudASRProviderPreset.presets {
      let hasKey = !(keychain.read(account: preset.id) ?? "").isEmpty
      if var existing = decoded[preset.id] {
        existing.hasAPIKey = hasKey
        decoded[preset.id] = existing
      } else if hasKey {
        decoded[preset.id] = CloudASRUserConfig(
          baseURL: preset.defaultBaseURL,
          model: preset.defaultModel,
          isEnabled: true,
          hasAPIKey: true
        )
      }
    }
    return decoded
  }

  nonisolated static func resolvedEndpoint(
    for providerID: String,
    defaults: UserDefaults = .standard,
    keychain: KeychainPasswordStoring = KeychainPasswordStore(service: keychainService)
  ) -> CloudASRResolvedEndpoint? {
    guard let preset = CloudASRProviderPreset.preset(for: providerID) else { return nil }
    let map = loadConfigs(defaults: defaults, keychain: keychain)
    let cfg = map[providerID]
    let baseURL = (cfg?.baseURL).flatMap { $0.isEmpty ? nil : $0 } ?? preset.defaultBaseURL
    let model = (cfg?.model).flatMap { $0.isEmpty ? nil : $0 } ?? preset.defaultModel
    let key = keychain.read(account: providerID)
    if preset.requiresKey && (key ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return nil
    }
    return CloudASRResolvedEndpoint(preset: preset, baseURL: baseURL, model: model, apiKey: key)
  }
}

// ============================================================
// MARK: - Cloud ASR Engine
// ============================================================

nonisolated final class CloudASREngine: TranscriptEngine {
  let id: TranscriptEngineID = .cloudASR
  let providerID: String
  private let defaults: UserDefaults
  private let keychain: KeychainPasswordStoring
  private let session: URLSessionProtocol
  private let cancelFlag = TranscriptCancelFlag()

  private static let doubaoResourceID = "volc.bigasr.auc_turbo"

  init(
    providerID: String,
    defaults: UserDefaults = .standard,
    keychain: KeychainPasswordStoring = KeychainPasswordStore(service: CloudASRConfigurationStore.keychainService),
    session: URLSessionProtocol = URLSession.shared
  ) {
    self.providerID = providerID
    self.defaults = defaults
    self.keychain = keychain
    self.session = session
  }

  func availability(for locale: Locale) async -> TranscriptEngineAvailability {
    CloudASRConfigurationStore.resolvedEndpoint(
      for: providerID,
      defaults: defaults,
      keychain: keychain
    ) != nil ? .available : .unsupported
  }

  func transcribe(
    asset: AVAsset,
    tracks: [AVAssetTrack],
    locale: Locale,
    contextualStrings: [String],
    progress: (@Sendable (TranscriptProgress) -> Void)?
  ) async throws -> TranscriptResult {
    cancelFlag.reset()
    guard let endpoint = CloudASRConfigurationStore.resolvedEndpoint(
      for: providerID,
      defaults: defaults,
      keychain: keychain
    ) else {
      throw VideoEditorTranscriptError.remoteNotAllowed
    }

    let samples = try await LocalAudioChunker.loadMono16kSamples(asset: asset, tracks: tracks)
    try cancelFlag.check()
    guard !samples.isEmpty else { return TranscriptResult(words: []) }

    let chunks = LocalAudioChunker.splitAtSilence(
      samples: samples,
      targetSeconds: endpoint.preset.chunkTargetSeconds,
      maxSeconds: endpoint.preset.chunkMaxSeconds
    )
    guard !chunks.isEmpty else { return TranscriptResult(words: []) }

    let contextPrompt = String(contextualStrings.joined(separator: ", ").prefix(600))
    var allWords: [VideoEditorTranscriptWord] = []

    for (index, chunk) in chunks.enumerated() {
      try cancelFlag.check()
      let wavData = LocalAudioChunker.encodeWAV16kMono(samples: samples[chunk.sampleRange])
      let chunkWords = try await transcribeChunkWithRetry(
        endpoint: endpoint,
        wavData: wavData,
        chunkStart: chunk.start,
        chunkEnd: chunk.end,
        locale: locale,
        contextPrompt: contextPrompt
      )
      allWords.append(contentsOf: chunkWords)
      progress?(.transcribing(fraction: Double(index + 1) / Double(chunks.count)))
    }

    return TranscriptResult(words: allWords)
  }

  func cancel() {
    cancelFlag.cancel()
  }

  /// Sends a short 0.4s silent WAV sample to validate endpoint URL, credentials, and model availability.
  static func testConnection(
    endpoint: CloudASRResolvedEndpoint,
    session: URLSessionProtocol = URLSession.shared
  ) async throws -> Int {
    let start = Date()
    let silentSamples = [Float](repeating: 0, count: 6_400)
    let wav = LocalAudioChunker.encodeWAV16kMono(samples: silentSamples[...])
    let engine = CloudASREngine(providerID: endpoint.preset.id, session: session)
    _ = try await engine.sendSingleChunk(
      endpoint: endpoint,
      wavData: wav,
      chunkStart: 0,
      chunkEnd: 0.4,
      locale: Locale(identifier: "zh-Hans"),
      contextPrompt: ""
    )
    return max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
  }

  // ============================================================
  // MARK: - Wire Protocols & Retry
  // ============================================================

  private func transcribeChunkWithRetry(
    endpoint: CloudASRResolvedEndpoint,
    wavData: Data,
    chunkStart: TimeInterval,
    chunkEnd: TimeInterval,
    locale: Locale,
    contextPrompt: String
  ) async throws -> [VideoEditorTranscriptWord] {
    var lastError: Error = VideoEditorTranscriptError.failed("Cloud ASR failed")
    for attempt in 0 ..< 3 {
      try cancelFlag.check()
      if attempt > 0 {
        let backoffNanoseconds = UInt64(pow(2.0, Double(attempt)) * 800_000_000)
        try await Task.sleep(nanoseconds: backoffNanoseconds)
      }
      do {
        return try await sendSingleChunk(
          endpoint: endpoint,
          wavData: wavData,
          chunkStart: chunkStart,
          chunkEnd: chunkEnd,
          locale: locale,
          contextPrompt: contextPrompt
        )
      } catch let err as CloudASRHTTPFailure {
        if !err.isRetryable {
          throw VideoEditorTranscriptError.failed(err.message)
        }
        lastError = VideoEditorTranscriptError.failed(err.message)
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        lastError = error
      }
    }
    throw lastError
  }

  private struct CloudASRHTTPFailure: Error {
    let statusCode: Int
    let message: String
    let isRetryable: Bool
  }

  func sendSingleChunk(
    endpoint: CloudASRResolvedEndpoint,
    wavData: Data,
    chunkStart: TimeInterval,
    chunkEnd: TimeInterval,
    locale: Locale,
    contextPrompt: String
  ) async throws -> [VideoEditorTranscriptWord] {
    let request = try Self.buildRequest(
      endpoint: endpoint,
      wavData: wavData,
      locale: locale,
      contextPrompt: contextPrompt
    )
    let (data, response) = try await session.data(for: request)
    try cancelFlag.check()
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200 ... 299).contains(status) else {
      let detail = Self.extractErrorMessage(from: data) ?? "HTTP \(status)"
      let retryable = status == 429 || status >= 500
      throw CloudASRHTTPFailure(statusCode: status, message: "\(endpoint.preset.name): \(detail)", isRetryable: retryable)
    }

    switch endpoint.preset.wireProtocol {
    case .doubaoFlash:
      return try Self.parseDoubaoResponse(data, chunkStart: chunkStart, chunkEnd: chunkEnd)
    case .openAITranscriptions:
      return try Self.parseOpenAIResponse(data, chunkStart: chunkStart, chunkEnd: chunkEnd)
    }
  }

  static func buildRequest(
    endpoint: CloudASRResolvedEndpoint,
    wavData: Data,
    locale: Locale,
    contextPrompt: String
  ) throws -> URLRequest {
    var base = endpoint.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    while base.hasSuffix("/") { base.removeLast() }

    switch endpoint.preset.wireProtocol {
    case .doubaoFlash:
      let urlString = base.hasSuffix("/auc/bigmodel/recognize/flash")
        ? base
        : "\(base)/auc/bigmodel/recognize/flash"
      guard let url = URL(string: urlString) else {
        throw VideoEditorTranscriptError.failed("Invalid Doubao URL")
      }
      var reqOptions: [String: Any] = [
        "enable_itn": true,
        "enable_punc": true,
        "model_name": endpoint.model,
        "show_utterances": true,
      ]
      if !contextPrompt.isEmpty {
        reqOptions["corpus"] = ["context": contextPrompt]
      }
      let payload: [String: Any] = [
        "audio": ["data": wavData.base64EncodedString()],
        "request": reqOptions,
        "user": ["uid": "rockshot"],
      ]
      var request = URLRequest(url: url)
      request.httpMethod = "POST"
      request.timeoutInterval = 90
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      if let key = endpoint.apiKey, !key.isEmpty {
        request.setValue(key, forHTTPHeaderField: "X-Api-Key")
      }
      request.setValue(doubaoResourceID, forHTTPHeaderField: "X-Api-Resource-Id")
      request.setValue(UUID().uuidString, forHTTPHeaderField: "X-Api-Request-Id")
      request.setValue("-1", forHTTPHeaderField: "X-Api-Sequence")
      request.httpBody = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
      return request

    case .openAITranscriptions:
      guard let url = RemoteTranscriptionEngine.endpointURL(forBaseURL: base) else {
        throw VideoEditorTranscriptError.failed("Invalid transcription URL")
      }
      let wantsVerbose = endpoint.preset.supportsVerboseSegments
        || (endpoint.preset.id == "openai" && endpoint.model == "whisper-1")
      let boundary = "rockshot-asr-\(UUID().uuidString)"
      var fields: [(String, String)] = [
        ("model", endpoint.model),
        ("response_format", wantsVerbose ? "verbose_json" : "json"),
      ]
      if wantsVerbose {
        fields.append(("timestamp_granularities[]", "word"))
        fields.append(("timestamp_granularities[]", "segment"))
      }
      if !contextPrompt.isEmpty && wantsVerbose {
        fields.append(("prompt", contextPrompt))
      }

      var body = Data()
      func append(_ str: String) { body.append(Data(str.utf8)) }
      for (name, value) in fields {
        append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n")
      }
      append("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"chunk.wav\"\r\nContent-Type: audio/wav\r\n\r\n")
      body.append(wavData)
      append("\r\n--\(boundary)--\r\n")

      var request = URLRequest(url: url)
      request.httpMethod = "POST"
      request.timeoutInterval = 90
      request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
      if let key = endpoint.apiKey, !key.isEmpty {
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
      }
      request.httpBody = body
      return request
    }
  }

  static func parseDoubaoResponse(
    _ data: Data,
    chunkStart: TimeInterval,
    chunkEnd: TimeInterval
  ) throws -> [VideoEditorTranscriptWord] {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw VideoEditorTranscriptError.failed("Unreadable Doubao response")
    }
    let result = (root["result"] as? [String: Any]) ?? root
    if let utterances = result["utterances"] as? [[String: Any]], !utterances.isEmpty {
      var words: [VideoEditorTranscriptWord] = []
      for utt in utterances {
        let text = LocalAudioChunker.stripASRControlTags((utt["text"] as? String) ?? "")
        guard !text.isEmpty else { continue }
        let startMS = (utt["start_time"] as? NSNumber)?.doubleValue ?? 0
        let endMS = (utt["end_time"] as? NSNumber)?.doubleValue ?? (startMS + 500)
        let uStart = chunkStart + startMS / 1000.0
        let uEnd = max(uStart + 0.08, chunkStart + endMS / 1000.0)

        if let rawWords = utt["words"] as? [[String: Any]], !rawWords.isEmpty {
          let timed = rawWords.compactMap { w -> VideoEditorTranscriptWord? in
            guard let wText = (w["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !wText.isEmpty,
                  let ws = (w["start_time"] as? NSNumber)?.doubleValue
            else { return nil }
            let we = (w["end_time"] as? NSNumber)?.doubleValue ?? (ws + 80)
            let s = chunkStart + ws / 1000.0
            let e = max(s + 0.04, chunkStart + we / 1000.0)
            return VideoEditorTranscriptWord(start: s, duration: e - s, text: wText)
          }
          if !timed.isEmpty {
            words.append(contentsOf: timed)
            continue
          }
        }
        words.append(contentsOf: LocalAudioChunker.distributeWords(text: text, start: uStart, end: uEnd))
      }
      return words
    }

    if let text = result["text"] as? String {
      return LocalAudioChunker.distributeWords(text: text, start: chunkStart, end: chunkEnd)
    }
    return []
  }

  static func parseOpenAIResponse(
    _ data: Data,
    chunkStart: TimeInterval,
    chunkEnd: TimeInterval
  ) throws -> [VideoEditorTranscriptWord] {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw VideoEditorTranscriptError.failed("Unreadable transcription response")
    }
    if let rawWords = root["words"] as? [[String: Any]], !rawWords.isEmpty {
      let parsed = rawWords.compactMap { item -> VideoEditorTranscriptWord? in
        guard let text = (item["word"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty,
              let s = (item["start"] as? NSNumber)?.doubleValue,
              let e = (item["end"] as? NSNumber)?.doubleValue
        else { return nil }
        return VideoEditorTranscriptWord(
          start: chunkStart + s,
          duration: max(0.04, e - s),
          text: LocalAudioChunker.stripASRControlTags(text)
        )
      }.filter { !$0.text.isEmpty }
      if !parsed.isEmpty { return parsed }
    }

    if let segments = root["segments"] as? [[String: Any]], !segments.isEmpty {
      var words: [VideoEditorTranscriptWord] = []
      for seg in segments {
        guard let text = seg["text"] as? String,
              let s = (seg["start"] as? NSNumber)?.doubleValue,
              let e = (seg["end"] as? NSNumber)?.doubleValue
        else { continue }
        words.append(contentsOf: LocalAudioChunker.distributeWords(
          text: text,
          start: chunkStart + s,
          end: max(chunkStart + s + 0.08, chunkStart + e)
        ))
      }
      if !words.isEmpty { return words }
    }

    if let text = root["text"] as? String {
      return LocalAudioChunker.distributeWords(text: text, start: chunkStart, end: chunkEnd)
    }
    return []
  }

  private static func extractErrorMessage(from data: Data) -> String? {
    guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      return String(data: data.prefix(160), encoding: .utf8)
    }
    if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String {
      return msg
    }
    if let err = obj["error"] as? String {
      return err
    }
    if let msg = obj["message"] as? String {
      return msg
    }
    return nil
  }
}
