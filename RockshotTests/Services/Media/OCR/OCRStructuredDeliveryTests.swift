/**
 * [INPUT]: 依赖 OCRStructuredAnalyzer、OCRStructuredCache、OCRStructuredPayload、OCRStructuredDelivery；用独立命名的 NSPasteboard 验证写入
 * [OUTPUT]: 导出 OCRStructuredDeliveryTests（仲裁、缓存命中与过期、剪贴板多格式、散文零打扰）
 * [POS]: RockshotTests/Services/Media/OCR 的交付层回归。从不写入 NSPasteboard.general。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import XCTest
@testable import Rockshot

final class OCRStructuredDeliveryTests: XCTestCase {
  private let size = CGSize(width: 1600, height: 900)

  private func box(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat) -> OCRTextLine {
    OCRTextLine(
      text: text,
      confidence: 0.9,
      boundingBox: CGRect(
        x: x / size.width,
        y: (size.height - top - 24) / size.height,
        width: width / size.width,
        height: 24 / size.height
      )
    )
  }

  private var tableLines: [OCRTextLine] {
    let rows = [["Name", "Qty"], ["Apple", "3"], ["Pear", "12"]]
    return rows.enumerated().flatMap { index, row in
      zip(row, [100, 500] as [CGFloat]).map {
        box($0, x: $1, top: 100 + CGFloat(index) * 40, width: CGFloat($0.count) * 14)
      }
    }
  }

  private var codeLines: [OCRTextLine] {
    let source = ["func a() {", "    return 1", "}"]
    return source.enumerated().map { index, raw in
      let indent = raw.prefix { $0 == " " }.count
      let text = raw.trimmingCharacters(in: .whitespaces)
      return box(text, x: 100 + CGFloat(indent) * 12, top: 100 + CGFloat(index) * 30, width: CGFloat(text.count) * 12)
    }
  }

  // MARK: - Arbitration

  func testTableLinesProduceTable() {
    guard case .table(let table)? = OCRStructuredAnalyzer.analyze(lines: tableLines, aspectRatio: size.width / size.height) else {
      return XCTFail("expected a table")
    }
    XCTAssertEqual(table.rowCount, 3)
    XCTAssertEqual(table.columnCount, 2)
  }

  func testCodeLinesProduceCode() {
    guard case .code(let block)? = OCRStructuredAnalyzer.analyze(lines: codeLines, aspectRatio: size.width / size.height) else {
      return XCTFail("expected code")
    }
    XCTAssertEqual(block.text, "func a() {\n    return 1\n}")
  }

  func testOperatorTableWithoutBlocksStaysATable() {
    // "==" and "->" rows look like code line by line, but there is no block structure.
    let rows = [["Token", "Meaning", "Example"], ["==", "equals", "a == b"], ["->", "returns", "f -> g"], ["!=", "differs", "a != b"]]
    let lines = rows.enumerated().flatMap { index, row in
      zip(row, [100, 500, 900] as [CGFloat]).map {
        box($0, x: $1, top: 100 + CGFloat(index) * 40, width: CGFloat($0.count) * 14)
      }
    }
    guard case .table? = OCRStructuredAnalyzer.analyze(lines: lines, aspectRatio: size.width / size.height) else {
      return XCTFail("expected a table")
    }
  }

  func testProseLinesProduceNothing() {
    let lines = (0..<4).map {
      box("Just an ordinary sentence number \($0) that reads like prose.", x: 100, top: 100 + CGFloat($0) * 40, width: 800)
    }
    XCTAssertNil(OCRStructuredAnalyzer.analyze(lines: lines, aspectRatio: size.width / size.height))
  }

  // MARK: - Cache

  func testCacheReturnsStructureForRecordedText() {
    let cache = OCRStructuredCache()
    cache.record(text: "Name Qty\nApple 3\nPear 12", lines: tableLines, aspectRatio: size.width / size.height)
    guard case .table? = cache.content(forClipboardText: "Name Qty\nApple 3\nPear 12\n") else {
      return XCTFail("expected a table for the recorded text")
    }
  }

  func testCacheMatchesTextWithQRSectionAppended() {
    let cache = OCRStructuredCache()
    let text = "Name Qty\nApple 3\nPear 12"
    cache.record(text: text, lines: tableLines, aspectRatio: size.width / size.height)
    XCTAssertNotNil(cache.content(forClipboardText: text + "\n\nQR\nhttps://a.b"))
  }

  func testCacheEntryExpires() {
    let cache = OCRStructuredCache()
    let start = Date()
    cache.record(text: "Name Qty\nApple 3\nPear 12", lines: tableLines, aspectRatio: 16 / 9, now: start)
    let later = start.addingTimeInterval(OCRStructuredCache.lifetime + 1)
    // Expired entry falls back to text-only analysis, which finds no code here.
    XCTAssertNil(cache.content(forClipboardText: "Name Qty\nApple 3\nPear 12", now: later))
  }

  func testRecordedProseDoesNotFallBackToTextAnalysis() {
    let cache = OCRStructuredCache()
    let prose = (0..<3).map {
      box("A plain sentence about nothing in particular number \($0).", x: 100, top: 100 + CGFloat($0) * 40, width: 700)
    }
    let text = "A plain sentence"
    cache.record(text: text, lines: prose, aspectRatio: 16 / 9)
    XCTAssertNil(cache.content(forClipboardText: text))
  }

  func testUnknownTextFallsBackToTextOnlyCodeDetection() {
    let cache = OCRStructuredCache()
    guard case .code(let block)? = cache.content(forClipboardText: "$ cd project\n$ npm install") else {
      return XCTFail("expected terminal text to be recognized without geometry")
    }
    XCTAssertEqual(block.kind, .terminal)
    XCTAssertNil(cache.content(forClipboardText: "Hello there\nHow are you today"))
  }

  func testFormatterRecordsLinesInSharedCache() {
    let formatter = OCRTextLayoutFormatter(imageSize: size, prefersCJK: false)
    let text = formatter.format(tableLines)
    guard case .table? = OCRStructuredCache.shared.content(forClipboardText: text) else {
      return XCTFail("formatter output should resolve to the table it came from")
    }
  }

  // MARK: - Pasteboard

  func testTableActionWritesHTMLTabularTextAndString() throws {
    let table = OCRTable(rows: [["Name", "Qty"], ["Pear", "12"]], hasHeader: true, numericColumns: [1])
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }

    XCTAssertTrue(OCRStructuredDelivery.write(.copyTable, content: .table(table), to: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "Name\tQty\nPear\t12")
    XCTAssertEqual(pasteboard.string(forType: .tabularText), "Name\tQty\nPear\t12")
    let html = try XCTUnwrap(pasteboard.string(forType: .html))
    XCTAssertTrue(html.contains("<th>Name</th>"))
    XCTAssertTrue(html.contains("<td align=\"right\">12</td>"))
  }

  func testMarkdownAndCodeActionsWritePlainString() {
    let table = OCRTable(rows: [["A", "B"], ["1", "2"]], hasHeader: true, numericColumns: [0, 1])
    let block = OCRCodeBlock(text: "def f():\n    return 1", kind: .sourceCode, removedLineNumbers: true)
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }

    XCTAssertTrue(OCRStructuredDelivery.write(.copyMarkdownTable, content: .table(table), to: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "| A | B |\n| ---: | ---: |\n| 1 | 2 |")
    XCTAssertNil(pasteboard.string(forType: .html))

    XCTAssertTrue(OCRStructuredDelivery.write(.copyCode, content: .code(block), to: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "def f():\n    return 1")
  }

  func testMismatchedActionLeavesPasteboardUntouched() {
    let block = OCRCodeBlock(text: "x\ny", kind: .sourceCode, removedLineNumbers: false)
    let pasteboard = NSPasteboard.withUniqueName()
    defer { pasteboard.releaseGlobally() }
    pasteboard.setString("keep", forType: .string)

    XCTAssertFalse(OCRStructuredDelivery.write(.copyTable, content: .code(block), to: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "keep")
  }

  func testActionsPerContentKind() {
    let table = OCRTable(rows: [["A", "B"], ["1", "2"]], hasHeader: true, numericColumns: [])
    let block = OCRCodeBlock(text: "x\ny", kind: .terminal, removedLineNumbers: false)
    XCTAssertEqual(OCRStructuredContent.table(table).actions, [.copyTable, .copyMarkdownTable])
    XCTAssertEqual(OCRStructuredContent.code(block).actions, [.copyCode])
  }
}
