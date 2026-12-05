//
//  GIFQualityPreset.swift
//  Rockshot
//
//  [INPUT]: L10n.RecordingToolbar / L10n.GIF；GIFConverter.Options
//  [OUTPUT]: GIFQualityPreset、GIFEncodeLadderStage
//  [POS]: 定义 GIF 录制质量档位（含微信公众号优化档位）及对应的帧率、分辨率、帧数上限、大小预算与渐进压缩阶梯。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import CoreGraphics
import Foundation

/// Single compression stage in the adaptive post-encode ladder (mildest first).
nonisolated struct GIFEncodeLadderStage: Equatable, Sendable {
  let colors: Int
  let lossy: Int
  let scale: Double
}

/// Selectable recording GIF quality presets balancing file size and visual clarity.
nonisolated enum GIFQualityPreset: String, CaseIterable, Identifiable, Codable, Sendable {
  case wechat
  case compact
  case balanced
  case high

  var id: String { rawValue }

  /// Target capture / export frame rate before static-frame merging.
  var fps: Int {
    switch self {
    case .wechat: return 15
    case .compact: return 12
    case .balanced: return 15
    case .high: return 20
    }
  }

  /// Maximum width in pixels (source width used when smaller).
  var maxWidth: CGFloat {
    switch self {
    case .wechat: return 640
    case .compact: return 560
    case .balanced: return 960
    case .high: return 1280
    }
  }

  /// Hard cap on output frame count (decimated uniformly with duration preserved when exceeded).
  var maxFrames: Int? {
    switch self {
    case .wechat: return 300
    case .compact: return 240
    case .balanced: return 450
    case .high: return nil
    }
  }

  /// Target file-size ceiling in bytes for the adaptive compression ladder.
  var targetMaxBytes: Int? {
    switch self {
    case .wechat: return 6 * 1024 * 1024
    case .compact: return 3 * 1024 * 1024
    case .balanced: return 10 * 1024 * 1024
    case .high: return nil
    }
  }

  /// Fraction of 80×80 grayscale pixels allowed to change while treating a frame as static.
  var staticMergeRatio: Double {
    switch self {
    case .wechat: return 0.001
    case .compact: return 0.0015
    case .balanced: return 0.001
    case .high: return 0.0005
    }
  }

  /// Mean grayscale delta below which every second near-static frame may be folded.
  var redundantDropMean: Double? {
    switch self {
    case .wechat: return 0.35
    case .compact: return 0.50
    case .balanced: return 0.25
    case .high: return nil
    }
  }

  /// Local FPS floor respected when folding low-motion redundant frames.
  var minFPS: Double? {
    switch self {
    case .wechat: return 12
    case .compact: return 10
    case .balanced: return 12
    case .high: return nil
    }
  }

  /// Ordered mild-to-strong encode ladder executed until file size fits `targetMaxBytes`.
  var encodeLadder: [GIFEncodeLadderStage] {
    switch self {
    case .wechat, .compact, .balanced:
      return Self.standardLadder
    case .high:
      return [GIFEncodeLadderStage(colors: 256, lossy: 0, scale: 1.0)]
    }
  }

  private static let standardLadder: [GIFEncodeLadderStage] = [
    GIFEncodeLadderStage(colors: 256, lossy: 0, scale: 1.00),
    GIFEncodeLadderStage(colors: 256, lossy: 60, scale: 1.00),
    GIFEncodeLadderStage(colors: 256, lossy: 80, scale: 1.00),
    GIFEncodeLadderStage(colors: 192, lossy: 80, scale: 1.00),
    GIFEncodeLadderStage(colors: 128, lossy: 100, scale: 1.00),
    GIFEncodeLadderStage(colors: 96, lossy: 120, scale: 1.00),
    GIFEncodeLadderStage(colors: 128, lossy: 100, scale: 0.85),
    GIFEncodeLadderStage(colors: 96, lossy: 120, scale: 0.72),
    GIFEncodeLadderStage(colors: 64, lossy: 150, scale: 0.58),
  ]

  /// Full `GIFConverter.Options` derived from this quality preset.
  var converterOptions: GIFConverter.Options {
    GIFConverter.Options(
      fps: fps,
      maxWidth: maxWidth,
      loopCount: 0,
      maxFrames: maxFrames,
      targetMaxBytes: targetMaxBytes,
      staticMergeRatio: staticMergeRatio,
      redundantDropMean: redundantDropMean,
      minFPS: minFPS,
      encodeLadder: encodeLadder
    )
  }

  @MainActor
  var displayName: String {
    switch self {
    case .wechat: return L10n.RecordingToolbar.gifQualityWeChat
    case .compact: return L10n.RecordingToolbar.gifQualityCompact
    case .balanced: return L10n.RecordingToolbar.gifQualityBalanced
    case .high: return L10n.RecordingToolbar.gifQualityHigh
    }
  }

  @MainActor
  var specSummary: String {
    switch self {
    case .wechat: return L10n.RecordingToolbar.gifQualityWeChatSummary
    case .compact: return L10n.RecordingToolbar.gifQualityCompactSummary
    case .balanced: return L10n.RecordingToolbar.gifQualityBalancedSummary
    case .high: return L10n.RecordingToolbar.gifQualityHighSummary
    }
  }
}
