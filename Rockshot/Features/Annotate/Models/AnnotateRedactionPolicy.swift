//
//  AnnotateRedactionPolicy.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation、PreferencesKeys、BlurType 与 AnnotateSensitiveDataKind。
 * [OUTPUT]: 提供 AnnotateRedactionRuleCategory、AnnotateRedactionPolicy（读写 UserDefaults、解析自定义敏感词与分类汇总）。
 * [POS]: Features/Annotate/Models 智能隐私脱敏策略唯一事实源，被检测引擎、标注栏就地菜单、设置页与 config.toml 编解码共用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated enum AnnotateRedactionRuleCategory: String, CaseIterable, Identifiable, Sendable {
  case credentials
  case phone
  case email
  case cardAndID
  case personName
  case urlAndIP
  case customTerm

  var id: String { rawValue }

  /// 可在界面中切换开关的内置检测类别（不含自定义词表，自定义词表单独配置）。
  static let toggleableCategories: [AnnotateRedactionRuleCategory] = [
    .credentials,
    .phone,
    .email,
    .cardAndID,
    .personName,
    .urlAndIP,
  ]

  static func category(for kind: AnnotateSensitiveDataKind, subtype: AnnotateSensitiveSubtype = .generic) -> AnnotateRedactionRuleCategory? {
    switch kind {
    case .accessToken:
      return .credentials
    case .credential:
      return subtype == .nationalID ? .cardAndID : .credentials
    case .phoneNumber:
      return .phone
    case .email:
      return .email
    case .creditCard, .paymentCardExpiration, .paymentCardholderName:
      return .cardAndID
    case .personName:
      return .personName
    case .url:
      return .urlAndIP
    case .customTerm:
      return .customTerm
    case .face, .person:
      return nil
    }
  }

  var displayName: String {
    switch self {
    case .credentials: return L10n.SuperAnnotate.redactionRuleCredentials
    case .phone: return L10n.SuperAnnotate.redactionRulePhone
    case .email: return L10n.SuperAnnotate.redactionRuleEmail
    case .cardAndID: return L10n.SuperAnnotate.redactionRuleCardAndID
    case .personName: return L10n.SuperAnnotate.redactionRulePersonName
    case .urlAndIP: return L10n.SuperAnnotate.redactionRuleURLAndIP
    case .customTerm: return L10n.SuperAnnotate.redactionRuleCustomTerm
    }
  }

  var shortSummaryName: String {
    switch self {
    case .credentials: return L10n.SuperAnnotate.redactionShortCredentials
    case .phone: return L10n.SuperAnnotate.redactionShortPhone
    case .email: return L10n.SuperAnnotate.redactionShortEmail
    case .cardAndID: return L10n.SuperAnnotate.redactionShortCardAndID
    case .personName: return L10n.SuperAnnotate.redactionShortPersonName
    case .urlAndIP: return L10n.SuperAnnotate.redactionShortURLAndIP
    case .customTerm: return L10n.SuperAnnotate.redactionShortCustomTerm
    }
  }
}

nonisolated struct AnnotateRedactionPolicy: Equatable, Sendable {
  var detectCredentials: Bool = true
  var detectPhone: Bool = true
  var detectEmail: Bool = true
  var detectCardAndID: Bool = true
  var detectPersonName: Bool = false
  var detectURLAndIP: Bool = false
  var defaultStyleRawValue: String = "skeleton"
  var customTerms: [String] = []

  /// 与旧版行为对齐的全检测预设（不含通用人名与自定义词，用于兼容历史单测调用）。
  static let legacyAllBuiltIn = AnnotateRedactionPolicy(
    detectCredentials: true,
    detectPhone: true,
    detectEmail: true,
    detectCardAndID: true,
    detectPersonName: false,
    detectURLAndIP: true,
    defaultStyleRawValue: "skeleton",
    customTerms: []
  )

  /// 支持用户在设置页选择的四种脱敏遮挡样式。
  static let supportedStyleRawValues: [String] = [
    "skeleton",
    "pixelated",
    "gaussian",
    "secureRedact",
  ]

  var defaultBlurType: BlurType {
    switch defaultStyleRawValue {
    case "pixelated": return .pixelated
    case "gaussian": return .gaussian
    case "secureRedact", "solid": return .secureRedact
    default: return .skeleton
    }
  }

  func isEnabled(_ category: AnnotateRedactionRuleCategory) -> Bool {
    switch category {
    case .credentials: return detectCredentials
    case .phone: return detectPhone
    case .email: return detectEmail
    case .cardAndID: return detectCardAndID
    case .personName: return detectPersonName
    case .urlAndIP: return detectURLAndIP
    case .customTerm: return !normalizedCustomTerms.isEmpty
    }
  }

  mutating func setEnabled(_ enabled: Bool, for category: AnnotateRedactionRuleCategory) {
    switch category {
    case .credentials: detectCredentials = enabled
    case .phone: detectPhone = enabled
    case .email: detectEmail = enabled
    case .cardAndID: detectCardAndID = enabled
    case .personName: detectPersonName = enabled
    case .urlAndIP: detectURLAndIP = enabled
    case .customTerm: break
    }
  }

  var normalizedCustomTerms: [String] {
    Self.normalizeCustomTerms(customTerms)
  }

  static func parseCustomTerms(from multilineText: String) -> [String] {
    let separators = CharacterSet.newlines.union(CharacterSet(charactersIn: ",，;；"))
    return normalizeCustomTerms(multilineText.components(separatedBy: separators))
  }

  static func formatCustomTerms(_ terms: [String]) -> String {
    normalizeCustomTerms(terms).joined(separator: "\n")
  }

  static func normalizeCustomTerms(_ terms: [String]) -> [String] {
    var seen = Set<String>()
    var output: [String] = []
    for raw in terms {
      let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      guard trimmed.count >= 2 else { continue }
      let key = trimmed.lowercased()
      if seen.insert(key).inserted {
        output.append(trimmed)
      }
    }
    return output
  }

  static func load(from defaults: UserDefaults = .standard) -> AnnotateRedactionPolicy {
    let rawTerms = defaults.string(forKey: PreferencesKeys.annotateRedactionCustomTerms) ?? ""
    let styleRaw = defaults.string(forKey: PreferencesKeys.annotateRedactionDefaultStyle) ?? "skeleton"
    return AnnotateRedactionPolicy(
      detectCredentials: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectCredentials) as? Bool ?? true,
      detectPhone: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectPhone) as? Bool ?? true,
      detectEmail: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectEmail) as? Bool ?? true,
      detectCardAndID: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectCardAndID) as? Bool ?? true,
      detectPersonName: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectPersonName) as? Bool ?? false,
      detectURLAndIP: defaults.object(forKey: PreferencesKeys.annotateRedactionDetectURLAndIP) as? Bool ?? false,
      defaultStyleRawValue: supportedStyleRawValues.contains(styleRaw) ? styleRaw : "skeleton",
      customTerms: parseCustomTerms(from: rawTerms)
    )
  }

  func save(to defaults: UserDefaults = .standard) {
    defaults.set(detectCredentials, forKey: PreferencesKeys.annotateRedactionDetectCredentials)
    defaults.set(detectPhone, forKey: PreferencesKeys.annotateRedactionDetectPhone)
    defaults.set(detectEmail, forKey: PreferencesKeys.annotateRedactionDetectEmail)
    defaults.set(detectCardAndID, forKey: PreferencesKeys.annotateRedactionDetectCardAndID)
    defaults.set(detectPersonName, forKey: PreferencesKeys.annotateRedactionDetectPersonName)
    defaults.set(detectURLAndIP, forKey: PreferencesKeys.annotateRedactionDetectURLAndIP)
    defaults.set(defaultStyleRawValue, forKey: PreferencesKeys.annotateRedactionDefaultStyle)
    defaults.set(Self.formatCustomTerms(customTerms), forKey: PreferencesKeys.annotateRedactionCustomTerms)
  }

  /// 生成可读的命中分类摘要，例如 "2 邮箱 · 1 人名"。
  static func summaryBreakdown(for kinds: [AnnotateSensitiveDataKind]) -> String? {
    var counts: [AnnotateRedactionRuleCategory: Int] = [:]
    for kind in kinds {
      guard let category = AnnotateRedactionRuleCategory.category(for: kind) else { continue }
      counts[category, default: 0] += 1
    }
    let ordered = AnnotateRedactionRuleCategory.allCases.compactMap { category -> String? in
      guard let count = counts[category], count > 0 else { return nil }
      return "\(count) \(category.shortSummaryName)"
    }
    guard !ordered.isEmpty else { return nil }
    return ordered.joined(separator: " · ")
  }
}
