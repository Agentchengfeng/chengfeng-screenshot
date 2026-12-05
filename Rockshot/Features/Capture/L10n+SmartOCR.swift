/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift 的 string / format 入口；键前缀 ocr. 由 manifest.json 映射到 Capture.xcstrings
 * [OUTPUT]: 导出 L10n.SmartOCR（智能 OCR 结果卡的标题、摘要与三个一键动作）
 * [POS]: Features/Capture 的智能 OCR 字符串。独立于共享 L10n.swift，避免多人并行修改同一个大文件。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

extension L10n {
  nonisolated enum SmartOCR {
    static let tableTitle = string(
      "ocr.smart-table-title",
      defaultValue: "Table detected",
      comment: "Title of the OCR result card when the captured text is a table"
    )
    static let codeTitle = string(
      "ocr.smart-code-title",
      defaultValue: "Code detected",
      comment: "Title of the OCR result card when the captured text is source code, JSON or YAML"
    )
    static let terminalTitle = string(
      "ocr.smart-terminal-title",
      defaultValue: "Terminal output detected",
      comment: "Title of the OCR result card when the captured text is terminal output"
    )
    static func tableSummary(rows: Int, columns: Int) -> String {
      format(
        "ocr.smart-table-summary",
        defaultValue: "%1$d rows × %2$d columns",
        comment: "Size of a detected table in the OCR result card. %1$d is the row count, %2$d the column count.",
        rows,
        columns
      )
    }
    static func codeSummary(lines: Int) -> String {
      format(
        "ocr.smart-code-summary",
        defaultValue: "%d lines, indentation restored",
        comment: "Size of detected code in the OCR result card. %d is the line count.",
        lines
      )
    }
    static let copyTable = string(
      "ocr.smart-copy-table",
      defaultValue: "Copy as Table (Excel / Feishu)",
      comment: "Button that copies a detected table so it pastes as cells into Excel, Feishu, Numbers or Notion"
    )
    static let copyMarkdownTable = string(
      "ocr.smart-copy-markdown-table",
      defaultValue: "Copy Markdown Table",
      comment: "Button that copies a detected table as a GitHub Flavored Markdown table"
    )
    static let copyCode = string(
      "ocr.smart-copy-code",
      defaultValue: "Copy Indented Code",
      comment: "Button that copies detected code with clean indentation and without line numbers"
    )
  }
}
