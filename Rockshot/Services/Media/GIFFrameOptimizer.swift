//
//  GIFFrameOptimizer.swift
//  Rockshot
//
//  [INPUT]: Foundation, CoreGraphics, ImageIO, UniformTypeIdentifiers, GIFEncodeLadderStage
//  [OUTPUT]: GIFFrameSignature, GIFFrameDiff, GIFStreamingFrameReducer, GIFFrameCapIndices, GIFPostEncodeOptimizer
//  [POS]: 借鉴 qiaomu-tiny-gif 的四阶段质量优先压缩引擎：以「上一保留帧」为基准做静止帧合并与低动态冗余抽帧
//         （保持精确总时长），并支持帧数上限均匀抽帧与自适应渐进压缩阶梯（gifsicle -O3/--lossy 或纯 Apple 缩放回退）。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// MARK: - Luma Frame Signature & Diff

/// Compact 80×80 grayscale thumbnail used to detect static or near-static frames cheaply.
nonisolated struct GIFFrameSignature: Equatable, Sendable {
  let width: Int
  let height: Int
  let luma: [UInt8]

  static func from(_ image: CGImage, sampleDimension: Int = 80) -> GIFFrameSignature? {
    let w = max(8, min(sampleDimension, image.width))
    let h = max(8, min(sampleDimension, image.height))
    let count = w * h
    var buffer = [UInt8](repeating: 0, count: count)
    guard let graySpace = CGColorSpace(name: CGColorSpace.linearGray) ?? Optional(CGColorSpaceCreateDeviceGray()) else {
      return nil
    }
    let drawn: Bool = buffer.withUnsafeMutableBytes { rawBuffer in
      guard let base = rawBuffer.baseAddress,
            let ctx = CGContext(
              data: base,
              width: w,
              height: h,
              bitsPerComponent: 8,
              bytesPerRow: w,
              space: graySpace,
              bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else {
        return false
      }
      ctx.interpolationQuality = .low
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    guard drawn else { return nil }
    return GIFFrameSignature(width: w, height: h, luma: buffer)
  }
}

/// Content-difference metrics between an incoming frame and the last kept frame.
nonisolated enum GIFFrameDiff {
  struct Metrics: Equatable, Sendable {
    let changedRatio: Double
    let meanDiff: Double
  }

  static func compare(
    _ lhs: GIFFrameSignature,
    _ rhs: GIFFrameSignature,
    pixelThreshold: Int = 20
  ) -> Metrics {
    guard lhs.width == rhs.width, lhs.height == rhs.height, lhs.luma.count == rhs.luma.count, !lhs.luma.isEmpty else {
      return Metrics(changedRatio: 1.0, meanDiff: 255.0)
    }
    let count = lhs.luma.count
    var changed = 0
    var sum = 0
    for i in 0..<count {
      let diff = abs(Int(lhs.luma[i]) - Int(rhs.luma[i]))
      sum += diff
      if diff > pixelThreshold {
        changed += 1
      }
    }
    return Metrics(
      changedRatio: Double(changed) / Double(count),
      meanDiff: Double(sum) / Double(count)
    )
  }
}

// MARK: - Streaming Content-Aware Reducer

/// Folds consecutive static or near-static frames into the **last kept** frame's delay
/// in O(1) memory while preserving exact playback timing and slow pan/scroll motion.
nonisolated struct GIFStreamingFrameReducer<Frame> {
  struct Output {
    let frame: Frame
    let delay: Double
  }

  private struct Held {
    let frame: Frame
    let signature: GIFFrameSignature?
    var delay: Double
  }

  let staticMergeRatio: Double
  let redundantDropMean: Double?
  let minFPS: Double?

  private var held: Held?
  private var previousWasDropped = false

  private(set) var inputFrames = 0
  private(set) var mergedStaticFrames = 0
  private(set) var droppedRedundantFrames = 0

  init(
    staticMergeRatio: Double = 0.001,
    redundantDropMean: Double? = nil,
    minFPS: Double? = nil
  ) {
    self.staticMergeRatio = staticMergeRatio
    self.redundantDropMean = redundantDropMean
    self.minFPS = minFPS
  }

  /// Processes the next ordered frame, returning a completed prior frame if ready to write.
  mutating func append(frame: Frame, signature: GIFFrameSignature?, delay: Double) -> Output? {
    inputFrames += 1
    guard var current = held else {
      held = Held(frame: frame, signature: signature, delay: delay)
      previousWasDropped = false
      return nil
    }

    if let currentSig = current.signature, let nextSig = signature {
      let metrics = GIFFrameDiff.compare(currentSig, nextSig)

      // Stage 1: Exact/near-exact static frame merge against the last KEPT frame.
      if staticMergeRatio > 0, metrics.changedRatio < staticMergeRatio {
        current.delay += delay
        held = current
        mergedStaticFrames += 1
        return nil
      }

      // Stage 2: Low-motion redundant frame drop (every 2nd consecutive low-motion frame),
      // bounded by the local `minFPS` delay ceiling so motion sections stay smooth.
      if let dropMean = redundantDropMean,
         !previousWasDropped,
         metrics.meanDiff < dropMean {
        let maxDelay = minFPS.flatMap { $0 > 0 ? 1.0 / $0 : nil }
        if maxDelay.map({ current.delay + delay <= $0 }) ?? true {
          current.delay += delay
          held = current
          previousWasDropped = true
          droppedRedundantFrames += 1
          return nil
        }
      }
    }

    let emitted = Output(frame: current.frame, delay: current.delay)
    held = Held(frame: frame, signature: signature, delay: delay)
    previousWasDropped = false
    return emitted
  }

  /// Flushes the final held frame once input ends.
  mutating func finish() -> Output? {
    guard let current = held else { return nil }
    held = nil
    return Output(frame: current.frame, delay: current.delay)
  }
}

// MARK: - Frame Count Cap Decimation

/// Uniformly decimates frame indices down to `maxFrames` while folding skipped frame durations
/// into each preceding kept frame so total duration never shrinks.
nonisolated enum GIFFrameCapIndices {
  static func keptIntervals(frameCount: Int, maxFrames: Int) -> [Range<Int>] {
    guard frameCount > 0, maxFrames > 0 else { return [] }
    if frameCount <= maxFrames {
      return (0..<frameCount).map { $0..<($0 + 1) }
    }
    let stride = Double(frameCount) / Double(maxFrames)
    var keptStarts: [Int] = []
    keptStarts.reserveCapacity(maxFrames)
    var nextKeep = 0.0
    for i in 0..<frameCount where Double(i) >= nextKeep {
      keptStarts.append(i)
      nextKeep += stride
    }
    if keptStarts.isEmpty { keptStarts.append(0) }

    var ranges: [Range<Int>] = []
    ranges.reserveCapacity(keptStarts.count)
    for idx in keptStarts.indices {
      let start = keptStarts[idx]
      let end = idx + 1 < keptStarts.count ? keptStarts[idx + 1] : frameCount
      ranges.append(start..<end)
    }
    return ranges
  }

  /// Rewrites `sourceURL` to `outputURL` keeping at most `maxFrames` frames and exact total duration.
  static func capGIFFile(
    at sourceURL: URL,
    to outputURL: URL,
    maxFrames: Int,
    loopCount: Int
  ) throws -> Int {
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else {
      throw GIFConversionError.noFrames
    }
    let count = CGImageSourceGetCount(source)
    guard count > maxFrames, maxFrames > 0 else {
      try FileManager.default.copyItem(at: sourceURL, to: outputURL)
      return count
    }

    let intervals = keptIntervals(frameCount: count, maxFrames: maxFrames)
    try? FileManager.default.removeItem(at: outputURL)
    guard let destination = CGImageDestinationCreateWithURL(
      outputURL as CFURL,
      UTType.gif.identifier as CFString,
      intervals.count,
      nil
    ) else {
      throw GIFConversionError.destinationCreationFailed
    }

    let gifProperties: [String: Any] = [
      kCGImagePropertyGIFDictionary as String: [
        kCGImagePropertyGIFLoopCount as String: loopCount,
        kCGImagePropertyGIFHasGlobalColorMap as String: true,
      ]
    ]
    CGImageDestinationSetProperties(destination, gifProperties as CFDictionary)

    var written = 0
    for range in intervals {
      autoreleasepool {
        guard let image = CGImageSourceCreateImageAtIndex(source, range.lowerBound, nil) else { return }
        var accumulatedDelay = 0.0
        for idx in range {
          accumulatedDelay += frameDelay(in: source, at: idx)
        }
        let props: [String: Any] = [
          kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFDelayTime as String: accumulatedDelay,
            kCGImagePropertyGIFUnclampedDelayTime as String: accumulatedDelay,
          ]
        ]
        CGImageDestinationAddImage(destination, image, props as CFDictionary)
        written += 1
      }
    }

    guard written > 0, CGImageDestinationFinalize(destination) else {
      throw GIFConversionError.finalizationFailed
    }
    return written
  }

  static func frameDelay(in source: CGImageSource, at index: Int) -> Double {
    let props = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any]
    let gif = props?[kCGImagePropertyGIFDictionary as String] as? [String: Any]
    return gif?[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double
      ?? gif?[kCGImagePropertyGIFDelayTime as String] as? Double
      ?? 0.1
  }
}

// MARK: - Post-Encode Adaptive Compression Ladder

/// Executes progressive optimization (`gifsicle` color/lossy/lanczos3 ladder when available,
/// or streaming ImageIO resolution fallback otherwise) until `targetMaxBytes` is reached.
nonisolated enum GIFPostEncodeOptimizer {
  struct Result: Sendable {
    let chosenStage: GIFEncodeLadderStage?
    let usedGifsicle: Bool
    let outputBytes: Int
    let metBudget: Bool
  }

  static func locateGifsicle() -> URL? {
    let candidates = [
      "/opt/homebrew/bin/gifsicle",
      "/usr/local/bin/gifsicle",
      "/usr/bin/gifsicle",
    ]
    for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
      return URL(fileURLWithPath: path)
    }
    if let pathEnv = ProcessInfo.processInfo.environment["PATH"] {
      for dir in pathEnv.split(separator: ":") {
        let candidate = "\(dir)/gifsicle"
        if FileManager.default.isExecutableFile(atPath: candidate) {
          return URL(fileURLWithPath: candidate)
        }
      }
    }
    return nil
  }

  static func optimize(
    inputURL: URL,
    outputURL: URL,
    targetMaxBytes: Int?,
    ladder: [GIFEncodeLadderStage],
    loopCount: Int
  ) -> Result {
    let rawBytes = fileSize(at: inputURL)
    let stages = ladder.isEmpty ? [GIFEncodeLadderStage(colors: 256, lossy: 0, scale: 1.0)] : ladder

    if let gifsicleURL = locateGifsicle() {
      return runGifsicleLadder(
        gifsicleURL: gifsicleURL,
        inputURL: inputURL,
        outputURL: outputURL,
        rawBytes: rawBytes,
        targetMaxBytes: targetMaxBytes,
        ladder: stages
      )
    }

    // Pure-Apple fallback when `gifsicle` is not installed on the host Mac.
    if let budget = targetMaxBytes, rawBytes > budget {
      if let scaledResult = runPureAppleScaleFallback(
        inputURL: inputURL,
        outputURL: outputURL,
        rawBytes: rawBytes,
        targetMaxBytes: budget,
        loopCount: loopCount
      ) {
        return scaledResult
      }
    }

    copyReplacing(from: inputURL, to: outputURL)
    let finalBytes = fileSize(at: outputURL)
    return Result(
      chosenStage: nil,
      usedGifsicle: false,
      outputBytes: finalBytes,
      metBudget: targetMaxBytes.map { finalBytes <= $0 } ?? true
    )
  }

  private static func runGifsicleLadder(
    gifsicleURL: URL,
    inputURL: URL,
    outputURL: URL,
    rawBytes: Int,
    targetMaxBytes: Int?,
    ladder: [GIFEncodeLadderStage]
  ) -> Result {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("rockshot-gif-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    var bestURL = inputURL
    var bestBytes = rawBytes
    var bestStage: GIFEncodeLadderStage?

    for (index, stage) in ladder.enumerated() {
      let stageOut = tempDir.appendingPathComponent("stage-\(index).gif")
      var args = ["-O3", "--colors", "\(stage.colors)"]
      if stage.lossy > 0 {
        args.append("--lossy=\(stage.lossy)")
      }
      if stage.scale < 0.999 {
        args.append(contentsOf: ["--resize-method", "lanczos3", "--scale", String(format: "%.2f", stage.scale)])
      }
      args.append(contentsOf: [inputURL.path, "-o", stageOut.path])

      var ok = runProcess(executable: gifsicleURL, arguments: args)
      if !ok && stage.scale < 0.999 {
        // Fallback if an older gifsicle rejects `--resize-method lanczos3`.
        var retryArgs = ["-O3", "--colors", "\(stage.colors)"]
        if stage.lossy > 0 { retryArgs.append("--lossy=\(stage.lossy)") }
        retryArgs.append(contentsOf: ["--scale", String(format: "%.2f", stage.scale), inputURL.path, "-o", stageOut.path])
        ok = runProcess(executable: gifsicleURL, arguments: retryArgs)
      }
      guard ok else { continue }

      let candidateBytes = fileSize(at: stageOut)
      guard candidateBytes > 0 else { continue }

      if candidateBytes < bestBytes {
        bestBytes = candidateBytes
        bestURL = stageOut
        bestStage = stage
      }

      if let budget = targetMaxBytes {
        if candidateBytes <= budget {
          copyReplacing(from: stageOut, to: outputURL)
          return Result(
            chosenStage: stage,
            usedGifsicle: true,
            outputBytes: candidateBytes,
            metBudget: true
          )
        }
      } else if stage.lossy == 0 && stage.scale >= 0.999 {
        // Lossless optimization mode (no byte cap): stop right after lossless -O3 pass.
        break
      }
    }

    copyReplacing(from: bestURL, to: outputURL)
    let finalBytes = fileSize(at: outputURL)
    return Result(
      chosenStage: bestStage,
      usedGifsicle: true,
      outputBytes: finalBytes,
      metBudget: targetMaxBytes.map { finalBytes <= $0 } ?? true
    )
  }

  private static func runPureAppleScaleFallback(
    inputURL: URL,
    outputURL: URL,
    rawBytes: Int,
    targetMaxBytes: Int,
    loopCount: Int
  ) -> Result? {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("rockshot-gif-scale-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    var bestURL: URL?
    var bestBytes = rawBytes
    var bestStage: GIFEncodeLadderStage?
    let scales = [0.85, 0.72, 0.60, 0.50]

    for (index, scale) in scales.enumerated() {
      let stageOut = tempDir.appendingPathComponent("scale-\(index).gif")
      guard scaleGIFFile(from: inputURL, to: stageOut, scale: scale, loopCount: loopCount) else { continue }
      let bytes = fileSize(at: stageOut)
      guard bytes > 0 else { continue }
      let stage = GIFEncodeLadderStage(colors: 256, lossy: 0, scale: scale)
      if bytes < bestBytes {
        bestBytes = bytes
        bestURL = stageOut
        bestStage = stage
      }
      if bytes <= targetMaxBytes {
        copyReplacing(from: stageOut, to: outputURL)
        return Result(chosenStage: stage, usedGifsicle: false, outputBytes: bytes, metBudget: true)
      }
    }

    guard let bestURL else { return nil }
    copyReplacing(from: bestURL, to: outputURL)
    let finalBytes = fileSize(at: outputURL)
    return Result(
      chosenStage: bestStage,
      usedGifsicle: false,
      outputBytes: finalBytes,
      metBudget: finalBytes <= targetMaxBytes
    )
  }

  private static func scaleGIFFile(
    from sourceURL: URL,
    to outputURL: URL,
    scale: Double,
    loopCount: Int
  ) -> Bool {
    guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil) else { return false }
    let count = CGImageSourceGetCount(source)
    guard count > 0, let first = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return false }

    let outW = max(120, Int((Double(first.width) * scale).rounded()))
    let outH = max(120, Int((Double(first.height) * scale).rounded()))
    if outW >= first.width { return false }

    try? FileManager.default.removeItem(at: outputURL)
    guard let destination = CGImageDestinationCreateWithURL(
      outputURL as CFURL,
      UTType.gif.identifier as CFString,
      count,
      nil
    ) else { return false }

    let gifProperties: [String: Any] = [
      kCGImagePropertyGIFDictionary as String: [
        kCGImagePropertyGIFLoopCount as String: loopCount,
        kCGImagePropertyGIFHasGlobalColorMap as String: true,
      ]
    ]
    CGImageDestinationSetProperties(destination, gifProperties as CFDictionary)

    let srgb = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    for i in 0..<count {
      autoreleasepool {
        guard let img = CGImageSourceCreateImageAtIndex(source, i, nil) else { return }
        guard let ctx = CGContext(
          data: nil,
          width: outW,
          height: outH,
          bitsPerComponent: 8,
          bytesPerRow: 0,
          space: img.colorSpace ?? srgb,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: outW, height: outH))
        guard let scaled = ctx.makeImage() else { return }
        let delay = GIFFrameCapIndices.frameDelay(in: source, at: i)
        let props: [String: Any] = [
          kCGImagePropertyGIFDictionary as String: [
            kCGImagePropertyGIFDelayTime as String: delay,
            kCGImagePropertyGIFUnclampedDelayTime as String: delay,
          ]
        ]
        CGImageDestinationAddImage(destination, scaled, props as CFDictionary)
      }
    }
    return CGImageDestinationFinalize(destination)
  }

  private static func runProcess(executable: URL, arguments: [String]) -> Bool {
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    do {
      try process.run()
    } catch {
      return false
    }
    let deadline = Date().addingTimeInterval(25)
    while process.isRunning && Date() < deadline {
      Thread.sleep(forTimeInterval: 0.02)
    }
    if process.isRunning {
      process.terminate()
      return false
    }
    return process.terminationStatus == 0
  }

  private static func fileSize(at url: URL) -> Int {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
  }

  private static func copyReplacing(from src: URL, to dst: URL) {
    if src.standardizedFileURL == dst.standardizedFileURL { return }
    try? FileManager.default.removeItem(at: dst)
    try? FileManager.default.copyItem(at: src, to: dst)
  }
}
