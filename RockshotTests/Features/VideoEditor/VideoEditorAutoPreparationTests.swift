//
//  VideoEditorAutoPreparationTests.swift
//  RockshotTests
//
/**
 * [INPUT]: depends on VideoEditorAutoPreparationPreferences, VideoEditorState, VideoEditorActivityFixture, RecordingMetadataStore, CaptionSegment, VideoEditorCaptionResolver, and XCTest
 * [OUTPUT]: provides VideoEditorAutoPreparationTests verifying auto-zoom/auto-caption preferences, idempotency, background caption generation, Undo, and bilingual rendering
 * [POS]: unit test suite inside RockshotTests/Features/VideoEditor
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AVFoundation
import CoreGraphics
import XCTest
@testable import Rockshot

@MainActor
final class VideoEditorAutoPreparationTests: XCTestCase {
  private var suiteName: String!
  private var defaults: UserDefaults!
  private var tempDir: URL!
  private var retained: [AnyObject] = []

  override func setUpWithError() throws {
    suiteName = "VideoEditorAutoPreparationTests.\(UUID().uuidString)"
    defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    retained = []
    if let suiteName {
      defaults?.removePersistentDomain(forName: suiteName)
    }
    if let tempDir {
      try? FileManager.default.removeItem(at: tempDir)
    }
  }

  func testAutoPreparationPreferencesDefaultToEnabledAndBalanced() {
    XCTAssertTrue(VideoEditorAutoPreparationPreferences.isAutoZoomEnabled(defaults: defaults))
    XCTAssertEqual(VideoEditorAutoPreparationPreferences.autoZoomStyle(defaults: defaults), .balanced)
    XCTAssertTrue(VideoEditorAutoPreparationPreferences.isAutoCaptionsEnabled(defaults: defaults))

    VideoEditorAutoPreparationPreferences.setAutoZoomEnabled(false, defaults: defaults)
    VideoEditorAutoPreparationPreferences.setAutoZoomStyle(.dynamic, defaults: defaults)
    VideoEditorAutoPreparationPreferences.setAutoCaptionsEnabled(false, defaults: defaults)

    XCTAssertFalse(VideoEditorAutoPreparationPreferences.isAutoZoomEnabled(defaults: defaults))
    XCTAssertEqual(VideoEditorAutoPreparationPreferences.autoZoomStyle(defaults: defaults), .dynamic)
    XCTAssertFalse(VideoEditorAutoPreparationPreferences.isAutoCaptionsEnabled(defaults: defaults))
  }

  func testBilingualCaptionDisplayModesRenderAndExportProperly() {
    var seg = CaptionSegment(sourceRange: 1.0 ... 3.0, text: "Hello Rockshot")
    seg.translatedText = "你好 Rockshot"

    XCTAssertEqual(seg.renderedText(for: .original), "Hello Rockshot")
    XCTAssertEqual(seg.renderedText(for: .bilingual), "Hello Rockshot\n你好 Rockshot")
    XCTAssertEqual(seg.renderedText(for: .translation), "你好 Rockshot")

    let clips = [TimelineClip(source: .primary, sourceDuration: 5.0)]
    let cues = VideoEditorCaptionResolver.outputCues(
      segments: [seg],
      playbackPlacements: TimelineSequence.playableLayout(clips),
      sequenceMap: TimelineSequenceMap(clips: clips, speedSegments: []),
      displayMode: .bilingual
    )
    XCTAssertEqual(cues.count, 1)
    XCTAssertEqual(cues.first?.text, "Hello Rockshot\n你好 Rockshot")
  }

  func testFreshRecordingGeneratesAutoZoomAndBackgroundCaptionsWithUndo() async throws {
    let videoURL = try await VideoEditorActivityFixture.makeVideoFile(in: tempDir, duration: 6, audio: true)
    defer { try? RecordingMetadataStore.delete(for: videoURL) }

    let mouseSamples: [RecordedMouseSample] = stride(from: 0.0, through: 6.0, by: 1.0 / 30.0).map { t in
      let point = t < 1.8 ? CGPoint(x: 0.15, y: 0.2) : CGPoint(x: 0.32, y: 0.42)
      return RecordedMouseSample(time: t, normalizedX: point.x, normalizedY: point.y, isInsideCapture: true)
    }
    let cursorCapture = RecordingCursorCapture(clicks: [
      RecordedClick(time: 2.0, button: .left, phase: .down, normalizedX: 0.32, normalizedY: 0.42),
      RecordedClick(time: 2.08, button: .left, phase: .up, normalizedX: 0.32, normalizedY: 0.42),
    ])
    let metadata = RecordingMetadata(
      captureSize: CGSize(width: 1920, height: 1080),
      samplesPerSecond: 30,
      mouseSamples: mouseSamples,
      cursorCapture: cursorCapture,
      isCursorBaked: false
    )
    try RecordingMetadataStore.save(metadata, for: videoURL)

    let state = VideoEditorState(url: videoURL)
    retained.append(state)
    await state.loadMetadata()
    XCTAssertTrue(state.canGenerateCaptions)
    XCTAssertNotNil(state.recordingMetadata)

    nonisolated(unsafe) var callCount = 0
    state.runInitialAutoPreparationIfNeeded(defaults: defaults) { _, _, _, _, progress in
      callCount += 1
      progress?(.transcribing(fraction: 0.45))
      return (
        segments: [CaptionSegment(sourceRange: 0.3 ... 1.6, text: "Automatic captions.")],
        unrecognized: 0
      )
    }

    // Calling a second time must be idempotent.
    state.runInitialAutoPreparationIfNeeded(defaults: defaults) { _, _, _, _, _ in
      callCount += 1
      return (segments: [], unrecognized: 0)
    }

    for _ in 0 ..< 120 where state.captions.isEmpty || state.zoomSegments.isEmpty {
      try await Task.sleep(nanoseconds: 25_000_000)
    }

    XCTAssertEqual(callCount, 1)
    XCTAssertFalse(state.isExporting)
    XCTAssertNil(state.backgroundCaptionProgress)
    XCTAssertFalse(state.zoomSegments.isEmpty)
    XCTAssertEqual(state.captions.segments.map(\.text), ["Automatic captions."])
    XCTAssertTrue(state.hasUnsavedChanges)

    // 1-step Undo reverts the most recent automatic edit cleanly.
    let zoomCountAfterAuto = state.zoomSegments.count
    state.undo()
    if state.captions.isEmpty {
      XCTAssertEqual(state.zoomSegments.count, zoomCountAfterAuto)
      state.undo()
      XCTAssertTrue(state.zoomSegments.isEmpty)
    } else {
      XCTAssertTrue(state.zoomSegments.isEmpty)
      state.undo()
      XCTAssertTrue(state.captions.isEmpty)
    }
  }

  func testRestoredSessionSkipsInitialAutoPreparation() async throws {
    let videoURL = try await VideoEditorActivityFixture.makeVideoFile(in: tempDir, duration: 2, audio: true)
    let sessionData = VideoEditorSessionData(sourceSnapshotURL: videoURL, recordingMetadata: nil)
    let state = VideoEditorState(url: videoURL, sessionData: sessionData)
    retained.append(state)
    await state.loadMetadata()
    XCTAssertTrue(state.hasRestoredSessionSnapshot)

    nonisolated(unsafe) var invoked = false
    state.runInitialAutoPreparationIfNeeded(defaults: defaults) { _, _, _, _, _ in
      invoked = true
      return (
        segments: [CaptionSegment(sourceRange: 0 ... 1, text: "Skipped")],
        unrecognized: 0
      )
    }

    try await Task.sleep(nanoseconds: 50_000_000)
    XCTAssertFalse(invoked)
    XCTAssertTrue(state.captions.isEmpty)
  }
}
