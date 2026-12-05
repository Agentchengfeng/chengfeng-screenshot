/**
 * [INPUT]: 依赖 OCRRowClustering.swift 的 OCRRowClusterer / OCRCell / OCRRow；依赖 OCRResult.swift 的 OCRTextLine
 * [OUTPUT]: 导出 OCRTable、OCRTableExtractor、OCRNumericText（TSV/CSV/Markdown/HTML 渲染见 OCRTableRendering.swift）
 * [POS]: Services/Media/OCR 的表格结构还原器。输入带坐标的 OCR 行，输出行列网格；不碰剪贴板，由 Features/Capture/OCRDelivery 消费。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

/// A reconstructed grid. Every row has exactly `columnCount` cells; absent cells are "".
nonisolated struct OCRTable: Equatable {
  var rows: [[String]]
  /// The first row is a header: no numeric cells and at least half of the columns filled.
  var hasHeader: Bool
  /// Columns whose body cells are mostly numbers; rendered right-aligned in Markdown.
  var numericColumns: Set<Int>

  var columnCount: Int { rows.first?.count ?? 0 }
  var rowCount: Int { rows.count }
}

/// Rules for deciding that a cell is a number, shared by detection and repair.
nonisolated enum OCRNumericText {
  private static let allowedSymbols = Set(",.%+-−–()¥$€£￥‰: ")
  private static let unitSuffixes = Set("kKmMbB万亿元")

  static func isNumeric(_ text: String) -> Bool {
    var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
    var stripped = 0
    while stripped < 2, let last = body.last, unitSuffixes.contains(last), body.count > 1 {
      body.removeLast()
      stripped += 1
    }
    var digits = 0
    for scalar in body.unicodeScalars {
      if isDigit(scalar) {
        digits += 1
      } else if !allowedSymbols.contains(Character(scalar)) {
        return false
      }
    }
    return digits > 0
  }

  /// Placeholders that say "nothing here" and must not count against a numeric column.
  static func isPlaceholder(_ text: String) -> Bool {
    ["-", "—", "–", "N/A", "n/a", "NA", "无", "/"].contains(text.trimmingCharacters(in: .whitespaces))
  }

  /// Fixes letter-for-digit confusions (O, o, l, I) when the cell is one confusion away
  /// from a number and carries at least one real digit. Returns nil when no fix applies.
  static func repairedDigits(_ text: String) -> String? {
    guard text.count <= 16, !isNumeric(text) else { return nil }
    let map: [Character: Character] = ["O": "0", "o": "0", "l": "1", "I": "1", "|": "1"]
    var hasRealDigit = false
    var changed = false
    var output = ""
    for character in text {
      if let replacement = map[character] {
        output.append(replacement)
        changed = true
      } else {
        if character.unicodeScalars.allSatisfy(isDigit) { hasRealDigit = true }
        output.append(character)
      }
    }
    guard changed, hasRealDigit, isNumeric(output) else { return nil }
    return output
  }

  static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
    (0x30...0x39).contains(scalar.value) || (0xFF10...0xFF19).contains(scalar.value)
  }
}

nonisolated enum OCRTableExtractor {
  private struct Band {
    var lo: CGFloat
    var hi: CGFloat
  }

  /// Minimum gap between two columns, in multiples of the median text height.
  private static let minGutterInHeights: CGFloat = 0.5
  /// Longer typical cells mean wrapped prose in columns, not a table.
  private static let proseCellLength = 28

  /// - Parameters:
  ///   - lines: Vision lines, normalized, origin bottom-left.
  ///   - aspectRatio: image width / height.
  /// - Returns: the grid, or nil when the lines do not form at least 2 rows x 2 columns.
  static func extract(from lines: [OCRTextLine], aspectRatio: CGFloat) -> OCRTable? {
    let cells = OCRRowClusterer.cells(from: lines, aspectRatio: max(aspectRatio, 0.01), splitsInlineGaps: true)
    guard cells.count >= 4 else { return nil }
    let rows = OCRRowClusterer.rows(from: cells)
    guard rows.count >= 2 else { return nil }

    let multiRows = rows.filter { $0.cells.count >= 2 }
    guard multiRows.count >= 2, multiRows.count * 2 >= rows.count else { return nil }

    let medianHeight = OCRTextMetrics.median(cells.map(\.height))
    guard let bands = columnBands(
      from: multiRows,
      minGutter: medianHeight * minGutterInHeights,
      tolerance: multiRows.count >= 4 ? max(1, multiRows.count / 5) : 0
    ), bands.count >= 2 else { return nil }

    let (grid, spanningRows) = assign(rows, to: bands, medianHeight: medianHeight)
    guard spanningRows * 3 <= rows.count else { return nil }
    return finalize(grid: grid)
  }

  // MARK: - Columns

  /// Finds vertical gutters: x ranges covered by at most `tolerance` rows. Works for left,
  /// right, and centre aligned columns alike, because it looks at empty space only.
  private static func columnBands(from rows: [OCRRow], minGutter: CGFloat, tolerance: Int) -> [Band]? {
    var intervals: [(lo: CGFloat, hi: CGFloat, row: Int)] = []
    for (index, row) in rows.enumerated() {
      for cell in row.cells { intervals.append((cell.minX, cell.maxX, index)) }
    }
    let boundaries = Array(Set(intervals.flatMap { [$0.lo, $0.hi] })).sorted()
    guard let first = boundaries.first, let last = boundaries.last, boundaries.count >= 2 else { return nil }

    var gutters: [Band] = []
    for index in 0..<(boundaries.count - 1) {
      let lo = boundaries[index]
      let hi = boundaries[index + 1]
      guard hi > lo else { continue }
      let probe = (lo + hi) / 2
      let covering = Set(intervals.filter { $0.lo < probe && probe < $0.hi }.map(\.row)).count
      guard covering <= tolerance else { continue }
      if let previous = gutters.last, abs(previous.hi - lo) < .ulpOfOne {
        gutters[gutters.count - 1].hi = hi
      } else {
        gutters.append(Band(lo: lo, hi: hi))
      }
    }
    gutters = gutters.filter { $0.hi - $0.lo >= minGutter && $0.lo > first && $0.hi < last }

    var bands: [Band] = []
    var cursor = first
    for gutter in gutters {
      bands.append(Band(lo: cursor, hi: gutter.lo))
      cursor = gutter.hi
    }
    bands.append(Band(lo: cursor, hi: last))
    return bands
  }

  /// Puts every cell into a column. A cell that crosses a whole gutter is a spanning cell
  /// (title, merged header); it lands in the column where it starts.
  private static func assign(
    _ rows: [OCRRow],
    to bands: [Band],
    medianHeight: CGFloat
  ) -> (grid: [[String]], spanningRows: Int) {
    var grid: [[String]] = []
    var spanningRows = 0
    for row in rows {
      var slots = [String](repeating: "", count: bands.count)
      var rowSpans = false
      for cell in row.cells {
        let (column, spans) = columnIndex(for: cell, in: bands, margin: medianHeight * 0.2)
        rowSpans = rowSpans || spans
        slots[column] = slots[column].isEmpty ? cell.text : slots[column] + " " + cell.text
      }
      if rowSpans { spanningRows += 1 }
      grid.append(slots)
    }
    return (grid, spanningRows)
  }

  private static func columnIndex(for cell: OCRCell, in bands: [Band], margin: CGFloat) -> (Int, Bool) {
    let overlaps = bands.map { max(0, min($0.hi, cell.maxX) - max($0.lo, cell.minX)) }
    let reached = overlaps.enumerated().filter { $0.element > margin }.map(\.offset)
    if let firstReached = reached.first, reached.count >= 2 {
      return (firstReached, true)
    }
    if let best = overlaps.enumerated().max(by: { $0.element < $1.element }), best.element > 0 {
      return (best.offset, false)
    }
    let nearest = bands.enumerated().min {
      abs(($0.element.lo + $0.element.hi) / 2 - cell.midX) < abs(($1.element.lo + $1.element.hi) / 2 - cell.midX)
    }
    return (nearest?.offset ?? 0, false)
  }

  // MARK: - Validation and polish

  private static func finalize(grid rawGrid: [[String]]) -> OCRTable? {
    var grid = rawGrid
    // Drop columns that ended up empty so a lone gutter artefact cannot add a column.
    let keptColumns = (0..<(grid.first?.count ?? 0)).filter { column in
      grid.contains { !$0[column].isEmpty }
    }
    guard keptColumns.count >= 2 else { return nil }
    grid = grid.map { row in keptColumns.map { row[$0] } }

    let filledRows = grid.filter { $0.filter { !$0.isEmpty }.count >= 2 }
    guard filledRows.count >= 2 else { return nil }
    guard !looksLikeProse(grid), !looksLikeNumberedList(grid) else { return nil }

    let numericColumns = detectNumericColumns(in: grid, allowSingleValue: false)
    grid = repairNumericColumns(grid, numericColumns: numericColumns)
    let header = hasHeaderRow(grid)
    // Recompute against the body only: a header must not decide a column's alignment.
    let bodyNumeric = detectNumericColumns(in: header ? Array(grid.dropFirst()) : grid, allowSingleValue: true)
    return OCRTable(rows: grid, hasHeader: header, numericColumns: bodyNumeric)
  }

  private static func looksLikeProse(_ grid: [[String]]) -> Bool {
    let lengths = grid.flatMap { $0 }.filter { !$0.isEmpty }.map(\.count).sorted()
    guard !lengths.isEmpty else { return false }
    let median = lengths[lengths.count / 2]
    if median > proseCellLength * 2 { return true }
    return (grid.first?.count ?? 0) == 2 && median > proseCellLength && grid.count >= 4
  }

  /// "1 | text" pairs are a numbered list or an editor gutter, not a spreadsheet.
  private static func looksLikeNumberedList(_ grid: [[String]]) -> Bool {
    guard (grid.first?.count ?? 0) == 2, grid.count >= 3 else { return false }
    let numbers = grid.compactMap { row -> Int? in
      Int(row[0].trimmingCharacters(in: CharacterSet(charactersIn: ".)")))
    }
    guard numbers.count >= grid.count - 1 else { return false }
    return zip(numbers, numbers.dropFirst()).allSatisfy { $1 == $0 + 1 }
  }

  private static func detectNumericColumns(in grid: [[String]], allowSingleValue: Bool) -> Set<Int> {
    var result: Set<Int> = []
    for column in 0..<(grid.first?.count ?? 0) {
      let raw = grid.map { $0[column] }.filter { !$0.isEmpty }
      let placeholders = raw.filter(OCRNumericText.isPlaceholder).count
      let values = raw.filter { !OCRNumericText.isPlaceholder($0) }
      guard !values.isEmpty else { continue }
      if values.count == 1 {
        guard allowSingleValue, grid.count <= 2 || placeholders > 0 else { continue }
      }
      let numeric = values.filter { OCRNumericText.isNumeric($0) || OCRNumericText.repairedDigits($0) != nil }
      if Double(numeric.count) / Double(values.count) >= 0.7 { result.insert(column) }
    }
    return result
  }

  private static func repairNumericColumns(_ grid: [[String]], numericColumns: Set<Int>) -> [[String]] {
    grid.map { row in
      row.enumerated().map { column, text in
        numericColumns.contains(column) ? (OCRNumericText.repairedDigits(text) ?? text) : text
      }
    }
  }

  private static func hasHeaderRow(_ grid: [[String]]) -> Bool {
    guard let first = grid.first, grid.count >= 2 else { return false }
    let filled = first.filter { !$0.isEmpty }
    guard filled.count * 2 >= first.count else { return false }
    return !filled.contains { OCRNumericText.isNumeric($0) }
  }
}
