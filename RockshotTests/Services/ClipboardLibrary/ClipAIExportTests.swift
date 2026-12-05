//
//  ClipAIExportTests.swift
//  RockshotTests
//
//  [INPUT]: Rockshot 的 ClipAIImageDownscaler / ClipMarkdownExporter / ClipFeedItem / ClipPasteService.canCopyAsAIImage
//  [OUTPUT]: ClipAIExportTests
//  [POS]: 「复制为 AI 优化图」与「复制为 Markdown」的纯逻辑测试：长边 ≤ 1568 且不放大、坏文件回退下一个候选、
//         各类条目的 Markdown 形态。图片在内存里画出并写到临时目录，不碰系统剪贴板。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import XCTest
@testable import Rockshot

@MainActor
final class ClipAIExportTests: XCTestCase {
  private var tempDirectory: URL!

  override func setUpWithError() throws {
    try super.setUpWithError()
    tempDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("ClipAIExportTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: tempDirectory)
    try super.tearDownWithError()
  }

  // ------------------------------------------------------------
  // 工厂
  // ------------------------------------------------------------

  private func writePNG(width: Int, height: Int, name: String = "image.png") throws -> URL {
    let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    )!
    context.setFillColor(NSColor.systemTeal.cgColor)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let data = try XCTUnwrap(ImageEncoderSupport.encodePNG(try XCTUnwrap(context.makeImage())))
    let url = tempDirectory.appendingPathComponent(name)
    try data.write(to: url)
    return url
  }

  private func pixelSize(of data: Data) throws -> (Int, Int) {
    let rep = try XCTUnwrap(NSBitmapImageRep(data: data))
    return (rep.pixelsWide, rep.pixelsHigh)
  }

  private func clip(
    _ text: String?, kind: ClipKind, title: String? = nil, ocr: String? = nil, files: [String]? = nil
  ) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: kind, title: title ?? text ?? "untitled", plainText: text, ocrText: ocr,
      contentHash: UUID().uuidString, sourceAppBundleID: nil, sourceAppName: nil, createdAt: Date(),
      lastUsedAt: Date(), useCount: 0, isFavorite: false, tagsStorage: "", byteSize: 0,
      imageWidth: nil, imageHeight: nil, filePaths: files?.joined(separator: "\n")
    ))
  }

  private func capture(_ type: CaptureHistoryType, name: String, path: String, text: String? = nil) -> ClipFeedItem {
    .capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: path, fileName: name, captureType: type, fileSize: 1, capturedAt: Date(),
        width: 10, height: 10, duration: nil, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: text
    )
  }

  // ------------------------------------------------------------
  // 缩放
  // ------------------------------------------------------------

  func testTargetSizeKeepsAspectAndNeverUpscales() {
    XCTAssertEqual(ClipAIImageDownscaler.targetSize(width: 5120, height: 2880).width, 1568)
    XCTAssertEqual(ClipAIImageDownscaler.targetSize(width: 5120, height: 2880).height, 882)
    XCTAssertEqual(ClipAIImageDownscaler.targetSize(width: 2000, height: 4000).height, 1568)
    XCTAssertEqual(ClipAIImageDownscaler.targetSize(width: 2000, height: 4000).width, 784)
    let small = ClipAIImageDownscaler.targetSize(width: 800, height: 600)
    XCTAssertEqual(small.width, 800)
    XCTAssertEqual(small.height, 600)
    let exact = ClipAIImageDownscaler.targetSize(width: 1568, height: 900)
    XCTAssertEqual(exact.width, 1568)
    XCTAssertEqual(exact.height, 900)
    let degenerate = ClipAIImageDownscaler.targetSize(width: 0, height: 0)
    XCTAssertEqual(degenerate.width, 0)
  }

  func testLargeRetinaCaptureIsDownscaledToLongSide1568() throws {
    let url = try writePNG(width: 3200, height: 2000)
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(fromFiles: [url]))
    XCTAssertTrue(result.wasDownscaled)
    XCTAssertEqual(result.width, 1568)
    XCTAssertEqual(Double(result.height), 980, accuracy: 1)
    let size = try pixelSize(of: result.pngData)
    XCTAssertEqual(size.0, result.width)
    XCTAssertEqual(size.1, result.height)
  }

  func testTallImageIsLimitedOnItsHeight() throws {
    let url = try writePNG(width: 1000, height: 6000)
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(fromFiles: [url]))
    XCTAssertEqual(result.height, 1568)
    XCTAssertEqual(Double(result.width), 261, accuracy: 1)
  }

  func testSmallImageIsNotUpscaled() throws {
    let url = try writePNG(width: 640, height: 480)
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(fromFiles: [url]))
    XCTAssertFalse(result.wasDownscaled)
    XCTAssertEqual(result.width, 640)
    XCTAssertEqual(result.height, 480)
  }

  func testCustomLimitIsHonored() throws {
    let url = try writePNG(width: 400, height: 200)
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(fromFiles: [url], maxPixel: 100))
    XCTAssertEqual(result.width, 100)
    XCTAssertEqual(Double(result.height), 50, accuracy: 1)
  }

  func testUndecodableCandidateFallsBackToTheNext() throws {
    let broken = tempDirectory.appendingPathComponent("broken.bin")
    try Data("not an image".utf8).write(to: broken)
    let missing = tempDirectory.appendingPathComponent("missing.png")
    let good = try writePNG(width: 300, height: 300, name: "good.png")
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(fromFiles: [broken, missing, good]))
    XCTAssertEqual(result.width, 300)
    XCTAssertNil(ClipAIImageDownscaler.optimized(fromFiles: [broken, missing]))
    XCTAssertNil(ClipAIImageDownscaler.optimized(fromFiles: []))
  }

  func testOptimizedFromRawData() throws {
    let url = try writePNG(width: 2400, height: 1200)
    let data = try Data(contentsOf: url)
    let result = try XCTUnwrap(ClipAIImageDownscaler.optimized(from: data))
    XCTAssertEqual(result.width, 1568)
    XCTAssertEqual(Double(result.height), 784, accuracy: 1)
  }

  func testAIImageAvailability() {
    XCTAssertTrue(ClipPasteService.canCopyAsAIImage(clip(nil, kind: .image)))
    XCTAssertFalse(ClipPasteService.canCopyAsAIImage(clip("hello", kind: .text)))
    XCTAssertTrue(ClipPasteService.canCopyAsAIImage(capture(.screenshot, name: "a.png", path: "/tmp/a.png")))
    XCTAssertFalse(ClipPasteService.canCopyAsAIImage(capture(.video, name: "a.mov", path: "/tmp/a.mov")))
    XCTAssertFalse(ClipPasteService.canCopyAsAIImage(capture(.gif, name: "a.gif", path: "/tmp/a.gif")))
  }

  // ------------------------------------------------------------
  // Markdown
  // ------------------------------------------------------------

  func testMarkdownForScreenshotEmbedsImageAndQuotesRecognizedText() throws {
    let item = capture(.screenshot, name: "Shot [1].png", path: "/tmp/My Shot.png", text: "Total 99\nDue Friday")
    let markdown = try XCTUnwrap(ClipMarkdownExporter.markdown(for: item))
    XCTAssertTrue(markdown.hasPrefix("![Shot (1).png](file:///tmp/My%20Shot.png)"), markdown)
    XCTAssertTrue(markdown.contains("\n\n> Total 99\n> Due Friday"), markdown)
  }

  func testMarkdownForScreenshotWithoutTextIsJustTheImage() throws {
    let markdown = try XCTUnwrap(ClipMarkdownExporter.markdown(for: capture(.screenshot, name: "a.png", path: "/tmp/a.png")))
    XCTAssertEqual(markdown, "![a.png](file:///tmp/a.png)")
  }

  func testMarkdownForVideoCaptureIsALinkNotAnImage() throws {
    let markdown = try XCTUnwrap(ClipMarkdownExporter.markdown(for: capture(.video, name: "demo.mov", path: "/tmp/demo.mov")))
    XCTAssertEqual(markdown, "[demo.mov](file:///tmp/demo.mov)")
  }

  func testMarkdownForCopiedImageUsesGivenURLAndOCR() throws {
    let item = clip(nil, kind: .image, title: "Image", ocr: "gate 12")
    let url = URL(fileURLWithPath: "/tmp/editor-source.png")
    let markdown = try XCTUnwrap(ClipMarkdownExporter.markdown(for: item, imageURL: url))
    XCTAssertEqual(markdown, "![Image](file:///tmp/editor-source.png)\n\n> gate 12")
  }

  func testMarkdownForImageWithoutFileFallsBackToOCRQuote() throws {
    let withText = try XCTUnwrap(ClipMarkdownExporter.markdown(for: clip(nil, kind: .image, ocr: "only text")))
    XCTAssertEqual(withText, "> only text")
    XCTAssertNil(ClipMarkdownExporter.markdown(for: clip(nil, kind: .image)))
  }

  func testMarkdownForCodeUsesFenceAndEscapesInnerFences() throws {
    let simple = try XCTUnwrap(ClipMarkdownExporter.markdown(for: clip("let a = 1", kind: .code)))
    XCTAssertEqual(simple, "```\nlet a = 1\n```")
    let nested = try XCTUnwrap(ClipMarkdownExporter.markdown(for: clip("```swift\nx\n```", kind: .code)))
    XCTAssertTrue(nested.hasPrefix("~~~~\n"))
    XCTAssertTrue(nested.hasSuffix("\n~~~~"))
  }

  func testMarkdownForLinkColorFileAndText() throws {
    XCTAssertEqual(ClipMarkdownExporter.markdown(for: clip("https://a.com", kind: .link)), "<https://a.com>")
    XCTAssertEqual(
      ClipMarkdownExporter.markdown(for: clip("https://a.com", kind: .link, title: "A Site")),
      "[A Site](https://a.com)"
    )
    XCTAssertEqual(ClipMarkdownExporter.markdown(for: clip("#7B5CFF", kind: .color)), "`#7B5CFF`")
    XCTAssertEqual(ClipMarkdownExporter.markdown(for: clip("  hello  ", kind: .text)), "hello")
    let files = try XCTUnwrap(ClipMarkdownExporter.markdown(for: clip(nil, kind: .file, files: ["/tmp/a b.pdf", "/tmp/c.txt"])))
    XCTAssertEqual(files, "- [a b.pdf](file:///tmp/a%20b.pdf)\n- [c.txt](file:///tmp/c.txt)")
    XCTAssertNil(ClipMarkdownExporter.markdown(for: clip("   ", kind: .text)))
  }

  func testRecognizedTextIsClipped() throws {
    let long = String(repeating: "x", count: ClipMarkdownExporter.maxRecognizedTextLength + 500)
    let markdown = try XCTUnwrap(ClipMarkdownExporter.markdown(for: capture(.screenshot, name: "a.png", path: "/tmp/a.png", text: long)))
    XCTAssertTrue(markdown.hasSuffix("…"))
    XCTAssertLessThan(markdown.count, long.count)
  }

  func testMarkdownMenuAvailability() {
    XCTAssertFalse(ClipItemContextMenu.offersMarkdown(clip("hello", kind: .text)))
    XCTAssertFalse(ClipItemContextMenu.offersMarkdown(clip("hello", kind: .richText)))
    XCTAssertTrue(ClipItemContextMenu.offersMarkdown(clip("x", kind: .code)))
    XCTAssertTrue(ClipItemContextMenu.offersMarkdown(clip(nil, kind: .image)))
    XCTAssertTrue(ClipItemContextMenu.offersMarkdown(capture(.screenshot, name: "a.png", path: "/tmp/a.png")))
  }
}
