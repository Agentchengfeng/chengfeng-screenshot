//
//  ComposerTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 Rockshot 的 CombineImagesLayout、ComposerImageIO、L10n.Composer 与 SmartSliceModels。
 * [OUTPUT]: 验证选图分流建议、编号 PNG 写盘与本地化文案解析。
 * [POS]: RockshotTests/Features/Composer 的入口路由与 IO 单元测试。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import UniformTypeIdentifiers
import XCTest
@testable import Rockshot

@MainActor
final class ComposerTests: XCTestCase {
  // MARK: - Routing

  func testSuggestionRoutesByImageCountAndShape() {
    let phone = CGSize(width: 1170, height: 2532)
    let tall = CGSize(width: 1170, height: 9000)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: [tall]), .slicer)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: []), .slicer)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: [phone, phone]), .beforeAfter)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: [phone, CGSize(width: 1600, height: 900)]), .stitch)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: [tall, tall]), .stitch)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: [phone, phone, phone]), .bento)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: Array(repeating: phone, count: 5)), .bento)
    XCTAssertEqual(CombineImagesLayout.composerSuggestion(for: Array(repeating: phone, count: 6)), .stitch)
  }

  func testLongImageThreshold() {
    XCTAssertTrue(CombineImagesLayout.isLongImage(CGSize(width: 1000, height: 2200)))
    XCTAssertFalse(CombineImagesLayout.isLongImage(CGSize(width: 1000, height: 2199)))
    XCTAssertFalse(CombineImagesLayout.isLongImage(.zero))
  }

  // MARK: - Export naming

  func testNumberedFileNamesPadAndWiden() {
    XCTAssertEqual(ComposerImageIO.numberedFileName(index: 0, total: 5), "01.png")
    XCTAssertEqual(ComposerImageIO.numberedFileName(index: 8, total: 12), "09.png")
    XCTAssertEqual(ComposerImageIO.numberedFileName(index: 99, total: 120), "100.png")
    XCTAssertEqual(ComposerImageIO.numberedFileName(index: 0, total: 120), "001.png")
  }

  func testWriteNumberedPNGsCreatesReadableOrderedFiles() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("composer-test-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let context = try XCTUnwrap(ComposerDrawing.makeContext(width: 8, height: 6))
    let image = try XCTUnwrap(context.makeImage())

    let urls = try ComposerImageIO.writeNumberedPNGs([image, image, image], to: folder)
    XCTAssertEqual(urls.map(\.lastPathComponent), ["01.png", "02.png", "03.png"])
    for url in urls {
      let loaded = try XCTUnwrap(ComposerImageIO.loadImage(at: url))
      XCTAssertEqual(loaded.width, 8)
      XCTAssertEqual(loaded.height, 6)
      XCTAssertEqual(ComposerImageIO.pixelSize(of: url), CGSize(width: 8, height: 6))
    }
  }

  // MARK: - Strings

  func testComposerStringsResolveAndFormat() {
    XCTAssertFalse(L10n.Composer.windowTitle.isEmpty)
    XCTAssertFalse(L10n.Composer.exportAll.isEmpty)
    XCTAssertTrue(L10n.Composer.pagesCount(3).contains("3"))
    XCTAssertTrue(L10n.Composer.pickerChoiceMulti(4).contains("4"))
    XCTAssertFalse(L10n.Composer.windowTitle.hasPrefix("combine."), "string key leaked: table missing")
  }

  // MARK: - Aspect catalog

  func testSliceAspectRatios() {
    XCTAssertEqual(SliceAspect.portrait3x4.ratio, 0.75, accuracy: 0.0001)
    XCTAssertEqual(SliceAspect.portrait4x5.ratio, 0.8, accuracy: 0.0001)
    XCTAssertEqual(SliceAspect.square.ratio, 1)
    XCTAssertEqual(SliceAspect.landscape16x9.ratio, 16.0 / 9.0, accuracy: 0.0001)
    XCTAssertEqual(SliceAspect.allCases.map(\.ratioLabel), ["3:4", "4:5", "1:1", "16:9"])
  }

  func testSearchBandIsClamped() {
    XCTAssertEqual(SliceConfiguration(searchBand: 5).searchBand, 0.45)
    XCTAssertEqual(SliceConfiguration(searchBand: -1).searchBand, 0)
    XCTAssertEqual(SliceConfiguration().searchBand, 0.18)
  }

  // MARK: - Drop loader (fileURL + inline clipboard image data)

  func testDropLoaderAcceptsBothFileURLAndInlineImageData() throws {
    let context = try XCTUnwrap(ComposerDrawing.makeContext(width: 12, height: 10))
    let cgImage = try XCTUnwrap(context.makeImage())
    let png = try XCTUnwrap(ComposerImageIO.pngData(from: cgImage))

    let tempFile = FileManager.default.temporaryDirectory
      .appendingPathComponent("composer-drop-file-\(UUID().uuidString).png")
    try png.write(to: tempFile, options: .atomic)
    defer { try? FileManager.default.removeItem(at: tempFile) }

    let fileProvider = NSItemProvider(object: tempFile as NSURL)
    let inlineProvider = NSItemProvider(item: png as NSData, typeIdentifier: UTType.png.identifier)

    let exp = expectation(description: "drop loader resolves both file and inline image")
    var resolved: [URL] = []
    ComposerDropLoader.imageURLs(from: [fileProvider, inlineProvider]) { urls in
      resolved = urls
      exp.fulfill()
    }
    wait(for: [exp], timeout: 3.0)

    XCTAssertEqual(resolved.count, 2)
    XCTAssertEqual(resolved[0].standardizedFileURL, tempFile.standardizedFileURL)
    XCTAssertTrue(FileManager.default.fileExists(atPath: resolved[1].path))
    XCTAssertEqual(ComposerImageIO.pixelSize(of: resolved[1]), CGSize(width: 12, height: 10))
    try? FileManager.default.removeItem(at: resolved[1])
  }
}
