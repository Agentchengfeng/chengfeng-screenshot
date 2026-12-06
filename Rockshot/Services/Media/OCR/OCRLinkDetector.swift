//
//  OCRLinkDetector.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation（NSDataDetector、NSRegularExpression）与 PreferencesKeys。
 * [OUTPUT]: 提供 OCREntityKind、OCRActionableEntity、OCREntityDetectionOptions 与 OCRLinkDetector
 *           （检测网页链接、邮箱、电话号码与二维码载荷，输出去重后的可操作实体列表）。
 * [POS]: Services/Media/OCR 的结构化实体抽取层，供 CaptureViewModel 与 OCRLinkPromptManager 调用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated enum OCREntityKind: String, CaseIterable, Sendable {
  case link
  case email
  case phone
  case qrCode
}

nonisolated struct OCRActionableEntity: Equatable, Identifiable, Sendable {
  let kind: OCREntityKind
  let rawValue: String
  let displayValue: String
  let actionURL: URL?

  var id: String { "\(kind.rawValue)::\(rawValue)" }
}

nonisolated struct OCREntityDetectionOptions: Equatable, Sendable {
  var includeLinks: Bool = true
  var includeQRCodes: Bool = true
  var includeEmails: Bool = true
  var includePhones: Bool = true

  static func load(from defaults: UserDefaults = .standard) -> OCREntityDetectionOptions {
    OCREntityDetectionOptions(
      includeLinks: defaults.object(forKey: PreferencesKeys.ocrEntityLinksEnabled) as? Bool ?? true,
      includeQRCodes: defaults.object(forKey: PreferencesKeys.ocrEntityQRCodesEnabled) as? Bool ?? true,
      includeEmails: defaults.object(forKey: PreferencesKeys.ocrEntityEmailsEnabled) as? Bool ?? true,
      includePhones: defaults.object(forKey: PreferencesKeys.ocrEntityPhonesEnabled) as? Bool ?? true
    )
  }
}

nonisolated enum OCRLinkDetector {
  /// Upper bound on links surfaced in the post-capture prompt; keeps the
  /// prompt compact when a capture contains a wall of URLs.
  static let maxDetectedLinks = 3
  static let maxDetectedEntities = 8

  private static let emailRegex = try? NSRegularExpression(
    pattern: #"\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#,
    options: [.caseInsensitive]
  )
  private static let cnMobileRegex = try? NSRegularExpression(
    pattern: #"(?<!\d)(?:\+?86[\s-]?)?1[3-9]\d(?:[\s-]?\d{4}){2}(?!\d)"#
  )

  /// Returns unique web links (http/https, including bare domains promoted by
  /// NSDataDetector) found in `text`, in order of appearance.
  static func detectWebLinks(in text: String, limit: Int = maxDetectedLinks) -> [URL] {
    guard
      limit > 0,
      !text.isEmpty,
      let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    else {
      return []
    }

    let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
    var seenKeys = Set<String>()
    var links: [URL] = []

    detector.enumerateMatches(in: text, options: [], range: fullRange) { match, _, stop in
      guard
        let url = match?.url,
        let webURL = webURL(from: url),
        seenKeys.insert(dedupeKey(for: webURL)).inserted
      else {
        return
      }

      links.append(webURL)
      if links.count >= limit {
        stop.pointee = true
      }
    }

    return links
  }

  /// Extracts unique actionable entities (QR codes, web links, emails, phone numbers)
  /// from OCR text and detected QR payloads.
  static func detectEntities(
    in text: String,
    qrPayloads: [String] = [],
    options: OCREntityDetectionOptions = .load(),
    limit: Int = maxDetectedEntities
  ) -> [OCRActionableEntity] {
    guard limit > 0 else { return [] }
    var entities: [OCRActionableEntity] = []
    var seenKeys = Set<String>()

    func append(_ entity: OCRActionableEntity, dedupeKey key: String) {
      guard entities.count < limit, seenKeys.insert(key).inserted else { return }
      entities.append(entity)
    }

    // 1. QR Code payloads first (high explicit user intent)
    if options.includeQRCodes {
      for raw in qrPayloads {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        let parsedURL = URL(string: trimmed).flatMap(webURL(from:))
        let display = parsedURL.map(displayString(for:)) ?? trimmed
        let key = parsedURL.map(dedupeKey(for:)) ?? "qr:\(trimmed.lowercased())"
        append(
          OCRActionableEntity(kind: .qrCode, rawValue: trimmed, displayValue: display, actionURL: parsedURL),
          dedupeKey: key
        )
      }
    }

    guard !text.isEmpty, entities.count < limit else { return entities }
    let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)

    // 2. Links, mailto emails, and phone numbers via NSDataDetector
    if (options.includeLinks || options.includeEmails || options.includePhones),
       let detector = try? NSDataDetector(
         types: NSTextCheckingResult.CheckingType.link.rawValue
           | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
       ) {
      detector.enumerateMatches(in: text, options: [], range: fullRange) { match, _, stop in
        guard let match else { return }
        switch match.resultType {
        case .link:
          guard let url = match.url else { return }
          if url.scheme?.lowercased() == "mailto" {
            guard options.includeEmails else { return }
            let address = url.absoluteString
              .replacingOccurrences(of: "mailto:", with: "", options: [.caseInsensitive, .anchored])
              .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !address.isEmpty else { return }
            append(
              OCRActionableEntity(kind: .email, rawValue: address, displayValue: address, actionURL: URL(string: "mailto:\(address)")),
              dedupeKey: "email:\(address.lowercased())"
            )
          } else if let web = webURL(from: url), options.includeLinks {
            append(
              OCRActionableEntity(kind: .link, rawValue: web.absoluteString, displayValue: displayString(for: web), actionURL: web),
              dedupeKey: dedupeKey(for: web)
            )
          }
        case .phoneNumber:
          guard options.includePhones, let phone = match.phoneNumber else { return }
          let cleaned = phone.trimmingCharacters(in: .whitespacesAndNewlines)
          let digits = cleaned.filter(\.isNumber)
          guard (7...15).contains(digits.count), !looksLikeISODate(cleaned) else { return }
          let dialable = cleaned.filter { $0.isNumber || $0 == "+" }
          append(
            OCRActionableEntity(kind: .phone, rawValue: cleaned, displayValue: cleaned, actionURL: URL(string: "tel:\(dialable)")),
            dedupeKey: "phone:\(digits)"
          )
        default:
          break
        }
        if entities.count >= limit { stop.pointee = true }
      }
    }

    // 3. Fallback regex for emails NSDataDetector may miss in CJK/code contexts
    if options.includeEmails, entities.count < limit, let emailRegex = Self.emailRegex {
      let nsText = text as NSString
      emailRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, stop in
        guard let range = match?.range, range.location != NSNotFound else { return }
        let address = nsText.substring(with: range)
        append(
          OCRActionableEntity(kind: .email, rawValue: address, displayValue: address, actionURL: URL(string: "mailto:\(address)")),
          dedupeKey: "email:\(address.lowercased())"
        )
        if entities.count >= limit { stop.pointee = true }
      }
    }

    // 4. Fallback regex for Mainland China 11-digit mobile numbers
    if options.includePhones, entities.count < limit, let mobileRegex = Self.cnMobileRegex {
      let nsText = text as NSString
      mobileRegex.enumerateMatches(in: text, options: [], range: fullRange) { match, _, stop in
        guard let range = match?.range, range.location != NSNotFound else { return }
        let rawPhone = nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = rawPhone.filter(\.isNumber)
        let dialable = rawPhone.filter { $0.isNumber || $0 == "+" }
        append(
          OCRActionableEntity(kind: .phone, rawValue: rawPhone, displayValue: rawPhone, actionURL: URL(string: "tel:\(dialable)")),
          dedupeKey: "phone:\(digits)"
        )
        if entities.count >= limit { stop.pointee = true }
      }
    }

    return entities
  }

  /// Compact representation for UI display: scheme stripped, no trailing slash.
  static func displayString(for url: URL) -> String {
    var text = url.absoluteString
    for prefix in ["https://", "http://"] where text.lowercased().hasPrefix(prefix) {
      text.removeFirst(prefix.count)
      break
    }
    if text.hasSuffix("/") {
      text.removeLast()
    }
    return text
  }

  private static func looksLikeISODate(_ text: String) -> Bool {
    text.range(of: #"^(?:19|20)\d{2}[-/.]\d{1,2}[-/.]\d{1,2}$"#, options: .regularExpression) != nil
  }

  private static func webURL(from url: URL) -> URL? {
    guard
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https",
      let host = url.host, !host.isEmpty
    else {
      return nil
    }
    return url
  }

  /// Scheme and host are case-insensitive; path, query, and fragment are not.
  private static func dedupeKey(for url: URL) -> String {
    var key = url.absoluteString
    if var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
      components.scheme = components.scheme?.lowercased()
      components.host = components.host?.lowercased()
      key = components.url?.absoluteString ?? key
    }
    if key.hasSuffix("/") {
      key.removeLast()
    }
    return key
  }
}
