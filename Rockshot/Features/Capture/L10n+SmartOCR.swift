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

    // MARK: - Actionable Entity Prompt (Links / Email / Phone / QR)

    static var entityPromptTitleSingle: String {
      string("ocr.entity.title-single", defaultValue: "Actionable Item Detected", comment: "Entity prompt title for 1 detected item")
    }
    static func entityPromptTitleMultiple(_ count: Int) -> String {
      format("ocr.entity.title-multiple", defaultValue: "%d Actionable Items Detected", comment: "Entity prompt title for multiple items", count)
    }
    static var entityKindLink: String {
      string("ocr.entity.kind.link", defaultValue: "Web Links", comment: "OCR entity type: web links")
    }
    static var entityKindQR: String {
      string("ocr.entity.kind.qr", defaultValue: "QR Codes", comment: "OCR entity type: QR codes")
    }
    static var entityKindEmail: String {
      string("ocr.entity.kind.email", defaultValue: "Email Addresses", comment: "OCR entity type: email addresses")
    }
    static var entityKindPhone: String {
      string("ocr.entity.kind.phone", defaultValue: "Phone Numbers", comment: "OCR entity type: phone numbers")
    }
    static var entityActionEmail: String {
      string("ocr.entity.action.email", defaultValue: "Mail", comment: "Primary action button to compose email")
    }
    static var entityActionCall: String {
      string("ocr.entity.action.call", defaultValue: "Call", comment: "Primary action button to call phone number")
    }
    static var entityCopiedToast: String {
      string("ocr.entity.copied-toast", defaultValue: "Copied to Clipboard", comment: "Toast after copying an OCR entity")
    }
    static func entityShowMore(_ count: Int) -> String {
      format("ocr.entity.show-more", defaultValue: "Show %d more", comment: "Expand button when more than 3 OCR entities are detected", count)
    }
    static var entityCollapse: String {
      string("ocr.entity.collapse", defaultValue: "Show less", comment: "Collapse button for expanded OCR entity list")
    }

    // MARK: - Accessibility Direct Read

    static var preferAXTextTitle: String {
      string("ocr.ax-direct-read.title", defaultValue: "Prefer Direct App Text (Accessibility)", comment: "Setting row title for reading native text directly via Accessibility API")
    }
    static var preferAXTextDescription: String {
      string("ocr.ax-direct-read.description", defaultValue: "Reads exact text and indentation from terminals, IDEs, and browsers. Automatically falls back to image OCR when unavailable.", comment: "Setting row description for Accessibility direct text reading")
    }
    static var axDirectReadCopiedToast: String {
      string("ocr.ax-direct-read.copied-toast", defaultValue: "Copied · Direct Text", comment: "Toast suffix when OCR succeeded via native Accessibility direct read")
    }
    static var axPermissionGranted: String {
      string("ocr.ax-direct-read.granted", defaultValue: "Ready", comment: "Status badge when Accessibility permission is granted")
    }
    static var axPermissionGrantAction: String {
      string("ocr.ax-direct-read.grant-action", defaultValue: "Grant Access", comment: "Button to request Accessibility permission")
    }
  }
}
