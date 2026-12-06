//
//  AnnotateSensitiveDataDetector.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation（NSDataDetector、NSRegularExpression）、NaturalLanguage（NLTagger 人名识别）与 AnnotateRedactionPolicy。
 * [OUTPUT]: 提供 AnnotateSensitiveDataKind、AnnotateSensitiveTextMatch 与 AnnotateSensitiveDataDetector
 *           （检测 API Key / Bearer / JWT、大陆 11 位与国际手机号、Luhn 银行卡、身份证号/SSN、邮箱、URL/IPv4、通用中英文人名与自定义敏感词）。
 * [POS]: 隐私脱敏子系统的确定性规则引擎（纯计算、零网络、线程安全），供 AnnotateSensitiveRedactionService 调用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation
import NaturalLanguage

nonisolated enum AnnotateSensitiveDataKind: String, CaseIterable, Sendable {
  case email
  case phoneNumber
  case url
  case creditCard
  case paymentCardExpiration
  case paymentCardholderName
  case credential
  case accessToken
  case personName
  case customTerm
  case face
  case person
}

nonisolated enum AnnotateSensitiveSubtype: String, CaseIterable, Sendable {
  case generic
  case cnMobile
  case internationalPhone
  case nationalID
  case ipAddress
  case apiKey
  case bearerToken
  case jwt
}

nonisolated struct AnnotateSensitiveTextMatch: Equatable, Sendable {
  let kind: AnnotateSensitiveDataKind
  let range: NSRange
  let confidence: Float
  let subtype: AnnotateSensitiveSubtype

  init(
    kind: AnnotateSensitiveDataKind,
    range: NSRange,
    confidence: Float,
    subtype: AnnotateSensitiveSubtype = .generic
  ) {
    self.kind = kind
    self.range = range
    self.confidence = confidence
    self.subtype = subtype
  }
}

nonisolated struct AnnotateSensitiveDataDetector: Sendable {
  private static let linkAndPhoneDetector = try? NSDataDetector(
    types: NSTextCheckingResult.CheckingType.link.rawValue
      | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
  )

  private static let emailRegex = makeRegex(
    #"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#,
    options: [.caseInsensitive]
  )
  private static let creditCardRegex = makeRegex(#"\b(?:\d[ -]?){13,19}\b"#)
  private static let groupedCardRegex = makeRegex(#"^\d{4}(?:[ -]\d{4}){2,4}$"#)
  private static let fourByFourDigitsRegex = makeRegex(#"\b\d{4}[ -]\d{4}[ -]\d{4}[ -]\d{4}\b"#)

  private static let cnMobileRegex = makeRegex(
    #"(?<!\d)(?:\+?86[\s-]?)?1[3-9]\d(?:[\s-]?\d{4}){2}(?!\d)"#
  )
  private static let internationalPhoneRegex = makeRegex(
    #"(?<![\d+])\+(?:1[\s.-]?\(?\d{3}\)?[\s.-]?\d{3}[\s.-]?\d{4}|[1-9]\d{0,2}(?:[\s.-]?\d{2,4}){2,4})(?!\d)"#
  )

  private static let chineseNationalIDRegex = makeRegex(
    #"(?<!\d)[1-8]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)"#
  )
  private static let usSSNRegex = makeRegex(
    #"(?<!\d)(?!000|666|9\d\d)\d{3}-(?!00)\d{2}-(?!0000)\d{4}(?!\d)"#
  )

  private static let ipv4Regex = makeRegex(
    #"(?<![\d.A-Za-z])(?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?::\d{2,5})?(?![\d.])"#
  )

  private static let credentialValueRegex = makeRegex(
    #"\b(?:api[_-]?key|api[_-]?secret|access[_-]?token|auth[_-]?token|password|passwd|secret|client[_-]?secret|private[_-]?key|token)\b\s*[:=]\s*["']?([A-Za-z0-9_./+=:-]{6,})"#,
    options: [.caseInsensitive]
  )
  private static let bearerHeaderRegex = makeRegex(
    #"\bAuthorization\s*:\s*Bearer\s+([A-Za-z0-9._~+/=-]{10,})"#,
    options: [.caseInsensitive]
  )
  private static let standaloneBearerRegex = makeRegex(
    #"\bBearer\s+([A-Za-z0-9._~+/=-]{12,})"#
  )
  private static let accessTokenRegexes: [NSRegularExpression] = [
    makeRegex(#"\b(?:AKIA|ASIA)[0-9A-Z]{16}\b"#),
    makeRegex(#"\bgh[pousr]_[A-Za-z0-9_]{20,}\b"#),
    makeRegex(#"\bgithub_pat_[A-Za-z0-9_]{22,}\b"#),
    makeRegex(#"\bxox[baprs]-[A-Za-z0-9-]{10,}\b"#),
    makeRegex(#"\b(?:sk|pk|rk)_(?:live|test)_[A-Za-z0-9]{16,}\b"#),
    makeRegex(#"\bsk-(?:proj-|ant-[A-Za-z0-9_-]+-)?[A-Za-z0-9_-]{20,}\b"#),
    makeRegex(#"\bAIza[0-9A-Za-z_-]{35}\b"#),
    makeRegex(#"\b(?:hf|ntn)_[A-Za-z0-9]{20,}\b"#),
    makeRegex(#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{6,}\b"#),
  ]

  init() {}

  func detect(in text: String) -> [AnnotateSensitiveTextMatch] {
    detect(in: text, policy: .legacyAllBuiltIn)
  }

  func detect(in text: String, policy: AnnotateRedactionPolicy) -> [AnnotateSensitiveTextMatch] {
    guard !text.isEmpty else { return [] }
    let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
    var matches: [AnnotateSensitiveTextMatch] = []

    if policy.detectEmail || policy.detectURLAndIP || policy.detectPhone {
      appendNSDataDetectorMatches(
        in: text,
        fullRange: fullRange,
        includeEmail: policy.detectEmail,
        includeURL: policy.detectURLAndIP,
        includePhone: policy.detectPhone,
        to: &matches
      )
    }
    if policy.detectEmail {
      appendRegexMatches(Self.emailRegex, kind: .email, confidence: 0.94, in: text, fullRange: fullRange, to: &matches)
    }
    if policy.detectCardAndID {
      appendCreditCardMatches(in: text, fullRange: fullRange, to: &matches)
      appendNationalIDMatches(in: text, fullRange: fullRange, to: &matches)
    }
    if policy.detectPhone {
      appendPhoneMatches(in: text, fullRange: fullRange, to: &matches)
    }
    if policy.detectURLAndIP {
      appendIPv4Matches(in: text, fullRange: fullRange, to: &matches)
    }

    if policy.detectCredentials {
      appendCapturedRegexMatches(
        Self.credentialValueRegex,
        kind: .credential,
        confidence: 0.99,
        in: text,
        fullRange: fullRange,
        to: &matches
      )
      appendCapturedRegexMatches(
        Self.bearerHeaderRegex,
        kind: .accessToken,
        confidence: 0.97,
        in: text,
        fullRange: fullRange,
        to: &matches
      )
      appendCapturedRegexMatches(
        Self.standaloneBearerRegex,
        kind: .accessToken,
        confidence: 0.97,
        in: text,
        fullRange: fullRange,
        to: &matches
      )

      for regex in Self.accessTokenRegexes {
        appendRegexMatches(regex, kind: .accessToken, confidence: 0.98, in: text, fullRange: fullRange, to: &matches)
      }
    }

    if policy.detectPersonName {
      appendPersonNameMatches(in: text, to: &matches)
    }

    let customTerms = policy.normalizedCustomTerms
    if !customTerms.isEmpty {
      appendCustomTermMatches(customTerms, in: text, to: &matches)
    }

    return matches.sorted {
      if $0.range.location == $1.range.location {
        return $0.range.length < $1.range.length
      }
      return $0.range.location < $1.range.location
    }
  }

  private func appendNSDataDetectorMatches(
    in text: String,
    fullRange: NSRange,
    includeEmail: Bool,
    includeURL: Bool,
    includePhone: Bool,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    guard let detector = Self.linkAndPhoneDetector else { return }

    detector.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      switch result.resultType {
      case .link:
        let substring = Self.nsSubstring(of: text, with: result.range)
        if result.url?.scheme?.lowercased() == "mailto" || substring.contains("@") {
          guard includeEmail else { return }
          appendUnique(.init(kind: .email, range: result.range, confidence: 0.93), to: &matches)
        } else {
          guard includeURL else { return }
          appendUnique(.init(kind: .url, range: result.range, confidence: 0.88), to: &matches)
        }
      case .phoneNumber:
        guard includePhone else { return }
        let substring = Self.nsSubstring(of: text, with: result.range)
        let digits = substring.filter(\.isNumber)
        guard (7...15).contains(digits.count),
              !Self.looksLikeISODate(substring) else { return }
        appendUnique(.init(kind: .phoneNumber, range: result.range, confidence: 0.84), to: &matches)
      default:
        break
      }
    }
  }

  private static let personNameStopwords: Set<String> = [
    "apple", "google", "github", "swift", "macos", "windows", "linux", "docker", "claude",
    "gemini", "openai", "rockshot", "cleanshot", "finder", "safari", "chrome", "xcode",
    "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
    "january", "february", "march", "april", "june", "july", "august", "september",
    "october", "november", "december",
  ]

  /// 使用本机 NaturalLanguage NLTagger 识别中英文人名，过滤明显代码/技术专有名词以控制误报。
  private func appendPersonNameMatches(
    in text: String,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    let tagger = NLTagger(tagSchemes: [.nameType])
    tagger.string = text
    let options: NLTagger.Options = [.omitPunctuation, .omitWhitespace, .joinNames]
    let range = text.startIndex..<text.endIndex

    tagger.enumerateTags(in: range, unit: .word, scheme: .nameType, options: options) { tag, tokenRange in
      guard tag == .personalName else { return true }
      let candidate = String(text[tokenRange]).trimmingCharacters(in: .whitespacesAndNewlines)
      guard Self.isPlausiblePersonName(candidate) else { return true }
      let nsRange = NSRange(tokenRange, in: text)
      guard nsRange.length > 0 else { return true }
      // 不覆盖更高置信度的邮箱、密钥等已有命中。
      guard !matches.contains(where: { NSIntersectionRange($0.range, nsRange).length > 0 }) else {
        return true
      }
      appendUnique(.init(kind: .personName, range: nsRange, confidence: 0.78), to: &matches)
      return true
    }
  }

  static func isPlausiblePersonName(_ raw: String) -> Bool {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= 2, trimmed.count <= 40 else { return false }
    if trimmed.contains(where: { "_/@#:()[]{}<>=\\".contains($0) || $0.isNumber }) {
      return false
    }
    if personNameStopwords.contains(trimmed.lowercased()) {
      return false
    }

    let cjkCount = trimmed.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
    if cjkCount > 0 {
      return cjkCount >= 2 && cjkCount <= 4 && cjkCount == trimmed.count
    }

    let words = trimmed.split(separator: " ")
    guard (1...3).contains(words.count) else { return false }
    // 英文单字需首字母大写且长度 >= 3，双字/三字需每个词首字母大写且非全大写缩写。
    for word in words {
      guard let first = word.first, first.isUppercase, word.count >= 2 else { return false }
      if word.allSatisfy({ $0.isUppercase }) { return false }
    }
    if words.count == 1, words[0].count < 3 {
      return false
    }
    return true
  }

  /// 大小写不敏感匹配用户自定义的必打码敏感词。
  private func appendCustomTermMatches(
    _ terms: [String],
    in text: String,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    let nsText = text as NSString
    let totalLength = nsText.length
    for term in terms {
      guard term.count >= 2 else { continue }
      var searchLocation = 0
      while searchLocation < totalLength {
        let remaining = NSRange(location: searchLocation, length: totalLength - searchLocation)
        let found = nsText.range(of: term, options: [.caseInsensitive, .diacriticInsensitive], range: remaining)
        guard found.location != NSNotFound, found.length > 0 else { break }
        appendUnique(.init(kind: .customTerm, range: found, confidence: 1.0), to: &matches)
        searchLocation = found.location + found.length
      }
    }
  }

  private func appendPhoneMatches(
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    let grouped16Ranges = Self.fourByFourDigitsRegex
      .matches(in: text, options: [], range: fullRange)
      .map(\.range)

    Self.cnMobileRegex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      guard !grouped16Ranges.contains(where: { NSIntersectionRange($0, result.range).length > 0 }) else { return }
      appendUnique(.init(kind: .phoneNumber, range: result.range, confidence: 0.95, subtype: .cnMobile), to: &matches)
    }

    Self.internationalPhoneRegex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      let candidate = Self.nsSubstring(of: text, with: result.range)
      let digits = candidate.filter(\.isNumber)
      guard (8...15).contains(digits.count) else { return }
      appendUnique(.init(kind: .phoneNumber, range: result.range, confidence: 0.92, subtype: .internationalPhone), to: &matches)
    }
  }

  private func appendNationalIDMatches(
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    Self.chineseNationalIDRegex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      let candidate = Self.nsSubstring(of: text, with: result.range)
      guard Self.passesChineseNationalIDChecksum(candidate) else { return }
      appendUnique(.init(kind: .credential, range: result.range, confidence: 0.98, subtype: .nationalID), to: &matches)
    }

    Self.usSSNRegex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      appendUnique(.init(kind: .credential, range: result.range, confidence: 0.95, subtype: .nationalID), to: &matches)
    }
  }

  private func appendIPv4Matches(
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    Self.ipv4Regex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      // Avoid redacting URLs' host portion separately when NSDataDetector already captured the full URL.
      if matches.contains(where: { $0.kind == .url && NSIntersectionRange($0.range, result.range).length > 0 }) {
        return
      }
      appendUnique(.init(kind: .url, range: result.range, confidence: 0.91, subtype: .ipAddress), to: &matches)
    }
  }

  private func appendRegexMatches(
    _ regex: NSRegularExpression,
    kind: AnnotateSensitiveDataKind,
    confidence: Float,
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    regex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      appendUnique(.init(kind: kind, range: result.range, confidence: confidence), to: &matches)
    }
  }

  private func appendCapturedRegexMatches(
    _ regex: NSRegularExpression,
    kind: AnnotateSensitiveDataKind,
    confidence: Float,
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    regex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result, result.numberOfRanges > 1 else { return }
      let valueRange = result.range(at: 1)
      guard valueRange.location != NSNotFound, valueRange.length > 0 else { return }
      appendUnique(.init(kind: kind, range: valueRange, confidence: confidence), to: &matches)
    }
  }

  private func appendCreditCardMatches(
    in text: String,
    fullRange: NSRange,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    Self.creditCardRegex.enumerateMatches(in: text, options: [], range: fullRange) { result, _, _ in
      guard let result else { return }
      let candidate = Self.nsSubstring(of: text, with: result.range)
      let digits = candidate.filter(\.isNumber)
      guard (13...19).contains(digits.count),
            Self.hasPlausiblePaymentCardPrefix(digits),
            Self.passesLuhn(digits) || Self.isGroupedPaymentCardNumber(candidate) else { return }
      appendUnique(.init(kind: .creditCard, range: result.range, confidence: 0.98), to: &matches)
    }
  }

  private func appendUnique(
    _ candidate: AnnotateSensitiveTextMatch,
    to matches: inout [AnnotateSensitiveTextMatch]
  ) {
    if let overlappingIndex = matches.firstIndex(where: { NSIntersectionRange($0.range, candidate.range).length > 0 }) {
      let existing = matches[overlappingIndex]
      if candidate.confidence > existing.confidence || candidate.range.length > existing.range.length {
        matches[overlappingIndex] = candidate
      }
      return
    }
    matches.append(candidate)
  }

  private static func makeRegex(
    _ pattern: String,
    options: NSRegularExpression.Options = []
  ) -> NSRegularExpression {
    do {
      return try NSRegularExpression(pattern: pattern, options: options)
    } catch {
      preconditionFailure("Invalid sensitive-data regex: \(pattern)")
    }
  }

  private static func looksLikeISODate(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.range(of: #"^(?:19|20)\d{2}[-/.]\d{1,2}[-/.]\d{1,2}$"#, options: .regularExpression) != nil
  }

  static func passesChineseNationalIDChecksum(_ raw: String) -> Bool {
    let chars = Array(raw.uppercased())
    guard chars.count == 18 else { return false }
    let weights = [7, 9, 10, 5, 8, 4, 2, 1, 6, 3, 7, 9, 10, 5, 8, 4, 2]
    let mapping: [Character] = ["1", "0", "X", "9", "8", "7", "6", "5", "4", "3", "2"]
    var sum = 0
    for index in 0 ..< 17 {
      guard let digit = chars[index].wholeNumberValue else { return false }
      sum += digit * weights[index]
    }
    return chars[17] == mapping[sum % 11]
  }

  static func isGroupedPaymentCardNumber(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
    let digits = trimmed.filter(\.isNumber)
    return groupedCardRegex.firstMatch(in: trimmed, options: [], range: fullRange) != nil
      && hasPlausiblePaymentCardPrefix(digits)
  }

  static func hasPlausiblePaymentCardPrefix(_ digits: String) -> Bool {
    guard digits.count >= 2 else { return false }
    let prefix2 = Int(digits.prefix(2)) ?? -1
    let prefix3 = Int(digits.prefix(3)) ?? -1
    let prefix4 = Int(digits.prefix(4)) ?? -1

    return digits.hasPrefix("4")
      || (51...55).contains(prefix2)
      || prefix2 == 34
      || prefix2 == 37
      || (2221...2720).contains(prefix4)
      || digits.hasPrefix("6011")
      || digits.hasPrefix("65")
      || (644...649).contains(prefix3)
      || digits.hasPrefix("35")
      || prefix2 == 30
      || prefix2 == 36
      || prefix2 == 38
      || prefix2 == 39
      || digits.hasPrefix("62")
  }

  static func passesLuhn(_ digits: String) -> Bool {
    var sum = 0
    var shouldDouble = false

    for character in digits.reversed() {
      guard let digit = character.wholeNumberValue else { return false }
      var value = digit
      if shouldDouble {
        value *= 2
        if value > 9 { value -= 9 }
      }
      sum += value
      shouldDouble.toggle()
    }

    return sum > 0 && sum.isMultiple(of: 10)
  }

  static func nsSubstring(of text: String, with range: NSRange) -> String {
    guard let swiftRange = Range(range, in: text) else { return "" }
    return String(text[swiftRange])
  }
}
