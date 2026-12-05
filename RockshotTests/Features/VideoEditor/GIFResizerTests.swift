//
//  GIFResizerTests.swift
//  RockshotTests
//
//  Unit tests for resizing animated GIFs off the main actor.
//

import CoreMedia
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Rockshot

@MainActor
final class GIFResizerTests: XCTestCase {

  private var directory: URL!

  override func setUpWithError() throws {
    try super.setUpWithError()
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("GIFResizerTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: directory)
    directory = nil
    try super.tearDownWithError()
  }

  func testResize_preservesFramesDelaysAndLoopCount() async throws {
    let delays = [0.1, 0.2, 0.3]
    let sourceURL = try makeGIF(size: CGSize(width: 80, height: 40), delays: delays, loopCount: 2)
    let outputURL = directory.appendingPathComponent("out/resized.gif")

    try await GIFResizer.resize(
      sourceURL: sourceURL,
      targetSize: CGSize(width: 40, height: 20),
      outputURL: outputURL
    ) { _ in }

    let source = try XCTUnwrap(CGImageSourceCreateWithURL(outputURL as CFURL, nil))
    XCTAssertEqual(CGImageSourceGetCount(source), delays.count)

    let firstFrame = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
    XCTAssertEqual(firstFrame.width, 40)
    XCTAssertEqual(firstFrame.height, 20)

    for (index, expectedDelay) in delays.enumerated() {
      let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
      let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
      let delay = try XCTUnwrap(gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
      XCTAssertEqual(delay, expectedDelay, accuracy: 0.001)
    }

    let fileProperties = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
    let gif = fileProperties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
    XCTAssertEqual(gif?[kCGImagePropertyGIFLoopCount] as? Int, 2)
  }

  func testResize_runsFrameWorkOffTheMainThread() async throws {
    let sourceURL = try makeGIF(size: CGSize(width: 20, height: 20), delays: [0.1, 0.1], loopCount: 0)
    let progressThreads = ProgressRecorder()

    try await GIFResizer.resize(
      sourceURL: sourceURL,
      targetSize: CGSize(width: 10, height: 10),
      outputURL: directory.appendingPathComponent("resized.gif")
    ) { progress in
      progressThreads.record(progress: progress, isMainThread: Thread.isMainThread)
    }

    let samples = progressThreads.samples
    XCTAssertFalse(samples.isEmpty)
    XCTAssertTrue(samples.allSatisfy { !$0.isMainThread })
    XCTAssertEqual(samples.last?.progress, 1.0)
  }

  func testResize_missingSourceThrows() async {
    do {
      try await GIFResizer.resize(
        sourceURL: directory.appendingPathComponent("missing.gif"),
        targetSize: CGSize(width: 10, height: 10),
        outputURL: directory.appendingPathComponent("resized.gif")
      ) { _ in }
      XCTFail("Expected cannotReadSource")
    } catch {
      XCTAssertEqual(error as? GIFResizeError, .cannotReadSource)
    }
  }

  func testGIFFrameTimeline_exportPlanTrimsSplitsAndDeletesSegments() {
    // 10 frames × 0.2s = 2.0s total
    let slices = (0..<10).map { idx in
      GIFFrameSlice(
        index: idx,
        startTime: Double(idx) * 0.2,
        endTime: Double(idx + 1) * 0.2,
        delay: 0.2
      )
    }
    let firstHalf = TimelineClip(
      source: .primary,
      sourceDuration: 2.0,
      sourceStart: 0.2,
      sourceEnd: 0.8,
      slotStart: 0.0,
      slotEnd: 0.8
    )
    let secondHalf = TimelineClip(
      source: .primary,
      sourceDuration: 2.0,
      sourceStart: 1.4,
      sourceEnd: 1.8,
      slotStart: 1.4,
      slotEnd: 2.0
    )

    let plan = GIFFrameTimeline.exportPlan(slices: slices, clips: [firstHalf, secondHalf])
    // firstHalf keeps frames 1, 2, 3 (0.2..0.8 = 0.6s)
    // secondHalf keeps frames 7, 8 (1.4..1.8 = 0.4s)
    XCTAssertEqual(plan.map(\.sourceIndex), [1, 2, 3, 7, 8])
    let plannedDuration = plan.reduce(0.0) { $0 + $1.delay }
    XCTAssertEqual(plannedDuration, 1.0, accuracy: 0.001)
  }

  func testGIFFrameTimeline_exportEditedGIFAndStateSplitDelete() async throws {
    // 20 frames × 0.1s = 2.0s total
    let delays = Array(repeating: 0.1, count: 20)
    let sourceURL = try makeGIF(size: CGSize(width: 60, height: 40), delays: delays, loopCount: 0)
    let state = VideoEditorState(url: sourceURL)
    await state.loadMetadata()

    XCTAssertTrue(state.isGIF)
    XCTAssertEqual(state.clips.count, 1)
    XCTAssertEqual(CMTimeGetSeconds(state.timelineDuration), 2.0, accuracy: 0.05)

    // Split at 1.0s into two 1.0s clips, then split second clip at 1.5s and delete middle clip (1.0..1.5)
    state.seek(to: CMTime(seconds: 1.0, preferredTimescale: 600))
    XCTAssertTrue(state.canSplitAtPlayhead)
    let split1 = state.splitClip(atTimeline: 1.0)
    XCTAssertNotNil(split1)
    XCTAssertEqual(state.clips.count, 2)

    let split2 = state.splitClip(atTimeline: 1.5)
    XCTAssertNotNil(split2)
    XCTAssertEqual(state.clips.count, 3)

    let middleID = try XCTUnwrap(split2?.first)
    state.removeClip(id: middleID)
    XCTAssertEqual(state.clips.count, 2)
    XCTAssertTrue(state.hasUnsavedChanges)

    let outURL = directory.appendingPathComponent("edited.gif")
    try await GIFFrameTimeline.exportEditedGIF(
      sourceURL: sourceURL,
      clips: state.clips,
      targetSize: CGSize(width: 60, height: 40),
      outputURL: outURL
    ) { _ in }

    let edited = try XCTUnwrap(GIFFrameTimeline.load(url: outURL))
    XCTAssertEqual(edited.slices.count, 15)
    XCTAssertEqual(edited.totalDuration, 1.5, accuracy: 0.15)
  }

  func testGIFFrameTimeline_compressionPresetScalesAndTracksStateChanges() async throws {
    let delays = Array(repeating: 0.1, count: 10)
    let sourceURL = try makeGIF(size: CGSize(width: 800, height: 400), delays: delays, loopCount: 0)
    let state = VideoEditorState(url: sourceURL)
    await state.loadMetadata()
    state.recalculateEstimatedFileSize(immediate: true)
    try await Task.sleep(nanoseconds: 150_000_000)

    XCTAssertFalse(state.hasUnsavedChanges)
    XCTAssertFalse(state.hasSizeImpactingChanges)
    let baselineEstimate = state.estimatedFileSize
    XCTAssertGreaterThan(baselineEstimate, 0)
    XCTAssertGreaterThan(state.sourceFileSize, 0)

    var settings = state.exportSettings
    settings.gifQualityPreset = .compact
    state.updateExportSettings(settings)
    state.recalculateEstimatedFileSize(immediate: true)
    try await Task.sleep(nanoseconds: 150_000_000)

    XCTAssertTrue(state.hasUnsavedChanges)
    XCTAssertTrue(state.hasSizeImpactingChanges)
    XCTAssertTrue(state.hasGIFClipOrCompressionChanges)
    XCTAssertLessThan(state.estimatedFileSize, baselineEstimate)

    let outURL = directory.appendingPathComponent("compressed.gif")
    try await GIFFrameTimeline.exportEditedGIF(
      sourceURL: sourceURL,
      clips: state.clips,
      targetSize: state.exportSettings.exportSize(from: state.naturalSize),
      qualityPreset: state.exportSettings.gifQualityPreset,
      outputURL: outURL
    ) { _ in }

    let edited = try XCTUnwrap(GIFFrameTimeline.load(url: outURL))
    XCTAssertLessThanOrEqual(edited.naturalSize.width, GIFQualityPreset.compact.maxWidth)
    XCTAssertEqual(edited.totalDuration, 1.0, accuracy: 0.15)
  }

  // MARK: - Helpers

  private func makeGIF(size: CGSize, delays: [Double], loopCount: Int) throws -> URL {
    let url = directory.appendingPathComponent("source-\(UUID().uuidString).gif")
    let destination = try XCTUnwrap(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, delays.count, nil)
    )
    CGImageDestinationSetProperties(destination, [
      kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: loopCount],
    ] as CFDictionary)

    for (index, delay) in delays.enumerated() {
      let context = try XCTUnwrap(CGContext(
        data: nil,
        width: Int(size.width),
        height: Int(size.height),
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ))
      let r = CGFloat((index * 47 + 15) % 256) / 255.0
      let g = CGFloat((index * 97 + 40) % 256) / 255.0
      let b = CGFloat((index * 151 + 80) % 256) / 255.0
      context.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 1))
      context.fill(CGRect(origin: .zero, size: size))
      let image = try XCTUnwrap(context.makeImage())
      CGImageDestinationAddImage(destination, image, [
        kCGImagePropertyGIFDictionary: [
          kCGImagePropertyGIFDelayTime: delay,
          kCGImagePropertyGIFUnclampedDelayTime: delay,
        ],
      ] as CFDictionary)
    }
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return url
  }
}

private nonisolated final class ProgressRecorder: @unchecked Sendable {
  struct Sample {
    let progress: Double
    let isMainThread: Bool
  }

  private let lock = NSLock()
  private var _samples: [Sample] = []

  var samples: [Sample] {
    lock.withLock { _samples }
  }

  func record(progress: Double, isMainThread: Bool) {
    lock.withLock { _samples.append(Sample(progress: progress, isMainThread: isMainThread)) }
  }
}
