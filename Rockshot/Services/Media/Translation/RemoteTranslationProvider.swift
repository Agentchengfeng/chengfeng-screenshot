//
//  RemoteTranslationProvider.swift
//  Rockshot
//
//  Translates text through a remote engine: a custom OpenAI-compatible endpoint
//  or an agent CLI.
//

import Foundation

/// Sends one prompt to a remote engine and returns its text reply.
struct TranslationPromptCompleter {
  let complete: @MainActor (String) async throws -> String
  private let completeWithSystem: (@MainActor (_ system: String, _ user: String, _ fallbackPrompt: String) async throws -> String)?

  init(_ complete: @escaping @MainActor (String) async throws -> String) {
    self.complete = complete
    self.completeWithSystem = nil
  }

  init(
    complete: @escaping @MainActor (String) async throws -> String,
    completeWithSystem: @escaping @MainActor (_ system: String, _ user: String, _ fallbackPrompt: String) async throws -> String
  ) {
    self.complete = complete
    self.completeWithSystem = completeWithSystem
  }

  @MainActor
  func complete(system: String, user: String, fallbackPrompt: String) async throws -> String {
    if let completeWithSystem {
      return try await completeWithSystem(system, user, fallbackPrompt)
    }
    return try await complete(fallbackPrompt)
  }

  static func endpoint(
    _ model: CustomOCRModel,
    keychainStore: OCRKeychainStoring = OCRKeychainStore(),
    session: URLSessionProtocol = URLSession.shared,
    timeout: TimeInterval
  ) -> TranslationPromptCompleter {
    let client = OpenAICompatibleChatClient(model: model, keychainStore: keychainStore, session: session, timeout: timeout)
    return TranslationPromptCompleter(
      complete: { prompt in
        try await client.complete(messages: [
          ChatCompletionMessage(role: "user", text: prompt),
        ])
      },
      completeWithSystem: { system, user, fallbackPrompt in
        do {
          return try await client.complete(messages: [
            ChatCompletionMessage(role: "system", text: system),
            ChatCompletionMessage(role: "user", text: user),
          ])
        } catch RemoteOCRError.httpStatus(400, _) {
          return try await client.complete(messages: [
            ChatCompletionMessage(role: "user", text: fallbackPrompt),
          ])
        }
      }
    )
  }

  static func agentCLI(_ kind: AnnotateAgentCLIKind) -> TranslationPromptCompleter {
    TranslationPromptCompleter { prompt in
      try await AgentCLITextRunner(kind: kind).complete(prompt)
    }
  }

  static func engine(_ engine: RemoteTranslationEngine, endpointTimeout: TimeInterval) -> TranslationPromptCompleter {
    switch engine {
    case .freeGoogle:
      return TranslationPromptCompleter { prompt in prompt }
    case .freeBilibili:
      return .endpoint(BilibiliIndexTranslator.freeModel, timeout: endpointTimeout)
    case .endpoint(let model):
      return .endpoint(model, timeout: endpointTimeout)
    case .agentCLI(let kind):
      return .agentCLI(kind)
    }
  }
}

struct RemoteTranslationProvider {
  private let completer: TranslationPromptCompleter
  private let directEngine: RemoteTranslationEngine?

  init(
    model: CustomOCRModel,
    keychainStore: OCRKeychainStoring = OCRKeychainStore(),
    session: URLSessionProtocol = URLSession.shared,
    timeout: TimeInterval = 60
  ) {
    completer = .endpoint(model, keychainStore: keychainStore, session: session, timeout: timeout)
    directEngine = nil
  }

  init(engine: RemoteTranslationEngine) {
    completer = .engine(engine, endpointTimeout: 60)
    directEngine = engine
  }

  init(completer: TranslationPromptCompleter) {
    self.completer = completer
    directEngine = nil
  }

  func translate(_ text: String, to target: TranslationLanguage) async throws -> String {
    if directEngine == .freeGoogle {
      let translated = try await FreeWebTranslator.translateSingle(text, targetLanguage: target.identifier)
        .trimmingCharacters(in: .whitespacesAndNewlines)
      guard !translated.isEmpty else { throw RemoteOCRError.invalidResponse }
      return translated
    }
    let content = try await completer.complete(
      system: Self.systemInstruction(target: target),
      user: text,
      fallbackPrompt: Self.prompt(text: text, target: target)
    )
    let translated = Self.stripWrapperTags(from: content)
    guard !translated.isEmpty else {
      throw RemoteOCRError.invalidResponse
    }
    return translated
  }

  static func systemInstruction(target: TranslationLanguage) -> String {
    """
    Translate the user's text into \(target.englishName) (\(target.identifier)). \
    Keep the original line breaks and paragraph structure. \
    Output only the translation, with no explanation, no quotes, and no tags.
    """
  }

  /// Fallback single-message prompt for endpoints that reject the `system` role or CLI runners.
  static func prompt(text: String, target: TranslationLanguage) -> String {
    """
    Translate the text between <text> tags into \(target.englishName) (\(target.identifier)). \
    Keep the original line breaks and paragraph structure. \
    Output only the translation, with no explanation, no quotes, and no tags.

    <text>
    \(text)
    </text>
    """
  }

  /// Strips accidental `<text>...</text>` wrapper tags if echoed by a model.
  static func stripWrapperTags(from raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let lower = trimmed.lowercased()
    guard lower.hasPrefix("<text>"), lower.hasSuffix("</text>"), trimmed.count >= 13 else {
      return trimmed
    }
    let start = trimmed.index(trimmed.startIndex, offsetBy: 6)
    let end = trimmed.index(trimmed.endIndex, offsetBy: -7)
    return String(trimmed[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
