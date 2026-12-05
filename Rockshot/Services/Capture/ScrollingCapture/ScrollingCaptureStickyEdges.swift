//
//  ScrollingCaptureStickyEdges.swift
//  Rockshot
//
//  Finds fixed chrome along the top and bottom of a scrolling viewport, such
//  as a browser toolbar, a pinned header, a cookie banner, or a floating
//  button, so stitching can keep it out of every strip.
//

import Foundation

nonisolated struct ScrollingCaptureStickyEdges: Equatable {
  /// Heights in image pixels.
  var top: Int
  var bottom: Int

  static let none = ScrollingCaptureStickyEdges(top: 0, bottom: 0)

  init(top: Int, bottom: Int) {
    self.top = max(0, top)
    self.bottom = max(0, bottom)
  }
}

/// Judges each row by the share of its contrasty pixels that stayed put, rather
/// than asking whether the whole row is unchanged. Most chrome does not span
/// the width: a floating button sits in a margin with content scrolling past
/// beside it, so a whole-row test never sees it.
nonisolated enum ScrollingCaptureStickyEdgeDetector {
  /// Luma difference below which a pixel counts as unchanged.
  static let sameRowTolerance = 6
  /// Share of a row's contrasty pixels that must stay put for the row to count
  /// as chrome. Well below a majority because chrome rarely spans the width;
  /// voting across frame pairs keeps coincidental matches out.
  static let chromeRowFraction = 0.4
  /// Contrast a sample needs along its row before it says anything. Flat
  /// background agrees at every offset and would make any row look frozen.
  static let contrastFloor = 12
  /// Contrasty samples a row needs before it can be judged at all.
  static let minimumContrastySamples = 6
  /// Non-chrome rows tolerated inside a band before it is considered finished,
  /// since chrome is not always one solid block.
  static let maximumGapRows = 48

  /// Estimate from one frame pair. Only meaningful when the two frames really
  /// moved: between frames that did not scroll, every row looks frozen.
  static func detect(
    previous: ScrollingCaptureLumaPlane,
    current: ScrollingCaptureLumaPlane,
    columnStart: Int = 0,
    columnEnd: Int? = nil,
    maximumFraction: Double = 0.3
  ) -> ScrollingCaptureStickyEdges {
    let samples = chromeRows(
      previous: previous,
      current: current,
      columnStart: columnStart,
      columnEnd: columnEnd,
      maximumFraction: maximumFraction
    )
    guard !samples.isEmpty else { return .none }
    var accumulator = ScrollingCaptureStickyEdgeAccumulator()
    for _ in 0..<ScrollingCaptureStickyEdgeAccumulator.minimumVotes {
      accumulator.add(samples)
    }
    return accumulator.edges(frameHeight: previous.height, maximumFraction: maximumFraction)
  }

  /// Verdict per row of the candidate top and bottom regions: true where the row
  /// looks like fixed chrome, false where it scrolled, and absent where it
  /// carries too little contrast to say.
  ///
  /// Rows are judged over `columnStart..<columnEnd`, which should leave out
  /// static side columns: a sidebar stays put in every row, and would push
  /// ordinary content rows toward the chrome threshold.
  static func chromeRows(
    previous: ScrollingCaptureLumaPlane,
    current: ScrollingCaptureLumaPlane,
    columnStart: Int = 0,
    columnEnd: Int? = nil,
    maximumFraction: Double = 0.3
  ) -> [Int: Bool] {
    guard previous.width == current.width, previous.height == current.height else { return [:] }

    let height = previous.height
    let firstColumn = max(0, columnStart)
    let lastColumn = min(previous.width, columnEnd ?? previous.width)
    guard lastColumn - firstColumn > minimumContrastySamples else { return [:] }
    let limit = Int(Double(height) * maximumFraction)
    let columnStep = max(1, (lastColumn - firstColumn) / 80)

    func isChrome(row: Int) -> Bool? {
      var contrasty = 0
      var stayed = 0
      for column in stride(from: firstColumn, to: lastColumn, by: columnStep) {
        let value = current.value(x: column, y: row)
        let neighbour = current.value(x: min(lastColumn - 1, column + columnStep), y: row)
        guard abs(value - neighbour) >= contrastFloor else { continue }
        contrasty += 1
        if abs(value - previous.value(x: column, y: row)) <= sameRowTolerance {
          stayed += 1
        }
      }
      guard contrasty >= minimumContrastySamples else { return nil }
      return Double(stayed) / Double(contrasty) >= chromeRowFraction
    }

    var samples: [Int: Bool] = [:]
    for row in 0..<limit {
      if let verdict = isChrome(row: row) { samples[row] = verdict }
      let mirrored = height - 1 - row
      if mirrored > row, let verdict = isChrome(row: mirrored) { samples[mirrored] = verdict }
    }
    return samples
  }

  /// Share of a column's contrasty pixels that must stay put for the column to
  /// count as static. Higher than the row threshold: a sidebar spans the whole
  /// content height, so a real one reads close to all of it.
  static let staticColumnFraction = 0.6
  /// Widest share of the frame either side band may claim. A window capture
  /// can hold a wide sidebar, but the scrolling area has to remain.
  static let maximumSideFraction = 0.45

  /// Single-pair estimate of static columns along the leading and trailing
  /// edges, judged over rows `rowStart..<rowEnd` so fixed header and footer
  /// rows do not make every column look frozen.
  static func detectSides(
    previous: ScrollingCaptureLumaPlane,
    current: ScrollingCaptureLumaPlane,
    rowStart: Int,
    rowEnd: Int
  ) -> ScrollingCaptureStaticSides {
    let samples = staticColumns(previous: previous, current: current, rowStart: rowStart, rowEnd: rowEnd)
    guard !samples.isEmpty else { return .none }
    var accumulator = ScrollingCaptureStickyEdgeAccumulator()
    for _ in 0..<ScrollingCaptureStickyEdgeAccumulator.minimumVotes {
      accumulator.add(samples)
    }
    return accumulator.sides(frameWidth: previous.width)
  }

  /// Verdict per column of the candidate leading and trailing regions: true
  /// where the column stayed put, false where it scrolled, and absent where it
  /// carries too little contrast to say.
  static func staticColumns(
    previous: ScrollingCaptureLumaPlane,
    current: ScrollingCaptureLumaPlane,
    rowStart: Int,
    rowEnd: Int
  ) -> [Int: Bool] {
    guard previous.width == current.width, previous.height == current.height else { return [:] }

    let width = previous.width
    let firstRow = max(0, rowStart)
    let lastRow = min(previous.height, rowEnd)
    guard lastRow - firstRow > minimumContrastySamples else { return [:] }
    let limit = Int(Double(width) * maximumSideFraction)
    let rowStep = max(1, (lastRow - firstRow) / 80)

    func isStatic(column: Int) -> Bool? {
      var contrasty = 0
      var stayed = 0
      for row in stride(from: firstRow, to: lastRow, by: rowStep) {
        let value = current.value(x: column, y: row)
        let neighbour = current.value(x: column, y: min(lastRow - 1, row + rowStep))
        guard abs(value - neighbour) >= contrastFloor else { continue }
        contrasty += 1
        if abs(value - previous.value(x: column, y: row)) <= sameRowTolerance {
          stayed += 1
        }
      }
      guard contrasty >= minimumContrastySamples else { return nil }
      return Double(stayed) / Double(contrasty) >= staticColumnFraction
    }

    var samples: [Int: Bool] = [:]
    for column in 0..<limit {
      if let verdict = isStatic(column: column) { samples[column] = verdict }
      let mirrored = width - 1 - column
      if mirrored > column, let verdict = isStatic(column: mirrored) { samples[mirrored] = verdict }
    }
    return samples
  }
}

/// Widths in image pixels of static columns along the leading and trailing
/// edges of a viewport, such as a window sidebar.
nonisolated struct ScrollingCaptureStaticSides: Equatable {
  var leading: Int
  var trailing: Int

  static let none = ScrollingCaptureStaticSides(leading: 0, trailing: 0)

  init(leading: Int, trailing: Int) {
    self.leading = max(0, leading)
    self.trailing = max(0, trailing)
  }
}

/// Votes per row across many frame pairs. A single pair is a poor witness: a
/// link-status bar only shows while the pointer rests on a link, and pale rows
/// sometimes carry too little contrast to judge. Chrome is whatever stays put
/// over and over.
nonisolated struct ScrollingCaptureStickyEdgeAccumulator {
  private var judged: [Int: Int] = [:]
  private var chrome: [Int: Int] = [:]
  private(set) var rounds = 0

  /// Pairs a row must be judged in before its votes are trusted.
  static let minimumVotes = 3
  /// Share of a row's judgements that must say chrome.
  static let chromeVoteFraction = 0.5
  /// Rows added to any detected band. The outer rows of chrome are shadow and
  /// antialiasing that rarely vote, so the measurement lands just inside it.
  static let bandMargin = 16
  /// Extra margin that scales with the band, since taller chrome carries a
  /// taller soft edge.
  static let bandMarginFraction = 0.25
  /// Rows or columns without a verdict that a band may span before it is
  /// considered finished. Chrome that is briefly too pale to judge stays in;
  /// a margin of blank page does not.
  static let maximumUnknownRun = 24

  mutating func add(_ samples: [Int: Bool]) {
    guard !samples.isEmpty else { return }
    rounds += 1
    for (row, isChrome) in samples {
      judged[row, default: 0] += 1
      if isChrome { chrome[row, default: 0] += 1 }
    }
  }

  func edges(frameHeight: Int, maximumFraction: Double = 0.3) -> ScrollingCaptureStickyEdges {
    let bands = bandDepths(length: frameHeight, maximumFraction: maximumFraction, maximumTotalFraction: 0.5)
    return ScrollingCaptureStickyEdges(top: bands.leading, bottom: bands.trailing)
  }

  /// Static side columns the votes support, for votes cast by column.
  func sides(frameWidth: Int) -> ScrollingCaptureStaticSides {
    let bands = bandDepths(
      length: frameWidth,
      maximumFraction: ScrollingCaptureStickyEdgeDetector.maximumSideFraction,
      maximumTotalFraction: 0.7
    )
    return ScrollingCaptureStaticSides(leading: bands.leading, trailing: bands.trailing)
  }

  /// Band depths from both ends of the voted axis, or zero for both when they
  /// would claim more than `maximumTotalFraction` of it.
  private func bandDepths(
    length frameHeight: Int,
    maximumFraction: Double,
    maximumTotalFraction: Double
  ) -> (leading: Int, trailing: Int) {
    guard frameHeight > 0 else { return (0, 0) }
    let limit = Int(Double(frameHeight) * maximumFraction)

    func settled(_ row: Int) -> Bool? {
      guard let total = judged[row], total >= Self.minimumVotes else { return nil }
      return Double(chrome[row] ?? 0) / Double(total) >= Self.chromeVoteFraction
    }

    func bandDepth(_ rows: [Int]) -> Int {
      var depth = 0
      var gap = 0
      var unknown = 0
      for (index, row) in rows.enumerated() {
        switch settled(row) {
        case .some(true):
          depth = index + 1
          gap = 0
          unknown = 0
        case .some(false):
          gap += 1
          unknown = 0
          if gap > ScrollingCaptureStickyEdgeDetector.maximumGapRows { return depth }
        case .none:
          // A band has to be continuously supported. Blank rows and columns
          // carry no verdict, and skipping over them lets one fixed-looking
          // line far out in a margin drag the band across everything between:
          // a page with wide white margins was read as a sidebar taking 61% of
          // the frame, leaving almost nothing to align by.
          unknown += 1
          if unknown > Self.maximumUnknownRun { return depth }
        }
      }
      return depth
    }

    func padded(_ depth: Int) -> Int {
      guard depth > 0 else { return 0 }
      let margin = max(Self.bandMargin, Int(Double(depth) * Self.bandMarginFraction))
      return min(limit, depth + margin)
    }

    let top = padded(bandDepth(Array(0..<limit)))
    let bottom = padded(bandDepth((0..<limit).map { frameHeight - 1 - $0 }))
    guard Double(top + bottom) < Double(frameHeight) * maximumTotalFraction else { return (0, 0) }
    return (top, bottom)
  }
}

/// Column-exact tracker for static sidebars along the leading and trailing edges.
/// Unlike `ScrollingCaptureStickyEdgeAccumulator` (which pads inward for safe matching),
/// this measures the exact pixel boundary where stationary sidebar columns give way to
/// scrolling content, while ignoring blank white page margins.
nonisolated struct ScrollingCaptureExactSideTracker {
  private var width = 0
  private var movedRounds: [Int] = []
  private var verticalContrastRounds: [Int] = []
  private var rightContrastRounds: [Int] = []
  private var leftContrastRounds: [Int] = []
  private(set) var rounds = 0

  mutating func observe(
    previous: ScrollingCaptureLumaPlane,
    current: ScrollingCaptureLumaPlane,
    rowStart: Int,
    rowEnd: Int
  ) {
    guard previous.width == current.width, previous.height == current.height else { return }
    let spanRows = rowEnd - rowStart
    guard spanRows >= 24, previous.width > 0 else { return }

    if width != previous.width {
      width = previous.width
      movedRounds = [Int](repeating: 0, count: width)
      verticalContrastRounds = [Int](repeating: 0, count: width)
      rightContrastRounds = [Int](repeating: 0, count: width)
      leftContrastRounds = [Int](repeating: 0, count: width)
      rounds = 0
    }

    rounds += 1
    let rowStep = max(1, spanRows / 96)
    let sampledRows = max(1, (spanRows + rowStep - 1) / rowStep)
    let movedThreshold = max(3, sampledRows / 20)

    for x in 0..<width {
      var changed = 0
      var vContrasty = 0
      var rContrasty = 0
      var lContrasty = 0
      let rightX = min(width - 1, x + 1)
      let leftX = max(0, x - 1)

      for row in stride(from: rowStart, to: rowEnd, by: rowStep) {
        let curr = current.value(x: x, y: row)
        let prev = previous.value(x: x, y: row)
        if abs(curr - prev) > 8 {
          changed += 1
        }
        let belowRow = min(rowEnd - 1, row + rowStep)
        if abs(curr - current.value(x: x, y: belowRow)) >= 12 {
          vContrasty += 1
        }
        if abs(curr - current.value(x: rightX, y: row)) >= 6 {
          rContrasty += 1
        }
        if abs(curr - current.value(x: leftX, y: row)) >= 6 {
          lContrasty += 1
        }
      }

      if changed >= movedThreshold { movedRounds[x] += 1 }
      if vContrasty >= 4 { verticalContrastRounds[x] += 1 }
      if rContrasty >= 4 { rightContrastRounds[x] += 1 }
      if lContrasty >= 4 { leftContrastRounds[x] += 1 }
    }
  }

  var exactLeadingWidth: Int {
    computedSides.leading
  }

  var exactTrailingWidth: Int {
    computedSides.trailing
  }

  private var computedSides: (leading: Int, trailing: Int) {
    guard rounds >= 1, width >= 120 else { return (0, 0) }
    let maxSide = Int(Double(width) * ScrollingCaptureStickyEdgeDetector.maximumSideFraction)

    var rawLeading = 0
    for x in 0..<maxSide {
      if movedRounds[x] >= 1 {
        rawLeading = x
        break
      }
    }
    func isLeadingContrast(_ x: Int, rawLeading: Int) -> Bool {
      if verticalContrastRounds[x] > 0 { return true }
      return x < rawLeading - 1 ? rightContrastRounds[x] > 0 : leftContrastRounds[x] > 0
    }
    var leading = 0
    if rawLeading >= 40,
       let lastContrastX = (0..<rawLeading).last(where: { isLeadingContrast($0, rawLeading: rawLeading) }) {
      let trimmed = lastContrastX + 1
      let contrastCount = (0..<trimmed).reduce(into: 0) { count, x in
        if isLeadingContrast(x, rawLeading: rawLeading) { count += 1 }
      }
      if trimmed >= 40 && contrastCount >= max(4, trimmed / 16) {
        leading = trimmed
      }
    }

    var rawTrailing = 0
    for offset in 0..<maxSide {
      let x = width - 1 - offset
      if movedRounds[x] >= 1 {
        rawTrailing = offset
        break
      }
    }
    func isTrailingContrast(_ x: Int, rawStart: Int) -> Bool {
      if verticalContrastRounds[x] > 0 { return true }
      return x > rawStart ? leftContrastRounds[x] > 0 : rightContrastRounds[x] > 0
    }
    var trailing = 0
    if rawTrailing >= 40 {
      let rawStart = width - rawTrailing
      if let firstContrastX = (rawStart..<width).first(where: { isTrailingContrast($0, rawStart: rawStart) }) {
        let trimmed = width - firstContrastX
        let contrastCount = (firstContrastX..<width).reduce(into: 0) { count, x in
          if isTrailingContrast(x, rawStart: rawStart) { count += 1 }
        }
        if trimmed >= 40 && contrastCount >= max(4, trimmed / 16) {
          trailing = trimmed
        }
      }
    }

    if leading + trailing >= Int(Double(width) * 0.65) {
      return (0, 0)
    }
    return (leading, trailing)
  }
}
