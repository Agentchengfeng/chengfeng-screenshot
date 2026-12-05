/**
 * [INPUT]: 依赖 OCRTableExtractor.swift 的 OCRTable
 * [OUTPUT]: 导出 OCRTable 的 tsv / csv / markdown / html 四种渲染
 * [POS]: OCRTable 的纯文本序列化层。TSV 与 HTML 成对写入 NSPasteboard，让 Excel、飞书、Numbers、Notion 粘贴为多格表格。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension OCRTable {
  /// Tab-separated values, one row per line. Tabs and newlines inside a cell become spaces.
  var tsv: String {
    rows.map { row in row.map(Self.flattened).joined(separator: "\t") }.joined(separator: "\n")
  }

  /// RFC 4180 CSV. Cells with a comma, quote, or line break are quoted.
  var csv: String {
    rows.map { row in row.map(Self.csvField).joined(separator: ",") }.joined(separator: "\n")
  }

  /// GitHub Flavored Markdown. The first row is always the header, because GFM requires one.
  var markdown: String {
    guard let header = rows.first else { return "" }
    let columnCount = header.count
    var lines = [markdownRow(header)]
    let separators = (0..<columnCount).map { numericColumns.contains($0) ? "---:" : "---" }
    lines.append("| " + separators.joined(separator: " | ") + " |")
    lines.append(contentsOf: rows.dropFirst().map(markdownRow))
    return lines.joined(separator: "\n")
  }

  /// A bare `<table>` with the charset hint pasteboard consumers need for CJK text.
  var html: String {
    var output = "<meta charset=\"utf-8\"><table border=\"1\" cellspacing=\"0\" cellpadding=\"4\">"
    for (index, row) in rows.enumerated() {
      let isHeader = hasHeader && index == 0
      let tag = isHeader ? "th" : "td"
      output += "<tr>"
      for (column, cell) in row.enumerated() {
        let align = !isHeader && numericColumns.contains(column) ? " align=\"right\"" : ""
        output += "<\(tag)\(align)>\(Self.htmlEscaped(Self.flattened(cell)))</\(tag)>"
      }
      output += "</tr>"
    }
    return output + "</table>"
  }

  // MARK: - Private

  private func markdownRow(_ row: [String]) -> String {
    "| " + row.map { Self.flattened($0).replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
  }

  private static func flattened(_ text: String) -> String {
    text
      .replacingOccurrences(of: "\t", with: " ")
      .replacingOccurrences(of: "\r\n", with: " ")
      .replacingOccurrences(of: "\n", with: " ")
      .replacingOccurrences(of: "\r", with: " ")
  }

  private static func csvField(_ text: String) -> String {
    guard text.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return text }
    return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
  }

  private static func htmlEscaped(_ text: String) -> String {
    text
      .replacingOccurrences(of: "&", with: "&amp;")
      .replacingOccurrences(of: "<", with: "&lt;")
      .replacingOccurrences(of: ">", with: "&gt;")
  }
}
