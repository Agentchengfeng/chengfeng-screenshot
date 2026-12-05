//
//  VideoEditorFileSizeEstimator.swift
//  Rockshot
//
//  [INPUT]: CoreGraphics, Foundation; ExportSettings, VideoEditorExportLayout, GIFQualityPreset
//  [OUTPUT]: VideoEditorFileSizeEstimator (Input, estimateBytes, deltaPercent, formatBytes)
//  [POS]: Pure file-size estimation and formatting engine shared by VideoEditorState, bottom bar summary, and unit tests.
//  [PROTOCOL]: Update this header on change, then check CLAUDE.md
//

import CoreGraphics
import Foundation

nonisolated enum VideoEditorFileSizeEstimator {
  struct Input: Sendable {
    let isGIF: Bool
    let sourceFileSize: Int64
    let naturalSize: CGSize
    let sourceDuration: TimeInterval
    let outputDuration: TimeInterval
    let exportSettings: ExportSettings
    let hasBackground: Bool
    let backgroundPadding: CGFloat
  }

  static func estimateBytes(_ input: Input) -> Int64 {
    guard input.sourceFileSize > 0 else { return 0 }

    let exportSize = input.exportSettings.exportSize(from: input.naturalSize)
    let originalPixels = max(0, input.naturalSize.width * input.naturalSize.height)

    // 1. Editing an existing GIF (crop/resize, trim/split/delete, optional compression preset).
    if input.isGIF {
      let effectiveSize: CGSize
      if let preset = input.exportSettings.gifQualityPreset {
        effectiveSize = clampedGIFSize(exportSize, maxWidth: preset.maxWidth)
      } else {
        effectiveSize = exportSize
      }

      let pixelRatio = originalPixels > 0
        ? (effectiveSize.width * effectiveSize.height) / originalPixels
        : 1.0
      let durationRatio = input.sourceDuration > 0
        ? max(0.01, min(1.0, input.outputDuration / input.sourceDuration))
        : 1.0
      var estimated = Double(input.sourceFileSize) * pixelRatio * durationRatio

      if let preset = input.exportSettings.gifQualityPreset {
        estimated *= gifCompressionMultiplier(for: preset)
        if let ceiling = preset.targetMaxBytes {
          estimated = min(estimated, Double(ceiling) * 0.92)
        }
      }
      return Int64(max(estimated, 1024))
    }

    // 2. Converting a video recording into an animated GIF.
    if input.exportSettings.outputFormat == .gif {
      let preset = input.exportSettings.effectiveConversionGIFPreset
      let outputSeconds = max(0.1, input.outputDuration)
      let canvasSize = effectiveCanvasSize(
        exportSize: exportSize,
        hasBackground: input.hasBackground,
        backgroundPadding: input.backgroundPadding
      )
      let clampedSize = clampedGIFSize(canvasSize, maxWidth: preset.maxWidth)

      var estimatedFrames = outputSeconds * Double(preset.fps)
      if let maxFrames = preset.maxFrames {
        estimatedFrames = min(estimatedFrames, Double(maxFrames))
      }
      // Static-frame folding typically trims ~25-30% of raw frames in screen recordings.
      estimatedFrames = max(1.0, estimatedFrames * 0.72)

      let pixelCount = max(1.0, Double(clampedSize.width * clampedSize.height))
      var estimated = estimatedFrames * pixelCount * gifBytesPerPixelPerFrame(for: preset)
      if let ceiling = preset.targetMaxBytes {
        estimated = min(estimated, Double(ceiling) * 0.92)
      }
      return Int64(max(estimated, 4096))
    }

    // 3. Standard video export.
    guard input.sourceDuration > 0 else { return 0 }
    let trimRatio = max(0.01, input.outputDuration / input.sourceDuration)
    let canvasSize = effectiveCanvasSize(
      exportSize: exportSize,
      hasBackground: input.hasBackground,
      backgroundPadding: input.backgroundPadding
    )
    let dimensionRatio = originalPixels > 0
      ? (canvasSize.width * canvasSize.height) / originalPixels
      : 1.0
    let qualityMultiplier = Double(input.exportSettings.quality.bitrateMultiplier)
    let audioMultiplier: Double = switch input.exportSettings.audioMode {
    case .mute: 0.9
    case .keep, .custom: 1.0
    }

    let estimated = Double(input.sourceFileSize) * trimRatio * dimensionRatio * qualityMultiplier * audioMultiplier
    return Int64(max(estimated, 1024))
  }

  static func deltaPercent(current: Int64, estimated: Int64) -> Int? {
    guard current > 0, estimated > 0 else { return nil }
    return Int(((Double(estimated) - Double(current)) / Double(current) * 100.0).rounded())
  }

  static func formatBytes(_ bytes: Int64) -> String {
    guard bytes > 0 else { return "—" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
  }

  private static func effectiveCanvasSize(
    exportSize: CGSize,
    hasBackground: Bool,
    backgroundPadding: CGFloat
  ) -> CGSize {
    if hasBackground, backgroundPadding > 0 {
      return CGSize(
        width: exportSize.width + backgroundPadding * 2,
        height: exportSize.height + backgroundPadding * 2
      )
    }
    return exportSize
  }

  private static func clampedGIFSize(_ size: CGSize, maxWidth: CGFloat) -> CGSize {
    guard size.width > 0, size.height > 0 else { return size }
    guard size.width > maxWidth else { return VideoEditorExportLayout.evenSize(size) }
    let scale = maxWidth / size.width
    return VideoEditorExportLayout.evenSize(
      CGSize(width: maxWidth, height: size.height * scale)
    )
  }

  private static func gifCompressionMultiplier(for preset: GIFQualityPreset) -> Double {
    switch preset {
    case .compact: return 0.65
    case .wechat: return 0.78
    case .balanced: return 0.90
    case .high: return 1.0
    }
  }

  private static func gifBytesPerPixelPerFrame(for preset: GIFQualityPreset) -> Double {
    switch preset {
    case .compact: return 0.065
    case .wechat: return 0.075
    case .balanced: return 0.085
    case .high: return 0.11
    }
  }
}
