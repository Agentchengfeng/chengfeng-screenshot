/**
 * [INPUT]: 依赖 OCRCodeExtractor、OCRCodeClassifier、OCRLineNumber、OCRTextLine；坐标用像素换算成 Vision 归一化框
 * [OUTPUT]: 导出 OCRCodeExtractorTests（行号栏剥离、数字字面量保护、2/4 空格缩进还原、终端/JSON/YAML 判别、字形修复、散文拒识）
 * [POS]: RockshotTests/Services/Media/OCR 的代码还原回归。只测纯函数，不碰剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import XCTest
@testable import Rockshot

final class OCRCodeExtractorTests: XCTestCase {
  private let size = CGSize(width: 1600, height: 900)
  /// One monospace column is 12 px wide; code starts at x = 120.
  private let charWidth: CGFloat = 12
  private let codeX: CGFloat = 120
  private let rowPitch: CGFloat = 30

  private func box(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat = 24) -> OCRTextLine {
    OCRTextLine(
      text: text,
      confidence: 0.9,
      boundingBox: CGRect(
        x: x / size.width,
        y: (size.height - top - height) / size.height,
        width: width / size.width,
        height: height / size.height
      )
    )
  }

  /// Code rows as an IDE shows them. Vision drops the indent from the text, so the cell
  /// holds the trimmed text and the indent lives in its x position.
  /// - Parameters:
  ///   - numbered: first line number; nil draws no gutter.
  ///   - skipRows: row slots left empty, to model blank lines.
  private func codeLines(
    _ source: [String],
    numbered: Int? = nil,
    skipRows: Set<Int> = [],
    blankNumbers: Bool = false
  ) -> [OCRTextLine] {
    var lines: [OCRTextLine] = []
    var number = numbered ?? 0
    for (slot, raw) in source.enumerated() {
      let top = 100 + CGFloat(slot) * rowPitch
      if numbered != nil { number += 1 }
      if raw.isEmpty && !blankNumbers { continue }
      if numbered != nil {
        lines.append(box("\(number)", x: 40, top: top, width: charWidth * CGFloat(String(number).count)))
      }
      guard !raw.isEmpty else { continue }
      let indent = raw.prefix { $0 == " " }.count
      let text = raw.trimmingCharacters(in: .whitespaces)
      lines.append(box(text, x: codeX + CGFloat(indent) * charWidth, top: top, width: CGFloat(text.count) * charWidth))
    }
    return lines
  }

  private func extract(_ lines: [OCRTextLine]) -> OCRCodeBlock? {
    OCRCodeExtractor.extract(from: lines, aspectRatio: size.width / size.height)
  }

  private let swiftSample = [
    "func greet(name: String) -> String {",
    "    if name.isEmpty {",
    "        return \"Hi\"",
    "    }",
    "    return \"Hello, \\(name)\"",
    "}",
  ]

  // MARK: - Gutter and indentation

  func testLineNumberGutterIsStrippedAndFourSpaceIndentRestored() throws {
    let block = try XCTUnwrap(extract(codeLines(swiftSample, numbered: 11)))
    XCTAssertEqual(block.text, swiftSample.joined(separator: "\n"))
    XCTAssertEqual(block.kind, .sourceCode)
    XCTAssertTrue(block.removedLineNumbers)
  }

  func testTwoSpaceIndentIsKeptAsTwoSpaces() throws {
    let source = [
      "function f(a) {",
      "  if (a) {",
      "    return 1;",
      "  }",
      "  return 2;",
      "}",
    ]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
    XCTAssertFalse(block.removedLineNumbers)
  }

  func testWholeSnippetIndentedInTheScreenshotIsDedented() throws {
    let indented = swiftSample.map { "      " + $0 }
    let block = try XCTUnwrap(extract(codeLines(indented)))
    XCTAssertEqual(block.text, swiftSample.joined(separator: "\n"))
  }

  func testMergedGutterAndTextObservationIsSplit() throws {
    // Some captures return "12 let x = 1" as one observation.
    let source = ["def total(items):", "    result = 0", "    for item in items:", "        result += item", "    return result"]
    let lines = source.enumerated().map { index, raw -> OCRTextLine in
      let text = "\(index + 1)  " + raw
      return box(text, x: 40, top: 100 + CGFloat(index) * rowPitch, width: CGFloat(text.count) * charWidth)
    }
    // Gutter text "N  " is 3 columns, so code starts at x = 40 + 36.
    let block = try XCTUnwrap(extract(lines))
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
    XCTAssertTrue(block.removedLineNumbers)
  }

  func testRealNumericLiteralsAreNotTreatedAsLineNumbers() throws {
    let source = ["values = [", "    100,", "    200,", "    300,", "]", "def total():", "    return sum(values)"]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertFalse(block.removedLineNumbers)
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  func testLineNumberParsing() {
    XCTAssertEqual(OCRLineNumber.parse("12 | let x")?.number, 12)
    XCTAssertEqual(OCRLineNumber.parse("12 | let x")?.rest, "let x")
    XCTAssertEqual(OCRLineNumber.parse("007: x")?.number, 7)
    XCTAssertEqual(OCRLineNumber.parse("  9")?.rest, "")
    XCTAssertNil(OCRLineNumber.parse("3.14 is pi"))
    XCTAssertNil(OCRLineNumber.parse("1, 2, 3"))
    XCTAssertNil(OCRLineNumber.parse("12345 too long"))
    XCTAssertNil(OCRLineNumber.parse("2x"))
  }

  func testBlankLinesAreRecoveredFromRowGaps() throws {
    let source = [
      "import Foundation",
      "",
      "struct A {",
      "    var x = 1",
      "}",
    ]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  func testBlankLinesWithOnlyANumberInTheGutter() throws {
    let source = ["import Foundation", "", "struct A {", "    var x = 1", "}"]
    let block = try XCTUnwrap(extract(codeLines(source, numbered: 1, blankNumbers: true)))
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  // MARK: - Kinds

  func testTerminalSessionKeepsItsText() throws {
    let source = ["$ git status", "On branch main", "nothing to commit, working tree clean", "$ ls -la"]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(block.kind, .terminal)
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  func testJSONGetsTwoSpaceIndentFromGeometry() throws {
    let source = [
      "{",
      "  \"name\": \"rockshot\",",
      "  \"tags\": [",
      "    \"ocr\",",
      "    \"table\"",
      "  ]",
      "}",
    ]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(block.kind, .json)
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  func testFlatJSONTextIsReindentedByBracketDepth() throws {
    let flat = "{\n\"name\": \"a\",\n\"tags\": [\n\"x\",\n\"y\"\n],\n\"meta\": {\"k\": \"}\"}\n}"
    let block = try XCTUnwrap(OCRCodeExtractor.extract(fromText: flat))
    XCTAssertEqual(block.kind, .json)
    XCTAssertEqual(
      block.text,
      "{\n  \"name\": \"a\",\n  \"tags\": [\n    \"x\",\n    \"y\"\n  ],\n  \"meta\": {\"k\": \"}\"}\n}"
    )
  }

  func testYAMLIsDetected() throws {
    let source = ["services:", "  web:", "    image: nginx", "    ports:", "      - \"80:80\"", "  db:", "    image: postgres"]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(block.kind, .yaml)
    XCTAssertEqual(block.text, source.joined(separator: "\n"))
  }

  func testTextPathStripsGutterAndKeepsExistingIndent() throws {
    let text = "1  def f(x):\n2      if x:\n3          return 1\n4      return 0"
    let block = try XCTUnwrap(OCRCodeExtractor.extract(fromText: text))
    XCTAssertEqual(block.text, "def f(x):\n    if x:\n        return 1\n    return 0")
  }

  func testProseIsNotCode() {
    let source = [
      "The quick brown fox jumps over the lazy dog.",
      "Pack my box with five dozen liquor jugs, please.",
      "Sphinx of black quartz, judge my vow of silence.",
    ]
    XCTAssertNil(extract(codeLines(source)))
    XCTAssertNil(OCRCodeExtractor.extract(fromText: source.joined(separator: "\n")))
  }

  func testChineseProseIsNotCode() {
    let source = ["今天的会议主要讨论了下个季度的产品路线图和预算分配问题", "大家一致认为需要优先投入截图识别能力的建设工作"]
    XCTAssertNil(extract(codeLines(source)))
  }

  // MARK: - Glyph repair

  func testLigatureGlyphsAndCurlyQuotesAreRepairedOutsideStrings() throws {
    let source = [
      "if a ≠ b && c ≥ 2 {",
      "    let s = “x ≠ y”",
      "    print(\"a ≠ b\")",
      "}",
    ]
    let block = try XCTUnwrap(extract(codeLines(source)))
    XCTAssertEqual(
      block.text,
      "if a != b && c >= 2 {\n    let s = \"x ≠ y\"\n    print(\"a ≠ b\")\n}"
    )
  }

  func testDashOptionPrefixIsRepairedInTerminalOutput() {
    XCTAssertEqual(OCRCodeClassifier.repairGlyphs("$ npm install —save-dev vitest", kind: .terminal), "$ npm install --save-dev vitest")
    XCTAssertEqual(OCRCodeClassifier.repairGlyphs("ls –la", kind: .terminal), "ls -la")
    XCTAssertEqual(OCRCodeClassifier.repairGlyphs("let x = 5 — 3", kind: .sourceCode), "let x = 5 — 3")
  }

  func testInlineCommentPreservesLigatureGlyph() {
    XCTAssertEqual(
      OCRCodeClassifier.repairGlyphs("if a ≠ b { // keep ≠ in comment", kind: .sourceCode),
      "if a != b { // keep ≠ in comment"
    )
  }

  func testCurlyQuotedJSONIsDetectedAndRepaired() throws {
    let flat = "{\n“name”: “rockshot”,\n“ok”: true\n}"
    let block = try XCTUnwrap(OCRCodeExtractor.extract(fromText: flat))
    XCTAssertEqual(block.kind, .json)
    XCTAssertEqual(block.text, "{\n  \"name\": \"rockshot\",\n  \"ok\": true\n}")
  }

  func testIndentQuantizerSnapsNoisyOffsets() {
    let columns = [0.0, 4.2, 8.1, 3.9, 12.4, 0.2]
    let texts = ["a", "b", "c", "d", "e", "f"]
    XCTAssertEqual(IndentQuantizer.spaces(for: columns, texts: texts), [0, 4, 8, 4, 12, 0])
    XCTAssertEqual(IndentQuantizer.spaces(for: [0, 2.1, 3.9, 6.2], texts: ["a", "b", "c", "d"]), [0, 2, 4, 6])
  }
}
