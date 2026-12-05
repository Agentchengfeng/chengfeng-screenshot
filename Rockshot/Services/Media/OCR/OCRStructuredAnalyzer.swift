/**
 * [INPUT]: 依赖 OCRTableExtractor 的 OCRTable 与 extract；依赖 OCRCodeExtractor 的 OCRCodeBlock 与 extract
 * [OUTPUT]: 导出 OCRStructuredContent、OCRStructuredAnalyzer
 * [POS]: 表格与代码两个还原器之上的仲裁层。一次 OCR 最多得出一种结构；散文返回 nil，调用方走纯文本快路径。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum OCRStructuredContent: Equatable {
  case table(OCRTable)
  case code(OCRCodeBlock)
}

nonisolated enum OCRStructuredAnalyzer {
  /// Geometry path for Vision results.
  /// Code wins over a table, with two exceptions: YAML (a label list looks like a two column
  /// table) and source code with no bracket or semicolon structure (an operator table).
  static func analyze(lines: [OCRTextLine], aspectRatio: CGFloat) -> OCRStructuredContent? {
    let code = OCRCodeExtractor.extract(from: lines, aspectRatio: aspectRatio)
    let table = OCRTableExtractor.extract(from: lines, aspectRatio: aspectRatio)
    switch (code, table) {
    case let (code?, table?):
      return prefersTable(over: code, table: table) ? .table(table) : .code(code)
    case let (code?, nil):
      return .code(code)
    case let (nil, table?):
      return .table(table)
    case (nil, nil):
      return nil
    }
  }

  /// Text path for engines without geometry. Only code can be recognized from text alone.
  static func analyze(plainText text: String) -> OCRStructuredContent? {
    OCRCodeExtractor.extract(fromText: text).map(OCRStructuredContent.code)
  }

  private static func prefersTable(over code: OCRCodeBlock, table: OCRTable) -> Bool {
    switch code.kind {
    case .yaml:
      return true
    case .sourceCode:
      return table.columnCount >= 3 && !hasBlockStructure(code.text)
    case .json, .terminal:
      return false
    }
  }

  private static func hasBlockStructure(_ text: String) -> Bool {
    text.split(separator: "\n").contains { line in
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      return trimmed.hasSuffix("{") || trimmed.hasSuffix("}") || trimmed.hasSuffix(";") || trimmed.hasPrefix("}")
    }
  }
}
