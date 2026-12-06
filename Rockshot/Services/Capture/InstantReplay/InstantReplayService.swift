//
//  InstantReplayService.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ScreenCaptureKit、VideoToolbox、AVFoundation、IOKit.ps、InstantReplayModels、
 *          ClipboardLibraryPreferences（复用隐私黑名单）、CaptureHistoryStore 与 QuickAccessManager。
 * [OUTPUT]: 提供 InstantReplayService.shared（全版本 macOS 13+ 可用的后台环形回溯录制服务、隐私熔断与瞬时无重编码保存）。
 * [POS]: Services/Capture/InstantReplay 的运行时服务层，默认关闭，开启后在菜单栏与设置页同步状态。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import AVFoundation
import Combine
import CoreMedia
import Foundation
import IOKit.ps
import ScreenCaptureKit
import VideoToolbox

@MainActor
final class InstantReplayService: NSObject, ObservableObject {
  static let shared = InstantReplayService()

  enum State: Equatable {
    case off
    case buffering(seconds: Int)
    case pausedPrivacy(appName: String)
    case pausedBattery
    case saving
  }

  @Published private(set) var state: State = .off

  private let ringBuffer = InstantReplayRingBuffer()
  private let captureQueue = DispatchQueue(label: "ai.qiaomu.rockshot.instant-replay.capture", qos: .utility)

  private var configuration = InstantReplayConfiguration()
  private var stream: SCStream?
  private var streamOutput: InstantReplayStreamOutput?
  private var compressionSession: VTCompressionSession?
  private var workspaceObserver: NSObjectProtocol?
  private var lockObserver: NSObjectProtocol?
  private var unlockObserver: NSObjectProtocol?
  private var defaultsObserver: NSObjectProtocol?
  private var batteryPollTimer: Timer?
  private var isScreenLocked = false

  private override init() {
    super.init()
  }

  func startObservingPreferences() {
    guard defaultsObserver == nil else { return }
    defaultsObserver = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      Task { @MainActor in
        self?.syncWithPreferences()
      }
    }
    syncWithPreferences()
  }

  func syncWithPreferences() {
    let next = InstantReplayConfiguration.load()
    let needsRestart = next.enabled != configuration.enabled
      || next.quality != configuration.quality
    configuration = next
    ringBuffer.reconfigure(maxDurationSeconds: Double(next.duration.rawValue))

    guard next.enabled else {
      stopAll()
      return
    }

    installSystemGuardsIfNeeded()
    if evaluatePauseConditions() {
      return
    }
    if needsRestart || stream == nil {
      Task { @MainActor [weak self] in
        await self?.startCapturePipeline()
      }
    } else {
      state = .buffering(seconds: next.duration.rawValue)
    }
  }

  func setEnabled(_ enabled: Bool) {
    UserDefaults.standard.set(enabled, forKey: PreferencesKeys.replayRecordingEnabled)
    syncWithPreferences()
  }

  /// 一键将内存中最近 N 秒的回溯画面无重编码封装为 MP4，存入导出目录并弹出 Quick Access。
  @discardableResult
  func saveReplay() async -> URL? {
    guard configuration.enabled else {
      AppToastManager.shared.show(
        message: L10n.InstantReplay.notEnabledToast,
        style: .warning,
        duration: 2.5,
        variant: .compact
      )
      return nil
    }

    let packets = ringBuffer.snapshot().compactMap(\.sampleBuffer)
    guard let firstBuffer = packets.first,
          let formatDescription = CMSampleBufferGetFormatDescription(firstBuffer),
          packets.count >= 2
    else {
      AppToastManager.shared.show(
        message: L10n.InstantReplay.emptyBufferToast,
        style: .warning,
        duration: 2.2,
        variant: .compact
      )
      return nil
    }

    let previousState = state
    state = .saving
    defer {
      if configuration.enabled {
        state = previousState == .saving ? .buffering(seconds: configuration.duration.rawValue) : previousState
      } else {
        state = .off
      }
    }

    let outputURL = makeReplayOutputURL()
    do {
      try await Self.writePassthroughMP4(
        samples: packets,
        formatDescription: formatDescription,
        to: outputURL
      )
      CaptureHistoryStore.shared.addCapture(url: outputURL, captureType: .video)
      _ = await QuickAccessManager.shared.addVideo(url: outputURL)
      AppToastManager.shared.show(
        message: L10n.InstantReplay.savedToast,
        style: .success,
        duration: 2.0,
        variant: .compact
      )
      DiagnosticLogger.shared.log(.info, .recording, "Instant replay saved", context: [
        "frames": "\(packets.count)",
        "durationSec": "\(configuration.duration.rawValue)",
      ])
      return outputURL
    } catch {
      DiagnosticLogger.shared.logError(.recording, error, "Instant replay export failed")
      AppToastManager.shared.show(
        message: error.localizedDescription,
        style: .error,
        duration: 3.0,
        variant: .compact
      )
      return nil
    }
  }

  // MARK: - Guards (Privacy & Battery)

  private func installSystemGuardsIfNeeded() {
    if workspaceObserver == nil {
      workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
        forName: NSWorkspace.didActivateApplicationNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          _ = self?.evaluatePauseConditions()
        }
      }
    }
    if lockObserver == nil {
      lockObserver = DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name("com.apple.screenIsLocked"),
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          self?.isScreenLocked = true
          _ = self?.evaluatePauseConditions()
        }
      }
    }
    if unlockObserver == nil {
      unlockObserver = DistributedNotificationCenter.default().addObserver(
        forName: Notification.Name("com.apple.screenIsUnlocked"),
        object: nil,
        queue: .main
      ) { [weak self] _ in
        Task { @MainActor in
          self?.isScreenLocked = false
          _ = self?.evaluatePauseConditions()
        }
      }
    }
    if batteryPollTimer == nil {
      batteryPollTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
        Task { @MainActor in
          _ = self?.evaluatePauseConditions()
        }
      }
    }
  }

  @discardableResult
  private func evaluatePauseConditions() -> Bool {
    guard configuration.enabled else { return true }

    if isScreenLocked {
      pauseAndWipe(newState: .pausedPrivacy(appName: "Lock Screen"))
      return true
    }

    if configuration.clearOnExcludedApp,
       let frontApp = NSWorkspace.shared.frontmostApplication,
       let bundleID = frontApp.bundleIdentifier,
       ClipboardLibraryPreferences.excludedBundleIDs().contains(bundleID) {
      pauseAndWipe(newState: .pausedPrivacy(appName: frontApp.localizedName ?? bundleID))
      return true
    }

    if configuration.pauseOnBattery && Self.isRunningOnBatteryPower() {
      pauseAndWipe(newState: .pausedBattery)
      return true
    }

    // 恢复采集
    if stream == nil {
      Task { @MainActor [weak self] in
        await self?.startCapturePipeline()
      }
    } else {
      state = .buffering(seconds: configuration.duration.rawValue)
    }
    return false
  }

  private func pauseAndWipe(newState: State) {
    ringBuffer.clear()
    stopStreamAndEncoder()
    state = newState
  }

  private func stopAll() {
    ringBuffer.clear()
    stopStreamAndEncoder()
    if let workspaceObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver)
      self.workspaceObserver = nil
    }
    if let lockObserver {
      DistributedNotificationCenter.default().removeObserver(lockObserver)
      self.lockObserver = nil
    }
    if let unlockObserver {
      DistributedNotificationCenter.default().removeObserver(unlockObserver)
      self.unlockObserver = nil
    }
    batteryPollTimer?.invalidate()
    batteryPollTimer = nil
    state = .off
  }

  // MARK: - Capture + Hardware H.264 Pipeline

  private func startCapturePipeline() async {
    guard configuration.enabled else { return }
    stopStreamAndEncoder()

    do {
      let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
      let mainDisplayID = CGMainDisplayID()
      guard let display = content.displays.first(where: { $0.displayID == mainDisplayID }) ?? content.displays.first else {
        return
      }

      let targetSize = Self.scaledDimensions(
        width: display.width,
        height: display.height,
        maxLongEdge: configuration.quality.maxLongEdge
      )

      let encoder = try Self.makeCompressionSession(
        width: targetSize.width,
        height: targetSize.height,
        fps: configuration.quality.fps,
        bitRate: configuration.quality.averageBitRate,
        ringBuffer: ringBuffer
      )
      compressionSession = encoder

      let filter = SCContentFilter(display: display, excludingWindows: [])
      let streamConfig = SCStreamConfiguration()
      streamConfig.width = targetSize.width
      streamConfig.height = targetSize.height
      streamConfig.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(configuration.quality.fps))
      streamConfig.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
      streamConfig.showsCursor = true
      streamConfig.queueDepth = 4

      let output = InstantReplayStreamOutput(compressionSession: encoder)
      let newStream = SCStream(filter: filter, configuration: streamConfig, delegate: nil)
      try newStream.addStreamOutput(output, type: .screen, sampleHandlerQueue: captureQueue)
      try await newStream.startCapture()

      stream = newStream
      streamOutput = output
      state = .buffering(seconds: configuration.duration.rawValue)
    } catch {
      DiagnosticLogger.shared.logError(.recording, error, "Instant replay stream failed to start")
      stopStreamAndEncoder()
    }
  }

  private func stopStreamAndEncoder() {
    if let currentStream = stream {
      stream = nil
      streamOutput = nil
      Task {
        try? await currentStream.stopCapture()
      }
    }
    if let session = compressionSession {
      VTCompressionSessionInvalidate(session)
      compressionSession = nil
    }
  }

  // MARK: - Static Helpers

  nonisolated static func scaledDimensions(width: Int, height: Int, maxLongEdge: Int) -> (width: Int, height: Int) {
    let longEdge = max(width, height)
    guard longEdge > maxLongEdge, longEdge > 0 else {
      return (max(2, width - (width % 2)), max(2, height - (height % 2)))
    }
    let scale = Double(maxLongEdge) / Double(longEdge)
    let w = max(2, Int((Double(width) * scale).rounded()) & ~1)
    let h = max(2, Int((Double(height) * scale).rounded()) & ~1)
    return (w, h)
  }

  nonisolated private static func isRunningOnBatteryPower() -> Bool {
    guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
          !sources.isEmpty
    else { return false }
    for source in sources {
      guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
            let powerState = info[kIOPSPowerSourceStateKey as String] as? String
      else { continue }
      if powerState == (kIOPSBatteryPowerValue as String) {
        return true
      }
    }
    return false
  }

  private func makeReplayOutputURL() -> URL {
    let dir = SandboxFileAccessManager.shared.exportLocationURL
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
    let name = "Rockshot_Replay_\(formatter.string(from: Date())).mp4"
    return dir.appendingPathComponent(name)
  }

  nonisolated private static func makeCompressionSession(
    width: Int,
    height: Int,
    fps: Int,
    bitRate: Int,
    ringBuffer: InstantReplayRingBuffer
  ) throws -> VTCompressionSession {
    var sessionOut: VTCompressionSession?
    let refcon = Unmanaged.passUnretained(ringBuffer).toOpaque()
    let callback: VTCompressionOutputCallback = { outputCallbackRefCon, _, status, _, sampleBuffer in
      guard status == noErr, let sampleBuffer, let outputCallbackRefCon else { return }
      let buffer = Unmanaged<InstantReplayRingBuffer>.fromOpaque(outputCallbackRefCon).takeUnretainedValue()
      let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
      guard pts.isFinite else { return }
      let byteSize = CMSampleBufferGetTotalSampleSize(sampleBuffer)
      let isKeyFrame = InstantReplayService.isKeyFrameSample(sampleBuffer)
      buffer.append(InstantReplayBufferedPacket(
        sampleBuffer: sampleBuffer,
        ptsSeconds: pts,
        byteSize: byteSize,
        isKeyFrame: isKeyFrame
      ))
    }

    let status = VTCompressionSessionCreate(
      allocator: kCFAllocatorDefault,
      width: Int32(width),
      height: Int32(height),
      codecType: kCMVideoCodecType_H264,
      encoderSpecification: nil,
      imageBufferAttributes: nil,
      compressedDataAllocator: nil,
      outputCallback: callback,
      refcon: refcon,
      compressionSessionOut: &sessionOut
    )
    guard status == noErr, let session = sessionOut else {
      throw NSError(domain: "InstantReplay", code: Int(status), userInfo: [NSLocalizedDescriptionKey: "Failed to initialize hardware H.264 encoder"])
    }

    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: NSNumber(value: fps))
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: NSNumber(value: 2.0))
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: NSNumber(value: bitRate))
    VTSessionSetProperty(session, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
    VTCompressionSessionPrepareToEncodeFrames(session)
    return session
  }

  nonisolated private static func isKeyFrameSample(_ sampleBuffer: CMSampleBuffer) -> Bool {
    guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[CFString: Any]],
          let first = attachments.first
    else { return true }
    let notSync = (first[kCMSampleAttachmentKey_NotSync] as? Bool) ?? false
    return !notSync
  }

  nonisolated private static func writePassthroughMP4(
    samples: [CMSampleBuffer],
    formatDescription: CMFormatDescription,
    to outputURL: URL
  ) async throws {
    if FileManager.default.fileExists(atPath: outputURL.path) {
      try? FileManager.default.removeItem(at: outputURL)
    }

    let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: formatDescription)
    input.expectsMediaDataInRealTime = false
    guard writer.canAdd(input) else {
      throw NSError(domain: "InstantReplay", code: -1, userInfo: [NSLocalizedDescriptionKey: "Unable to configure MP4 writer"])
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw writer.error ?? NSError(domain: "InstantReplay", code: -2, userInfo: [NSLocalizedDescriptionKey: "Unable to start MP4 writer"])
    }

    let firstPTS = CMSampleBufferGetPresentationTimeStamp(samples[0])
    writer.startSession(atSourceTime: .zero)

    for sample in samples {
      let pts = CMSampleBufferGetPresentationTimeStamp(sample)
      let adjustedPTS = CMTimeSubtract(pts, firstPTS)
      var timing = CMSampleTimingInfo(
        duration: CMSampleBufferGetDuration(sample),
        presentationTimeStamp: adjustedPTS,
        decodeTimeStamp: .invalid
      )
      var shiftedBuffer: CMSampleBuffer?
      guard CMSampleBufferCreateCopyWithNewTiming(
        allocator: kCFAllocatorDefault,
        sampleBuffer: sample,
        sampleTimingEntryCount: 1,
        sampleTimingArray: &timing,
        sampleBufferOut: &shiftedBuffer
      ) == noErr, let shifted = shiftedBuffer else { continue }

      while !input.isReadyForMoreMediaData {
        try await Task.sleep(nanoseconds: 5_000_000)
      }
      input.append(shifted)
    }

    input.markAsFinished()
    await withCheckedContinuation { continuation in
      writer.finishWriting {
        continuation.resume()
      }
    }
    if writer.status == .failed, let error = writer.error {
      throw error
    }
  }
}

private final class InstantReplayStreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
  private let compressionSession: VTCompressionSession

  init(compressionSession: VTCompressionSession) {
    self.compressionSession = compressionSession
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen,
          sampleBuffer.isValid,
          let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
    else { return }
    let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
    let duration = CMSampleBufferGetDuration(sampleBuffer)
    VTCompressionSessionEncodeFrame(
      compressionSession,
      imageBuffer: pixelBuffer,
      presentationTimeStamp: pts,
      duration: duration,
      frameProperties: nil,
      sourceFrameRefcon: nil,
      infoFlagsOut: nil
    )
  }
}
