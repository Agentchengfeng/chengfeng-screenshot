//
//  WebDAVAndInstantReplayTests.swift
//  RockshotTests
//

import XCTest
@testable import Rockshot

final class WebDAVAndInstantReplayTests: XCTestCase {
  func testWebDAVDirectoryNormalizationAndPublicURLResolution() {
    XCTAssertEqual(WebDAVCloudProvider.normalizeDirectory("///rockshot/screens/"), "rockshot/screens")
    XCTAssertEqual(WebDAVCloudProvider.normalizeDirectory("   "), "rockshot")

    let config = CloudConfiguration(
      providerType: .webDAV,
      bucket: "/rockshot",
      region: "",
      endpoint: "https://nas.example.com:5006/dav",
      customDomain: "https://cdn.example.com",
      expireTime: .permanent
    )
    XCTAssertTrue(config.isValid)

    let provider = WebDAVCloudProvider(config: config, username: "joe", password: "secret")
    XCTAssertEqual(
      provider.targetURL(for: "rockshot/2026_demo.png").absoluteString,
      "https://nas.example.com:5006/dav/rockshot/2026_demo.png"
    )
    XCTAssertEqual(
      provider.generatePublicURL(for: "rockshot/2026_demo.png").absoluteString,
      "https://cdn.example.com/rockshot/2026_demo.png"
    )
  }

  func testInstantReplayRingBufferDropsNonKeyPrefixAndEvictsByGOP() {
    let buffer = InstantReplayRingBuffer(maxDurationSeconds: 4.0, maxByteBudget: 50 * 1024 * 1024)

    // 首帧非关键帧应被丢弃
    buffer.append(.init(sampleBuffer: nil, ptsSeconds: 0.0, byteSize: 100, isKeyFrame: false))
    XCTAssertTrue(buffer.snapshot().isEmpty)

    // 写入 4 个 GOP（每 2 秒一个关键帧）
    for second in 0...8 {
      buffer.append(.init(
        sampleBuffer: nil,
        ptsSeconds: Double(second),
        byteSize: 1000,
        isKeyFrame: second % 2 == 0
      ))
    }

    let snap = buffer.snapshot()
    XCTAssertFalse(snap.isEmpty)
    XCTAssertTrue(snap.first?.isKeyFrame == true)
    XCTAssertLessThanOrEqual(buffer.bufferedDurationSeconds, 6.0)

    buffer.clear()
    XCTAssertTrue(buffer.snapshot().isEmpty)
    XCTAssertEqual(buffer.bufferedByteCount, 0)
  }

  func testInstantReplayScaledDimensionsPreserveEvenAlignment() {
    let scaled = InstantReplayService.scaledDimensions(width: 3024, height: 1964, maxLongEdge: 1920)
    XCTAssertEqual(scaled.width % 2, 0)
    XCTAssertEqual(scaled.height % 2, 0)
    XCTAssertLessThanOrEqual(max(scaled.width, scaled.height), 1920)
  }

  func testStripSubtitleMarkupRemovesTimestampsAndIndices() {
    let srt = """
    1
    00:00:01,000 --> 00:00:03,000
    Hello Rockshot

    2
    00:00:04,000 --> 00:00:06,500
    Instant Replay works
    """
    XCTAssertEqual(ClipOCRIndexer.stripSubtitleMarkup(srt), "Hello Rockshot\nInstant Replay works")
  }
}
