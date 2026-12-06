//
//  RecordingUXUpgradeTests.swift
//  RockshotTests
//
/**
 * [INPUT]: Depends on XCTest, AVFoundation, CoreMedia, AppKit, and @testable import Rockshot.
 * [OUTPUT]: Exports RecordingUXUpgradeTests covering default-on Mic & Studio mode, zero-failure mic fallback, ~15Hz PreRecordMicMonitor, 5s RecordingMutedMicGuard, skippable 3-2-1 countdown, 10s Redo-Take guard, Clean-Stage wallpaper shield, and icon audit.
 * [POS]: Comprehensive verification suite for Round-2 Recording UX upgrades in RockshotTests/Features/Recording.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AppKit
import AVFoundation
import CoreMedia
@testable import Rockshot
import XCTest

private nonisolated struct MockMicrophoneAvailabilityChecker: MicrophoneAvailabilityChecking {
  let status: AVAuthorizationStatus
  let grantOnRequest: Bool
  let hasInputDevices: Bool

  func authorizationStatus() -> AVAuthorizationStatus {
    status
  }

  func requestAccess() async -> Bool {
    grantOnRequest
  }

  func hasAvailableInputDevices(preferredDeviceID _: String?) -> Bool {
    hasInputDevices
  }
}

@MainActor
final class RecordingUXUpgradeTests: XCTestCase {
  private var defaults: UserDefaults!

  override func setUp() async throws {
    try await super.setUp()
    defaults = UserDefaultsFactory.make()
  }

  // MARK: - 1. Default Mic ON + Default Studio ON + Zero-Failure Fallback

  func testDefaults_microphoneAndStudioRecordingEnabledByDefault_whileGIFStaysSilent() throws {
    XCTAssertTrue(RecordingToolbarPreferences.captureMicrophone(defaults: defaults))
    XCTAssertTrue(RecordingToolbarPreferences.studioRecording(defaults: defaults))

    let state = RecordingToolbarState(defaults: defaults)
    XCTAssertTrue(state.captureMicrophone)
    XCTAssertTrue(state.studioRecording)
    XCTAssertTrue(state.isStudioRecordingActive)

    // GIF output keeps Studio inactive and suppresses audio/microphone capture.
    state.outputMode = .gif
    XCTAssertFalse(state.isStudioRecordingActive)
    XCTAssertFalse(
      RecordingToolbarPreferences.effectiveCaptureMicrophone(
        outputMode: .gif,
        captureMicrophone: state.captureMicrophone
      )
    )
    XCTAssertFalse(
      RecordingToolbarPreferences.effectiveCaptureSystemAudio(
        outputMode: .gif,
        captureAudio: state.captureAudio
      )
    )
    XCTAssertTrue(
      RecordingToolbarPreferences.effectiveCaptureMicrophone(
        outputMode: .video,
        captureMicrophone: true
      )
    )

    // Default TOML document matches Exporter defaults for capture_microphone & studio_mode.
    let defaultTOML = try SimpleTOMLParser.parse(RockshotConfigurationDefaultDocument.toml())
    XCTAssertEqual(defaultTOML.value(at: "recording", "capture_microphone")?.boolValue, true)
    XCTAssertEqual(defaultTOML.value(at: "recording", "studio_mode")?.boolValue, true)

    let exportedTOML = try SimpleTOMLParser.parse(RockshotConfigurationExporter.exportTOML(defaults: defaults))
    XCTAssertEqual(exportedTOML.value(at: "recording", "capture_microphone")?.boolValue, true)
    XCTAssertEqual(exportedTOML.value(at: "recording", "studio_mode")?.boolValue, true)
  }

  func testGracefulMicFallback_notDeterminedDeniedRestrictedAndMissingDevicesNeverThrow() async {
    // 1. notDetermined -> granted
    let grantedResult = await MicrophoneFallbackResolver.resolve(
      requestedCaptureMicrophone: true,
      outputMode: .video,
      checker: MockMicrophoneAvailabilityChecker(status: .notDetermined, grantOnRequest: true, hasInputDevices: true)
    )
    XCTAssertTrue(grantedResult.effectiveCaptureMicrophone)
    XCTAssertNil(grantedResult.fallbackReason)

    // 2. notDetermined -> denied degrades cleanly without failing
    let declinedResult = await MicrophoneFallbackResolver.resolve(
      requestedCaptureMicrophone: true,
      outputMode: .video,
      checker: MockMicrophoneAvailabilityChecker(status: .notDetermined, grantOnRequest: false, hasInputDevices: true)
    )
    XCTAssertFalse(declinedResult.effectiveCaptureMicrophone)
    XCTAssertEqual(declinedResult.fallbackReason, .permissionDenied)

    // 3. denied & restricted -> degrades cleanly and surfaces amber fallback pill on toolbar state
    let state = RecordingToolbarState(defaults: defaults)
    state.microphoneAvailabilityChecker = MockMicrophoneAvailabilityChecker(
      status: .denied,
      grantOnRequest: false,
      hasInputDevices: true
    )
    await state.evaluatePreRecordMicrophone(isPreRecordMode: true)
    XCTAssertEqual(state.micFallbackReason, .permissionDenied)
    XCTAssertTrue(state.shouldShowMicFallbackBanner)
    XCTAssertFalse(state.micFallbackReason?.bannerText.isEmpty ?? true)
    XCTAssertFalse(state.preRecordMicMonitor.isMonitoring)

    // 4. authorized but zero audio input devices -> degrades cleanly with .noInputDevices
    state.microphoneAvailabilityChecker = MockMicrophoneAvailabilityChecker(
      status: .authorized,
      grantOnRequest: true,
      hasInputDevices: false
    )
    await state.evaluatePreRecordMicrophone(isPreRecordMode: true)
    XCTAssertEqual(state.micFallbackReason, .noInputDevices)
    XCTAssertTrue(state.shouldShowMicFallbackBanner)
    XCTAssertFalse(state.preRecordMicMonitor.isMonitoring)

    // 5. GIF mode suppresses fallback banner cleanly
    state.outputMode = .gif
    await state.evaluatePreRecordMicrophone(isPreRecordMode: true)
    XCTAssertNil(state.micFallbackReason)
    XCTAssertFalse(state.shouldShowMicFallbackBanner)
  }

  // MARK: - 2. Pre-Record ~15Hz Live Mic Level Meter & 5s Muted-Mic Guard

  func testPreRecordMicMonitor_samplesVoiceLevelAt15HzAndStopsOnRecordStart() async throws {
    let silentBuffer = try makeFloatPCMSampleBuffer(amplitude: 0.0)
    let speechBuffer = try makeFloatPCMSampleBuffer(amplitude: 0.25) // ~ -12 dBFS

    let silentMetrics = try XCTUnwrap(RecordingMicLevelMath.rmsAndDBFS(from: silentBuffer))
    XCTAssertLessThanOrEqual(silentMetrics.dbFS, -100)
    XCTAssertEqual(RecordingMicLevelMath.normalizedVoiceLevel(dbFS: silentMetrics.dbFS), 0)

    let speechMetrics = try XCTUnwrap(RecordingMicLevelMath.rmsAndDBFS(from: speechBuffer))
    XCTAssertEqual(speechMetrics.dbFS, -12.04, accuracy: 0.5)
    XCTAssertGreaterThan(RecordingMicLevelMath.normalizedVoiceLevel(dbFS: speechMetrics.dbFS), 0.8)

    let monitor = PreRecordMicMonitor(publishHz: 15.0)
    let state = RecordingToolbarState(defaults: defaults, preRecordMicMonitor: monitor)
    state.microphoneAvailabilityChecker = MockMicrophoneAvailabilityChecker(
      status: .authorized,
      grantOnRequest: true,
      hasInputDevices: true
    )
    await state.evaluatePreRecordMicrophone(isPreRecordMode: true)
    XCTAssertTrue(monitor.isMonitoring)

    // Feed speech buffer at t = 10.0s -> level rises
    monitor.ingestSampleBufferForTesting(speechBuffer, now: 10.0)
    await Task.yield()
    XCTAssertGreaterThan(monitor.normalizedLevel, 0.45)

    // Sub-15Hz sample (20ms later < 66.7ms) is throttled; sample at +80ms updates
    let firstPublished = monitor.normalizedLevel
    monitor.ingestSampleBufferForTesting(speechBuffer, now: 10.02)
    await Task.yield()
    XCTAssertEqual(monitor.normalizedLevel, firstPublished, accuracy: 0.0001)

    monitor.ingestSampleBufferForTesting(speechBuffer, now: 10.10)
    await Task.yield()
    XCTAssertGreaterThan(monitor.normalizedLevel, firstPublished)

    // Starting recording preparation immediately stops the preview monitor and zeros the meter!
    state.isPreparingToRecord = true
    XCTAssertFalse(monitor.isMonitoring)
    XCTAssertEqual(monitor.normalizedLevel, 0)
  }

  func testMutedMicGuard_triggersAfter5sBelowMinus58dBFS_respectsPause_andAutoHidesAboveMinus48dBFS() {
    let guardMonitor = RecordingMutedMicGuard()
    guardMonitor.startMonitoring(now: 100.0)
    XCTAssertFalse(guardMonitor.isWarningVisible)

    // Continuously muted (-64 dBFS < -58 dBFS) up to 4.9s -> no warning yet
    guardMonitor.recordMicrophoneLevel(dbFS: -64.0, now: 102.0)
    guardMonitor.recordMicrophoneLevel(dbFS: -61.0, now: 104.9)
    XCTAssertFalse(guardMonitor.isWarningVisible)

    // Pause at 4.9s for 10 seconds -> paused span must NOT trigger 5s muted-mic toast!
    guardMonitor.pause(now: 104.9)
    guardMonitor.evaluateElapsed(now: 114.9)
    XCTAssertFalse(guardMonitor.isWarningVisible)

    // Resume at 114.9s; 0.2s later total active duration reaches 5.1s -> warning becomes visible!
    guardMonitor.resume(now: 114.9)
    guardMonitor.recordMicrophoneLevel(dbFS: -62.0, now: 115.1)
    XCTAssertTrue(guardMonitor.isWarningVisible)

    // Faint -52 dBFS (still <= -48 dBFS) does not clear warning (hysteresis prevents flicker)
    guardMonitor.recordMicrophoneLevel(dbFS: -52.0, now: 115.5)
    XCTAssertTrue(guardMonitor.isWarningVisible)

    // Voice energy at -44 dBFS (> -48 dBFS) auto-hides the warning immediately!
    guardMonitor.recordMicrophoneLevel(dbFS: -44.0, now: 115.8)
    XCTAssertFalse(guardMonitor.isWarningVisible)

    // Subsequent silence during normal pauses in speech never re-triggers the initial muted-mic warning
    guardMonitor.recordMicrophoneLevel(dbFS: -70.0, now: 122.0)
    XCTAssertFalse(guardMonitor.isWarningVisible)
  }

  func testMutedMicGuard_healthyEarlySpeechPreventsWarningAt5s() {
    let guardMonitor = RecordingMutedMicGuard()
    guardMonitor.startMonitoring(now: 0.0)
    guardMonitor.recordMicrophoneLevel(dbFS: -42.0, now: 1.4) // spoke early
    guardMonitor.recordMicrophoneLevel(dbFS: -72.0, now: 5.5) // quiet later
    guardMonitor.evaluateElapsed(now: 6.0)
    XCTAssertFalse(guardMonitor.isWarningVisible)
  }

  // MARK: - 3. Skippable 3-2-1 Countdown & Non-Capture Sharing Guarantee

  func testRecordingCountdown_ticksSkipWithSpaceOrClickAndCancelWithEsc() {
    let controller = RecordingCountdownController()
    defer { controller.close() }

    // 0s mode starts immediately
    var immediateCount = 0
    controller.start(
      seconds: 0,
      anchorRect: CGRect(x: 100, y: 100, width: 600, height: 400),
      outputMode: .video,
      showWindow: false,
      onComplete: { immediateCount += 1 },
      onCancel: { XCTFail("Should not cancel 0s countdown") }
    )
    XCTAssertEqual(immediateCount, 1)
    XCTAssertFalse(controller.isActive)

    // 3s natural tick progression: 3 -> 2 -> 1 -> complete
    var completed = false
    controller.start(
      seconds: 3,
      anchorRect: CGRect(x: 100, y: 100, width: 600, height: 400),
      outputMode: .video,
      tickInterval: 60,
      showWindow: false,
      onComplete: { completed = true },
      onCancel: { XCTFail("Should not cancel") }
    )
    XCTAssertEqual(controller.remainingSeconds, 3)
    controller.tick()
    XCTAssertEqual(controller.remainingSeconds, 2)
    XCTAssertFalse(completed)
    controller.tick()
    XCTAssertEqual(controller.remainingSeconds, 1)
    XCTAssertFalse(completed)
    controller.tick()
    XCTAssertTrue(completed)
    XCTAssertFalse(controller.isActive)

    // Space (keyCode 49) skips immediately to recording
    var skippedWithSpace = false
    controller.start(
      seconds: 3,
      anchorRect: CGRect(x: 100, y: 100, width: 600, height: 400),
      outputMode: .video,
      tickInterval: 60,
      showWindow: false,
      onComplete: { skippedWithSpace = true },
      onCancel: { XCTFail("Space must skip, not cancel") }
    )
    XCTAssertTrue(controller.handleKeyCode(49))
    XCTAssertTrue(skippedWithSpace)
    XCTAssertFalse(controller.isActive)

    // Esc (keyCode 53) cancels cleanly without firing onComplete
    var cancelledWithEsc = false
    controller.start(
      seconds: 3,
      anchorRect: CGRect(x: 100, y: 100, width: 600, height: 400),
      outputMode: .video,
      tickInterval: 60,
      showWindow: false,
      onComplete: { XCTFail("Esc must cancel, not start") },
      onCancel: { cancelledWithEsc = true }
    )
    XCTAssertTrue(controller.handleKeyCode(53))
    XCTAssertTrue(cancelledWithEsc)
    XCTAssertFalse(controller.isActive)
  }

  func testRecordingCountdownWindow_isNonCapturedAndRegisteredAsRecordingControls() throws {
    try skipIfRunningInCI("Requires onscreen NSPanel and WindowServer")
    let controller = RecordingCountdownController()
    defer { controller.close() }

    controller.start(
      seconds: 3,
      anchorRect: CGRect(x: 200, y: 200, width: 500, height: 320),
      outputMode: .video,
      tickInterval: 60,
      showWindow: true,
      onComplete: {},
      onCancel: {}
    )

    let panel = try XCTUnwrap(controller.windowForTesting)
    XCTAssertEqual(panel.sharingType, .none)
    XCTAssertTrue(
      CaptureChromeWindowRegistry.shared
        .windowIDs(roles: [.recordingControls])
        .contains(CGWindowID(panel.windowNumber))
    )
  }

  // MARK: - 4. 1-Click Restart / Redo Take (<= 10s Instant, > 10s Two-Click, ⌘⇧R)

  func testInlineDiscardGuard_instantRedoAtOrUnder10s_andTwoClickAbove10s() throws {
    var guardState = RecordingInlineDiscardGuard()

    // <= 10s is instant 1-click redo take!
    XCTAssertEqual(guardState.registerTap(for: .restart, elapsedSeconds: 0, now: 10.0), .executeImmediately)
    XCTAssertEqual(guardState.registerTap(for: .restart, elapsedSeconds: 10, now: 12.0), .executeImmediately)

    // > 10s arms confirmation on tap 1, confirms on tap 2 within 3.5s
    XCTAssertEqual(
      guardState.registerTap(for: .restart, elapsedSeconds: 11, now: 20.0),
      .armedConfirmation(.restart)
    )
    XCTAssertEqual(
      guardState.registerTap(for: .restart, elapsedSeconds: 12, now: 21.5),
      .executeConfirmed
    )

    // Expiry after > 3.5s requires re-arming
    XCTAssertEqual(
      guardState.registerTap(for: .restart, elapsedSeconds: 25, now: 30.0),
      .armedConfirmation(.restart)
    )
    XCTAssertEqual(
      guardState.registerTap(for: .restart, elapsedSeconds: 29, now: 34.0),
      .armedConfirmation(.restart)
    )

    // Verify ⌘⇧R key matching
    let cmdShiftR = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command, .shift],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "R",
        charactersIgnoringModifiers: "r",
        isARepeat: false,
        keyCode: 15
      )
    )
    XCTAssertTrue(RecordingCoordinator.matchesCommandShiftR(cmdShiftR))

    let cmdOnlyR = try XCTUnwrap(
      NSEvent.keyEvent(
        with: .keyDown,
        location: .zero,
        modifierFlags: [.command],
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "r",
        charactersIgnoringModifiers: "r",
        isARepeat: false,
        keyCode: 15
      )
    )
    XCTAssertFalse(RecordingCoordinator.matchesCommandShiftR(cmdOnlyR))
  }

  // MARK: - 5. Clean-Stage Instant Wallpaper Shield & Semantic Icon Audit

  func testCleanStageWallpaperShield_sitsStrictlyAboveDesktopIconsAndBelowNormalWindows() throws {
    let shieldLevel = RecordingDesktopWallpaperShieldWindow.desktopShieldWindowLevel.rawValue
    let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
    let normalWindowLevel = Int(CGWindowLevelForKey(.normalWindow))

    XCTAssertEqual(shieldLevel, desktopIconLevel + 1)
    XCTAssertLessThan(shieldLevel, normalWindowLevel)

    // Verify aspect-fill vs aspect-fit wallpaper geometry math
    let screenBounds = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    let fillLayout = DesktopWallpaperDrawLayout.placement(
      imageSize: CGSize(width: 1600, height: 1200),
      in: screenBounds,
      scaling: .scaleProportionallyUpOrDown,
      allowClipping: true
    )
    XCTAssertEqual(fillLayout.drawRect.width, 1920, accuracy: 0.01)
    XCTAssertEqual(fillLayout.drawRect.height, 1440, accuracy: 0.01)

    let fitLayout = DesktopWallpaperDrawLayout.placement(
      imageSize: CGSize(width: 1600, height: 1200),
      in: screenBounds,
      scaling: .scaleProportionallyUpOrDown,
      allowClipping: false
    )
    XCTAssertEqual(fitLayout.drawRect.width, 1440, accuracy: 0.01)
    XCTAssertEqual(fitLayout.drawRect.height, 1080, accuracy: 0.01)

    try skipIfRunningInCI("Requires onscreen NSScreen")
    let screen = try XCTUnwrap(NSScreen.main)
    let controller = RecordingDesktopWallpaperShieldController()
    defer { controller.deactivate() }

    let syntheticImage = NSImage(size: NSSize(width: 64, height: 64))
    controller.activate(screens: [screen], customWallpaperImage: syntheticImage)
    XCTAssertTrue(controller.isActive)
    let shieldWindow = try XCTUnwrap(controller.shieldWindows.first)
    XCTAssertEqual(shieldWindow.sharingType, .readOnly)
    XCTAssertTrue(shieldWindow.ignoresMouseEvents)
    XCTAssertFalse(
      CaptureChromeWindowRegistry.shared
        .windowIDs(roles: [.recordingControls])
        .contains(shieldWindow.shieldWindowID)
    )

    controller.deactivate()
    XCTAssertFalse(controller.isActive)
    XCTAssertTrue(controller.shieldWindows.isEmpty)
  }

  func testRecordingToolbarIcons_areSemanticallyDistinctAndValidSFSymbols() {
    XCTAssertEqual(RecordingCaptureMode.fullscreen.iconName, "display")
    XCTAssertEqual(RecordingCaptureMode.area.iconName, "rectangle.dashed")
    XCTAssertEqual(RecordingCaptureMode.application.iconName, "macwindow")
    XCTAssertNotEqual(RecordingCaptureMode.application.iconName, "square.on.square")

    XCTAssertEqual(RecordingOutputMode.video.iconName, "film")
    XCTAssertEqual(RecordingOutputMode.gif.iconName, "square.stack.3d.forward.dottedline")

    let requiredSymbols = [
      RecordingCaptureMode.fullscreen.iconName,
      RecordingCaptureMode.area.iconName,
      RecordingCaptureMode.application.iconName,
      RecordingOutputMode.video.iconName,
      RecordingOutputMode.gif.iconName,
      "camera.viewfinder",
      "web.camera.fill",
      "web.camera",
      "mic.fill",
      "mic.slash",
      "mic.badge.xmark",
      "speaker.wave.2.fill",
      "speaker.slash",
      "arrow.counterclockwise",
      "trash",
      "stop.fill",
    ]
    for symbol in requiredSymbols {
      XCTAssertNotNil(
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil),
        "Expected valid macOS SF Symbol: \(symbol)"
      )
    }
  }

  // MARK: - Synthetic PCM SampleBuffer Helper

  private func makeFloatPCMSampleBuffer(
    amplitude: Float,
    sampleCount: Int = 480,
    sampleRate: Double = 48_000
  ) throws -> CMSampleBuffer {
    var asbd = AudioStreamBasicDescription(
      mSampleRate: sampleRate,
      mFormatID: kAudioFormatLinearPCM,
      mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
      mBytesPerPacket: 4,
      mFramesPerPacket: 1,
      mBytesPerFrame: 4,
      mChannelsPerFrame: 1,
      mBitsPerChannel: 32,
      mReserved: 0
    )

    var formatDesc: CMAudioFormatDescription?
    let descStatus = CMAudioFormatDescriptionCreate(
      allocator: kCFAllocatorDefault,
      asbd: &asbd,
      layoutSize: 0,
      layout: nil,
      magicCookieSize: 0,
      magicCookie: nil,
      extensions: nil,
      formatDescriptionOut: &formatDesc
    )
    XCTAssertEqual(descStatus, noErr)
    let resolvedFormat = try XCTUnwrap(formatDesc)

    let samples = [Float](repeating: amplitude, count: sampleCount)
    let byteLength = sampleCount * MemoryLayout<Float>.size

    var blockBuffer: CMBlockBuffer?
    let blockStatus = CMBlockBufferCreateWithMemoryBlock(
      allocator: kCFAllocatorDefault,
      memoryBlock: nil,
      blockLength: byteLength,
      blockAllocator: kCFAllocatorDefault,
      customBlockSource: nil,
      offsetToData: 0,
      dataLength: byteLength,
      flags: kCMBlockBufferAssureMemoryNowFlag,
      blockBufferOut: &blockBuffer
    )
    XCTAssertEqual(blockStatus, noErr)
    let resolvedBlock = try XCTUnwrap(blockBuffer)

    try samples.withUnsafeBytes { rawBuffer in
      let baseAddress = try XCTUnwrap(rawBuffer.baseAddress)
      let replaceStatus = CMBlockBufferReplaceDataBytes(
        with: baseAddress,
        blockBuffer: resolvedBlock,
        offsetIntoDestination: 0,
        dataLength: byteLength
      )
      XCTAssertEqual(replaceStatus, noErr)
    }

    var sampleBuffer: CMSampleBuffer?
    let sampleStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
      allocator: kCFAllocatorDefault,
      dataBuffer: resolvedBlock,
      formatDescription: resolvedFormat,
      sampleCount: sampleCount,
      presentationTimeStamp: CMTime(value: 0, timescale: CMTimeScale(sampleRate)),
      packetDescriptions: nil,
      sampleBufferOut: &sampleBuffer
    )
    XCTAssertEqual(sampleStatus, noErr)
    return try XCTUnwrap(sampleBuffer)
  }
}
