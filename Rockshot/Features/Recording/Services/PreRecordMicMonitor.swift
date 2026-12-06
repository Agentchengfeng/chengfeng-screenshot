//
//  PreRecordMicMonitor.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on AVFoundation, CoreMedia, MicrophoneAudioCapturer, RecordingMicrophoneDeviceProvider, and MicrophoneFallbackReason.
 * [OUTPUT]: Exports RecordingMicLevelMath, MicrophoneAvailabilityChecking, MicrophoneFallbackResolver, and PreRecordMicMonitor (~15Hz RMS preview meter).
 * [POS]: Pre-record microphone availability & live level service inside Features/Recording/Services; stops preview capture before ScreenRecordingManager starts.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AVFoundation
import Combine
import CoreMedia
import Foundation

// MARK: - Pure RMS & dBFS Math

nonisolated enum RecordingMicLevelMath {
  static let silenceFloorDBFS: Float = -120.0
  static let previewMinDBFS: Float = -52.0
  static let previewMaxDBFS: Float = -8.0

  static func dbFS(fromRMS rms: Float) -> Float {
    guard rms > 1e-6 else { return silenceFloorDBFS }
    return max(silenceFloorDBFS, 20.0 * log10(rms))
  }

  static func normalizedVoiceLevel(dbFS: Float) -> Float {
    guard dbFS > previewMinDBFS else { return 0 }
    let linear = (dbFS - previewMinDBFS) / (previewMaxDBFS - previewMinDBFS)
    return min(1.0, max(0.0, linear))
  }

  static func rmsAndDBFS(from sampleBuffer: CMSampleBuffer) -> (rms: Float, dbFS: Float)? {
    guard let rms = rms(from: sampleBuffer) else { return nil }
    return (rms, dbFS(fromRMS: rms))
  }

  /// Computes root-mean-square amplitude across all channels/frames of an LPCM `CMSampleBuffer`.
  static func rms(from sampleBuffer: CMSampleBuffer) -> Float? {
    guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer) else {
      return nil
    }
    let format = AVAudioFormat(cmAudioFormatDescription: formatDesc)
    let frames = CMSampleBufferGetNumSamples(sampleBuffer)
    guard frames > 0,
          let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
      return nil
    }
    pcm.frameLength = AVAudioFrameCount(frames)
    guard CMSampleBufferCopyPCMDataIntoAudioBufferList(
      sampleBuffer,
      at: 0,
      frameCount: Int32(frames),
      into: pcm.mutableAudioBufferList
    ) == noErr else {
      return nil
    }

    let asbd = format.streamDescription.pointee
    let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
    let bits = asbd.mBitsPerChannel
    let buffers = UnsafeMutableAudioBufferListPointer(pcm.mutableAudioBufferList)

    var sumSquares: Double = 0
    var total = 0

    for buffer in buffers {
      guard let data = buffer.mData else { continue }
      let byteCount = Int(buffer.mDataByteSize)
      if isFloat, bits == 32 {
        let count = byteCount / MemoryLayout<Float>.size
        let ptr = data.assumingMemoryBound(to: Float.self)
        for i in 0 ..< count {
          let s = ptr[i]
          sumSquares += Double(s * s)
        }
        total += count
      } else if !isFloat, bits == 16 {
        let count = byteCount / MemoryLayout<Int16>.size
        let ptr = data.assumingMemoryBound(to: Int16.self)
        let scale = Float(Int16.max)
        for i in 0 ..< count {
          let s = Float(ptr[i]) / scale
          sumSquares += Double(s * s)
        }
        total += count
      } else if !isFloat, bits == 32 {
        let count = byteCount / MemoryLayout<Int32>.size
        let ptr = data.assumingMemoryBound(to: Int32.self)
        let scale = Float(Int32.max)
        for i in 0 ..< count {
          let s = Float(ptr[i]) / scale
          sumSquares += Double(s * s)
        }
        total += count
      }
    }

    guard total > 0 else { return nil }
    return Float((sumSquares / Double(total)).squareRoot())
  }
}

// MARK: - Microphone Availability & Zero-Failure Fallback Resolver

nonisolated protocol MicrophoneAvailabilityChecking: Sendable {
  func authorizationStatus() -> AVAuthorizationStatus
  func requestAccess() async -> Bool
  func hasAvailableInputDevices(preferredDeviceID: String?) -> Bool
}

nonisolated struct SystemMicrophoneAvailabilityChecker: MicrophoneAvailabilityChecking {
  func authorizationStatus() -> AVAuthorizationStatus {
    AVCaptureDevice.authorizationStatus(for: .audio)
  }

  func requestAccess() async -> Bool {
    // Avoid blocking headless XCTest runs on macOS TCC system prompts unless injected.
    if NSClassFromString("XCTestCase") != nil {
      return AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    }
    return await AVCaptureDevice.requestAccess(for: .audio)
  }

  func hasAvailableInputDevices(preferredDeviceID: String?) -> Bool {
    RecordingMicrophoneDeviceProvider.captureDevice(matching: preferredDeviceID) != nil
  }
}

nonisolated struct MicrophoneResolutionResult: Equatable, Sendable {
  let effectiveCaptureMicrophone: Bool
  let fallbackReason: MicrophoneFallbackReason?

  var didDegrade: Bool { fallbackReason != nil }
}

nonisolated enum MicrophoneFallbackResolver {
  /// Resolves effective microphone capture without EVER failing or throwing:
  /// - GIF output mode always stays silent (`effectiveCaptureMicrophone == false`, `fallbackReason == nil`).
  /// - `.notDetermined` requests permission cleanly; denial degrades to `false` + `.permissionDenied`.
  /// - `.denied` / `.restricted` degrades to `false` + `.permissionDenied`.
  /// - Zero input devices degrades to `false` + `.noInputDevices`.
  static func resolve(
    requestedCaptureMicrophone: Bool,
    outputMode: RecordingOutputMode = .video,
    preferredDeviceID: String? = nil,
    checker: MicrophoneAvailabilityChecking = SystemMicrophoneAvailabilityChecker()
  ) async -> MicrophoneResolutionResult {
    guard outputMode != .gif, requestedCaptureMicrophone else {
      return MicrophoneResolutionResult(effectiveCaptureMicrophone: false, fallbackReason: nil)
    }

    let status = checker.authorizationStatus()
    switch status {
    case .notDetermined:
      let granted = await checker.requestAccess()
      guard granted else {
        return MicrophoneResolutionResult(
          effectiveCaptureMicrophone: false,
          fallbackReason: .permissionDenied
        )
      }
    case .denied, .restricted:
      return MicrophoneResolutionResult(
        effectiveCaptureMicrophone: false,
        fallbackReason: .permissionDenied
      )
    case .authorized:
      break
    @unknown default:
      return MicrophoneResolutionResult(
        effectiveCaptureMicrophone: false,
        fallbackReason: .permissionDenied
      )
    }

    guard checker.hasAvailableInputDevices(preferredDeviceID: preferredDeviceID) else {
      return MicrophoneResolutionResult(
        effectiveCaptureMicrophone: false,
        fallbackReason: .noInputDevices
      )
    }

    return MicrophoneResolutionResult(effectiveCaptureMicrophone: true, fallbackReason: nil)
  }
}

// MARK: - Pre-Record ~15Hz Live Microphone Monitor

private nonisolated final class PreRecordSampleProcessor: NSObject, MicrophoneAudioCapturerDelegate, @unchecked Sendable {
  private let queue = DispatchQueue(label: "ai.qiaomu.rockshot.recording.prerecord-mic-meter", qos: .userInteractive)
  private let publishInterval: CFAbsoluteTime
  private var smoothedLevel: Float = 0
  private var lastPublishTime: CFAbsoluteTime = 0
  private let onUpdate: @Sendable (Float, Float) -> Void

  init(
    publishHz: Double = 15.0,
    onUpdate: @escaping @Sendable (Float, Float) -> Void
  ) {
    self.publishInterval = publishHz > 0 ? (1.0 / publishHz) : 0
    self.onUpdate = onUpdate
    super.init()
  }

  func microphoneCapturer(_ capturer: MicrophoneAudioCapturer, didOutput sampleBuffer: CMSampleBuffer) {
    ingest(sampleBuffer)
  }

  func ingest(_ sampleBuffer: CMSampleBuffer, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
    guard let metrics = RecordingMicLevelMath.rmsAndDBFS(from: sampleBuffer) else { return }
    ingest(dbFS: metrics.dbFS, now: now)
  }

  func ingest(dbFS: Float, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
    queue.async { [weak self] in
      guard let self else { return }
      let rawLevel = RecordingMicLevelMath.normalizedVoiceLevel(dbFS: dbFS)
      let blend: Float = rawLevel > self.smoothedLevel ? 0.58 : 0.24
      self.smoothedLevel = self.smoothedLevel * (1.0 - blend) + rawLevel * blend
      let clamped = self.smoothedLevel < 0.02 ? 0 : min(1.0, self.smoothedLevel)

      guard now - self.lastPublishTime >= self.publishInterval else { return }
      self.lastPublishTime = now
      self.onUpdate(clamped, dbFS)
    }
  }

  func reset() {
    queue.async { [weak self] in
      self?.smoothedLevel = 0
      self?.lastPublishTime = 0
    }
  }

  func flushForTesting() {
    queue.sync {}
  }
}

@MainActor
final class PreRecordMicMonitor: ObservableObject {
  static let targetPublishHz: Double = 15.0

  @Published private(set) var normalizedLevel: Float = 0
  @Published private(set) var dbFS: Float = RecordingMicLevelMath.silenceFloorDBFS
  @Published private(set) var isMonitoring: Bool = false

  private let captureSessionFactory: MicrophoneCaptureSessionFactory
  private let allowHardwareCaptureInTests: Bool
  private var capturer: MicrophoneAudioCapturer?
  private var activeDeviceID: String?
  private var processor: PreRecordSampleProcessor?

  init(
    publishHz: Double = PreRecordMicMonitor.targetPublishHz,
    captureSessionFactory: MicrophoneCaptureSessionFactory = AVFoundationMicrophoneCaptureSessionFactory(),
    allowHardwareCaptureInTests: Bool = false
  ) {
    self.captureSessionFactory = captureSessionFactory
    self.allowHardwareCaptureInTests = allowHardwareCaptureInTests
    self.processor = PreRecordSampleProcessor(publishHz: publishHz) { [weak self] level, decibels in
      Task { @MainActor [weak self] in
        guard let self, self.isMonitoring else { return }
        self.normalizedLevel = level
        self.dbFS = decibels
      }
    }
  }

  func start(deviceID: String?) {
    let normalizedID = RecordingMicrophoneDeviceProvider.normalizedCaptureDeviceID(deviceID)
    if isMonitoring, activeDeviceID == normalizedID {
      return
    }

    stop()
    activeDeviceID = normalizedID
    isMonitoring = true

    if NSClassFromString("XCTestCase") != nil, !allowHardwareCaptureInTests {
      return
    }

    let newCapturer = MicrophoneAudioCapturer(
      preferredDeviceID: normalizedID,
      captureSessionFactory: captureSessionFactory
    )
    newCapturer.delegate = processor
    capturer = newCapturer
    newCapturer.start()
  }

  func stop() {
    let hadCapturer = capturer != nil || isMonitoring
    capturer?.delegate = nil
    capturer?.stop()
    capturer = nil
    activeDeviceID = nil
    isMonitoring = false
    processor?.reset()
    if hadCapturer {
      normalizedLevel = 0
      dbFS = RecordingMicLevelMath.silenceFloorDBFS
    }
  }

  func ingestSampleBufferForTesting(_ sampleBuffer: CMSampleBuffer, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
    processor?.ingest(sampleBuffer, now: now)
    processor?.flushForTesting()
  }

  func ingestDecibelsForTesting(_ decibels: Float, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
    processor?.ingest(dbFS: decibels, now: now)
    processor?.flushForTesting()
  }
}
