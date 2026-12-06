//
//  VideoFrameInsetTests.swift
//  RockshotTests
//
//  Verifies VideoEditorFrameInsetHelper edge color sampling, inward inset geometry,
//  backward-compatible session persistence, undo/redo, and ZoomCompositor WYSIWYG rendering.
//

import AVFoundation
import CoreImage
import CoreVideo
import SwiftUI
import XCTest
@testable import Rockshot

private struct VideoRectRecorderLayer: VideoEditorStudioLayer {
  let onComposite: @Sendable (CGRect, CGRect) -> Void

  var space: VideoEditorStudioLayerSpace { .canvas }
  var isActive: Bool { true }

  func composite(onto image: CIImage, context: VideoEditorStudioLayerContext) -> CIImage {
    onComposite(context.extent, context.videoRect)
    return image
  }
}

private final class LockedBox<T>: @unchecked Sendable {
  private let lock = NSLock()
  var value: T
  init(_ value: T) { self.value = value }
  func update(_ transform: (inout T) -> Void) {
    lock.lock()
    defer { lock.unlock() }
    transform(&value)
  }
}

@MainActor
final class VideoFrameInsetTests: XCTestCase {
  private var tempDirectory: URL!

  override func setUp() async throws {
    try await super.setUp()
    tempDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotTests_VideoFrameInset_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
  }

  override func tearDown() async throws {
    if let tempDirectory {
      try? FileManager.default.removeItem(at: tempDirectory)
    }
    try await super.tearDown()
  }

  // MARK: - Helper Geometry & Sampling

  func testInsetLayoutPreservesAspectRatioAndClampsSafely() {
    let cardRect = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let sourceSize = CGSize(width: 1920, height: 1080)

    let zeroLayout = VideoEditorFrameInsetHelper.layout(cardRect: cardRect, sourceSize: sourceSize, inset: 0)
    XCTAssertEqual(zeroLayout.clampedInset, 0)
    XCTAssertEqual(zeroLayout.videoContentRect, cardRect)

    let insetLayout = VideoEditorFrameInsetHelper.layout(cardRect: cardRect, sourceSize: sourceSize, inset: 40)
    XCTAssertEqual(insetLayout.clampedInset, 40, accuracy: 0.01)
    XCTAssertEqual(insetLayout.videoContentRect.height, 1000, accuracy: 0.01)
    XCTAssertEqual(
      insetLayout.videoContentRect.width / insetLayout.videoContentRect.height,
      16.0 / 9.0,
      accuracy: 0.001
    )
    XCTAssertEqual(insetLayout.videoContentRect.midX, cardRect.midX, accuracy: 0.01)
    XCTAssertEqual(insetLayout.videoContentRect.midY, cardRect.midY, accuracy: 0.01)

    let smallCard = CGRect(x: 0, y: 0, width: 100, height: 100)
    let clampedLayout = VideoEditorFrameInsetHelper.layout(cardRect: smallCard, sourceSize: smallCard.size, inset: 120)
    XCTAssertEqual(clampedLayout.clampedInset, 45, accuracy: 0.01)
    XCTAssertGreaterThanOrEqual(clampedLayout.videoContentRect.width, 10)
    XCTAssertGreaterThanOrEqual(clampedLayout.videoContentRect.height, 10)
  }

  func testDominantEdgeColorSamplesPerimeterOverCenterOnCGImageAndPixelBuffer() throws {
    let image = try makeBorderedCGImage(
      size: CGSize(width: 120, height: 80),
      borderColor: CGColor(srgbRed: 0.1, green: 0.85, blue: 0.25, alpha: 1),
      centerColor: CGColor(srgbRed: 0.9, green: 0.1, blue: 0.1, alpha: 1),
      borderWidth: 16
    )

    let cgSample = try XCTUnwrap(VideoEditorFrameInsetHelper.dominantEdgeColor(cgImage: image))
    XCTAssertGreaterThan(cgSample.green, 0.75)
    XCTAssertLessThan(cgSample.red, 0.25)

    let pixelBuffer = try makeBorderedPixelBuffer(
      width: 120,
      height: 80,
      borderBGRA: (30, 220, 25, 255),
      centerBGRA: (25, 25, 230, 255),
      borderWidth: 20
    )

    let fullSample = try XCTUnwrap(VideoEditorFrameInsetHelper.dominantEdgeColor(pixelBuffer: pixelBuffer))
    XCTAssertGreaterThan(fullSample.green, 0.75)
    XCTAssertLessThan(fullSample.red, 0.25)

    // Zoomed crop inside the center box should sample red instead of green.
    let centerCrop = CGRect(x: 35, y: 25, width: 50, height: 30)
    let zoomedSample = try XCTUnwrap(
      VideoEditorFrameInsetHelper.dominantEdgeColor(pixelBuffer: pixelBuffer, cropRect: centerCrop)
    )
    XCTAssertGreaterThan(zoomedSample.red, 0.75)
    XCTAssertLessThan(zoomedSample.green, 0.25)
  }

  // MARK: - Persistence & Undo

  func testSessionPersistenceRoundTripsInsetAndDecodesLegacyV1JSON() throws {
    let sourceURL = tempDirectory.appendingPathComponent("source.mov")
    FileManager.default.createFile(atPath: sourceURL.path, contents: Data())

    let session = VideoEditorSessionData(
      sourceSnapshotURL: sourceURL,
      backgroundStyle: .gradient(.aurora),
      backgroundPadding: 40,
      backgroundInset: 36,
      backgroundShadowIntensity: 0.5,
      backgroundCornerRadius: 16,
      backgroundOuterCornerRadius: 28,
      backgroundFrameStyle: .glass
    )

    let encoded = try JSONEncoder().encode(PersistedVideoEditorEditState(sessionData: session))
    let decoded = try JSONDecoder().decode(PersistedVideoEditorEditState.self, from: encoded)
    let restored = decoded.sessionData(sourceSnapshotURL: sourceURL, recordingMetadata: nil)

    XCTAssertEqual(restored.backgroundInset, 36)
    XCTAssertEqual(restored.backgroundOuterCornerRadius, 28)
    XCTAssertEqual(restored.backgroundFrameStyle, .glass)

    // Strip Round-2 fields to simulate an older schema v1 manifest.
    var rawObject = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    rawObject.removeValue(forKey: "backgroundInset")
    rawObject.removeValue(forKey: "backgroundOuterCornerRadius")
    rawObject.removeValue(forKey: "backgroundFrameStyle")
    let legacyData = try JSONSerialization.data(withJSONObject: rawObject)
    let legacyDecoded = try JSONDecoder().decode(PersistedVideoEditorEditState.self, from: legacyData)
    let legacyRestored = legacyDecoded.sessionData(sourceSnapshotURL: sourceURL, recordingMetadata: nil)

    XCTAssertEqual(legacyRestored.backgroundInset, 0)
    XCTAssertNil(legacyRestored.backgroundOuterCornerRadius)
    XCTAssertEqual(legacyRestored.backgroundFrameStyle, .none)
  }

  func testStateFrameSettingsUndoRedoAndConcentricOuterCorners() async throws {
    let movie = try await StudioCompositorFixture.solidMovie(color: .blue, size: CGSize(width: 128, height: 128), in: tempDirectory)
    let state = VideoEditorState(url: movie)
    defer { state.cancelPendingPerformanceWork() }

    XCTAssertEqual(state.backgroundInset, 0)
    XCTAssertEqual(state.backgroundFrameStyle, .none)
    XCTAssertEqual(state.resolvedOuterCornerRadius, 0)

    var updated = state.frameSettings
    updated.style = .gradient(.ocean)
    updated.padding = 40
    updated.inset = 48
    updated.cornerRadius = 16
    updated.frameStyle = .glass
    state.setFrameSettings(updated)

    XCTAssertEqual(state.backgroundInset, 48)
    XCTAssertEqual(state.backgroundFrameStyle, .glass)
    XCTAssertEqual(state.resolvedOuterCornerRadius, 36) // 16 + 40 * 0.5

    state.undo()
    XCTAssertEqual(state.backgroundInset, 0)
    XCTAssertEqual(state.backgroundFrameStyle, .none)

    state.redo()
    XCTAssertEqual(state.backgroundInset, 48)
    XCTAssertEqual(state.backgroundFrameStyle, .glass)
  }

  func testSingleInsetAndFrameStyleEditMarksHasUnsavedChanges() async throws {
    let movie = try await StudioCompositorFixture.solidMovie(color: .blue, size: CGSize(width: 128, height: 128), in: tempDirectory)
    let state = VideoEditorState(url: movie)
    defer { state.cancelPendingPerformanceWork() }

    XCTAssertFalse(state.hasUnsavedChanges)

    state.backgroundInset = 24
    try await Task.sleep(nanoseconds: 50_000_000)
    XCTAssertTrue(state.hasUnsavedChanges, "A single backgroundInset edit must mark hasUnsavedChanges")

    state.markAsSaved()
    XCTAssertFalse(state.hasUnsavedChanges)

    state.backgroundFrameStyle = .hairline
    try await Task.sleep(nanoseconds: 50_000_000)
    XCTAssertTrue(state.hasUnsavedChanges, "A single backgroundFrameStyle edit must mark hasUnsavedChanges")
  }

  // MARK: - Compositor End-to-End Parity

  func testZoomCompositorRendersInsetMatteAndMapsCanvasVideoRectToInnerContent() async throws {
    let size = CGSize(width: 160, height: 160)
    let borderedMovie = try await makeBorderedMovie(
      size: size,
      borderBGRA: (0, 255, 0, 255),
      centerBGRA: (0, 0, 255, 255),
      borderWidth: 24,
      in: tempDirectory
    )

    let composition = AVMutableComposition()
    let screenTrackID = try await StudioCompositorFixture.insertVideo(from: borderedMovie, into: composition)

    let captured = LockedBox<(extent: CGRect, videoRect: CGRect)?>(nil)
    let probeLayer = VideoRectRecorderLayer { extent, videoRect in
      captured.update { $0 = (extent, videoRect) }
    }

    let padding: CGFloat = 32
    let inset: CGFloat = 24
    let compositor = ZoomCompositor(
      zooms: [],
      renderSize: size,
      backgroundStyle: .solidColor(Color(.sRGB, red: 0, green: 0, blue: 1, opacity: 1)),
      backgroundPadding: padding,
      backgroundInset: inset,
      shadowIntensity: 0.5,
      cornerRadius: 12,
      outerCornerRadius: 24,
      frameStyle: .glass,
      studioRecipe: VideoEditorStudioRecipe(layers: [probeLayer])
    )
    let videoComposition = try await compositor.createVideoComposition(
      for: composition,
      timeRange: CMTimeRange(start: .zero, duration: composition.duration),
      screenTrackID: screenTrackID
    )
    videoComposition.renderSize = compositor.paddedRenderSize

    // Outer corner at (2, 2) is clipped by outerCornerRadius = 24 -> black/transparent
    let clippedCornerPixel = try await StudioCompositorFixture.firstPixel(
      of: composition,
      videoComposition: videoComposition,
      at: CGPoint(x: 2, y: 2)
    )
    XCTAssertLessThan(clippedCornerPixel.b, 30, "Expected outer corner clipped, got \(clippedCornerPixel)")

    // Outer backdrop region (outside card, inside outer corner): pure sRGB blue
    let backdropPixel = try await StudioCompositorFixture.firstPixel(
      of: composition,
      videoComposition: videoComposition,
      at: CGPoint(x: 20, y: 20)
    )
    XCTAssertTrue(backdropPixel.isDominantly(.blue), "Expected blue backdrop, got \(backdropPixel)")

    // Inset matte region (inside card at padding + 10, outside shrunk inner video): green (edge color)
    let mattePixel = try await StudioCompositorFixture.firstPixel(
      of: composition,
      videoComposition: videoComposition,
      at: CGPoint(x: padding + 10, y: padding + 10)
    )
    XCTAssertTrue(mattePixel.isDominantly(.green), "Expected green inset matte, got \(mattePixel)")

    // Center of inner videoContentRect: red
    let centerPixel = try await StudioCompositorFixture.firstPixel(
      of: composition,
      videoComposition: videoComposition,
      at: CGPoint(x: compositor.paddedRenderSize.width / 2, y: compositor.paddedRenderSize.height / 2)
    )
    XCTAssertTrue(centerPixel.isDominantly(.red), "Expected red inner video center, got \(centerPixel)")

    let recorded = try XCTUnwrap(captured.value)
    XCTAssertEqual(recorded.extent.size, compositor.paddedRenderSize)
    XCTAssertEqual(recorded.videoRect.minX, padding + inset, accuracy: 0.5)
    XCTAssertEqual(recorded.videoRect.minY, padding + inset, accuracy: 0.5)
    XCTAssertEqual(recorded.videoRect.width, size.width - inset * 2, accuracy: 0.5)
    XCTAssertEqual(recorded.videoRect.height, size.height - inset * 2, accuracy: 0.5)
  }

  // MARK: - Fixtures

  private func makeBorderedCGImage(
    size: CGSize,
    borderColor: CGColor,
    centerColor: CGColor,
    borderWidth: CGFloat
  ) throws -> CGImage {
    let w = Int(size.width)
    let h = Int(size.height)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let ctx = try XCTUnwrap(CGContext(
      data: nil,
      width: w,
      height: h,
      bitsPerComponent: 8,
      bytesPerRow: w * 4,
      space: space,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ))
    ctx.setFillColor(borderColor)
    ctx.fill(CGRect(origin: .zero, size: size))
    ctx.setFillColor(centerColor)
    ctx.fill(CGRect(origin: .zero, size: size).insetBy(dx: borderWidth, dy: borderWidth))
    return try XCTUnwrap(ctx.makeImage())
  }

  private func makeBorderedPixelBuffer(
    width: Int,
    height: Int,
    borderBGRA: (UInt8, UInt8, UInt8, UInt8),
    centerBGRA: (UInt8, UInt8, UInt8, UInt8),
    borderWidth: Int
  ) throws -> CVPixelBuffer {
    var buffer: CVPixelBuffer?
    let attrs: [CFString: Any] = [
      kCVPixelBufferCGImageCompatibilityKey: true,
      kCVPixelBufferCGBitmapContextCompatibilityKey: true,
    ]
    CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &buffer)
    let pb = try XCTUnwrap(buffer)
    CVPixelBufferLockBaseAddress(pb, [])
    defer { CVPixelBufferUnlockBaseAddress(pb, []) }
    let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb)).assumingMemoryBound(to: UInt8.self)
    let rowBytes = CVPixelBufferGetBytesPerRow(pb)
    for y in 0 ..< height {
      for x in 0 ..< width {
        let isBorder = x < borderWidth || x >= width - borderWidth || y < borderWidth || y >= height - borderWidth
        let c = isBorder ? borderBGRA : centerBGRA
        let p = base + y * rowBytes + x * 4
        p[0] = c.0; p[1] = c.1; p[2] = c.2; p[3] = c.3
      }
    }
    return pb
  }

  private func makeBorderedMovie(
    size: CGSize,
    borderBGRA: (UInt8, UInt8, UInt8, UInt8),
    centerBGRA: (UInt8, UInt8, UInt8, UInt8),
    borderWidth: Int,
    in directory: URL
  ) async throws -> URL {
    let url = directory.appendingPathComponent("bordered-\(UUID().uuidString).mov")
    let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: Int(size.width),
      AVVideoHeightKey: Int(size.height),
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
      kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
      kCVPixelBufferWidthKey as String: Int(size.width),
      kCVPixelBufferHeightKey as String: Int(size.height),
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)

    let w = Int(size.width)
    let h = Int(size.height)
    for frame in 0 ..< 10 {
      while !input.isReadyForMoreMediaData {
        try await Task.sleep(nanoseconds: 2_000_000)
      }
      let pool = try XCTUnwrap(adaptor.pixelBufferPool)
      var buffer: CVPixelBuffer?
      CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
      let pb = try XCTUnwrap(buffer)
      CVPixelBufferLockBaseAddress(pb, [])
      let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(pb)).assumingMemoryBound(to: UInt8.self)
      let rowBytes = CVPixelBufferGetBytesPerRow(pb)
      for y in 0 ..< h {
        for x in 0 ..< w {
          let isBorder = x < borderWidth || x >= w - borderWidth || y < borderWidth || y >= h - borderWidth
          let c = isBorder ? borderBGRA : centerBGRA
          let p = base + y * rowBytes + x * 4
          p[0] = c.0; p[1] = c.1; p[2] = c.2; p[3] = c.3
        }
      }
      CVPixelBufferUnlockBaseAddress(pb, [])
      adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
    }
    input.markAsFinished()
    await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    return url
  }
}
