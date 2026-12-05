//
//  VideoEditorFileSizeEstimatorTests.swift
//  RockshotTests
//
//  Unit tests for VideoEditorFileSizeEstimator and ExportSettings backward compatibility.
//

import CoreGraphics
import Foundation
import XCTest
@testable import Rockshot

@MainActor
final class VideoEditorFileSizeEstimatorTests: XCTestCase {

  func testVideoEstimate_shrinksOnTrimDownscaleQualityAndMute() {
    let base = VideoEditorFileSizeEstimator.Input(
      isGIF: false,
      sourceFileSize: 10_000_000,
      naturalSize: CGSize(width: 1920, height: 1080),
      sourceDuration: 10.0,
      outputDuration: 10.0,
      exportSettings: ExportSettings(),
      hasBackground: false,
      backgroundPadding: 0
    )

    let baseline = VideoEditorFileSizeEstimator.estimateBytes(base)
    XCTAssertEqual(baseline, 10_000_000)

    let trimmed = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: false,
        sourceFileSize: 10_000_000,
        naturalSize: CGSize(width: 1920, height: 1080),
        sourceDuration: 10.0,
        outputDuration: 5.0,
        exportSettings: ExportSettings(),
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    XCTAssertLessThan(trimmed, baseline)

    var settings = ExportSettings()
    settings.quality = .medium
    settings.dimensionPreset = .percent50
    settings.audioMode = .mute
    let compressed = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: false,
        sourceFileSize: 10_000_000,
        naturalSize: CGSize(width: 1920, height: 1080),
        sourceDuration: 10.0,
        outputDuration: 10.0,
        exportSettings: settings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    XCTAssertLessThan(compressed, trimmed)
  }

  func testVideoToGIFEstimate_respondsToPresetsAndBudgets() {
    var compactSettings = ExportSettings()
    compactSettings.outputFormat = .gif
    compactSettings.gifQualityPreset = .compact

    var wechatSettings = ExportSettings()
    wechatSettings.outputFormat = .gif
    wechatSettings.gifQualityPreset = .wechat

    var highSettings = ExportSettings()
    highSettings.outputFormat = .gif
    highSettings.gifQualityPreset = .high

    let compact = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: false,
        sourceFileSize: 40_000_000,
        naturalSize: CGSize(width: 1920, height: 1080),
        sourceDuration: 30.0,
        outputDuration: 30.0,
        exportSettings: compactSettings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    let wechat = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: false,
        sourceFileSize: 40_000_000,
        naturalSize: CGSize(width: 1920, height: 1080),
        sourceDuration: 30.0,
        outputDuration: 30.0,
        exportSettings: wechatSettings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    let high = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: false,
        sourceFileSize: 40_000_000,
        naturalSize: CGSize(width: 1920, height: 1080),
        sourceDuration: 30.0,
        outputDuration: 30.0,
        exportSettings: highSettings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )

    XCTAssertLessThanOrEqual(compact, Int64(Double(GIFQualityPreset.compact.targetMaxBytes!) * 0.92))
    XCTAssertLessThanOrEqual(wechat, Int64(Double(GIFQualityPreset.wechat.targetMaxBytes!) * 0.92))
    XCTAssertLessThan(compact, high)
    XCTAssertLessThan(wechat, high)
  }

  func testGIFEditEstimate_tracksTrimScaleAndCompression() {
    var settings = ExportSettings()
    let untouched = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: true,
        sourceFileSize: 8_000_000,
        naturalSize: CGSize(width: 1000, height: 600),
        sourceDuration: 10.0,
        outputDuration: 10.0,
        exportSettings: settings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    XCTAssertEqual(untouched, 8_000_000)

    settings.dimensionPreset = .percent50
    settings.gifQualityPreset = .compact
    let compressedAndTrimmed = VideoEditorFileSizeEstimator.estimateBytes(
      VideoEditorFileSizeEstimator.Input(
        isGIF: true,
        sourceFileSize: 8_000_000,
        naturalSize: CGSize(width: 1000, height: 600),
        sourceDuration: 10.0,
        outputDuration: 5.0,
        exportSettings: settings,
        hasBackground: false,
        backgroundPadding: 0
      )
    )
    XCTAssertLessThan(compressedAndTrimmed, 2_000_000)
  }

  func testDeltaPercentAndLegacyExportSettingsDecoding() throws {
    XCTAssertEqual(VideoEditorFileSizeEstimator.deltaPercent(current: 1000, estimated: 400), -60)
    XCTAssertEqual(VideoEditorFileSizeEstimator.deltaPercent(current: 1000, estimated: 1250), 25)
    XCTAssertNil(VideoEditorFileSizeEstimator.deltaPercent(current: 0, estimated: 1000))
    XCTAssertNil(VideoEditorFileSizeEstimator.deltaPercent(current: 1000, estimated: 0))

    let legacyJSON = """
    {
      "quality": "Medium",
      "dimensionPreset": "80%",
      "customWidth": 1280,
      "customHeight": 720,
      "aspectRatioLocked": true,
      "audioMode": "Mute",
      "audioVolume": 0.0,
      "systemAudioVolume": 1.0,
      "microphoneAudioVolume": 1.0
    }
    """
    let decoded = try JSONDecoder().decode(ExportSettings.self, from: XCTUnwrap(legacyJSON.data(using: .utf8)))
    XCTAssertEqual(decoded.quality, .medium)
    XCTAssertEqual(decoded.dimensionPreset, .percent80)
    XCTAssertEqual(decoded.audioMode, .mute)
    XCTAssertEqual(decoded.outputFormat, .video)
    XCTAssertNil(decoded.gifQualityPreset)
  }
}
