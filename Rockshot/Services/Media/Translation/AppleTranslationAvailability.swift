//
//  AppleTranslationAvailability.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation、Translation 框架（LanguageAvailability）与 AppleTranslationRunner / TranslationEngineResolver
 * [OUTPUT]: 提供 AppleTranslationAvailabilityStatus 与 AppleTranslationAvailability（非阻塞离线语言包检测与自动路由降级）
 * [POS]: Services/Media/Translation 内的前置可用性守卫；在挂载 SwiftUI .translationTask 前检查离线包是否已 .installed，未安装时无感切换至 FreeWebTranslator，彻底消除 macOS "Download Languages to Translate" 阻塞弹窗
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation
import Translation

nonisolated enum AppleTranslationAvailabilityStatus: String, Equatable, Sendable {
  case installed
  case supported
  case unsupported
}

nonisolated enum AppleTranslationAvailability {
  typealias Checker = @Sendable (
    _ sourceLanguageIdentifier: String?,
    _ sampleText: String,
    _ targetLanguageIdentifier: String
  ) async -> AppleTranslationAvailabilityStatus

  /// Canonicalizes BCP-47 identifiers so `LanguageAvailability` receives identifiers Apple Translation recognizes.
  static func canonicalLocaleIdentifier(_ raw: String?) -> String? {
    guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
      return nil
    }
    let lower = trimmed.lowercased().replacingOccurrences(of: "_", with: "-")
    if lower.hasPrefix("zh") {
      let isTraditional = ["hant", "tw", "hk", "mo"].contains { lower.contains($0) }
      return isTraditional ? "zh-Hant" : "zh-Hans"
    }
    let primary = String(lower.split(separator: "-").first ?? Substring(lower))
    if let match = TranslationLanguage.all.first(where: { $0.identifier.lowercased() == primary }) {
      return match.identifier
    }
    return trimmed
  }

  /// Resolves the best source language identifier from sample text first, falling back to an explicit speech locale.
  static func detectSourceIdentifier(explicit: String?, sampleText: String) -> String? {
    let trimmedSample = sampleText.trimmingCharacters(in: .whitespacesAndNewlines)
    if !trimmedSample.isEmpty,
       let detected = TranslationSourceLanguageDetector.detect(String(trimmedSample.prefix(1_200))),
       let canonical = canonicalLocaleIdentifier(detected) {
      return canonical
    }
    return canonicalLocaleIdentifier(explicit)
  }

  static func isSameLanguage(_ lhs: String, _ rhs: String) -> Bool {
    guard let a = canonicalLocaleIdentifier(lhs)?.lowercased(),
          let b = canonicalLocaleIdentifier(rhs)?.lowercased()
    else { return false }
    return a == b
  }

  /// Queries `LanguageAvailability().status(from:to:)` WITHOUT mounting `.translationTask`.
  /// Returns `.installed` ONLY when the offline language pair is already downloaded on this Mac.
  static func status(
    sourceLanguageIdentifier: String?,
    sampleText: String,
    targetLanguageIdentifier: String
  ) async -> AppleTranslationAvailabilityStatus {
    guard #available(macOS 15.0, *) else { return .unsupported }
    guard let canonicalTarget = canonicalLocaleIdentifier(targetLanguageIdentifier) else {
      return .unsupported
    }
    let targetLocale = Locale.Language(identifier: canonicalTarget)
    let availability = LanguageAvailability()

    if let resolvedSource = detectSourceIdentifier(explicit: sourceLanguageIdentifier, sampleText: sampleText) {
      if isSameLanguage(resolvedSource, canonicalTarget) {
        return .unsupported
      }
      let sourceLocale = Locale.Language(identifier: resolvedSource)
      let pairStatus = await availability.status(from: sourceLocale, to: targetLocale)
      return mapStatus(pairStatus)
    }

    let snippet = String(sampleText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(600))
    guard !snippet.isEmpty else { return .unsupported }
    do {
      let inferredStatus = try await availability.status(for: snippet, to: targetLocale)
      return mapStatus(inferredStatus)
    } catch {
      return .unsupported
    }
  }

  /// Resolves `.apple` or `.unavailable` routes non-blockingly:
  /// - Only keeps `.apple` when `LanguageAvailability` confirms `.installed` AND a concrete source locale is known.
  /// - When `.supported` (which would pop up macOS's blocking `"Download Languages to Translate"` modal!)
  ///   or `.unsupported`, seamlessly routes to `.remote(.freeGoogle)` (`FreeWebTranslator`).
  static func nonBlockingRoute(
    for route: TranslationRoute,
    sourceLanguageIdentifier: String?,
    sampleText: String,
    targetLanguageIdentifier: String,
    checker: Checker = Self.status
  ) async -> (route: TranslationRoute, resolvedSourceIdentifier: String?) {
    switch route {
    case .remote:
      return (route, sourceLanguageIdentifier)
    case .unavailable:
      return (.remote(.freeGoogle), nil)
    case .apple:
      let resolvedSource = detectSourceIdentifier(explicit: sourceLanguageIdentifier, sampleText: sampleText)
      let availability = await checker(
        resolvedSource ?? sourceLanguageIdentifier,
        sampleText,
        targetLanguageIdentifier
      )
      guard availability == .installed, let installedSource = resolvedSource else {
        return (.remote(.freeGoogle), nil)
      }
      return (.apple, installedSource)
    }
  }

  @available(macOS 15.0, *)
  private static func mapStatus(_ status: LanguageAvailability.Status) -> AppleTranslationAvailabilityStatus {
    switch status {
    case .installed:
      return .installed
    case .supported:
      return .supported
    case .unsupported:
      return .unsupported
    @unknown default:
      return .unsupported
    }
  }
}
