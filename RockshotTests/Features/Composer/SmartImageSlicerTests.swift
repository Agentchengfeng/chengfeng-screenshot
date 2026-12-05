//
//  SmartImageSlicerTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 Rockshot 的 SmartImageSlicerService、SmartSliceModels 与 SlicePageRenderer。
 * [OUTPUT]: 验证行能量、空白谷零断行切线精度、页数估算、比例与背景框渲染。
 * [POS]: RockshotTests/Features/Composer 的长图切片算法单元测试。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import XCTest
@testable import Rockshot

@MainActor
final class SmartImageSlicerTests: XCTestCase {
  // MARK: - Fixtures

  /// White gray-scale page with striped "text" bars at `bars` (row ranges, top-down).
  /// Stripes give every bar row strong horizontal edges, like glyphs.
  private func textBuffer(width: Int, height: Int, bars: [Range<Int>]) -> [UInt8] {
    var pixels = [UInt8](repeating: 255, count: width * height)
    for bar in bars {
      for row in bar where row >= 0 && row < height {
        for column in 20 ..< (width - 20) where (column / 3) % 2 == 0 {
          pixels[row * width + column] = 0
        }
      }
    }
    return pixels
  }

  /// Bars of `barHeight` every `pitch` rows, skipping any bar that overlaps a `gaps` range.
  private func regularBars(height: Int, pitch: Int = 40, barHeight: Int = 14, gaps: [Range<Int>] = []) -> [Range<Int>] {
    stride(from: 10, to: height - barHeight, by: pitch).compactMap { start in
      let bar = start ..< start + barHeight
      return gaps.contains(where: { $0.overlaps(bar) }) ? nil : bar
    }
  }

  private func cgImage(gray pixels: [UInt8], width: Int, height: Int) -> CGImage {
    let provider = CGDataProvider(data: Data(pixels) as CFData)!
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
    )!
  }

  private func configuration(_ aspect: SliceAspect = .portrait3x4, framing: SliceFraming? = nil) -> SliceConfiguration {
    SliceConfiguration(aspect: aspect, searchBand: 0.18, framing: framing)
  }

  // MARK: - Row energy

  func testRowEnergyIsZeroOnFlatAndNoisyWhitespace() {
    let width = 200
    var pixels = [UInt8](repeating: 250, count: width * 4)
    // Row 1: JPEG-like noise under the noise floor.
    for column in 0 ..< width { pixels[width + column] = column.isMultiple(of: 2) ? 247 : 252 }
    let energy = SmartImageSlicerService.rowEnergy(luma: pixels, width: width, height: 4)
    XCTAssertEqual(energy.count, 4)
    XCTAssertTrue(energy.allSatisfy { $0 <= SmartImageSlicerService.quietThreshold }, "\(energy)")
  }

  func testRowEnergyIsHighOnTextRows() {
    let width = 300
    let buffer = textBuffer(width: width, height: 60, bars: [20 ..< 34])
    let energy = SmartImageSlicerService.rowEnergy(luma: buffer, width: width, height: 60)
    XCTAssertGreaterThan(energy[27], 20)
    XCTAssertLessThanOrEqual(energy[5], SmartImageSlicerService.quietThreshold)
    XCTAssertLessThanOrEqual(energy[50], SmartImageSlicerService.quietThreshold)
  }

  func testRowEnergyFromCGImageMatchesBuffer() {
    let width = 300
    let height = 80
    let buffer = textBuffer(width: width, height: height, bars: [30 ..< 44])
    let energy = SmartImageSlicerService.rowEnergy(of: cgImage(gray: buffer, width: width, height: height))
    XCTAssertEqual(energy.count, height)
    XCTAssertGreaterThan(energy[37], 20, "text row must be busy")
    XCTAssertLessThanOrEqual(energy[10], SmartImageSlicerService.quietThreshold, "top margin must be quiet")
    XCTAssertLessThanOrEqual(energy[70], SmartImageSlicerService.quietThreshold, "bottom margin must be quiet")
  }

  // MARK: - Zero mid-line cuts

  func testEveryCutLandsInWhitespaceBetweenTextLines() {
    let width = 300
    let height = 3000
    let bars = regularBars(height: height)
    let energy = SmartImageSlicerService.rowEnergy(
      luma: textBuffer(width: width, height: height, bars: bars), width: width, height: height
    )
    let plan = SmartImageSlicerService.plan(rowEnergy: energy, imageWidth: width, configuration: configuration())

    XCTAssertEqual(plan.targetPageHeight, 400, accuracy: 0.5)
    XCTAssertEqual(plan.pageCount, 8)
    XCTAssertFalse(plan.cuts.isEmpty)
    for cut in plan.cuts {
      XCTAssertFalse(bars.contains(where: { $0.contains(cut) }), "cut \(cut) slices through a text line")
      XCTAssertLessThanOrEqual(energy[cut], SmartImageSlicerService.quietThreshold)
      // Centered in the 26 px gap: both neighbours within 4 rows are clean too.
      for offset in -4 ... 4 {
        XCTAssertLessThanOrEqual(energy[cut + offset], SmartImageSlicerService.quietThreshold, "cut \(cut) +\(offset)")
      }
    }
  }

  func testNaiveFixedHeightCutsWouldHitTextOnThisFixture() {
    // Guards the fixture: the naive even split must cut text, otherwise the test above proves nothing.
    let height = 3000
    let bars = regularBars(height: height)
    let naive = (1 ..< 8).map { $0 * height / 8 }
    XCTAssertTrue(naive.contains { cut in bars.contains(where: { $0.contains(cut) }) })
  }

  func testCutsAreMonotonicWithinBandAndRespectMinimumPage() {
    let width = 300
    let height = 3000
    let energy = SmartImageSlicerService.rowEnergy(
      luma: textBuffer(width: width, height: height, bars: regularBars(height: height)), width: width, height: height
    )
    let config = configuration()
    let plan = SmartImageSlicerService.plan(rowEnergy: energy, imageWidth: width, configuration: config)
    let pageHeight = Double(height) / Double(plan.pageCount)
    let band = Double(config.searchBand * plan.targetPageHeight)

    var previous = 0
    for (index, cut) in plan.cuts.enumerated() {
      let ideal = Double(index + 1) * pageHeight
      XCTAssertLessThanOrEqual(abs(Double(cut) - ideal), band + 1, "cut \(cut) left the ±18% band")
      XCTAssertGreaterThan(cut, previous)
      XCTAssertGreaterThanOrEqual(Double(cut - previous), pageHeight * Double(SmartImageSlicerService.minPageFraction))
      previous = cut
    }
    XCTAssertEqual(plan.ranges.first?.lowerBound, 0)
    XCTAssertEqual(plan.ranges.last?.upperBound, height)
    XCTAssertEqual(plan.ranges.reduce(0) { $0 + $1.count }, height)
  }

  func testPrefersWideParagraphGapOverNarrowLineGap() {
    let width = 600
    let height = 1500
    // Dense text everywhere (26 px line gaps) except one 100 px paragraph gap inside the search band.
    let paragraphGap = 820 ..< 920
    let bars = regularBars(height: height, gaps: [paragraphGap])
    let energy = SmartImageSlicerService.rowEnergy(
      luma: textBuffer(width: width, height: height, bars: bars), width: width, height: height
    )
    let plan = SmartImageSlicerService.plan(rowEnergy: energy, imageWidth: width, configuration: configuration())
    XCTAssertEqual(plan.cuts.count, 1)
    let cut = plan.cuts[0]
    // Removing the overlapped bars opens the real quiet run 784 ..< 930; its center is 857.
    XCTAssertTrue(paragraphGap.contains(cut), "cut \(cut) should sit in the paragraph gap \(paragraphGap)")
    XCTAssertEqual(Double(cut), 857, accuracy: 15, "cut should be near the paragraph gap center")
  }

  func testNoCleanValleyStillProducesValidCuts() {
    let width = 300
    let height = 1600
    // Solid wall of text: no gap at all.
    let energy = SmartImageSlicerService.rowEnergy(
      luma: textBuffer(width: width, height: height, bars: [0 ..< height]), width: width, height: height
    )
    let plan = SmartImageSlicerService.plan(rowEnergy: energy, imageWidth: width, configuration: configuration())
    XCTAssertEqual(plan.pageCount, 4)
    XCTAssertEqual(plan.cuts, plan.cuts.sorted())
    XCTAssertTrue(plan.cuts.allSatisfy { $0 > 0 && $0 < height })
  }

  func testBlankImageCutsAtIdealLines() {
    let width = 300
    let height = 1600
    let energy = [Float](repeating: 0, count: height)
    let plan = SmartImageSlicerService.plan(rowEnergy: energy, imageWidth: width, configuration: configuration())
    XCTAssertEqual(plan.pageCount, 4)
    for (index, cut) in plan.cuts.enumerated() {
      XCTAssertEqual(cut, (index + 1) * 400, accuracy: 2)
    }
  }

  // MARK: - Page count and aspect

  func testShortImageIsSinglePage() {
    let plan = SmartImageSlicerService.plan(
      rowEnergy: [Float](repeating: 0, count: 300), imageWidth: 300, configuration: configuration()
    )
    XCTAssertEqual(plan.pageCount, 1)
    XCTAssertTrue(plan.cuts.isEmpty)
    XCTAssertEqual(plan.ranges, [0 ..< 300])
  }

  func testTargetPageHeightFollowsAspectAndFraming() {
    let width = 1000
    XCTAssertEqual(SmartImageSlicerService.targetPageHeight(imageWidth: width, configuration: configuration(.portrait3x4)), 1333.3, accuracy: 0.5)
    XCTAssertEqual(SmartImageSlicerService.targetPageHeight(imageWidth: width, configuration: configuration(.portrait4x5)), 1250, accuracy: 0.5)
    XCTAssertEqual(SmartImageSlicerService.targetPageHeight(imageWidth: width, configuration: configuration(.square)), 1000, accuracy: 0.5)
    XCTAssertEqual(SmartImageSlicerService.targetPageHeight(imageWidth: width, configuration: configuration(.landscape16x9)), 562.5, accuracy: 0.5)

    var framing = SliceFraming.default
    framing.paddingFraction = 0.1
    // Page width 1200, page height 1600, content slot = 1600 - 2*100.
    XCTAssertEqual(
      SmartImageSlicerService.targetPageHeight(imageWidth: width, configuration: configuration(.portrait3x4, framing: framing)),
      1400, accuracy: 0.5
    )
  }

  // MARK: - Rendering

  func testRenderedFramedPagesKeepExactAspectRatio() {
    let width = 300
    let height = 1600
    let image = cgImage(gray: textBuffer(width: width, height: height, bars: regularBars(height: height)), width: width, height: height)
    for aspect in SliceAspect.allCases {
      let config = configuration(aspect, framing: .default)
      let plan = SmartImageSlicerService.plan(for: image, configuration: config)
      let pages = SlicePageRenderer.renderPages(source: image, plan: plan, configuration: config)
      XCTAssertEqual(pages.count, plan.pageCount, aspect.rawValue)
      for page in pages {
        XCTAssertEqual(CGFloat(page.width) / CGFloat(page.height), aspect.ratio, accuracy: 0.01, aspect.rawValue)
      }
    }
  }

  func testUnframedPagesAreExactCropsThatTileTheSource() {
    let width = 300
    let height = 1600
    let image = cgImage(gray: textBuffer(width: width, height: height, bars: regularBars(height: height)), width: width, height: height)
    let config = configuration()
    let plan = SmartImageSlicerService.plan(for: image, configuration: config)
    let pages = SlicePageRenderer.renderPages(source: image, plan: plan, configuration: config)
    XCTAssertEqual(pages.map(\.height).reduce(0, +), height)
    XCTAssertTrue(pages.allSatisfy { $0.width == width })
  }

  func testPageBadgeAndRoundedCanvasProduceTransparentCornersOnlyWhenRounded() {
    let image = cgImage(gray: [UInt8](repeating: 128, count: 300 * 400), width: 300, height: 400)
    var framing = SliceFraming.default
    framing.roundsCanvas = true
    let rounded = SlicePageRenderer.renderPage(slice: image, index: 0, total: 3, framing: framing, aspect: .portrait3x4)!
    framing.roundsCanvas = false
    let square = SlicePageRenderer.renderPage(slice: image, index: 0, total: 3, framing: framing, aspect: .portrait3x4)!
    XCTAssertEqual(alpha(of: rounded, x: 0, y: 0), 0)
    XCTAssertEqual(alpha(of: square, x: 0, y: 0), 255)
  }

  private func alpha(of image: CGImage, x: Int, y: Int) -> UInt8 {
    var pixel = [UInt8](repeating: 0, count: 4)
    let context = CGContext(
      data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return pixel[3]
  }
}
