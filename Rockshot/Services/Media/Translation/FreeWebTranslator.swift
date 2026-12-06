//
//  FreeWebTranslator.swift
//  Rockshot
//
/**
 * [INPUT]: depends on URLSessionProtocol, TranslationLanguage, and Foundation
 * [OUTPUT]: provides FreeWebTranslator (Google Translate gtx + elon.qiaomu.ai relay fallback with [0]/[1] anchor batching) and BilibiliIndexTranslator (free Index-Translate-35B-A3B endpoint)
 * [POS]: zero-configuration cloud translation runners inside Services/Media/Translation; used by RemoteTranslationProvider and RemoteBlockTranslator when Free Web Translate or Index-Translate 35B is selected
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import Foundation

nonisolated enum FreeWebTranslator {
  static let directEndpoint = "https://translate.googleapis.com/translate_a/single"
  static let relayEndpoint = "https://elon.qiaomu.ai/api/tr"
  static let directChunkLimit = 3_200
  static let relayChunkLimit = 280

  static func translateSingle(
    _ text: String,
    targetLanguage: String,
    session: URLSessionProtocol = URLSession.shared
  ) async throws -> String {
    let lines = try await translateLines([text], targetLanguage: targetLanguage, session: session)
    return lines.first ?? ""
  }

  /// Translates multiple lines preserving 1-to-1 line alignment using `[0] ... [1] ...` anchors,
  /// probing direct Google `gtx` first and automatically falling back to `elon.qiaomu.ai/api/tr`.
  static func translateLines(
    _ lines: [String],
    targetLanguage: String,
    session: URLSessionProtocol = URLSession.shared
  ) async throws -> [String] {
    guard !lines.isEmpty else { return [] }
    let tl = normalizedGoogleLanguageCode(targetLanguage)
    let groups = chunkLines(lines, maxCharacters: directChunkLimit)
    guard let first = groups.first else { return [] }

    var output: [String] = []
    output.reserveCapacity(lines.count)
    var useRelay = false

    do {
      output.append(contentsOf: try await translateGroup(first, tl: tl, useRelay: false, session: session))
    } catch is CancellationError {
      throw CancellationError()
    } catch {
      useRelay = true
      for small in chunkLines(first, maxCharacters: relayChunkLimit) {
        output.append(contentsOf: try await translateGroup(small, tl: tl, useRelay: true, session: session))
      }
    }

    guard groups.count > 1 else { return output }

    if !useRelay {
      for group in groups.dropFirst() {
        try Task.checkCancellation()
        if let direct = try? await translateGroup(group, tl: tl, useRelay: false, session: session) {
          output.append(contentsOf: direct)
        } else {
          for small in chunkLines(group, maxCharacters: relayChunkLimit) {
            output.append(contentsOf: try await translateGroup(small, tl: tl, useRelay: true, session: session))
          }
        }
      }
    } else {
      let remaining = Array(groups.dropFirst().joined())
      for small in chunkLines(remaining, maxCharacters: relayChunkLimit) {
        try Task.checkCancellation()
        output.append(contentsOf: try await translateGroup(small, tl: tl, useRelay: true, session: session))
      }
    }

    return output
  }

  static func chunkLines(_ lines: [String], maxCharacters: Int) -> [[String]] {
    var groups: [[String]] = []
    var current: [String] = []
    var currentLen = 0

    for raw in lines {
      let single = String(raw.replacingOccurrences(of: "\n", with: " ").prefix(maxCharacters))
      let cost = single.count + 6
      if !current.isEmpty && currentLen + cost > maxCharacters {
        groups.append(current)
        current = []
        currentLen = 0
      }
      current.append(single)
      currentLen += cost
    }
    if !current.isEmpty { groups.append(current) }
    return groups
  }

  private static func translateGroup(
    _ lines: [String],
    tl: String,
    useRelay: Bool,
    session: URLSessionProtocol
  ) async throws -> [String] {
    if lines.count == 1 {
      let raw = useRelay
        ? try await requestRelay(text: lines[0], tl: tl, session: session)
        : try await requestDirect(text: lines[0], tl: tl, session: session)
      return [raw.trimmingCharacters(in: .whitespacesAndNewlines)]
    }

    let joined = lines.enumerated().map { "[\($0.offset)] \($0.element)" }.joined(separator: "\n")
    let response = useRelay
      ? try await requestRelay(text: joined, tl: tl, session: session)
      : try await requestDirect(text: joined, tl: tl, session: session)

    if let anchored = parseAnchored(response, expectedCount: lines.count) {
      return anchored
    }

    let split = response.components(separatedBy: "\n").map { line -> String in
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      if let (_, endIndex) = parseMarker(in: trimmed, at: trimmed.startIndex) {
        return String(trimmed[endIndex...]).trimmingCharacters(in: .whitespacesAndNewlines)
      }
      return trimmed
    }
    if split.count == lines.count {
      return split
    }

    // Fallback per line when anchor count drifted.
    var fallback: [String] = []
    fallback.reserveCapacity(lines.count)
    for line in lines {
      try Task.checkCancellation()
      let item = useRelay
        ? try await requestRelay(text: line, tl: tl, session: session)
        : try await requestDirect(text: line, tl: tl, session: session)
      fallback.append(item.trimmingCharacters(in: .whitespacesAndNewlines))
    }
    return fallback
  }

  /// Parses `[0] ... [1] ...` or full-width `【0】 ... 【1】 ...` anchored translations.
  static func parseAnchored(_ text: String, expectedCount: Int) -> [String]? {
    guard expectedCount > 1 else { return nil }
    var hits: [(index: Int, markerStart: String.Index, contentStart: String.Index)] = []
    var expected = 0
    var cursor = text.startIndex

    while cursor < text.endIndex && expected < expectedCount {
      if let (idx, afterMarker) = parseMarker(in: text, at: cursor), idx == expected {
        hits.append((idx, cursor, afterMarker))
        expected += 1
        cursor = afterMarker
        continue
      }
      cursor = text.index(after: cursor)
    }

    guard hits.count == expectedCount else { return nil }
    var results: [String] = []
    results.reserveCapacity(expectedCount)
    for pos in 0 ..< hits.count {
      let start = hits[pos].contentStart
      let end = (pos + 1 < hits.count) ? hits[pos + 1].markerStart : text.endIndex
      let slice = text[start ..< end]
        .components(separatedBy: .newlines)
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
        .joined(separator: " ")
      results.append(slice)
    }
    return results
  }

  private static func parseMarker(in text: String, at start: String.Index) -> (Int, String.Index)? {
    guard start < text.endIndex else { return nil }
    let ch = text[start]
    let fullWidth: Bool
    if ch == "[" {
      fullWidth = false
    } else if ch == "【" {
      fullWidth = true
    } else {
      return nil
    }

    var cursor = text.index(after: start)
    while cursor < text.endIndex && text[cursor] == " " {
      cursor = text.index(after: cursor)
    }
    let digitStart = cursor
    while cursor < text.endIndex, let ascii = text[cursor].asciiValue, (48 ... 57).contains(ascii) {
      cursor = text.index(after: cursor)
    }
    guard cursor > digitStart, let number = Int(text[digitStart ..< cursor]) else { return nil }
    while cursor < text.endIndex && text[cursor] == " " {
      cursor = text.index(after: cursor)
    }
    guard cursor < text.endIndex else { return nil }
    let expectedClose: Character = fullWidth ? "】" : "]"
    guard text[cursor] == expectedClose else { return nil }
    return (number, text.index(after: cursor))
  }

  private static func requestDirect(
    text: String,
    tl: String,
    session: URLSessionProtocol
  ) async throws -> String {
    var comps = URLComponents(string: directEndpoint)!
    comps.queryItems = [
      URLQueryItem(name: "client", value: "gtx"),
      URLQueryItem(name: "sl", value: "auto"),
      URLQueryItem(name: "dt", value: "t"),
      URLQueryItem(name: "tl", value: tl),
    ]
    var request = URLRequest(url: comps.url!)
    request.httpMethod = "POST"
    request.timeoutInterval = 12
    request.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
    var bodyComps = URLComponents()
    bodyComps.queryItems = [URLQueryItem(name: "q", value: text)]
    request.httpBody = Data((bodyComps.percentEncodedQuery ?? "").utf8)

    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
          let parsed = parseGoogleGTXJSON(data)
    else {
      throw URLError(.badServerResponse)
    }
    return parsed
  }

  private static func requestRelay(
    text: String,
    tl: String,
    session: URLSessionProtocol
  ) async throws -> String {
    var comps = URLComponents(string: relayEndpoint)!
    comps.queryItems = [
      URLQueryItem(name: "tl", value: tl),
      URLQueryItem(name: "q", value: text),
    ]
    var request = URLRequest(url: comps.url!)
    request.httpMethod = "GET"
    request.timeoutInterval = 10
    let (data, response) = try await session.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200,
          let parsed = parseGoogleGTXJSON(data)
    else {
      throw URLError(.badServerResponse)
    }
    return parsed
  }

  static func parseGoogleGTXJSON(_ data: Data) -> String? {
    guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
          let parts = root.first as? [Any]
    else { return nil }
    let pieces = parts.compactMap { entry -> String? in
      (entry as? [Any])?.first as? String
    }
    let joined = pieces.joined()
    return joined.isEmpty ? nil : joined
  }

  static func normalizedGoogleLanguageCode(_ identifier: String) -> String {
    let lower = identifier.lowercased()
    if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") {
      return "zh-TW"
    }
    if lower.hasPrefix("zh") {
      return "zh-CN"
    }
    return identifier
  }
}

nonisolated enum BilibiliIndexTranslator {
  static let freeModel = CustomOCRModel(
    id: UUID(uuidString: "B111B111-0000-4000-8000-000000000035")!,
    name: "Index-Translate 35B",
    baseURL: "https://index-translate.bilibili.com/v1",
    modelIdentifier: "Index-Translate-35B-A3B",
    hasAPIKey: false
  )
}
