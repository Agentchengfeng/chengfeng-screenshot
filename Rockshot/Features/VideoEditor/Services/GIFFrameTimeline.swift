//
//  GIFFrameTimeline.swift
//  Rockshot
//
//  [INPUT]: AppKit, CoreGraphics, ImageIO, UniformTypeIdentifiers; TimelineClip, GIFPostEncodeOptimizer, GIFEncodeLadderStage, GIFResizeError
//  [OUTPUT]: GIFFrameSlice, GIFFrameTimeline（帧切片索引、缩略图条与单帧缓存解码、片段剪辑导出 exportPlan / exportEditedGIF）
//  [POS]: 为 VideoEditor 提供与视频一致的非破坏性 GIF 时间轴能力：首尾裁剪、S 键分割、选中删除与实时帧预览导出。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Single source frame span within an animated GIF.
nonisolated struct GIFFrameSlice: Equatable, Sendable {
  let index: Int
  let startTime: TimeInterval
  let endTime: TimeInterval
  let delay: Double
}

/// Indexed GIF frame timeline supporting fast O(log N) scrub lookup, cached frame decoding,
/// filmstrip thumbnail extraction, and clip-sequence export (trim, split, delete).
nonisolated final class GIFFrameTimeline: @unchecked Sendable {
  struct ExportFramePlan: Equatable, Sendable {
    let sourceIndex: Int
    let delay: Double
  }

  let url: URL
  let slices: [GIFFrameSlice]
  let totalDuration: TimeInterval
  let naturalSize: CGSize

  private let lock = NSLock()
  private let imageSource: CGImageSource
  private let cache = NSCache<NSNumber, NSImage>()

  private init(
    url: URL,
    imageSource: CGImageSource,
    slices: [GIFFrameSlice],
    totalDuration: TimeInterval,
    naturalSize: CGSize
  ) {
    self.url = url
    self.imageSource = imageSource
    self.slices = slices
    self.totalDuration = totalDuration
    self.naturalSize = naturalSize
    cache.countLimit = 180
  }

  static func load(url: URL) -> GIFFrameTimeline? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let count = CGImageSourceGetCount(source)
    guard count > 0 else { return nil }

    var size = CGSize(width: 640, height: 480)
    if let first = CGImageSourceCreateImageAtIndex(source, 0, nil) {
      size = CGSize(width: first.width, height: first.height)
    }

    var slices: [GIFFrameSlice] = []
    slices.reserveCapacity(count)
    var cursor: TimeInterval = 0
    for idx in 0 ..< count {
      let rawDelay = GIFFrameCapIndices.frameDelay(in: source, at: idx)
      let delay = max(0.02, rawDelay)
      let slice = GIFFrameSlice(
        index: idx,
        startTime: cursor,
        endTime: cursor + delay,
        delay: delay
      )
      slices.append(slice)
      cursor += delay
    }

    return GIFFrameTimeline(
      url: url,
      imageSource: source,
      slices: slices,
      totalDuration: cursor,
      naturalSize: size
    )
  }

  /// Binary search returning the source frame index covering `sourceTime`.
  func frameIndex(atSourceTime time: TimeInterval) -> Int {
    guard !slices.isEmpty else { return 0 }
    if time <= 0 { return 0 }
    if time >= totalDuration { return slices.count - 1 }

    var lo = 0
    var hi = slices.count - 1
    while lo <= hi {
      let mid = (lo + hi) / 2
      let slice = slices[mid]
      if time < slice.startTime {
        hi = mid - 1
      } else if time >= slice.endTime {
        lo = mid + 1
      } else {
        return slice.index
      }
    }
    return min(max(lo, 0), slices.count - 1)
  }

  /// Returns a cached full-resolution `NSImage` for the frame at `sourceTime`.
  func image(atSourceTime sourceTime: TimeInterval) -> NSImage? {
    let idx = frameIndex(atSourceTime: sourceTime)
    let key = NSNumber(value: idx)
    if let cached = cache.object(forKey: key) {
      return cached
    }
    let cgImage: CGImage? = lock.withLock {
      CGImageSourceCreateImageAtIndex(imageSource, idx, nil)
    }
    guard let cgImage else { return nil }
    let image = NSImage(cgImage: cgImage, size: naturalSize)
    cache.setObject(image, forKey: key)
    return image
  }

  /// Extracts evenly sampled timeline thumbnails for `VideoEditorClipStripView`.
  func extractThumbnails(count: Int = 24, maxHeight: CGFloat = 128) -> [NSImage] {
    guard count > 0, !slices.isEmpty, totalDuration > 0 else { return [] }
    let aspect = naturalSize.height > 0 ? naturalSize.width / naturalSize.height : 16.0 / 9.0
    let targetH = max(32, min(maxHeight, naturalSize.height > 0 ? naturalSize.height : maxHeight))
    let targetW = max(32, (targetH * aspect).rounded())
    let thumbSize = NSSize(width: targetW, height: targetH)

    var result: [NSImage] = []
    result.reserveCapacity(count)
    for i in 0 ..< count {
      autoreleasepool {
        let t = (Double(i) + 0.5) / Double(count) * totalDuration
        let idx = frameIndex(atSourceTime: t)
        let cgImage: CGImage? = lock.withLock {
          CGImageSourceCreateImageAtIndex(imageSource, idx, nil)
        }
        if let cgImage {
          result.append(NSImage(cgImage: cgImage, size: thumbSize))
        }
      }
    }
    return result
  }

  // MARK: - Clip Sequence Export Planning & Execution

  /// Maps edited `clips` onto kept source GIF frame indices and exact overlapping delays.
  static func exportPlan(slices: [GIFFrameSlice], clips: [TimelineClip]) -> [ExportFramePlan] {
    guard !slices.isEmpty, !clips.isEmpty else { return [] }
    var plan: [ExportFramePlan] = []

    for clip in clips {
      let clipStart = clip.sourceStart
      let clipEnd = clip.sourceEnd
      guard clipEnd > clipStart else { continue }

      var clipAdded = 0
      for slice in slices {
        if slice.endTime <= clipStart { continue }
        if slice.startTime >= clipEnd { break }

        let overlap = min(slice.endTime, clipEnd) - max(slice.startTime, clipStart)
        guard overlap >= 0.01 else { continue }
        plan.append(ExportFramePlan(sourceIndex: slice.index, delay: overlap))
        clipAdded += 1
      }

      // Ultra-short clip guard: keep at least the midpoint frame so a clip never vanishes.
      if clipAdded == 0 {
        let mid = (clipStart + clipEnd) / 2.0
        if let fallback = slices.first(where: { mid >= $0.startTime && mid < $0.endTime }) ?? slices.last {
          plan.append(ExportFramePlan(sourceIndex: fallback.index, delay: max(0.02, clipEnd - clipStart)))
        }
      }
    }
    return plan
  }

  /// Exports a GIF reflecting clip trims/splits/deletions, target dimensions, and optional compression preset.
  @MainActor
  static func exportEditedGIF(
    sourceURL: URL,
    clips: [TimelineClip],
    targetSize: CGSize,
    qualityPreset: GIFQualityPreset? = nil,
    outputURL: URL,
    onProgress: @escaping @Sendable (Double) -> Void
  ) async throws {
    let sourceAccess = SandboxFileAccessManager.shared.beginAccessingURL(sourceURL)
    let outputDirAccess = SandboxFileAccessManager.shared.beginAccessingURL(
      outputURL.deletingLastPathComponent()
    )
    defer {
      sourceAccess.stop()
      outputDirAccess.stop()
    }

    try await Task.detached(priority: .userInitiated) {
      guard let timeline = load(url: sourceURL) else {
        throw GIFResizeError.cannotReadSource
      }
      let effectiveClips = clips.isEmpty
        ? [TimelineClip(source: .primary, sourceDuration: timeline.totalDuration)]
        : clips
      let rawPlan = exportPlan(slices: timeline.slices, clips: effectiveClips)
      let plan = decimatePlan(rawPlan, maxFrames: qualityPreset?.maxFrames)
      guard !plan.isEmpty else {
        throw GIFResizeError.noFrames
      }

      let sourceProps = CGImageSourceCopyProperties(timeline.imageSource, nil) as? [String: Any]
      let gifProps = sourceProps?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
      let loopCount = gifProps?[kCGImagePropertyGIFLoopCount as String] as? Int ?? 0

      let workDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("rockshot-gif-edit-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
      defer { try? FileManager.default.removeItem(at: workDir) }

      let rawOut = workDir.appendingPathComponent("edited.gif")
      guard let destination = CGImageDestinationCreateWithURL(
        rawOut as CFURL,
        UTType.gif.identifier as CFString,
        plan.count,
        nil
      ) else {
        throw GIFResizeError.cannotCreateDestination
      }

      let destGIFProps: [String: Any] = [
        kCGImagePropertyGIFDictionary as String: [
          kCGImagePropertyGIFLoopCount as String: loopCount,
          kCGImagePropertyGIFHasGlobalColorMap as String: true,
        ]
      ]
      CGImageDestinationSetProperties(destination, destGIFProps as CFDictionary)

      let clampedSize: CGSize
      if let preset = qualityPreset, targetSize.width > preset.maxWidth, targetSize.width > 0 {
        let ratio = preset.maxWidth / targetSize.width
        clampedSize = VideoEditorExportLayout.evenSize(
          CGSize(width: preset.maxWidth, height: targetSize.height * ratio)
        )
      } else {
        clampedSize = targetSize
      }

      let targetWidth = max(2, Int(clampedSize.width.rounded()))
      let targetHeight = max(2, Int(clampedSize.height.rounded()))
      let needsResize = targetWidth != Int(timeline.naturalSize.width) || targetHeight != Int(timeline.naturalSize.height)
      let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

      for (idx, item) in plan.enumerated() {
        autoreleasepool {
          guard let sourceImage = CGImageSourceCreateImageAtIndex(timeline.imageSource, item.sourceIndex, nil) else {
            return
          }

          let outputImage: CGImage
          if needsResize {
            guard let ctx = CGContext(
              data: nil,
              width: targetWidth,
              height: targetHeight,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: sourceImage.colorSpace ?? srgb,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            ctx.interpolationQuality = .high
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: targetWidth, height: targetHeight))
            let fitted = VideoEditorExportLayout.aspectFitRect(
              sourceSize: CGSize(width: sourceImage.width, height: sourceImage.height),
              in: CGSize(width: targetWidth, height: targetHeight)
            )
            ctx.draw(sourceImage, in: fitted)
            guard let scaled = ctx.makeImage() else { return }
            outputImage = scaled
          } else {
            outputImage = sourceImage
          }

          let frameProps: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [
              kCGImagePropertyGIFDelayTime as String: item.delay,
              kCGImagePropertyGIFUnclampedDelayTime as String: item.delay,
            ]
          ]
          CGImageDestinationAddImage(destination, outputImage, frameProps as CFDictionary)
        }
        onProgress(Double(idx + 1) / Double(plan.count) * 0.85)
      }

      guard CGImageDestinationFinalize(destination) else {
        throw GIFResizeError.finalizationFailed
      }

      let optimizedURL = workDir.appendingPathComponent("optimized.gif")
      _ = GIFPostEncodeOptimizer.optimize(
        inputURL: rawOut,
        outputURL: optimizedURL,
        targetMaxBytes: qualityPreset?.targetMaxBytes,
        ladder: qualityPreset?.encodeLadder ?? [GIFEncodeLadderStage(colors: 256, lossy: 0, scale: 1.0)],
        loopCount: loopCount
      )

      try FileManager.default.createDirectory(
        at: outputURL.deletingLastPathComponent(),
        withIntermediateDirectories: true
      )
      try? FileManager.default.removeItem(at: outputURL)
      try FileManager.default.moveItem(at: optimizedURL, to: outputURL)
      onProgress(1.0)
    }.value
  }

  /// Uniformly decimates `plan` down to `maxFrames` while preserving total GIF playback duration.
  private static func decimatePlan(_ plan: [ExportFramePlan], maxFrames: Int?) -> [ExportFramePlan] {
    guard let maxFrames, maxFrames > 0, plan.count > maxFrames else {
      return plan
    }

    var keepMask = Array(repeating: false, count: plan.count)
    for slot in 0..<maxFrames {
      let idx = min(plan.count - 1, slot * plan.count / maxFrames)
      keepMask[idx] = true
    }

    var result: [ExportFramePlan] = []
    result.reserveCapacity(maxFrames)
    for (idx, item) in plan.enumerated() {
      if keepMask[idx] || result.isEmpty {
        result.append(item)
      } else {
        let last = result.removeLast()
        result.append(ExportFramePlan(sourceIndex: last.sourceIndex, delay: last.delay + item.delay))
      }
    }
    return result
  }
}
