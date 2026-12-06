/**
 * [INPUT]: 依赖 OCRTableExtractor、OCRTable 渲染、OCRTextLine；坐标用像素换算成 Vision 归一化框
 * [OUTPUT]: 导出 OCRTableExtractorTests（稀疏单元格、右对齐数字、CJK 表头、跨列标题、散文拒识、四种渲染）
 * [POS]: RockshotTests/Services/Media/OCR 的表格还原回归。只测纯函数，不碰剪贴板。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import XCTest
@testable import Rockshot

final class OCRTableExtractorTests: XCTestCase {
  private let size = CGSize(width: 1600, height: 900)

  /// Pixel box with top-left origin, converted to a Vision normalized box.
  private func line(_ text: String, x: CGFloat, top: CGFloat, width: CGFloat, height: CGFloat = 24) -> OCRTextLine {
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

  private func extract(_ lines: [OCRTextLine]) -> OCRTable? {
    OCRTableExtractor.extract(from: lines, aspectRatio: size.width / size.height)
  }

  /// Width of a text run at 14 px per column unit (CJK counts double).
  private func width(_ text: String) -> CGFloat {
    CGFloat(OCRTextMetrics.displayWidth(text)) * 14
  }

  // MARK: - Basic grids

  func testLeftAlignedGridBecomesTSV() throws {
    let rows = [
      ["Name", "Qty", "Price"],
      ["Apple", "3", "1.50"],
      ["Banana", "12", "0.25"],
    ]
    let lines = rows.enumerated().flatMap { index, row in
      zip(row, [100, 400, 700] as [CGFloat]).map { line($0, x: $1, top: 100 + CGFloat(index) * 40, width: width($0)) }
    }
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows, rows)
    XCTAssertTrue(table.hasHeader)
    XCTAssertEqual(table.tsv, "Name\tQty\tPrice\nApple\t3\t1.50\nBanana\t12\t0.25")
  }

  func testRightAlignedNumbersStayInTheirColumn() throws {
    // Numbers share a right edge at x = 900, so their left edges differ.
    func right(_ text: String, top: CGFloat) -> OCRTextLine {
      line(text, x: 900 - width(text), top: top, width: width(text))
    }
    let lines = [
      line("Item", x: 100, top: 100, width: width("Item")), right("Amount", top: 100),
      line("Consulting", x: 100, top: 140, width: width("Consulting")), right("12,000.00", top: 140),
      line("Hosting", x: 100, top: 180, width: width("Hosting")), right("45.00", top: 180),
      line("Domain", x: 100, top: 220, width: width("Domain")), right("9.99", top: 220),
    ]
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows.map { $0[1] }, ["Amount", "12,000.00", "45.00", "9.99"])
    XCTAssertEqual(table.numericColumns, [1])
    XCTAssertTrue(table.markdown.contains("| --- | ---: |"))
  }

  func testSparseCellsKeepEmptyColumns() throws {
    let lines = [
      line("Task", x: 100, top: 100, width: width("Task")),
      line("Owner", x: 500, top: 100, width: width("Owner")),
      line("Status", x: 900, top: 100, width: width("Status")),
      line("Design", x: 100, top: 140, width: width("Design")),
      line("Status", x: 900, top: 140, width: width("Status")),
      line("Build", x: 100, top: 180, width: width("Build")),
      line("Mia", x: 500, top: 180, width: width("Mia")),
      line("Ship", x: 100, top: 220, width: width("Ship")),
      line("Leo", x: 500, top: 220, width: width("Leo")),
      line("Done", x: 900, top: 220, width: width("Done")),
    ]
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows[1], ["Design", "", "Status"])
    XCTAssertEqual(table.rows[2], ["Build", "Mia", ""])
    XCTAssertEqual(table.tsv.split(separator: "\n", omittingEmptySubsequences: false)[1], "Design\t\tStatus")
  }

  func testCJKHeadersAndCenterAlignedCells() throws {
    let rows = [
      ["姓名", "部门", "月薪"],
      ["张三", "研发部", "25,000"],
      ["李四", "市场营销部", "18,500"],
    ]
    let starts: [CGFloat] = [100, 400, 800]
    let lines = rows.enumerated().flatMap { index, row in
      zip(row, starts).map { line($0, x: $1, top: 100 + CGFloat(index) * 40, width: width($0)) }
    }
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows, rows)
    XCTAssertTrue(table.hasHeader)
    XCTAssertEqual(table.numericColumns, [2])
  }

  func testTitleSpanningColumnsDoesNotBreakTheGrid() throws {
    let rows = [["A", "B", "C"], ["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]]
    var lines = [line("Quarterly summary of everything", x: 100, top: 60, width: 900)]
    lines += rows.enumerated().flatMap { index, row in
      zip(row, [100, 500, 900] as [CGFloat]).map { line($0, x: $1, top: 120 + CGFloat(index) * 40, width: width($0)) }
    }
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rowCount, 5)
    XCTAssertEqual(table.rows[0], ["Quarterly summary of everything", "", ""])
    XCTAssertEqual(table.rows[4], ["7", "8", "9"])
    XCTAssertFalse(table.hasHeader)
  }

  func testInlineGapsInOneObservationAreSplit() throws {
    let rows = ["Name      Qty     Price", "Apple     3       1.50", "Banana    12      0.25"]
    let lines = rows.enumerated().map { index, text in
      line(text, x: 100, top: 100 + CGFloat(index) * 40, width: width(text))
    }
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows, [["Name", "Qty", "Price"], ["Apple", "3", "1.50"], ["Banana", "12", "0.25"]])
  }

  func testLetterForDigitConfusionIsRepairedInNumericColumns() throws {
    let rows = [["Item", "Count"], ["Pens", "1O0"], ["Ink", "25"], ["Pads", "3l"]]
    let lines = rows.enumerated().flatMap { index, row in
      zip(row, [100, 500] as [CGFloat]).map { line($0, x: $1, top: 100 + CGFloat(index) * 40, width: width($0)) }
    }
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rows.map { $0[1] }, ["Count", "100", "25", "31"])
  }

  func testShortPlaceholderCellStaysInSameRow() throws {
    let lines = [
      line("Region", x: 100, top: 100, width: width("Region")),
      line("Q1", x: 500, top: 100, width: width("Q1")),
      line("Q2", x: 800, top: 100, width: width("Q2")),
      line("North", x: 100, top: 140, width: width("North")),
      line("-", x: 500, top: 150, width: 10, height: 6),
      line("42", x: 800, top: 140, width: width("42")),
      line("South", x: 100, top: 180, width: width("South")),
      line("18", x: 500, top: 180, width: width("18")),
      line("27", x: 800, top: 180, width: width("27")),
    ]
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.rowCount, 3)
    XCTAssertEqual(table.rows[1], ["North", "-", "42"])
    XCTAssertEqual(table.numericColumns, [1, 2])
  }

  func testMergedSubheaderInFourRowTableKeepsColumns() throws {
    let lines = [
      line("Product & SKU", x: 100, top: 100, width: 460),
      line("Price", x: 800, top: 100, width: width("Price")),
      line("Desk", x: 100, top: 140, width: width("Desk")),
      line("D-10", x: 450, top: 140, width: width("D-10")),
      line("320", x: 800, top: 140, width: width("320")),
      line("Chair", x: 100, top: 180, width: width("Chair")),
      line("C-20", x: 450, top: 180, width: width("C-20")),
      line("180", x: 800, top: 180, width: width("180")),
      line("Lamp", x: 100, top: 220, width: width("Lamp")),
      line("L-30", x: 450, top: 220, width: width("L-30")),
      line("45", x: 800, top: 220, width: width("45")),
    ]
    let table = try XCTUnwrap(extract(lines))
    XCTAssertEqual(table.columnCount, 3)
    XCTAssertEqual(table.rows[0], ["Product & SKU", "", "Price"])
    XCTAssertEqual(table.rows[1], ["Desk", "D-10", "320"])
  }

  // MARK: - Rejections

  func testParagraphsAreNotTables() {
    let lines = (0..<5).map {
      line("This is a full width paragraph line number \($0) with plenty of words.", x: 100, top: 100 + CGFloat($0) * 40, width: 1200)
    }
    XCTAssertNil(extract(lines))
  }

  func testTwoColumnProseIsNotATable() {
    let sentence = "The committee reviewed the proposal at length before voting"
    let lines = (0..<6).flatMap { index in
      [
        line(sentence, x: 100, top: 100 + CGFloat(index) * 40, width: 600),
        line(sentence, x: 820, top: 100 + CGFloat(index) * 40, width: 600),
      ]
    }
    XCTAssertNil(extract(lines))
  }

  func testNumberedListIsNotATable() {
    let lines = (1...4).flatMap { number in
      [
        line("\(number)", x: 100, top: 100 + CGFloat(number) * 40, width: 14),
        line("Item number \(number)", x: 200, top: 100 + CGFloat(number) * 40, width: 180),
      ]
    }
    XCTAssertNil(extract(lines))
  }

  func testSingleRowAndSingleColumnAreRejected() {
    XCTAssertNil(extract([line("A", x: 100, top: 100, width: 14), line("B", x: 400, top: 100, width: 14)]))
    XCTAssertNil(extract((0..<4).map { line("Row \($0)", x: 100, top: 100 + CGFloat($0) * 40, width: 80) }))
  }

  // MARK: - Rendering

  func testRenderersEscapeSpecialCharacters() {
    let table = OCRTable(
      rows: [["Name", "Note"], ["A|B", "say \"hi\", ok"], ["<x>", "1 & 2\tzz"], ["Multi", "line1\nline2"]],
      hasHeader: true,
      numericColumns: []
    )
    XCTAssertEqual(table.csv, "Name,Note\nA|B,\"say \"\"hi\"\", ok\"\n<x>,1 & 2\tzz\nMulti,\"line1\nline2\"")
    XCTAssertTrue(table.markdown.contains("| A\\|B | say \"hi\", ok |"))
    XCTAssertTrue(table.html.contains("<th>Name</th>"))
    XCTAssertTrue(table.html.contains("<td>&lt;x&gt;</td>"))
    XCTAssertTrue(table.html.contains("<td>1 &amp; 2 zz</td>"))
    XCTAssertTrue(table.html.hasPrefix("<meta charset=\"utf-8\"><table"))
    XCTAssertEqual(table.tsv.split(separator: "\n")[2], "<x>\t1 & 2 zz")
    XCTAssertEqual(table.tsv.split(separator: "\n")[3], "Multi\tline1 line2")
  }

  func testMarkdownAlignsNumericColumnsRight() {
    let table = OCRTable(rows: [["Item", "Qty"], ["Pen", "3"]], hasHeader: true, numericColumns: [1])
    XCTAssertEqual(table.markdown, "| Item | Qty |\n| --- | ---: |\n| Pen | 3 |")
  }

  func testNumericTextRules() {
    XCTAssertTrue(OCRNumericText.isNumeric("¥1,200.50"))
    XCTAssertTrue(OCRNumericText.isNumeric("(45)"))
    XCTAssertTrue(OCRNumericText.isNumeric("12%"))
    XCTAssertTrue(OCRNumericText.isNumeric("3.5万"))
    XCTAssertTrue(OCRNumericText.isNumeric("12.5万元"))
    XCTAssertFalse(OCRNumericText.isNumeric("Bob"))
    XCTAssertFalse(OCRNumericText.isNumeric("Q3 plan"))
    XCTAssertEqual(OCRNumericText.repairedDigits("1O0"), "100")
    XCTAssertNil(OCRNumericText.repairedDigits("OOO"))
    XCTAssertNil(OCRNumericText.repairedDigits("Bob"))
  }
}
