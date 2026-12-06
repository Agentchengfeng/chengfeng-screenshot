//
//  VideoEditorCaptionTranslator.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Combine、SwiftUI、Translation 框架与 AppleTranslationAvailability / BlockTranslator / RemoteBlockTranslator
 * [OUTPUT]: 提供 VideoEditorCaptionTranslationError、VideoEditorCaptionTranslator 与 VideoEditorCaptionTranslationHost
 * [POS]: 视频编辑器字幕翻译协调器与隐藏 SwiftUI .translationTask 宿主；在离线语言包未安装（.supported / .unsupported）时拒绝挂载 .translationTask 并无感走 FreeWebTranslator
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Combine
import SwiftUI
import Translation

nonisolated enum VideoEditorCaptionTranslationError: Error, Equatable {
  case requiresMacOS15
}

@MainActor
final class VideoEditorCaptionTranslator: ObservableObject {
  struct Request: Equatable {
    let token: UUID
    let texts: [String]
    let sourceLanguageIdentifier: String?
    let targetLanguageIdentifier: String
  }

  typealias RemoteFallbackRunner = @Sendable (
    _ texts: [String],
    _ target: TranslationLanguage
  ) async throws -> BlockTranslationOutput

  /// What the host should translate next; nil when idle.
  @Published private(set) var request: Request?
  private var continuation: CheckedContinuation<BlockTranslationOutput, Error>?
  private var token: UUID?

  /// Explicit and nonisolated: the synthesized main-actor deinit hops through the
  /// back-deployed swift_task_deinitOnExecutor, which aborts on macOS 13-15 (#668).
  nonisolated deinit {}

  /// Non-blocking entry point used by 1-click Bilingual Captions and Agent `translate_captions`:
  /// checks `LanguageAvailability().status(from:to:)` BEFORE posting a `.translationTask` request.
  /// If offline packs are not `.installed`, routes straight to `FreeWebTranslator` (`RemoteBlockTranslator(engine: .freeGoogle)`).
  func translateNonBlocking(
    _ texts: [String],
    sourceLanguage: String?,
    target: TranslationLanguage,
    route: TranslationRoute,
    availabilityChecker: AppleTranslationAvailability.Checker = AppleTranslationAvailability.status,
    remoteFallback: RemoteFallbackRunner = { blocks, targetLang in
      try await RemoteBlockTranslator(engine: .freeGoogle).translate(blocks, to: targetLang)
    }
  ) async throws -> (output: BlockTranslationOutput, effectiveRoute: TranslationRoute) {
    let sampleText = texts.prefix(12).joined(separator: "\n")
    let resolved = await AppleTranslationAvailability.nonBlockingRoute(
      for: route,
      sourceLanguageIdentifier: sourceLanguage,
      sampleText: sampleText,
      targetLanguageIdentifier: target.identifier,
      checker: availabilityChecker
    )

    if case .remote(.freeGoogle) = resolved.route, route != .remote(.freeGoogle) {
      let output = try await remoteFallback(texts, target)
      return (output, .remote(.freeGoogle))
    }

    do {
      let output = try await translate(
        texts,
        sourceLanguage: resolved.resolvedSourceIdentifier ?? sourceLanguage,
        target: target,
        route: resolved.route
      )
      return (output, resolved.route)
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      if case .apple = resolved.route {
        let output = try await remoteFallback(texts, target)
        return (output, .remote(.freeGoogle))
      }
      throw error
    }
  }

  /// One result per text, in order (nil = nothing came back for it).
  func translate(
    _ texts: [String],
    sourceLanguage: String?,
    target: TranslationLanguage,
    route: TranslationRoute
  ) async throws -> BlockTranslationOutput {
    switch route {
    case .remote(let engine):
      return try await RemoteBlockTranslator(engine: engine).translate(texts, to: target)
    case .unavailable:
      throw VideoEditorCaptionTranslationError.requiresMacOS15
    case .apple:
      try Task.checkCancellation()
      // Apple Translation rejects source languages it doesn't know; let it detect those.
      let source = sourceLanguage.flatMap { identifier -> String? in
        let code = VideoEditorAgentToolbox.languageCode(identifier)
        return TranslationLanguage.all.contains { VideoEditorAgentToolbox.languageCode($0.identifier) == code } ? identifier : nil
      }
      let token = UUID()
      return try await withTaskCancellationHandler {
        try await withCheckedThrowingContinuation { continuation in
          finish(with: .failure(CancellationError()))
          self.continuation = continuation
          self.token = token
          request = Request(
            token: token, texts: texts, sourceLanguageIdentifier: source, targetLanguageIdentifier: target.identifier
          )
        }
      } onCancel: {
        Task { @MainActor [weak self] in self?.complete(token: token, result: .failure(CancellationError())) }
      }
    }
  }

  func complete(token: UUID, result: Result<BlockTranslationOutput, Error>) {
    guard self.token == token else { return }
    request = nil
    finish(with: result)
  }

  private func finish(with result: Result<BlockTranslationOutput, Error>) {
    guard let continuation else { return }
    self.continuation = nil
    self.token = nil
    continuation.resume(with: result)
  }

  /// Error text for the model, which relays it to the user.
  static func message(for error: Error) -> String? {
    if error as? VideoEditorCaptionTranslationError == .requiresMacOS15 {
      return "Translating needs macOS 15 or later, or a translation endpoint in Rockshot's settings. Tell the user."
    }
    guard #available(macOS 15.0, *), !(error is CancellationError) else { return nil }
    switch AppleTranslationRunner.failure(from: error) {
    case .unsupportedLanguagePair:
      return "Apple Translation can't translate between these languages. Tell the user; a translation endpoint in Rockshot's settings may."
    case .unableToIdentifyLanguage:
      return "Apple Translation couldn't tell which language the captions are in. Tell the user."
    case .cancelled:
      return "The language download was cancelled, so nothing was translated."
    case .other(let detail):
      return "The translation failed (\(detail)). Tell the user."
    }
  }
}

// MARK: - Host

/// Hidden host that runs Apple Translation requests for the editor window ONLY after
/// verifying `LanguageAvailability().status(from:to:) == .installed`.
struct VideoEditorCaptionTranslationHost: ViewModifier {
  @ObservedObject var translator: VideoEditorCaptionTranslator

  func body(content: Content) -> some View {
    if #available(macOS 15.0, *) {
      content.background {
        if translator.request != nil {
          VideoEditorCaptionTranslationTaskView(translator: translator)
        }
      }
    } else {
      content
    }
  }
}

@available(macOS 15.0, *)
private struct VideoEditorCaptionTranslationTaskView: View {
  @ObservedObject var translator: VideoEditorCaptionTranslator
  @State private var configuration: TranslationSession.Configuration?
  @State private var pending: VideoEditorCaptionTranslator.Request?

  var body: some View {
    Color.clear
      .frame(width: 1, height: 1)
      .allowsHitTesting(false)
      .accessibilityHidden(true)
      .translationTask(configuration) { @MainActor session in
        guard let request = pending else { return }
        pending = nil
        do {
          let output = try await AppleBlockTranslator.run(request.texts, session: session)
          translator.complete(token: request.token, result: .success(output))
        } catch {
          translator.complete(token: request.token, result: .failure(error))
        }
      }
      .onAppear { sync(translator.request) }
      .onChange(of: translator.request) { sync($0) }
  }

  /// Verifies `LanguageAvailability` BEFORE assigning `configuration` so `.translationTask`
  /// NEVER triggers macOS's blocking `"Download Languages to Translate"` sheet.
  private func sync(_ request: VideoEditorCaptionTranslator.Request?) {
    guard let request, request != pending else { return }
    pending = request

    Task { @MainActor in
      let sample = request.texts.prefix(12).joined(separator: "\n")
      let resolvedSource = AppleTranslationAvailability.detectSourceIdentifier(
        explicit: request.sourceLanguageIdentifier,
        sampleText: sample
      )
      let availability = await AppleTranslationAvailability.status(
        sourceLanguageIdentifier: resolvedSource ?? request.sourceLanguageIdentifier,
        sampleText: sample,
        targetLanguageIdentifier: request.targetLanguageIdentifier
      )

      guard pending == request else { return }

      if availability == .installed, let installedSource = resolvedSource {
        let next = TranslationSession.Configuration(
          source: Locale.Language(identifier: installedSource),
          target: Locale.Language(identifier: request.targetLanguageIdentifier)
        )
        if configuration?.source == next.source, configuration?.target == next.target {
          configuration?.invalidate()
        } else {
          configuration = next
        }
      } else {
        // Offline packs are not installed: DO NOT mount `.translationTask`; route to FreeWebTranslator.
        pending = nil
        let target = TranslationLanguage.language(for: request.targetLanguageIdentifier)
          ?? TranslationLanguage(identifier: request.targetLanguageIdentifier)
        do {
          let output = try await RemoteBlockTranslator(engine: .freeGoogle).translate(request.texts, to: target)
          translator.complete(token: request.token, result: .success(output))
        } catch {
          translator.complete(token: request.token, result: .failure(error))
        }
      }
    }
  }
}
