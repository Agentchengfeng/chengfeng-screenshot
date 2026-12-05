//
//  ClipTextTransform.swift
//  Rockshot
//
//  [INPUT]: Foundation 字符串与 JSONSerialization
//  [OUTPUT]: ClipTextTransform（12 种文本变换，apply 返回 nil 表示不适用）
//  [POS]: 面板右键菜单“变换后复制”的实现。纯函数，可单测；不读写剪贴板。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

enum ClipTextTransform: String, CaseIterable, Identifiable {
  case uppercase
  case lowercase
  case capitalized
  case trim
  case noWhitespace
  case snakeCase
  case camelCase
  case prettyJSON
  case base64Encode
  case base64Decode
  case urlEncode
  case urlDecode

  var id: String { rawValue }

  /// 菜单标题。示例形式本身说明了变换结果，不需要翻译。
  var title: String {
    switch self {
    case .uppercase: return "UPPERCASE"
    case .lowercase: return "lowercase"
    case .capitalized: return "Capitalized"
    case .trim: return "Trim"
    case .noWhitespace: return "NoWhitespace"
    case .snakeCase: return "snake_case"
    case .camelCase: return "camelCase"
    case .prettyJSON: return "JSON { }"
    case .base64Encode: return "Base64 ↑"
    case .base64Decode: return "Base64 ↓"
    case .urlEncode: return "URL %20 ↑"
    case .urlDecode: return "URL %20 ↓"
    }
  }

  func apply(_ text: String) -> String? {
    switch self {
    case .uppercase: return text.uppercased()
    case .lowercase: return text.lowercased()
    case .capitalized: return text.capitalized
    case .trim: return text.trimmingCharacters(in: .whitespacesAndNewlines)
    case .noWhitespace: return text.filter { !$0.isWhitespace }
    case .snakeCase: return Self.words(in: text).map { $0.lowercased() }.joined(separator: "_")
    case .camelCase:
      let words = Self.words(in: text)
      guard let first = words.first else { return "" }
      return first.lowercased() + words.dropFirst().map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }.joined()
    case .prettyJSON:
      guard let data = text.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
            let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
      else { return nil }
      return String(data: pretty, encoding: .utf8)
    case .base64Encode: return Data(text.utf8).base64EncodedString()
    case .base64Decode:
      let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
      let padded = trimmed + String(repeating: "=", count: (4 - trimmed.count % 4) % 4)
      guard let data = Data(base64Encoded: padded) else { return nil }
      return String(data: data, encoding: .utf8)
    case .urlEncode: return text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(["&", "=", "+", "?"]))
    case .urlDecode: return text.removingPercentEncoding
    }
  }

  /// 拆词：按非字母数字分隔，并拆开 camelCase 的大小写边界。
  static func words(in text: String) -> [String] {
    var words: [String] = []
    var current = ""
    var previous: Character?
    for char in text {
      if char.isLetter || char.isNumber {
        if let previous, previous.isLowercase, char.isUppercase, !current.isEmpty {
          words.append(current)
          current = ""
        }
        current.append(char)
      } else if !current.isEmpty {
        words.append(current)
        current = ""
      }
      previous = char
    }
    if !current.isEmpty { words.append(current) }
    return words
  }
}
