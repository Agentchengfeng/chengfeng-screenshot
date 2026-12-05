/**
 * [INPUT]: 依赖 OCRResult.swift 的 OCRTextLine（Vision 归一化框，原点在左下）
 * [OUTPUT]: 导出 OCRCell、OCRRow、OCRTextMetrics、OCRRowClusterer
 * [POS]: Services/Media/OCR 的几何底座。OCRTableExtractor 与 OCRCodeExtractor 共用它做行聚类，两者互不依赖。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

/// One piece of text with a box in "image-height units": x is scaled by the image
/// aspect ratio, so horizontal and vertical distances can be compared directly.
nonisolated struct OCRCell: Equatable {
  var text: String
  var minX: CGFloat
  var maxX: CGFloat
  var minY: CGFloat
  var maxY: CGFloat

  var width: CGFloat { maxX - minX }
  var height: CGFloat { maxY - minY }
  var midX: CGFloat { (minX + maxX) / 2 }
  var midY: CGFloat { (minY + maxY) / 2 }
}

/// Cells that share one visual line, ordered left to right.
nonisolated struct OCRRow {
  var cells: [OCRCell]

  var minY: CGFloat { cells.map(\.minY).min() ?? 0 }
  var maxY: CGFloat { cells.map(\.maxY).max() ?? 0 }
  var midY: CGFloat { cells.isEmpty ? 0 : cells.map(\.midY).reduce(0, +) / CGFloat(cells.count) }
  var height: CGFloat { OCRTextMetrics.median(cells.map(\.height)) }
  var minX: CGFloat { cells.map(\.minX).min() ?? 0 }
}

nonisolated enum OCRTextMetrics {
  static func median(_ values: [CGFloat]) -> CGFloat {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
  }

  /// Terminal-style column width: CJK and emoji take two columns, combining marks none.
  static func displayWidth(_ text: String) -> Int {
    text.unicodeScalars.reduce(into: 0) { total, scalar in
      total += displayWidth(of: scalar)
    }
  }

  static func displayWidth(of scalar: Unicode.Scalar) -> Int {
    switch scalar.value {
    case 0x0300...0x036F, 0x200B...0x200F, 0xFE00...0xFE0F:
      return 0
    case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF,
      0xFE30...0xFE6F, 0xFF00...0xFF60, 0xFFE0...0xFFE6, 0x1F300...0x1FAFF, 0x20000...0x3FFFD:
      return 2
    default:
      return 1
    }
  }
}

nonisolated enum OCRRowClusterer {
  /// Builds cells from OCR lines. With `splitsInlineGaps`, a line holding tabs or runs of
  /// two or more spaces becomes several cells whose boxes are estimated from text width.
  static func cells(
    from lines: [OCRTextLine],
    aspectRatio: CGFloat,
    splitsInlineGaps: Bool
  ) -> [OCRCell] {
    var cells: [OCRCell] = []
    for line in lines {
      let box = line.boundingBox
      guard box.width > 0, box.height > 0 else { continue }
      let segments = splitsInlineGaps ? inlineSegments(of: line.text) : [(line.text, 0, line.text.count)]
      let totalWidth = max(OCRTextMetrics.displayWidth(line.text), 1)
      let minX = box.minX * aspectRatio
      let width = box.width * aspectRatio
      for (text, startOffset, endOffset) in segments {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { continue }
        // Boxes cover the ink, not the padding spaces around a segment.
        let leading = text.prefix { $0.isWhitespace }.count
        let trailing = text.reversed().prefix { $0.isWhitespace }.count
        let startUnits = widthOfPrefix(line.text, characters: startOffset + leading)
        let endUnits = widthOfPrefix(line.text, characters: endOffset - trailing)
        cells.append(OCRCell(
          text: trimmed,
          minX: minX + width * CGFloat(startUnits) / CGFloat(totalWidth),
          maxX: minX + width * CGFloat(endUnits) / CGFloat(totalWidth),
          minY: box.minY,
          maxY: box.maxY
        ))
      }
    }
    return cells
  }

  /// Groups cells into rows, top to bottom. A cell joins the current row when its centre
  /// sits within half of the smaller height of the row centre.
  static func rows(from cells: [OCRCell]) -> [OCRRow] {
    let ordered = cells.sorted { $0.midY > $1.midY }
    var groups: [[OCRCell]] = []
    for cell in ordered {
      if let last = groups.last, belongs(cell, to: last) {
        groups[groups.count - 1].append(cell)
      } else {
        groups.append([cell])
      }
    }
    return groups.map { OCRRow(cells: $0.sorted { $0.minX < $1.minX }) }
  }

  // MARK: - Private

  private static func belongs(_ cell: OCRCell, to group: [OCRCell]) -> Bool {
    let center = group.map(\.midY).reduce(0, +) / CGFloat(group.count)
    let height = OCRTextMetrics.median(group.map(\.height))
    return abs(cell.midY - center) <= 0.5 * max(cell.height, height)
  }

  /// Splits at tabs and at runs of two or more spaces. Returns text with character offsets.
  private static func inlineSegments(of text: String) -> [(String, Int, Int)] {
    var segments: [(String, Int, Int)] = []
    var current = ""
    var start = 0
    var index = 0
    var pendingSpaces = 0
    for character in text {
      if character == "\t" {
        if !current.isEmpty { segments.append((current, start, index)) }
        current = ""
        pendingSpaces = 0
        start = index + 1
      } else if character == " " {
        pendingSpaces += 1
        current.append(character)
      } else {
        if pendingSpaces >= 2, !current.trimmingCharacters(in: .whitespaces).isEmpty {
          segments.append((current, start, index))
          current = ""
          start = index
        }
        pendingSpaces = 0
        current.append(character)
      }
      index += 1
    }
    if !current.isEmpty { segments.append((current, start, index)) }
    return segments
  }

  private static func widthOfPrefix(_ text: String, characters count: Int) -> Int {
    OCRTextMetrics.displayWidth(String(text.prefix(count)))
  }
}
