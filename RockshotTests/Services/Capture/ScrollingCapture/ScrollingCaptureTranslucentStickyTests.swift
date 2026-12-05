/**
 * [INPUT]: 依赖 XCTest、CoreGraphics 与 @testable import Rockshot 的 ScrollingCaptureStickyEdges 及 ScrollingCaptureStitcher。
 * [OUTPUT]: 提供 ScrollingCaptureTranslucentStickyTests：验证毛玻璃/Vibrancy 半透明顶栏、底角悬浮聊天球、
 *           中途浮现的回到顶部按钮与防误判边界。
 * [POS]: 滚动截图固定控件免疫能力的专项测试集，确保长图零重复顶栏、零悬浮残影且不伤正常内容。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import XCTest
@testable import Rockshot

final class ScrollingCaptureTranslucentStickyTests: XCTestCase {
  private struct StitchFailure: Error {}

  // ==========================================================================
  // MARK: - 毛玻璃 / Vibrancy 半透明顶栏
  // ==========================================================================

  func testTranslucentVibrancyNavbar_detectedDespiteBackgroundLumaShiftAndStitchedOnce() throws {
    let width = 280
    let height = 420
    let headerHeight = 56
    let step = 42
    let steps = 7

    let frame0 = try XCTUnwrap(makeTranslucentNavbarFrame(width: width, height: height, offset: 0, headerHeight: headerHeight))
    let frame1 = try XCTUnwrap(makeTranslucentNavbarFrame(width: width, height: height, offset: step, headerHeight: headerHeight))
    let luma0 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: frame0))
    let luma1 = try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: frame1))

    // 确认毛玻璃背后的明暗内容滚动已使导航栏绝对亮度发生大幅漂移（> 20），传统像素相等判定必然失效。
    let glassShift = abs(luma1.value(x: 120, y: 8) - luma0.value(x: 120, y: 8))
    XCTAssertGreaterThan(glassShift, 20, "Expected translucent glass luma to shift as dark/light content scrolls underneath")

    let detected = ScrollingCaptureStickyEdgeDetector.detect(previous: luma0, current: luma1)
    XCTAssertGreaterThanOrEqual(detected.top, headerHeight)
    XCTAssertEqual(detected.bottom, 0)

    let stitcher = ScrollingCaptureStitcher()
    _ = stitcher.start(with: frame0)
    for index in 1...steps {
      let frame = try XCTUnwrap(
        makeTranslucentNavbarFrame(width: width, height: height, offset: index * step, headerHeight: headerHeight)
      )
      let update = try XCTUnwrap(
        stitcher.append(frame, maxOutputHeight: 10_000, expectedSignedDeltaPixels: step)
      )
      guard case .appended(let deltaY) = update.outcome else {
        XCTFail("Step \(index) failed to append: \(update.outcome)")
        throw StitchFailure()
      }
      XCTAssertEqual(deltaY, step)
    }

    let merged = try XCTUnwrap(stitcher.mergedImage())
    let expectedHeight = height + steps * step
    XCTAssertEqual(merged.height, expectedHeight)

    // 除首帧顶部的唯一导航栏外，下方整张长图必须与无遮挡原文逐像素一致（零重复顶栏）。
    let pureDocument = try XCTUnwrap(
      makeTranslucentNavbarFrame(width: width, height: expectedHeight, offset: 0, headerHeight: 0)
    )
    XCTAssertEqual(
      rgbaSlice(of: merged, startRow: headerHeight, rowCount: expectedHeight - headerHeight),
      rgbaSlice(of: pureDocument, startRow: headerHeight, rowCount: expectedHeight - headerHeight)
    )
  }

  // ==========================================================================
  // MARK: - 底角悬浮聊天球（窄宽度 + 离底悬浮间隙）
  // ==========================================================================

  func testBottomCornerFloatingChatBubble_detectedAndNeverRepeatedAsGhostIcon() throws {
    let width = 300
    let height = 420
    let step = 44
    let steps = 7
    // 40×40 圆形聊天球位于右下角（仅占视口宽 13.3%，离底边悬空 22px）。
    let bubbleRect = CGRect(x: 240, y: 358, width: 40, height: 40)

    let frame0 = try XCTUnwrap(makeFloatingWidgetFrame(width: width, height: height, offset: 0, widgetRect: bubbleRect, translucent: false))
    let frame1 = try XCTUnwrap(makeFloatingWidgetFrame(width: width, height: height, offset: step, widgetRect: bubbleRect, translucent: false))
    let edges = ScrollingCaptureStickyEdgeDetector.detect(
      previous: try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: frame0)),
      current: try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: frame1))
    )
    XCTAssertEqual(edges.top, 0)
    XCTAssertGreaterThanOrEqual(edges.bottom, height - Int(bubbleRect.minY))

    let stitcher = ScrollingCaptureStitcher()
    _ = stitcher.start(with: frame0)
    for index in 1...steps {
      let frame = try XCTUnwrap(
        makeFloatingWidgetFrame(width: width, height: height, offset: index * step, widgetRect: bubbleRect, translucent: false)
      )
      let update = try XCTUnwrap(
        stitcher.append(frame, maxOutputHeight: 10_000, expectedSignedDeltaPixels: step)
      )
      guard case .appended(let deltaY) = update.outcome else {
        XCTFail("Step \(index) failed to append: \(update.outcome)")
        throw StitchFailure()
      }
      XCTAssertEqual(deltaY, step)
    }

    let merged = try XCTUnwrap(stitcher.mergedImage())
    let expectedHeight = height + steps * step
    XCTAssertEqual(merged.height, expectedHeight)

    // 长图主体（不含最底部最后一次定格区）必须零悬浮球残影，且曾被悬浮球挡住的内容在滚出后完整还原。
    let pureDocument = try XCTUnwrap(
      makeFloatingWidgetFrame(width: width, height: expectedHeight, offset: 0, widgetRect: nil, translucent: false)
    )
    let cleanBodyRows = expectedHeight - 90
    XCTAssertEqual(
      rgbaSlice(of: merged, startRow: 0, rowCount: cleanBodyRows),
      rgbaSlice(of: pureDocument, startRow: 0, rowCount: cleanBodyRows)
    )
  }

  // ==========================================================================
  // MARK: - 滚动中途动态浮现的毛玻璃「回到顶部」按钮
  // ==========================================================================

  func testDynamicTranslucentBackToTopButton_appearingMidScrollLeavesZeroGhostIcons() throws {
    let width = 300
    let height = 420
    let step = 40
    let steps = 7
    let pillRect = CGRect(x: 20, y: 364, width: 46, height: 32)

    let stitcher = ScrollingCaptureStitcher()
    // 首帧在页面顶部，尚未出现「回到顶部」按钮。
    let frame0 = try XCTUnwrap(
      makeFloatingWidgetFrame(width: width, height: height, offset: 0, widgetRect: nil, translucent: true)
    )
    _ = stitcher.start(with: frame0)

    for index in 1...steps {
      // 从第 1 步开始左下角浮现毛玻璃「回到顶部」胶囊按钮。
      let frame = try XCTUnwrap(
        makeFloatingWidgetFrame(width: width, height: height, offset: index * step, widgetRect: pillRect, translucent: true)
      )
      let update = try XCTUnwrap(
        stitcher.append(frame, maxOutputHeight: 10_000, expectedSignedDeltaPixels: step)
      )
      guard case .appended(let deltaY) = update.outcome else {
        XCTFail("Step \(index) failed to append: \(update.outcome)")
        throw StitchFailure()
      }
      XCTAssertEqual(deltaY, step)
    }

    let merged = try XCTUnwrap(stitcher.mergedImage())
    let expectedHeight = height + steps * step
    XCTAssertEqual(merged.height, expectedHeight)

    let pureDocument = try XCTUnwrap(
      makeFloatingWidgetFrame(width: width, height: expectedHeight, offset: 0, widgetRect: nil, translucent: true)
    )
    let cleanBodyRows = expectedHeight - 90
    XCTAssertEqual(
      rgbaSlice(of: merged, startRow: 0, rowCount: cleanBodyRows),
      rgbaSlice(of: pureDocument, startRow: 0, rowCount: cleanBodyRows)
    )
  }

  // ==========================================================================
  // MARK: - 防误判护栏（纯竖边框 + 窄滚动条轨道）
  // ==========================================================================

  func testFalsePositiveImmunity_verticalBordersAndNarrowScrollbarTrackReturnNone() throws {
    let width = 300
    let height = 420
    let f0 = try XCTUnwrap(makeBorderAndScrollbarFrame(width: width, height: height, offset: 0))
    let f1 = try XCTUnwrap(makeBorderAndScrollbarFrame(width: width, height: height, offset: 44))
    let edges = ScrollingCaptureStickyEdgeDetector.detect(
      previous: try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: f0)),
      current: try XCTUnwrap(ScrollingCaptureLumaPlane(cgImage: f1))
    )
    XCTAssertEqual(edges, .none)
  }

  // ==========================================================================
  // MARK: - Synthetic Frame Builders
  // ==========================================================================

  /// 生成带交替明暗背景带与顶部毛玻璃导航栏的帧。
  private func makeTranslucentNavbarFrame(
    width: Int,
    height: Int,
    offset: Int,
    headerHeight: Int
  ) -> CGImage? {
    func docLuma(x: Int, docY: Int) -> Int {
      // 每 42px（与单步滚动一致）交替深色横幅与亮色内容区，让滚过毛玻璃底下的背景产生大幅亮度反转。
      let bandDark = ((docY / 42) % 2) == 0
      let base = bandDark ? 42 : 226
      let hash = abs(((docY &* 73_856_093) ^ ((x / 5) &* 19_349_663)) % 90)
      let glyph = ((docY % 13) < 7 && x >= 20 && x < width - 20) ? (bandDark ? hash : -hash) : 0
      return min(250, max(12, base + glyph))
    }

    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)

    for y in 0..<height {
      for x in 0..<width {
        let v: Int
        if y < headerHeight {
          // 半径 6 盒式模糊模拟 backdrop-filter: blur()，再叠 55% 亮玻璃底色。
          var sum = 0
          var count = 0
          for ky in stride(from: -6, through: 6, by: 3) {
            for kx in stride(from: -6, through: 6, by: 3) {
              let sx = min(width - 1, max(0, x + kx))
              sum += docLuma(x: sx, docY: offset + max(0, y + ky))
              count += 1
            }
          }
          let blurred = sum / max(1, count)
          var glass = (blurred * 45 + 238 * 55) / 100

          // 固定前景导航元素：左侧 Logo、中部标题刻度、右侧搜索胶囊，以及底边 1px 细分割线。
          if y == headerHeight - 1 {
            glass = max(16, glass - 52)
          } else if y >= 15 && y < 41 {
            let inLogo = (x >= 18 && x < 44) && ((x + y) % 5 < 3)
            let inNav = (x >= 72 && x < 180) && (y % 6 < 3) && ((x / 4) % 3 != 0)
            let inPillBorder = (x >= 204 && x < 262) && (y == 17 || y == 38 || x == 204 || x == 261)
            if inLogo || inNav || inPillBorder {
              glass = (glass * 20 + 28 * 80) / 100
            }
          }
          v = min(255, max(0, glass))
        } else {
          v = docLuma(x: x, docY: offset + y)
        }

        let idx = y * bytesPerRow + x * 4
        pixels[idx] = UInt8(v)
        pixels[idx + 1] = UInt8(v * 95 / 100)
        pixels[idx + 2] = UInt8(min(255, v * 102 / 100))
        pixels[idx + 3] = 255
      }
    }
    return makeCGImage(width: width, height: height, bytesPerRow: bytesPerRow, pixels: pixels)
  }

  /// 生成带底角悬浮按钮（不透明圆球或半透明毛玻璃胶囊）的滚动帧。
  private func makeFloatingWidgetFrame(
    width: Int,
    height: Int,
    offset: Int,
    widgetRect: CGRect?,
    translucent: Bool
  ) -> CGImage? {
    func docLuma(x: Int, docY: Int) -> Int {
      let cell = ((docY &* 73_856_093) ^ ((x / 6) &* 19_349_663))
      return abs(cell) % 190 + 34
    }

    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)

    for y in 0..<height {
      for x in 0..<width {
        var v = docLuma(x: x, docY: offset + y)
        if let rect = widgetRect,
           x >= Int(rect.minX), x < Int(rect.maxX),
           y >= Int(rect.minY), y < Int(rect.maxY) {
          let lx = x - Int(rect.minX)
          let ly = y - Int(rect.minY)
          let w = Int(rect.width)
          let h = Int(rect.height)
          if translucent {
            // 毛玻璃圆角胶囊 + 内部向上箭头图标。
            var blur = 0
            for k in [-4, 0, 4] {
              blur += docLuma(x: min(width - 1, max(0, x + k)), docY: offset + y)
            }
            blur /= 3
            var glass = (blur * 35 + 40 * 65) / 100
            let isBorder = lx <= 1 || lx >= w - 2 || ly <= 1 || ly >= h - 2
            let isArrowStem = abs(lx - w / 2) <= 1 && ly >= 7 && ly <= h - 7
            let isArrowHead = ly >= 7 && ly <= 14 && abs(abs(lx - w / 2) - (ly - 7)) <= 1
            if isBorder || isArrowStem || isArrowHead {
              glass = 242
            }
            v = glass
          } else {
            // 圆形品牌色聊天球 + 白色对话点图标。
            let cx = Double(w - 1) / 2.0
            let cy = Double(h - 1) / 2.0
            let dist = hypot(Double(lx) - cx, Double(ly) - cy)
            let radius = Double(min(w, h)) / 2.0 - 1.0
            if dist <= radius {
              let isRim = dist >= radius - 2.0
              let isDots = abs(ly - h / 2) <= 2 && (abs(lx - (w / 2 - 7)) <= 2 || abs(lx - w / 2) <= 2 || abs(lx - (w / 2 + 7)) <= 2)
              v = (isRim || isDots) ? 246 : 58
            }
          }
        }
        let idx = y * bytesPerRow + x * 4
        pixels[idx] = UInt8(v)
        pixels[idx + 1] = UInt8(v * 7 / 8)
        pixels[idx + 2] = UInt8(v * 3 / 4)
        pixels[idx + 3] = 255
      }
    }
    return makeCGImage(width: width, height: height, bytesPerRow: bytesPerRow, pixels: pixels)
  }

  /// 生成带贯穿全高的竖分栏细线与右侧 12px 窄滚动条轨道的正常滚动页面。
  private func makeBorderAndScrollbarFrame(width: Int, height: Int, offset: Int) -> CGImage? {
    let bytesPerRow = width * 4
    var pixels = [UInt8](repeating: 255, count: height * bytesPerRow)
    for y in 0..<height {
      for x in 0..<width {
        let v: Int
        if x == 36 || x == 150 || x == width - 14 || x == width - 3 {
          v = 90
        } else if x > width - 14 && x < width - 3 {
          v = 232
        } else {
          let cell = (((offset + y) &* 73_856_093) ^ ((x / 6) &* 19_349_663))
          v = abs(cell) % 190 + 34
        }
        let idx = y * bytesPerRow + x * 4
        pixels[idx] = UInt8(v)
        pixels[idx + 1] = UInt8(v)
        pixels[idx + 2] = UInt8(v)
        pixels[idx + 3] = 255
      }
    }
    return makeCGImage(width: width, height: height, bytesPerRow: bytesPerRow, pixels: pixels)
  }

  private func makeCGImage(width: Int, height: Int, bytesPerRow: Int, pixels: [UInt8]) -> CGImage? {
    let data = Data(pixels) as CFData
    guard let provider = CGDataProvider(data: data) else { return nil }
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    return CGImage(
      width: width,
      height: height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: bytesPerRow,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
      provider: provider,
      decode: nil,
      shouldInterpolate: false,
      intent: .defaultIntent
    )
  }

  private func rgbaSlice(of image: CGImage, startRow: Int, rowCount: Int) -> [UInt8] {
    let width = image.width
    let height = image.height
    let bytesPerRow = width * 4
    var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    buffer.withUnsafeMutableBytes { raw in
      if let ctx = CGContext(
        data: raw.baseAddress,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: bitmapInfo
      ) {
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      }
    }
    let startByte = startRow * bytesPerRow
    let endByte = min(buffer.count, (startRow + rowCount) * bytesPerRow)
    return Array(buffer[startByte..<endByte])
  }
}
