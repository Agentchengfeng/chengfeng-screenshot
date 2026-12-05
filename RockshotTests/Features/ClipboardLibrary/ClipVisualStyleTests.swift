//
//  ClipVisualStyleTests.swift
//  RockshotTests
//
//  [INPUT]: ClipVisualStyle 与 ClipFeedItem
//  [OUTPUT]: 卡片头部类型名、图片尺寸与说明文字的回归测试
//  [POS]: 剪贴板面板界面层的纯函数测试，不渲染视图。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import XCTest
@testable import Rockshot

@MainActor
final class ClipVisualStyleTests: XCTestCase {
  private func clip(kind: ClipKind, width: Int? = nil, height: Int? = nil, bytes: Int64 = 0) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: kind, title: "x", plainText: nil, ocrText: nil, contentHash: UUID().uuidString,
      sourceAppBundleID: nil, sourceAppName: nil, createdAt: Date(), lastUsedAt: Date(), useCount: 0,
      isFavorite: false, tagsStorage: "", byteSize: bytes, imageWidth: width, imageHeight: height, filePaths: nil
    ))
  }

  func testImageCaptionJoinsSizeAndBytes() {
    let item = clip(kind: .image, width: 1920, height: 1080, bytes: 2_048_000)
    XCTAssertEqual(ClipVisualStyle.pixelSize(of: item), "1920 × 1080")
    let caption = ClipVisualStyle.imageCaption(of: item)
    XCTAssertTrue(caption.hasPrefix("1920 × 1080 · "), caption)
  }

  func testImageCaptionSkipsMissingParts() {
    XCTAssertEqual(ClipVisualStyle.imageCaption(of: clip(kind: .image)), "")
    XCTAssertEqual(ClipVisualStyle.imageCaption(of: clip(kind: .image, width: 10, height: 20)), "10 × 20")
  }

  func testTypeTitleMatchesSidebarCategory() {
    XCTAssertEqual(ClipVisualStyle.typeTitle(for: clip(kind: .richText)), ClipVisualStyle.title(for: .text))
    XCTAssertEqual(ClipVisualStyle.typeTitle(for: clip(kind: .image)), ClipVisualStyle.title(for: .image))
    XCTAssertTrue(ClipVisualStyle.isImage(clip(kind: .image)))
    XCTAssertFalse(ClipVisualStyle.isImage(clip(kind: .code)))

    let screenshot = ClipFeedItem.capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/a.png", fileName: "a.png",
        captureType: .screenshot, fileSize: 100, capturedAt: Date(),
        width: 100, height: 100, duration: nil, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: nil
    )
    let video = ClipFeedItem.capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/a.mov", fileName: "a.mov",
        captureType: .video, fileSize: 100, capturedAt: Date(),
        width: 100, height: 100, duration: 5, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: nil
    )
    XCTAssertTrue(ClipVisualStyle.isImage(screenshot))
    XCTAssertFalse(ClipVisualStyle.isImage(video))
  }
}

final class ClipImageThumbnailLayoutTests: XCTestCase {
  func testWideAndSquareImagesShowWhole() {
    let box = CGSize(width: 170, height: 80)
    XCTAssertTrue(ClipImageThumbnail.fitsWhole(image: CGSize(width: 1920, height: 1080), in: box))
    XCTAssertTrue(ClipImageThumbnail.fitsWhole(image: CGSize(width: 4000, height: 500), in: box))
  }

  func testTallImagesFillFromTop() {
    let box = CGSize(width: 170, height: 80)
    XCTAssertFalse(ClipImageThumbnail.fitsWhole(image: CGSize(width: 2160, height: 2880), in: box))
    XCTAssertFalse(ClipImageThumbnail.fitsWhole(image: CGSize(width: 1170, height: 2532), in: box))
  }

  func testDegenerateSizesFallBackToWhole() {
    XCTAssertTrue(ClipImageThumbnail.fitsWhole(image: .zero, in: CGSize(width: 10, height: 10)))
  }
}
