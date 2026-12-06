//
//  OnboardingLocalizationController.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 `AppLanguageManager` 与 `L10n.overrideLocaleIdentifier`。
 * [OUTPUT]: 对外提供 `OnboardingLocalizationController`，驱动引导流程内的即时多语言切换与持久化提交。
 * [POS]: `Rockshot/Features/Onboarding/Managers` 的多语言状态控制器，注入引导视图树以触发即时刷新。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Combine
import Foundation

@MainActor
final class OnboardingLocalizationController: ObservableObject {
  @Published var selectedLanguageIdentifier: String

  private let languageManager: AppLanguageManager

  init(languageManager: AppLanguageManager? = nil) {
    let resolvedLanguageManager = languageManager ?? .shared
    self.languageManager = resolvedLanguageManager
    selectedLanguageIdentifier = resolvedLanguageManager.selectedLanguageIdentifier
    let isUnderXCTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    if !isUnderXCTest {
      L10n.overrideLocaleIdentifier = resolvedLanguageManager.effectiveIdentifier(
        for: resolvedLanguageManager.selectedLanguageIdentifier
      )
    }
  }

  var availableOptions: [AppLanguageOption] {
    languageManager.availableOptions
  }

  var systemResolvedIdentifier: String {
    languageManager.systemResolvedIdentifier
  }

  var systemResolvedOption: AppLanguageOption? {
    languageManager.systemResolvedOption
  }

  var effectiveLanguageIdentifier: String {
    languageManager.effectiveIdentifier(for: selectedLanguageIdentifier)
  }

  var requiresRelaunchOnCompletion: Bool {
    languageManager.requiresRelaunch(for: selectedLanguageIdentifier)
  }

  func selectLanguage(_ identifier: String) {
    selectedLanguageIdentifier = identifier
    let effective = effectiveLanguageIdentifier
    L10n.overrideLocaleIdentifier = effective
    let isUnderXCTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    if !isUnderXCTest {
      languageManager.selectLanguage(identifier)
    }
  }

  func commitLanguageSelection() {
    guard selectedLanguageIdentifier != languageManager.selectedLanguageIdentifier else { return }
    languageManager.selectLanguage(selectedLanguageIdentifier)
  }

  func relaunchApplication() async throws {
    try await languageManager.relaunchApplication()
  }

  func string(_ key: String, defaultValue: String, comment: String) -> String {
    L10n.string(
      key,
      defaultValue: defaultValue,
      localeIdentifier: effectiveLanguageIdentifier,
      comment: comment
    )
  }

  func format(
    _ key: String,
    defaultValue: String,
    comment: String,
    arguments: [CVarArg]
  ) -> String {
    let format = string(key, defaultValue: defaultValue, comment: comment)
    return String(
      format: format,
      locale: Locale(identifier: effectiveLanguageIdentifier),
      arguments: arguments
    )
  }
}
