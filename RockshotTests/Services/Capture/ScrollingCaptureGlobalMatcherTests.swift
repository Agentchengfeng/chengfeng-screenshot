//
//  ScrollingCaptureGlobalMatcherTests.swift
//  RockshotTests
//
//  Regression tests for FFT global alignment, static sidebar compositing,
//  blank-margin exclusion, and Auto-Scroll guidance state.
//

import CoreGraphics
import XCTest
@testable import Rockshot

final class ScrollingCaptureGlobalMatcherTests: XCTestCase {

  private let viewportWidth = 640
  private let viewportHeight = 500
  private let sidebarWidth = 160
  private let headerHeight = 56
  private let documentHeight = 1600

  func testStitch_staticSidebarStickyHeaderAndTwoColumnCardGrid() throws {
    let stitcher = ScrollingCaptureStitcher()
    let frame0 = try XCTUnwrap(makeSubCastFrame(scrollOffset: 0))
    _ = stitcher.start(with: frame0)

    let steps = [130, 185, 160, 210, 145, 170]
    let bogusExpected = [325, 74, 400, 84, 360, 68]

    var cumulativeOffset = 0
    for (index, step) in steps.enumerated() {
      cumulativeOffset += step
      let nextFrame = try XCTUnwrap(makeSubCastFrame(scrollOffset: cumulativeOffset))
      let update = try XCTUnwrap(
        stitcher.append(
          nextFrame,
          maxOutputHeight: 10_000,
          expectedSignedDeltaPixels: bogusExpected[index]
        )
      )
      guard case .appended(let deltaY) = update.outcome else {
        XCTFail("Step \(index + 1) did not append: \(update.outcome)")
        return
      }
      XCTAssertEqual(deltaY, step, "Step \(index + 1) aligned to wrong offset")
    }

    let merged = try XCTUnwrap(stitcher.mergedImage())
    let expectedTotalHeight = viewportHeight + cumulativeOffset
    XCTAssertEqual(merged.height, expectedTotalHeight)

    let mergedPixels = try rgbaPixels(of: merged)
    let frame0Pixels = try rgbaPixels(of: frame0)
    let truthDoc = try XCTUnwrap(makeSubCastDocument(height: expectedTotalHeight))
    let truthPixels = try rgbaPixels(of: truthDoc)

    // 1. Right content pane (160..<640): sticky header appears once and card grid matches ground truth pixel-for-pixel.
    for y in 0..<expectedTotalHeight {
      let rowOffset = y * viewportWidth * 4
      for x in sidebarWidth..<viewportWidth {
        let idx = rowOffset + x * 4
        let actual = Array(mergedPixels[idx..<(idx + 4)])
        let expected = Array(truthPixels[idx..<(idx + 4)])
        if actual != expected {
          XCTFail("Content mismatch at (\(x), \(y)): got \(actual), expected \(expected)")
          return
        }
      }
    }

    // 2. Left static sidebar (0..<160): rows 0..<500 match Frame 0 pixel-for-pixel (no repeated items).
    for y in 0..<viewportHeight {
      let rowOffset = y * viewportWidth * 4
      for x in 0..<sidebarWidth {
        let idx = rowOffset + x * 4
        let actual = Array(mergedPixels[idx..<(idx + 4)])
        let expected = Array(frame0Pixels[idx..<(idx + 4)])
        if actual != expected {
          XCTFail("Sidebar top mismatch at (\(x), \(y)): got \(actual), expected \(expected)")
          return
        }
      }
    }

    // 3. Left sidebar extension (500..<outputHeight): uniform off-white background + 1px divider hairline at x = 159.
    for y in viewportHeight..<expectedTotalHeight {
      let rowOffset = y * viewportWidth * 4
      for x in 0..<(sidebarWidth - 2) {
        let idx = rowOffset + x * 4
        let actual = Array(mergedPixels[idx..<(idx + 4)])
        if actual != [246, 245, 243, 255] {
          XCTFail("Extended sidebar background mismatch at (\(x), \(y)): got \(actual)")
          return
        }
      }
      let dividerIdx = rowOffset + (sidebarWidth - 1) * 4
      let actualDivider = Array(mergedPixels[dividerIdx..<(dividerIdx + 4)])
      if actualDivider != [220, 220, 220, 255] {
        XCTFail("Extended sidebar divider mismatch at y=\(y): got \(actualDivider)")
        return
      }
    }
  }

  func testExactSideTracker_ignoresBlankWhiteMargins() throws {
    let width = 480
    let height = 360
    let margin = 100

    func centeredArticleFrame(offset: Int) -> CGImage? {
      var rects: [(rect: CGRect, gray: UInt8)] = []
      var y = -offset
      var rowIndex = 0
      while y < height {
        if y + 18 > 0 {
          let barWidth = 140 + ((rowIndex * 37) % 120)
          rects.append((CGRect(x: margin, y: max(0, y), width: barWidth, height: 14), UInt8(40 + (rowIndex * 23) % 90)))
        }
        y += 32
        rowIndex += 1
      }
      return TestImageFactory.solidWithRects(width: width, height: height, backgroundGray: 255, rects: rects)
    }

    let f0 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: try XCTUnwrap(centeredArticleFrame(offset: 0))))
    let f1 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: try XCTUnwrap(centeredArticleFrame(offset: 64))))
    let f2 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: try XCTUnwrap(centeredArticleFrame(offset: 128))))

    var tracker = ScrollingCaptureExactSideTracker()
    tracker.observe(previous: f0, current: f1, rowStart: 0, rowEnd: height)
    tracker.observe(previous: f1, current: f2, rowStart: 0, rowEnd: height)

    XCTAssertEqual(tracker.exactLeadingWidth, 0)
    XCTAssertEqual(tracker.exactTrailingWidth, 0)
  }

  func testGlobalMatcher_rejectsUnrelatedFrame() throws {
    let f0 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: try XCTUnwrap(makeSubCastFrame(scrollOffset: 0))))
    let unrelatedCG = try XCTUnwrap(
      TestImageFactory.solidWithRects(
        width: viewportWidth,
        height: viewportHeight,
        backgroundGray: 240,
        rects: [
          (CGRect(x: 190, y: 90, width: 380, height: 60), 30),
          (CGRect(x: 210, y: 210, width: 300, height: 80), 90),
          (CGRect(x: 180, y: 340, width: 410, height: 50), 150),
        ]
      )
    )
    let fUnrelated = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: unrelatedCG))

    let result = ScrollingCaptureGlobalMatcher.findBestDownwardOffset(
      previous: f0,
      current: fUnrelated,
      headerHeight: headerHeight,
      footerHeight: 0,
      columnStart: sidebarWidth + 10,
      columnEnd: viewportWidth - 10,
      minDelta: 18,
      maxDelta: 380
    )

    if let result {
      XCTAssertFalse(result.isUniqueLock)
    }
  }

  @MainActor
  func testAutoScrollingGuidance_isClearAndProgressTone() {
    let guidance = ScrollingCaptureSelectionGuidanceKind.autoScrolling.guidance
    XCTAssertFalse(guidance.title.isEmpty)
    XCTAssertFalse(guidance.detail?.isEmpty ?? true)
    if case .progress = guidance.tone {
      return
    }
    XCTFail("Expected .progress tone for autoScrolling guidance")
  }

  // MARK: - SubCast Synthetic Layout Helpers

  private func makeSubCastFrame(scrollOffset: Int) -> CGImage? {
    var pixels = [UInt8](repeating: 255, count: viewportWidth * viewportHeight * 4)
    paintDocumentContent(into: &pixels, height: viewportHeight, scrollOffset: scrollOffset)
    paintStickyHeader(into: &pixels)
    paintStaticSidebar(into: &pixels)
    return makeCGImage(width: viewportWidth, height: viewportHeight, pixels: pixels)
  }

  private func makeSubCastDocument(height: Int) -> CGImage? {
    var pixels = [UInt8](repeating: 255, count: viewportWidth * height * 4)
    paintDocumentContent(into: &pixels, height: height, scrollOffset: 0)
    paintStickyHeader(into: &pixels)
    return makeCGImage(width: viewportWidth, height: height, pixels: pixels)
  }

  private func paintStaticSidebar(into pixels: inout [UInt8]) {
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: 0, y: 0, width: sidebarWidth - 1, height: viewportHeight),
      rgba: (246, 245, 243, 255)
    )
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: sidebarWidth - 1, y: 0, width: 1, height: viewportHeight),
      rgba: (220, 220, 220, 255)
    )

    // Sidebar items at y = 24, 58, 92, ..., 432
    for index in 0..<12 {
      let y = 24 + index * 34
      let iconShade = UInt8((index * 47 + 40) % 180)
      fillRect(
        into: &pixels,
        imageWidth: viewportWidth,
        imageHeight: viewportHeight,
        rect: CGRect(x: 16, y: y, width: 16, height: 16),
        rgba: (iconShade, UInt8((iconShade &+ 60) % 200), 190, 255)
      )
      let labelW = 58 + ((index * 19) % 52)
      fillRect(
        into: &pixels,
        imageWidth: viewportWidth,
        imageHeight: viewportHeight,
        rect: CGRect(x: 40, y: y + 4, width: labelW, height: 8),
        rgba: (70, 70, 75, 255)
      )
    }
  }

  private func paintStickyHeader(into pixels: inout [UInt8]) {
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: sidebarWidth, y: 0, width: viewportWidth - sidebarWidth, height: headerHeight),
      rgba: (255, 255, 255, 255)
    )
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: sidebarWidth + 24, y: 12, width: 320, height: 30),
      rgba: (238, 238, 240, 255)
    )
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: sidebarWidth + 36, y: 23, width: 140, height: 8),
      rgba: (140, 140, 148, 255)
    )
    fillRect(
      into: &pixels,
      imageWidth: viewportWidth,
      imageHeight: viewportHeight,
      rect: CGRect(x: sidebarWidth, y: headerHeight - 1, width: viewportWidth - sidebarWidth, height: 1),
      rgba: (228, 228, 232, 255)
    )
  }

  private func paintDocumentContent(into pixels: inout [UInt8], height: Int, scrollOffset: Int) {
    // 2-column podcast card grid; each row is 190px tall (140px card + 50px caption & spacing).
    let cardWidth = 200
    let cardArtHeight = 112
    let rowStride = 190
    let startY = headerHeight + 18

    for rowIndex in 0..<12 {
      for col in 0..<2 {
        let cardIndex = rowIndex * 2 + col
        let docY = startY + rowIndex * rowStride
        let viewY = docY - scrollOffset
        if viewY + rowStride <= 0 || viewY >= height { continue }

        let x = sidebarWidth + 24 + col * (cardWidth + 24)
        // Unique artwork color & inner geometric block per card so repeating card frames differ.
        let r = UInt8((cardIndex * 53 + 40) % 210)
        let g = UInt8((cardIndex * 97 + 70) % 210)
        let b = UInt8((cardIndex * 131 + 90) % 210)
        fillRect(
          into: &pixels,
          imageWidth: viewportWidth,
          imageHeight: height,
          rect: CGRect(x: x, y: viewY, width: cardWidth, height: cardArtHeight),
          rgba: (r, g, b, 255)
        )
        // Shared top-left badge identical on every card (classic repeating-grid trap).
        fillRect(
          into: &pixels,
          imageWidth: viewportWidth,
          imageHeight: height,
          rect: CGRect(x: x + 8, y: viewY + 8, width: 42, height: 16),
          rgba: (32, 32, 36, 255)
        )
        // Unique inner emblem offset & width inside the card.
        let emblemX = x + 22 + ((cardIndex * 29) % 78)
        let emblemY = viewY + 34 + ((cardIndex * 17) % 36)
        let emblemW = 36 + ((cardIndex * 23) % 54)
        fillRect(
          into: &pixels,
          imageWidth: viewportWidth,
          imageHeight: height,
          rect: CGRect(x: emblemX, y: emblemY, width: emblemW, height: 28),
          rgba: (255 &- r, 255 &- g, 255 &- b, 255)
        )
        // Two title bars below the artwork with unique widths.
        let line1W = 110 + ((cardIndex * 31) % 85)
        let line2W = 70 + ((cardIndex * 43) % 100)
        fillRect(
          into: &pixels,
          imageWidth: viewportWidth,
          imageHeight: height,
          rect: CGRect(x: x, y: viewY + cardArtHeight + 10, width: line1W, height: 10),
          rgba: (40, 40, 44, 255)
        )
        fillRect(
          into: &pixels,
          imageWidth: viewportWidth,
          imageHeight: height,
          rect: CGRect(x: x, y: viewY + cardArtHeight + 26, width: line2W, height: 8),
          rgba: (130, 130, 138, 255)
        )
      }
    }
  }

  private func fillRect(
    into pixels: inout [UInt8],
    imageWidth: Int,
    imageHeight: Int,
    rect: CGRect,
    rgba: (UInt8, UInt8, UInt8, UInt8)
  ) {
    let minX = max(0, Int(rect.minX))
    let maxX = min(imageWidth, Int(rect.maxX))
    let minY = max(0, Int(rect.minY))
    let maxY = min(imageHeight, Int(rect.maxY))
    guard minX < maxX, minY < maxY else { return }

    for y in minY..<maxY {
      let rowOffset = y * imageWidth * 4
      for x in minX..<maxX {
        let idx = rowOffset + x * 4
        pixels[idx] = rgba.0
        pixels[idx + 1] = rgba.1
        pixels[idx + 2] = rgba.2
        pixels[idx + 3] = rgba.3
      }
    }
  }

  private func makeCGImage(width: Int, height: Int, pixels: [UInt8]) -> CGImage? {
    let data = Data(pixels) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    return CGImage(
      width: width,
      height: height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: width * 4,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider,
      decode: nil,
      shouldInterpolate: false,
      intent: .defaultIntent
    )
  }

  private func rgbaPixels(of image: CGImage) throws -> [UInt8] {
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    try pixels.withUnsafeMutableBytes { raw in
      let context = try XCTUnwrap(CGContext(
        data: raw.baseAddress,
        width: image.width,
        height: image.height,
        bitsPerComponent: 8,
        bytesPerRow: image.width * 4,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      ))
      context.interpolationQuality = .none
      context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return pixels
  }
}
