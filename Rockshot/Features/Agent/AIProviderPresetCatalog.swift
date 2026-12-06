//
//  AIProviderPresetCatalog.swift
//  Rockshot
//
/**
 * [INPUT]: depends on CustomOCRModelStore, PreferencesKeys, AgentProviderSelection, TranslationEngineSelection, CloudASRConfigurationStore, and URLSessionProtocol
 * [OUTPUT]: provides AIProviderPresetGroup, AIProviderPreset, and AIProviderPresetCatalog (preset definitions, live /v1/models discovery, and 1-click multi-surface wiring)
 * [POS]: unified provider directory inside Features/Agent; bridges Subcast/Capwise mainstream Chinese, global, and local LLM/VLM providers into Rockshot's shared endpoint store and feature routing matrix
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import Foundation

nonisolated enum AIProviderPresetGroup: String, CaseIterable, Identifiable, Sendable {
  case domestic = "Mainland China & Direct"
  case global = "Global & Gateways"
  case local = "Local Servers (No API Key)"

  var id: String { rawValue }
}

nonisolated struct AIProviderPreset: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let group: AIProviderPresetGroup
  let baseURL: String
  let recommendedModels: [String]
  let visionModels: [String]
  let apiKeyURL: String?
  let requiresKey: Bool
  /// Matching Cloud ASR preset ID when the same API key also powers cloud speech recognition.
  let matchingCloudASRID: String?
  let note: String

  var defaultModel: String { recommendedModels.first ?? "" }
}

enum AIProviderPresetCatalog {
  nonisolated static let presets: [AIProviderPreset] = [
    // Mainland China & Direct
    AIProviderPreset(
      id: "deepseek",
      name: "DeepSeek",
      group: .domestic,
      baseURL: "https://api.deepseek.com/v1",
      recommendedModels: ["deepseek-chat", "deepseek-reasoner"],
      visionModels: [],
      apiKeyURL: "https://platform.deepseek.com/api_keys",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Fast, cost-effective Chinese & English reasoning and translation."
    ),
    AIProviderPreset(
      id: "siliconflow",
      name: "SiliconFlow (硅基流动)",
      group: .domestic,
      baseURL: "https://api.siliconflow.cn/v1",
      recommendedModels: ["Qwen/Qwen3-32B", "Qwen/Qwen2.5-VL-72B-Instruct", "deepseek-ai/DeepSeek-V3"],
      visionModels: ["Qwen/Qwen2.5-VL-72B-Instruct"],
      apiKeyURL: "https://cloud.siliconflow.cn/account/ak",
      requiresKey: true,
      matchingCloudASRID: "siliconflow",
      note: "One key covers Chat, Vision OCR, Translation, and Cloud Qwen3-ASR."
    ),
    AIProviderPreset(
      id: "doubao",
      name: "Volcengine Ark (火山方舟 / 豆包)",
      group: .domestic,
      baseURL: "https://ark.cn-beijing.volces.com/api/v3",
      recommendedModels: ["doubao-seed-1-6-250615", "doubao-1-5-pro-32k-250115"],
      visionModels: ["doubao-seed-1-6-250615"],
      apiKeyURL: "https://console.volcengine.com/ark",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Multimodal Doubao Seed models with tool calling and vision."
    ),
    AIProviderPreset(
      id: "qwen-cn",
      name: "Alibaba Bailian (阿里百炼 Qwen)",
      group: .domestic,
      baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1",
      recommendedModels: ["qwen-plus", "qwen-vl-max", "qwen-turbo"],
      visionModels: ["qwen-vl-max"],
      apiKeyURL: "https://bailian.console.aliyun.com/?apiKey=1",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Official Qwen Plus and Qwen-VL Max OpenAI-compatible gateway."
    ),
    AIProviderPreset(
      id: "zhipu",
      name: "Zhipu BigModel (智谱 GLM)",
      group: .domestic,
      baseURL: "https://open.bigmodel.cn/api/paas/v4",
      recommendedModels: ["glm-4.5-air", "glm-4v-plus", "glm-4-flash"],
      visionModels: ["glm-4v-plus"],
      apiKeyURL: "https://open.bigmodel.cn/usercenter/proj-mgmt/apikeys",
      requiresKey: true,
      matchingCloudASRID: "glm",
      note: "One key covers GLM Chat, Vision, and GLM-ASR-2512."
    ),
    AIProviderPreset(
      id: "moonshot",
      name: "Moonshot Kimi (月之暗面)",
      group: .domestic,
      baseURL: "https://api.moonshot.cn/v1",
      recommendedModels: ["kimi-k2-0905-preview", "moonshot-v1-8k-vision-preview"],
      visionModels: ["moonshot-v1-8k-vision-preview"],
      apiKeyURL: "https://platform.moonshot.cn/console/api-keys",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Kimi K2 and Moonshot Vision endpoints."
    ),
    AIProviderPreset(
      id: "stepfun",
      name: "StepFun (阶跃星辰)",
      group: .domestic,
      baseURL: "https://api.stepfun.com/v1",
      recommendedModels: ["step-2-mini", "step-1v-8k"],
      visionModels: ["step-1v-8k"],
      apiKeyURL: "https://platform.stepfun.com/interface-key",
      requiresKey: true,
      matchingCloudASRID: "stepfun",
      note: "Supports Step Chat, Vision, and StepAudio-2.5-ASR."
    ),
    AIProviderPreset(
      id: "minimax-cn",
      name: "MiniMax",
      group: .domestic,
      baseURL: "https://api.minimaxi.com/v1",
      recommendedModels: ["MiniMax-M1", "MiniMax-Text-01"],
      visionModels: [],
      apiKeyURL: "https://platform.minimaxi.com/user-center/basic-information/interface-key",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Long-context MiniMax reasoning and text models."
    ),
    AIProviderPreset(
      id: "bilibili-free",
      name: "Bilibili Index-Translate 35B (Free)",
      group: .domestic,
      baseURL: "https://index-translate.bilibili.com/v1",
      recommendedModels: ["Index-Translate-35B-A3B"],
      visionModels: [],
      apiKeyURL: nil,
      requiresKey: false,
      matchingCloudASRID: nil,
      note: "Zero-key free subtitle and text translation model."
    ),

    // Global & Gateways
    AIProviderPreset(
      id: "openrouter",
      name: "OpenRouter",
      group: .global,
      baseURL: "https://openrouter.ai/api/v1",
      recommendedModels: ["google/gemini-2.5-flash", "anthropic/claude-sonnet-4", "openai/gpt-4.1-mini"],
      visionModels: ["google/gemini-2.5-flash", "anthropic/claude-sonnet-4", "openai/gpt-4.1-mini"],
      apiKeyURL: "https://openrouter.ai/keys",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Unified router to 300+ Claude, Gemini, OpenAI, and Qwen models."
    ),
    AIProviderPreset(
      id: "openai",
      name: "OpenAI",
      group: .global,
      baseURL: "https://api.openai.com/v1",
      recommendedModels: ["gpt-4.1-mini", "gpt-4o", "o4-mini"],
      visionModels: ["gpt-4.1-mini", "gpt-4o"],
      apiKeyURL: "https://platform.openai.com/api-keys",
      requiresKey: true,
      matchingCloudASRID: "openai",
      note: "Official GPT-4.1/4o Vision, Tools, and Audio Transcription."
    ),
    AIProviderPreset(
      id: "google-gemini",
      name: "Google Gemini API",
      group: .global,
      baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
      recommendedModels: ["gemini-2.5-flash", "gemini-2.5-pro"],
      visionModels: ["gemini-2.5-flash", "gemini-2.5-pro"],
      apiKeyURL: "https://aistudio.google.com/apikey",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Official Gemini OpenAI-compatible multimodal endpoint."
    ),
    AIProviderPreset(
      id: "groq",
      name: "Groq",
      group: .global,
      baseURL: "https://api.groq.com/openai/v1",
      recommendedModels: ["llama-3.3-70b-versatile", "meta-llama/llama-4-scout-17b-16e-instruct"],
      visionModels: ["meta-llama/llama-4-scout-17b-16e-instruct"],
      apiKeyURL: "https://console.groq.com/keys",
      requiresKey: true,
      matchingCloudASRID: "groq",
      note: "Ultra-fast LPU inference + Whisper large-v3-turbo speech."
    ),
    AIProviderPreset(
      id: "xai",
      name: "xAI Grok",
      group: .global,
      baseURL: "https://api.x.ai/v1",
      recommendedModels: ["grok-3-mini", "grok-2-vision-1212"],
      visionModels: ["grok-2-vision-1212"],
      apiKeyURL: "https://console.x.ai",
      requiresKey: true,
      matchingCloudASRID: nil,
      note: "Grok 3 reasoning and vision models."
    ),

    // Local Servers
    AIProviderPreset(
      id: "ollama",
      name: "Ollama (Local)",
      group: .local,
      baseURL: "http://127.0.0.1:11434/v1",
      recommendedModels: ["qwen3:8b", "gemma3:12b", "qwen2.5vl:7b"],
      visionModels: ["gemma3:12b", "qwen2.5vl:7b"],
      apiKeyURL: nil,
      requiresKey: false,
      matchingCloudASRID: nil,
      note: "Runs local Ollama models at 127.0.0.1:11434 with no API key."
    ),
    AIProviderPreset(
      id: "lmstudio",
      name: "LM Studio (Local)",
      group: .local,
      baseURL: "http://127.0.0.1:1234/v1",
      recommendedModels: ["local-model"],
      visionModels: ["local-model"],
      apiKeyURL: nil,
      requiresKey: false,
      matchingCloudASRID: nil,
      note: "Connects to LM Studio's local OpenAI server; click Fetch Models to list loaded models."
    ),
    AIProviderPreset(
      id: "magpie",
      name: "Magpie Local Gateway",
      group: .local,
      baseURL: "http://127.0.0.1:3425/v1",
      recommendedModels: ["default"],
      visionModels: ["default"],
      apiKeyURL: nil,
      requiresKey: false,
      matchingCloudASRID: nil,
      note: "Local model gateway on 127.0.0.1:3425."
    ),
  ]

  /// Queries `GET <baseURL>/models` on any OpenAI-compatible provider and returns sorted model IDs.
  nonisolated static func discoverModels(
    baseURL: String,
    apiKey: String?,
    session: URLSessionProtocol = URLSession.shared
  ) async throws -> [String] {
    guard let modelsURL = modelsEndpointURL(forBaseURL: baseURL) else {
      throw URLError(.badURL)
    }
    var request = URLRequest(url: modelsURL)
    request.httpMethod = "GET"
    request.timeoutInterval = 15
    if let apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines), !apiKey.isEmpty {
      request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
    }
    let (data, response) = try await session.data(for: request)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200 ... 299).contains(status),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    else {
      throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(status)"])
    }

    let items = (root["data"] as? [[String: Any]]) ?? (root["models"] as? [[String: Any]]) ?? []
    var seen = Set<String>()
    let ids = items.compactMap { item -> String? in
      guard let raw = (item["id"] as? String) ?? (item["name"] as? String) else { return nil }
      let cleaned = raw.hasPrefix("models/") ? String(raw.dropFirst("models/".count)) : raw
      return (!cleaned.isEmpty && seen.insert(cleaned).inserted) ? cleaned : nil
    }
    return ids.sorted()
  }

  nonisolated static func modelsEndpointURL(forBaseURL baseURL: String) -> URL? {
    var normalized = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    while normalized.hasSuffix("/") { normalized.removeLast() }
    guard !normalized.isEmpty else { return nil }
    if normalized.hasSuffix("/chat/completions") {
      normalized = String(normalized.dropLast("/chat/completions".count))
    }
    if normalized.hasSuffix("/models") {
      return URL(string: normalized)
    }
    if !normalized.hasSuffix("/v1") && !normalized.contains("/api/v3") && !normalized.contains("/api/paas/v4") && !normalized.contains("/openai") {
      normalized += "/v1"
    }
    return URL(string: normalized + "/models")
  }

  /// Wires a configured `CustomOCRModel` (and optional preset/API key) across Rockshot's AI surfaces in one click.
  @MainActor
  static func applyModelAcrossTasks(
    model: CustomOCRModel,
    preset: AIProviderPreset? = nil,
    rawAPIKey: String? = nil,
    defaults: UserDefaults = .standard
  ) {
    let endpointTag = "endpoint:\(model.id.uuidString)"
    defaults.set(endpointTag, forKey: PreferencesKeys.aiGlobalDefaultProvider)
    defaults.set(AgentProviderSelection.followGlobalDefault.persistedValue, forKey: PreferencesKeys.annotateAgentProvider)
    defaults.set(TranslationEngineSelection.followGlobalDefault.persistedValue, forKey: PreferencesKeys.translateSelectedEngine)

    let supportsVision = preset?.visionModels.contains(model.modelIdentifier) == true
      || model.modelIdentifier.lowercased().contains("vl")
      || model.modelIdentifier.lowercased().contains("vision")
      || model.modelIdentifier.lowercased().contains("gpt-4")
      || model.modelIdentifier.lowercased().contains("gemini")
      || model.modelIdentifier.lowercased().contains("claude")
    if supportsVision {
      defaults.set("custom:\(model.id.uuidString)", forKey: PreferencesKeys.ocrSelectedModel)
    }

    if let asrID = preset?.matchingCloudASRID,
       let key = rawAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines),
       !key.isEmpty {
      try? CloudASRConfigurationStore.shared.update(providerID: asrID, apiKey: key)
    }
  }
}
