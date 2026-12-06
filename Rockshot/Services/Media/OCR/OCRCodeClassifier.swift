/**
 * [INPUT]: 依赖 Foundation 字符串与正则匹配；无其他模块依赖
 * [OUTPUT]: 导出 OCRCodeClassifier（classify 判定类型、repairGlyphs 修复字形、reindentJSON 按括号重排缩进）
 * [POS]: OCRCodeExtractor 的判别层。只看去掉行号栏后的文本行，保证普通散文返回 nil，让纯文本快路径零打扰。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated enum OCRCodeClassifier {
  // MARK: - Classification

  /// - Parameter lines: non-empty trimmed lines, line numbers already removed.
  /// - Returns: the kind, or nil when the text reads as prose or data.
  static func classify(_ lines: [String]) -> OCRCodeKind? {
    guard lines.count >= 2 else { return nil }
    if isTerminal(lines) { return .terminal }
    if isJSON(lines) { return .json }
    if isSourceCode(lines) { return .sourceCode }
    if isYAML(lines) { return .yaml }
    return nil
  }

  private static func isTerminal(_ lines: [String]) -> Bool {
    let prompts = lines.filter { isPromptLine($0) }.count
    if prompts >= 1, lines.count <= 3 || prompts * 4 >= lines.count { return true }
    let logs = lines.filter { isLogLine($0) }.count
    return lines.count >= 3 && logs * 2 >= lines.count
  }

  static func isPromptLine(_ line: String) -> Bool {
    matches(#"^(\([^)]*\)\s*)?([\w.-]+@[\w.-]+[: ][^\s$#%]*\s*)?[$%❯➜]\s+[A-Za-z./~_-]"#, line)
      || matches(#"^[\w.-]+@[\w.-]+[: ]\S*\s*#\s+[A-Za-z./~_-]"#, line)
  }

  private static func isLogLine(_ line: String) -> Bool {
    matches(#"^(npm|yarn|pnpm) (ERR!|WARN|error|warn)"#, line)
      || matches(#"^(error|warning|fatal|Error|Warning|FATAL)[: ]"#, line)
      || matches(#"^Traceback \(most recent call last\)"#, line)
      || matches(#"^at .+\(.+:\d+(:\d+)?\)$"#, line)
      || matches(#"^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}"#, line)
      || matches(#"^\[(INFO|WARN|WARNING|ERROR|DEBUG|TRACE)\]"#, line)
      || matches(#"^[d-][rwx-]{9}\s"#, line)
  }

  private static func isJSON(_ lines: [String]) -> Bool {
    let joined = lines.joined(separator: "\n")
      .replacingOccurrences(of: "“", with: "\"")
      .replacingOccurrences(of: "”", with: "\"")
    guard let first = joined.first, let last = joined.last else { return false }
    guard (first == "{" && last == "}") || (first == "[" && last == "]") else { return false }
    return matches(#""[^"\n]+"\s*:"#, joined) || (first == "[" && matches(#"^\[\s*[\[{"\d]"#, joined))
  }

  private static func isYAML(_ lines: [String]) -> Bool {
    guard lines.count >= 3 else { return false }
    let keyed = lines.filter { matches(#"^(-\s+)?["']?[A-Za-z_][\w .-]*["']?:(\s+\S.*)?$"#, $0) }.count
    let listed = lines.filter { matches(#"^-\s+\S"#, $0) }.count
    let foreign = lines.contains { $0.hasSuffix(";") || $0.hasSuffix("{") || $0.hasPrefix("}") }
    guard !foreign, keyed >= 2 else { return false }
    let structured = Double(keyed + listed) / Double(lines.count) >= 0.8
    let lengths = lines.map(\.count).sorted()
    return structured && lengths[lengths.count / 2] <= 60 && (listed > 0 || keyed >= 4)
  }

  private static func isSourceCode(_ lines: [String]) -> Bool {
    var strong = 0
    var weight = 0.0
    for line in lines {
      let value = lineWeight(line)
      if value >= 1 { strong += 1 }
      weight += value
    }
    return strong >= 2 && weight / Double(lines.count) >= 0.4
  }

  /// Strong code lines weigh 1, weaker ones less, and sentences count against code.
  private static func lineWeight(_ line: String) -> Double {
    if line.hasPrefix("//") || line.hasPrefix("/*") || line.hasPrefix("*/") || line.hasPrefix("#!") { return 0.4 }
    if line.hasSuffix("{") || line.hasSuffix("}") || line.hasSuffix(";") || line.hasSuffix("};") { return 1 }
    if line.hasPrefix("}") || line.hasPrefix(")") || line.hasPrefix("]") { return 1 }
    if line.hasPrefix("<"), line.hasSuffix(">") { return 1 }
    if matches(#"^(import|from|def|class|func|function|const|let|var|struct|enum|interface|package|public|private|protected|static|final|fn|impl|pub|use|using|namespace|extension|protocol)\s+\S.*([=({:<>]|import\s)"#, line)
      || matches(#"^(import|package|using)\s+[\w.]+$"#, line)
      || matches(#"^#(include|import|define)\s"#, line) { return 1 }
    if matches(#"^(if|else|elif|for|while|switch|guard|return|try|catch|case|except|finally|do|defer|throw|await|yield)\b.*[({:;=]"#, line) { return 1 }
    if ["==", "!=", "=>", "->", "+=", "-=", "&&", "||", "::", "</", "/>", "<=", ">="].contains(where: { line.contains($0) }) { return 1 }
    if matches(#"^[A-Za-z_][\w.\[\]]*\s*[:+\-*/]?=\s*\S"#, line) { return 0.6 }
    if matches(#"[A-Za-z_]\w*\([^)]*\)"#, line) && line.contains(where: { "{};=:.".contains($0) }) { return 0.6 }
    if isProse(line) { return -1 }
    return 0.1
  }

  private static func isProse(_ line: String) -> Bool {
    if line.contains(where: { "{}();=<>[]_".contains($0) }) { return false }
    let words = line.split(separator: " ")
    let cjk = line.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count
    if cjk >= 8 { return true }
    guard words.count >= 5 else { return false }
    return line.hasSuffix(".") || line.hasSuffix(",") || line.hasSuffix("。")
  }

  // MARK: - Glyph repair

  /// Fixes confusions that are safe in code: curly quotes, font ligatures read as single
  /// glyphs, and dashes standing in for option prefixes. Quoted strings and comment lines
  /// keep their ligature glyphs.
  static func repairGlyphs(_ line: String, kind: OCRCodeKind) -> String {
    var text = line
      .replacingOccurrences(of: "\u{00A0}", with: " ")
      .replacingOccurrences(of: "\u{200B}", with: "")
      .replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
      .replacingOccurrences(of: "‘", with: "'").replacingOccurrences(of: "’", with: "'")
    text = text.replacingOccurrences(of: #"(^|\s)—(?=[A-Za-z])"#, with: "$1--", options: .regularExpression)
    text = text.replacingOccurrences(of: #"(^|\s)–(?=[A-Za-z])"#, with: "$1-", options: .regularExpression)
    guard kind != .terminal, !isCommentLine(text) else { return text }
    return replacingLigatures(in: text)
  }

  private static func isCommentLine(_ text: String) -> Bool {
    ["//", "#", "*", "/*", "--"].contains { text.hasPrefix($0) }
  }

  private static let ligatures: [Character: String] = ["≠": "!=", "≥": ">=", "≤": "<=", "⇒": "=>", "→": "->", "←": "<-", "≡": "==="]

  private static func replacingLigatures(in text: String) -> String {
    let characters = Array(text)
    var output = ""
    var quote: Character?
    var escaped = false
    var index = 0
    while index < characters.count {
      let character = characters[index]
      if let open = quote {
        if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == open { quote = nil }
        output.append(character)
      } else if character == "/", index + 1 < characters.count, characters[index + 1] == "/" {
        output.append(contentsOf: characters[index...])
        break
      } else if character == "\"" || character == "'" || character == "`" {
        quote = character
        output.append(character)
      } else if let replacement = ligatures[character] {
        output += replacement
      } else {
        output.append(character)
      }
      index += 1
    }
    return output
  }

  // MARK: - JSON

  /// Re-indents flat JSON lines by bracket depth, two spaces per level. Brackets inside
  /// strings are ignored.
  static func reindentJSON(_ lines: [String]) -> [String] {
    var depth = 0
    return lines.map { line in
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else { return "" }
      let leadingClosers = trimmed.prefix { $0 == "}" || $0 == "]" }.count
      let indent = max(0, depth - leadingClosers)
      depth = max(0, depth + bracketBalance(trimmed))
      return String(repeating: " ", count: indent * 2) + trimmed
    }
  }

  private static func bracketBalance(_ text: String) -> Int {
    var balance = 0
    var inString = false
    var escaped = false
    for character in text {
      if inString {
        if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
      } else if character == "\"" {
        inString = true
      } else if character == "{" || character == "[" {
        balance += 1
      } else if character == "}" || character == "]" {
        balance -= 1
      }
    }
    return balance
  }

  // MARK: - Helpers

  private static func matches(_ pattern: String, _ text: String) -> Bool {
    text.range(of: pattern, options: .regularExpression) != nil
  }
}
