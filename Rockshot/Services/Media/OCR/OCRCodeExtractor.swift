/**
 * [INPUT]: 依赖 OCRRowClustering.swift 的 OCRRowClusterer / OCRTextMetrics；依赖 OCRCodeClassifier.swift 的分类与字形修复
 * [OUTPUT]: 导出 OCRCodeKind、OCRCodeBlock、OCRCodeExtractor（带坐标与纯文本两条入口）
 * [POS]: Services/Media/OCR 的代码与终端还原器。剥离 IDE 行号栏，把左边缘 X 偏移还原成 2/4 空格缩进，再交给分类器判定类型。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum OCRCodeKind: String, Equatable {
  case sourceCode
  case json
  case yaml
  case terminal
}

nonisolated struct OCRCodeBlock: Equatable {
  var text: String
  var kind: OCRCodeKind
  /// A line-number gutter was found and removed.
  var removedLineNumbers: Bool

  var lineCount: Int { text.split(separator: "\n", omittingEmptySubsequences: false).count }
}

nonisolated enum OCRCodeExtractor {
  /// A rebuilt line before indentation is turned into spaces.
  private struct CodeLine {
    var text: String
    /// Left edge in terminal columns, relative to the leftmost code line. Fractional.
    var columns: Double
  }

  // MARK: - Entry points

  /// Geometry path: Vision lines drive gutter removal, indentation, and blank-line recovery.
  static func extract(from lines: [OCRTextLine], aspectRatio: CGFloat) -> OCRCodeBlock? {
    let cells = OCRRowClusterer.cells(from: lines, aspectRatio: max(aspectRatio, 0.01), splitsInlineGaps: false)
    var rows = OCRRowClusterer.rows(from: cells)
    guard rows.count >= 2 else { return nil }

    let midYs = rows.map(\.midY)
    let hasGutter = detectsGutter(in: rows.map { $0.cells.first?.text ?? "" })
    if hasGutter { rows = rows.map(removingGutter(from:)) }

    let unitWidth = columnWidth(of: rows)
    let pitch = OCRTextMetrics.median(zip(midYs, midYs.dropFirst()).map { $0 - $1 }.filter { $0 > 0 })
    let baseX = rows.filter { !$0.cells.isEmpty }.map(\.minX).min() ?? 0

    var codeLines: [CodeLine] = []
    for (index, row) in rows.enumerated() {
      if index > 0, pitch > 0, midYs[index - 1] - midYs[index] > pitch * 1.5 {
        let blanks = min(2, max(0, Int(((midYs[index - 1] - midYs[index]) / pitch).rounded()) - 1))
        codeLines.append(contentsOf: Array(repeating: CodeLine(text: "", columns: 0), count: blanks))
      }
      guard !row.cells.isEmpty else {
        codeLines.append(CodeLine(text: "", columns: 0))
        continue
      }
      codeLines.append(CodeLine(
        text: joined(row.cells, unitWidth: unitWidth),
        columns: unitWidth > 0 ? Double((row.minX - baseX) / unitWidth) : 0
      ))
    }
    return finish(codeLines, removedLineNumbers: hasGutter)
  }

  /// Text path for engines without geometry (custom endpoints). Keeps whatever indentation
  /// the text already carries; a flat JSON document is re-indented by bracket depth.
  static func extract(fromText text: String) -> OCRCodeBlock? {
    var rawLines = text.replacingOccurrences(of: "\r\n", with: "\n")
      .split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    guard rawLines.filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).count >= 2 else { return nil }

    let hasGutter = detectsGutter(in: rawLines)
    if hasGutter {
      // The smallest gap after a number is gutter padding; any extra gap is code indentation.
      let parsed = rawLines.map(OCRLineNumber.parse)
      let padding = parsed.compactMap { $0.flatMap { $0.rest.isEmpty ? nil : $0.gap } }.min() ?? 0
      rawLines = zip(rawLines, parsed).map { line, parsed in
        guard let parsed else { return line }
        return parsed.rest.isEmpty ? "" : String(repeating: " ", count: max(0, parsed.gap - padding)) + parsed.rest
      }
    }
    let codeLines = rawLines.map { line -> CodeLine in
      let leading = line.prefix { $0 == " " }.count + 4 * line.prefix { $0 == "\t" }.count
      return CodeLine(text: line.trimmingCharacters(in: .whitespaces), columns: Double(leading))
    }
    return finish(codeLines, removedLineNumbers: hasGutter, quantizes: false)
  }

  // MARK: - Assembly

  private static func finish(
    _ rawLines: [CodeLine],
    removedLineNumbers: Bool,
    quantizes: Bool = true
  ) -> OCRCodeBlock? {
    var lines = rawLines
    while lines.first?.text.isEmpty == true { lines.removeFirst() }
    while lines.last?.text.isEmpty == true { lines.removeLast() }
    let trimmed = lines.map(\.text).filter { !$0.isEmpty }
    guard trimmed.count >= 2, let kind = OCRCodeClassifier.classify(trimmed) else { return nil }

    let spaces: [Int]
    if kind == .terminal || !quantizes {
      spaces = lines.map { max(0, Int($0.columns.rounded())) }
    } else {
      spaces = IndentQuantizer.spaces(for: lines.map(\.columns), texts: lines.map(\.text))
    }

    var output = zip(lines, spaces).map { line, indent in
      line.text.isEmpty ? "" : String(repeating: " ", count: indent) + OCRCodeClassifier.repairGlyphs(line.text, kind: kind)
    }
    if kind == .sourceCode || kind == .json {
      output = recoverSwallowedClosingBraces(output, kind: kind)
    }
    if kind == .json, spaces.allSatisfy({ $0 == 0 }) {
      output = OCRCodeClassifier.reindentJSON(output)
    }
    return OCRCodeBlock(
      text: output.joined(separator: "\n"),
      kind: kind,
      removedLineNumbers: removedLineNumbers
    )
  }

  // MARK: - Swallowed Brace Recovery

  /// Apple Vision 经常把单独占一行的 `}` / `]` 漏检成空白行或在代码块末尾直接丢掉。
  /// 基于括号栈与缩进层级回填缺失的闭合括号，保证代码与 JSON 复制即可用。
  static func recoverSwallowedClosingBraces(_ lines: [String], kind: OCRCodeKind) -> [String] {
    guard kind == .sourceCode || kind == .json else { return lines }
    var result = lines

    // 1. 先修复被 Vision 误读成孤立竖线/I/l 的闭合大括号行（仅在存在未闭合 `{` 时生效）
    var preliminaryDepth = 0
    for index in result.indices {
      let trimmed = result[index].trimmingCharacters(in: .whitespaces)
      if preliminaryDepth > 0, ["|", "│", "┃", "I", "l"].contains(trimmed) {
        let indent = leadingSpaceCount(result[index])
        result[index] = String(repeating: " ", count: indent) + "}"
      }
      preliminaryDepth = max(0, preliminaryDepth + braceDelta(result[index], targetOpen: "{", targetClose: "}"))
    }

    // 2. 用缩进栈追踪未闭合的 `{`（JSON 同时追踪 `[`），在空白空行或末尾补回被吞掉的闭合符
    var openStack: [(closer: String, indent: Int)] = []
    var index = 0
    while index < result.count {
      let line = result[index]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      if trimmed.isEmpty {
        // 如果空行之后的下一条非空行缩进回退到了栈顶块的缩进或更浅，且该行并非以 `}` / `]` 开头，
        // 说明这个空行原本就是被 Vision 吞掉的闭合括号行。
        if let nextNonEmptyIndex = ((index + 1)..<result.count).first(where: { !result[$0].trimmingCharacters(in: .whitespaces).isEmpty }),
           let top = openStack.last {
          let nextLine = result[nextNonEmptyIndex]
          let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
          let nextIndent = leadingSpaceCount(nextLine)
          let startsWithCloser = nextTrimmed.hasPrefix("}") || nextTrimmed.hasPrefix("]")
          if !startsWithCloser && nextIndent <= top.indent {
            result[index] = String(repeating: " ", count: top.indent) + top.closer
            openStack.removeLast()
          }
        }
        index += 1
        continue
      }

      let indent = leadingSpaceCount(line)
      updateOpenStack(&openStack, for: trimmed, indent: indent, trackSquareBrackets: kind == .json)
      index += 1
    }

    // 3. 代码块末尾若仍有 1...3 个未闭合括号，按栈顶倒序在对应缩进位补全
    if !openStack.isEmpty, openStack.count <= 3 {
      for unclosed in openStack.reversed() {
        result.append(String(repeating: " ", count: unclosed.indent) + unclosed.closer)
      }
    }

    return result
  }

  private static func leadingSpaceCount(_ line: String) -> Int {
    line.prefix { $0 == " " }.count
  }

  private static func braceDelta(_ line: String, targetOpen: Character, targetClose: Character) -> Int {
    var delta = 0
    var quote: Character?
    var escaped = false
    let chars = Array(line)
    var i = 0
    while i < chars.count {
      let ch = chars[i]
      if let openQuote = quote {
        if escaped { escaped = false }
        else if ch == "\\" { escaped = true }
        else if ch == openQuote { quote = nil }
      } else if ch == "/", i + 1 < chars.count, chars[i + 1] == "/" {
        break
      } else if ch == "\"" || ch == "'" || ch == "`" {
        quote = ch
      } else if ch == targetOpen {
        delta += 1
      } else if ch == targetClose {
        delta -= 1
      }
      i += 1
    }
    return delta
  }

  private static func updateOpenStack(
    _ stack: inout [(closer: String, indent: Int)],
    for trimmed: String,
    indent: Int,
    trackSquareBrackets: Bool
  ) {
    var quote: Character?
    var escaped = false
    let chars = Array(trimmed)
    var i = 0
    while i < chars.count {
      let ch = chars[i]
      if let openQuote = quote {
        if escaped { escaped = false }
        else if ch == "\\" { escaped = true }
        else if ch == openQuote { quote = nil }
      } else if ch == "/", i + 1 < chars.count, chars[i + 1] == "/" {
        break
      } else if ch == "\"" || ch == "'" || ch == "`" {
        quote = ch
      } else if ch == "{" {
        stack.append(("}", indent))
      } else if ch == "}" {
        if let lastIndex = stack.lastIndex(where: { $0.closer == "}" }) {
          stack.remove(at: lastIndex)
        }
      } else if trackSquareBrackets, ch == "[" {
        stack.append(("]", indent))
      } else if trackSquareBrackets, ch == "]" {
        if let lastIndex = stack.lastIndex(where: { $0.closer == "]" }) {
          stack.remove(at: lastIndex)
        }
      }
      i += 1
    }
  }

  // MARK: - Gutter

  /// A gutter exists when most lines start with a number and the numbers climb by 1 to 3.
  private static func detectsGutter(in firstTexts: [String]) -> Bool {
    let nonEmpty = firstTexts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    let numbers = nonEmpty.compactMap { OCRLineNumber.parse($0)?.number }
    guard numbers.count >= 2, numbers.count * 10 >= nonEmpty.count * 6 else { return false }
    let pairs = zip(numbers, numbers.dropFirst())
    let climbing = pairs.filter { (1...3).contains($1 - $0) }.count
    return Double(climbing) / Double(numbers.count - 1) >= 0.7
  }

  /// Removes the leading number from a row, whether it is its own cell or part of the text.
  private static func removingGutter(from row: OCRRow) -> OCRRow {
    guard var first = row.cells.first, let parsed = OCRLineNumber.parse(first.text) else { return row }
    var cells = Array(row.cells.dropFirst())
    if parsed.rest.isEmpty { return OCRRow(cells: cells) }
    let totalWidth = max(OCRTextMetrics.displayWidth(first.text), 1)
    let removedWidth = OCRTextMetrics.displayWidth(first.text) - OCRTextMetrics.displayWidth(parsed.rest)
    first.minX += first.width * CGFloat(removedWidth) / CGFloat(totalWidth)
    first.text = parsed.rest
    cells.insert(first, at: 0)
    return OCRRow(cells: cells)
  }

  // MARK: - Metrics

  /// Width of one terminal column in image-height units, from the longer lines.
  private static func columnWidth(of rows: [OCRRow]) -> CGFloat {
    let samples = rows.flatMap(\.cells).compactMap { cell -> CGFloat? in
      let width = OCRTextMetrics.displayWidth(cell.text)
      return width >= 6 ? cell.width / CGFloat(width) : nil
    }
    return OCRTextMetrics.median(samples)
  }

  /// Joins cells of one row; the gap between cells becomes that many spaces.
  private static func joined(_ cells: [OCRCell], unitWidth: CGFloat) -> String {
    var output = ""
    var previousMaxX: CGFloat?
    for cell in cells {
      if let previous = previousMaxX {
        let spaces = unitWidth > 0 ? Int(((cell.minX - previous) / unitWidth).rounded()) : 1
        output += String(repeating: " ", count: max(1, spaces))
      }
      output += cell.text
      previousMaxX = cell.maxX
    }
    return output
  }
}

/// Parsing of an IDE line-number gutter such as `12`, `12 |`, or `012: let x`.
nonisolated enum OCRLineNumber {
  private static let separators = Set("|:.│┃")

  /// - Returns: the number, the text after it, and the count of spaces between them. Nil
  ///   when the text does not start with a standalone 1-4 digit number. `1,` or `3.14` are
  ///   real content and do not parse.
  static func parse(_ text: String) -> (number: Int, rest: String, gap: Int)? {
    var index = text.startIndex
    while index < text.endIndex, text[index] == " " { index = text.index(after: index) }
    let digitsStart = index
    while index < text.endIndex, text[index].isASCII, text[index].isNumber { index = text.index(after: index) }
    let digits = text[digitsStart..<index]
    guard (1...4).contains(digits.count), let number = Int(digits) else { return nil }

    var probe = index
    while probe < text.endIndex, text[probe] == " " { probe = text.index(after: probe) }
    if probe < text.endIndex, separators.contains(text[probe]) {
      let next = text.index(after: probe)
      let closesGutter = next == text.endIndex || [" ", "│", "┃"].contains(text[next])
      if closesGutter {
        index = next
      } else if probe == index {
        return nil
      }
    } else if index < text.endIndex, text[index] != " " {
      return nil
    }
    let afterNumber = text[index...]
    let gap = afterNumber.prefix { $0 == " " }.count
    let rest = afterNumber.trimmingCharacters(in: CharacterSet(charactersIn: " │┃"))
    return (number, rest, gap)
  }
}

/// Turns fractional left-edge columns into clean 2 or 4 space indentation.
nonisolated enum IndentQuantizer {
  static func spaces(for columns: [Double], texts: [String]) -> [Int] {
    let positives = columns.filter { $0 >= 1.5 }.sorted()
    guard let smallest = positives.first else {
      return zip(columns, texts).map { $0 >= 0.5 && $1.hasPrefix("*") ? 1 : 0 }
    }
    let cluster = positives.filter { $0 <= smallest + 1.0 }
    let step = cluster.reduce(0, +) / Double(cluster.count)
    let outputStep = step < 3.0 ? 2 : 4
    return zip(columns, texts).map { value, text in
      let level = value >= 1.5 ? Int((value / step).rounded()) : 0
      let residual = value - Double(level) * step
      let leadingStar = text.hasPrefix("*") && residual >= 0.5 ? 1 : 0
      return level * outputStep + leadingStar
    }
  }
}
