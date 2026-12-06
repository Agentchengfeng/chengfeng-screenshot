//
//  BlurProgressiveDisclosureTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 XCTest、AppKit 与 @testable import Rockshot。
 * [OUTPUT]: 提供 BlurProgressiveDisclosureTests 单元测试套件（验证马赛克 4 核心 + 6 更多渐进式拆分不重不漏、
 *           零误导清扫图标、零禁用闪烁星标及 10 款 BlurStyleGlyphView 光学矢量图标渲染非空）。
 * [POS]: 马赛克渐进式交互与图标语义审计的自动化回归门禁。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import XCTest
@testable import Rockshot

@MainActor
final class BlurProgressiveDisclosureTests: XCTestCase {
  func testPrimaryAndOverflowCases_partitionAllCasesDisjointlyWithCountsFourAndSix() {
    XCTAssertEqual(BlurType.primaryCases, [.pixelated, .gaussian, .skeleton, .secureRedact])
    XCTAssertEqual(BlurType.primaryCases.count, 4)

    XCTAssertEqual(
      BlurType.overflowCases,
      [.tape, .washi, .hexagonal, .crystallized, .pointillism, .halftone]
    )
    XCTAssertEqual(BlurType.overflowCases.count, 6)

    let primarySet = Set(BlurType.primaryCases)
    let overflowSet = Set(BlurType.overflowCases)
    XCTAssertTrue(primarySet.isDisjoint(with: overflowSet), "Primary and overflow blur sets must be strictly disjoint")
    XCTAssertEqual(primarySet.union(overflowSet), Set(BlurType.allCases))
    XCTAssertEqual(BlurType.primaryCases.count + BlurType.overflowCases.count, BlurType.allCases.count)

    for style in BlurType.primaryCases {
      XCTAssertFalse(style.isOverflowStyle)
    }
    for style in BlurType.overflowCases {
      XCTAssertTrue(style.isOverflowStyle)
    }
  }

  func testBlurIconsAndCustomGlyphs_neverUsePaintbrushAndRenderCrispTemplateVectors() throws {
    for blurType in BlurType.allCases {
      XCTAssertNotEqual(blurType.icon, "paintbrush", "\(blurType.rawValue) must never use misleading paintbrush sweep icon")
      XCTAssertFalse(blurType.icon.lowercased().contains("sparkles"))
      XCTAssertNotNil(
        NSImage(systemSymbolName: blurType.icon, accessibilityDescription: nil),
        "SF Symbol fallback '\(blurType.icon)' for \(blurType.rawValue) must exist on macOS"
      )

      let template = BlurStyleGlyphView.menuTemplateImage(for: blurType, pointSize: 14)
      XCTAssertTrue(template.isTemplate)
      let cgImage = try XCTUnwrap(template.cgImage(forProposedRect: nil, context: nil, hints: nil))
      let w = cgImage.width
      let h = cgImage.height
      var rgba = [UInt8](repeating: 0, count: w * h * 4)
      let space = CGColorSpaceCreateDeviceRGB()
      let ok = rgba.withUnsafeMutableBytes { ptr -> Bool in
        guard let ctx = CGContext(
          data: ptr.baseAddress,
          width: w,
          height: h,
          bitsPerComponent: 8,
          bytesPerRow: w * 4,
          space: space,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return false }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
        return true
      }
      XCTAssertTrue(ok)
      let nonTransparentPixels = stride(from: 3, to: rgba.count, by: 4).filter { rgba[$0] > 20 }.count
      XCTAssertGreaterThan(nonTransparentPixels, 8, "Custom vector swatch for \(blurType.rawValue) must draw visible ink")
    }

    // Verify popular emoji catalog contains zero banned sparkles character.
    XCTAssertFalse(AnnotateEmojiCatalog.popular.contains("\u{2728}"))
  }
}
