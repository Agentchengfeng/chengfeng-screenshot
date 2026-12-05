//
//  SuperStudioVideoTests.swift
//  RockshotTests
//
/**
 * [INPUT]: 依赖 XCTest、AVFoundation、CoreGraphics 与 @testable import Rockshot（VideoEditorSpringKinematics、VideoEditorCursorResolver、VideoEditorMotionBlurEngine、VideoEditorState+StudioPolish）。
 * [OUTPUT]: 提供 SuperStudioVideoTests 单元测试套件，验证二阶弹簧 C¹ 重定目标速度连续性、光标平滑零误差点击锚定、平移+缩放动态模糊耦合与一键大片精修单步撤销。
 * [POS]: RockshotTests/Features/VideoEditor 的物理运镜与大片精修专项回归测试。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AVFoundation
import CoreGraphics
import XCTest
@testable import Rockshot

final class SuperStudioVideoTests: XCTestCase {
  private var tempDirectory: URL!

  override func setUpWithError() throws {
    try super.setUpWithError()
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("SuperStudioVideoTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    tempDirectory = dir
  }

  override func tearDownWithError() throws {
    if let tempDirectory {
      try? FileManager.default.removeItem(at: tempDirectory)
    }
    tempDirectory = nil
    try super.tearDownWithError()
  }

  // ============================================================
  // MARK: - 1. Analytical Second-Order Spring Kinematics & C¹ Continuity
  // ============================================================

  func testSpring1D_closedFormSemigroupExactnessAcrossDampingRegimes() {
    let presets: [VideoEditorSpringParameters] = [
      VideoEditorSpringPreset.snappy.parameters,      // ζ = 0.90 (underdamped)
      VideoEditorSpringPreset.balanced.parameters,    // ζ = 0.95 (underdamped)
      VideoEditorSpringPreset.cinematic.parameters,   // ζ = 1.00 (critically damped)
      VideoEditorSpringParameters(response: 0.40, dampingRatio: 1.18), // overdamped
    ]

    for params in presets {
      let initial = VideoEditorSpringKinematics.SpringState1D(position: -0.35, velocity: 1.4)
      let oneShot = initial.advanced(by: 0.37, target: 0.82, parameters: params)
      let twoStep = initial
        .advanced(by: 0.14, target: 0.82, parameters: params)
        .advanced(by: 0.23, target: 0.82, parameters: params)

      XCTAssertEqual(oneShot.position, twoStep.position, accuracy: 1e-11)
      XCTAssertEqual(oneShot.velocity, twoStep.velocity, accuracy: 1e-10)
    }
  }

  func testSpringCamera_preservesPositionAndVelocityContinuityAcrossRetargets() {
    let transition: TimeInterval = 0.48
    let eps: TimeInterval = 1e-4

    // Case A: Back-to-back touching segments ([1.0...3.0] -> [3.0...5.2])
    let touchingA = ZoomSegment(
      startTime: 1.0,
      duration: 2.0,
      zoomLevel: 2.2,
      zoomCenter: CGPoint(x: 0.24, y: 0.28),
      zoomType: .manual
    )
    let touchingB = ZoomSegment(
      startTime: 3.0,
      duration: 2.2,
      zoomLevel: 2.8,
      zoomCenter: CGPoint(x: 0.76, y: 0.72),
      zoomType: .manual
    )

    let beforeSeam = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 3.0 - eps,
      segments: [touchingA, touchingB],
      autoFocusPaths: [:],
      transitionDuration: transition
    )
    let afterSeam = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 3.0 + eps,
      segments: [touchingA, touchingB],
      autoFocusPaths: [:],
      transitionDuration: transition
    )

    // Must bridge directly without zooming out to 1.0x!
    XCTAssertGreaterThan(beforeSeam.zoomLevel, 2.0)
    XCTAssertGreaterThan(afterSeam.zoomLevel, 2.0)
    XCTAssertEqual(Double(beforeSeam.zoomLevel), Double(afterSeam.zoomLevel), accuracy: 0.005)
    XCTAssertEqual(Double(beforeSeam.center.x), Double(afterSeam.center.x), accuracy: 0.002)
    XCTAssertEqual(Double(beforeSeam.center.y), Double(afterSeam.center.y), accuracy: 0.002)
    XCTAssertEqual(Double(beforeSeam.zoomVelocity), Double(afterSeam.zoomVelocity), accuracy: 0.05)
    XCTAssertEqual(Double(beforeSeam.centerVelocity.dx), Double(afterSeam.centerVelocity.dx), accuracy: 0.02)
    XCTAssertEqual(Double(beforeSeam.centerVelocity.dy), Double(afterSeam.centerVelocity.dy), accuracy: 0.02)

    // Case B: Mid-push-in overlapping retarget ([1.0...4.0] interrupted at t = 1.22 by [1.22...4.5])
    let interrupted = ZoomSegment(
      startTime: 1.0,
      duration: 3.0,
      zoomLevel: 2.0,
      zoomCenter: CGPoint(x: 0.25, y: 0.25),
      zoomType: .manual
    )
    let interrupting = ZoomSegment(
      startTime: 1.22,
      duration: 3.28,
      zoomLevel: 3.0,
      zoomCenter: CGPoint(x: 0.78, y: 0.30),
      zoomType: .manual
    )

    let preInterrupt = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 1.22 - eps,
      segments: [interrupted, interrupting],
      autoFocusPaths: [:],
      transitionDuration: transition
    )
    let postInterrupt = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 1.22 + eps,
      segments: [interrupted, interrupting],
      autoFocusPaths: [:],
      transitionDuration: transition
    )

    XCTAssertGreaterThan(preInterrupt.zoomVelocity, 0.5, "Camera is actively pushing in at t = 1.22")
    XCTAssertEqual(Double(preInterrupt.zoomLevel), Double(postInterrupt.zoomLevel), accuracy: 0.005)
    XCTAssertEqual(Double(preInterrupt.center.x), Double(postInterrupt.center.x), accuracy: 0.002)
    XCTAssertEqual(Double(preInterrupt.zoomVelocity), Double(postInterrupt.zoomVelocity), accuracy: 0.06)
    XCTAssertEqual(Double(preInterrupt.centerVelocity.dx), Double(postInterrupt.centerVelocity.dx), accuracy: 0.03)
    XCTAssertEqual(Double(preInterrupt.centerVelocity.dy), Double(postInterrupt.centerVelocity.dy), accuracy: 0.03)

    // Case C: Mid-zoom-out retarget across a 0.35s gap ([1.0...2.5] -> [2.85...5.0])
    let earlySeg = ZoomSegment(startTime: 1.0, duration: 1.5, zoomLevel: 2.5, zoomCenter: CGPoint(x: 0.3, y: 0.3))
    let reEntrySeg = ZoomSegment(startTime: 2.85, duration: 2.15, zoomLevel: 2.4, zoomCenter: CGPoint(x: 0.7, y: 0.7))

    let preReEntry = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 2.85 - eps,
      segments: [earlySeg, reEntrySeg],
      autoFocusPaths: [:],
      transitionDuration: 0.65
    )
    let postReEntry = VideoEditorAutoFocusEngine.resolvedCameraKinematics(
      at: 2.85 + eps,
      segments: [earlySeg, reEntrySeg],
      autoFocusPaths: [:],
      transitionDuration: 0.65
    )

    XCTAssertEqual(Double(preReEntry.zoomLevel), Double(postReEntry.zoomLevel), accuracy: 0.005)
    XCTAssertEqual(Double(preReEntry.zoomVelocity), Double(postReEntry.zoomVelocity), accuracy: 0.06)
    XCTAssertEqual(Double(preReEntry.centerVelocity.dx), Double(postReEntry.centerVelocity.dx), accuracy: 0.03)
  }

  func testSoftKneeViewportClamping_cushionsEdgeApproachWithContinuousDerivative() {
    let zoomLevel: CGFloat = 2.0
    let halfSpan: CGFloat = 0.5 / zoomLevel // 0.25 -> valid center [0.25 ... 0.75]
    let knee: CGFloat = 0.20

    // Inner linear zone is 1:1 identity
    let inner = VideoEditorSpringKinematics.softClampAxis(0.60, halfSpan: halfSpan, kneeRatio: knee)
    XCTAssertEqual(Double(inner.position), 0.60, accuracy: 1e-6)
    XCTAssertEqual(Double(inner.derivativeScale), 1.0, accuracy: 1e-6)

    // Sweep monotonically toward and past the right screen edge (0.50 -> 0.98)
    var prevPos: CGFloat = 0.50
    var prevSlope: CGFloat = 1.0
    for step in 1 ... 120 {
      let x = 0.50 + CGFloat(step) * 0.004
      let clamped = VideoEditorSpringKinematics.softClampAxis(x, halfSpan: halfSpan, kneeRatio: knee)
      XCTAssertGreaterThanOrEqual(clamped.position, prevPos - 1e-7)
      XCTAssertLessThanOrEqual(clamped.position, 0.75 + 1e-7, "Must never exceed valid viewport bound 0.75")
      XCTAssertLessThanOrEqual(clamped.derivativeScale, prevSlope + 1e-6)
      XCTAssertLessThan(abs(clamped.derivativeScale - prevSlope), 0.06, "Slope must decay smoothly without wall kink")
      prevPos = clamped.position
      prevSlope = clamped.derivativeScale
    }

    // Extreme corner target reaches exact geometric bound 0.75 so corner UI is never cropped off
    let corner = VideoEditorSpringKinematics.softClampAxis(0.95, halfSpan: halfSpan, kneeRatio: knee)
    XCTAssertEqual(Double(corner.position), 0.75, accuracy: 1e-6)
    XCTAssertEqual(Double(corner.derivativeScale), 0.0, accuracy: 1e-6)
  }

  func testAutoFocusFollowMouse_secondOrderSpringStartsFromZeroVelocityOnCursorJump() throws {
    // Cursor stays at (0.5, 0.5) until t = 0.5s, then jumps toward (0.85, 0.20)
    var samples: [RecordedMouseSample] = []
    for i in 0 ... 60 {
      let t = Double(i) / 60.0
      let pt = t < 0.5 ? CGPoint(x: 0.5, y: 0.5) : CGPoint(x: 0.85, y: 0.20)
      samples.append(RecordedMouseSample(time: t, normalizedX: pt.x, normalizedY: pt.y, isInsideCapture: true))
    }
    let metadata = RecordingMetadata(
      captureSize: CGSize(width: 1920, height: 1080),
      samplesPerSecond: 60,
      mouseSamples: samples
    )
    let segment = ZoomSegment(startTime: 0, duration: 1.0, zoomLevel: 2.0, zoomType: .auto, followSpeed: 0.65)
    let path = VideoEditorAutoFocusEngine.buildPath(from: metadata, segment: segment)
    XCTAssertGreaterThan(path.count, 30)

    // Verify finite-difference acceleration at t = 0.5s: first frame after jump accelerates gently
    // rather than snapping to peak velocity instantaneously like a 1st-order filter.
    let idxJump = try XCTUnwrap(path.firstIndex { $0.time >= 0.50 })
    guard idxJump >= 1, idxJump + 4 < path.count else {
      XCTFail("Expected samples after jump")
      return
    }
    func speed(at i: Int) -> Double {
      let dt = max(path[i + 1].time - path[i].time, 1e-5)
      return Double(hypot(path[i + 1].center.x - path[i].center.x, path[i + 1].center.y - path[i].center.y)) / dt
    }
    let vFirstStep = speed(at: idxJump - 1)
    let vPeakLater = (idxJump ..< min(idxJump + 8, path.count - 1)).map(speed).max() ?? 0
    XCTAssertGreaterThan(vPeakLater, vFirstStep * 1.35, "2nd-order spring ramps up velocity smoothly instead of snapping on frame 1")
  }

  // ============================================================
  // MARK: - 2. Cursor Glide Smoothing + Exact Click Coordinate Anchoring
  // ============================================================

  func testCursorGlide_removesHandMicroTremorWhileAnchoringExactClickCoordinates() throws {
    let frameSize = CGSize(width: 1920, height: 1080)

    // 30Hz mouse trajectory from (0.15, 0.20) -> (0.82, 0.76) -> (0.30, 0.65) with injected hand tremor
    var rawSamples: [RecordedMouseSample] = []
    for i in 0 ... 90 {
      let t = Double(i) / 30.0
      let baseX: CGFloat
      let baseY: CGFloat
      if t <= 1.0 {
        let u = CGFloat(t)
        baseX = 0.15 + (0.82 - 0.15) * u
        baseY = 0.20 + (0.76 - 0.20) * u
      } else if t <= 2.0 {
        let u = CGFloat(t - 1.0)
        baseX = 0.82 + (0.30 - 0.82) * u
        baseY = 0.76 + (0.65 - 0.76) * u
      } else {
        baseX = 0.30
        baseY = 0.65
      }
      // Alternating high-frequency hand micro-tremor (±0.012 normalized ≈ ±23px) during movement
      let tremorSign: CGFloat = (i % 2 == 0) ? 1 : -1
      let tremorAmp: CGFloat = (t > 0.1 && t < 1.9) ? 0.012 : 0
      rawSamples.append(
        RecordedMouseSample(
          time: t,
          normalizedX: baseX + tremorSign * tremorAmp,
          normalizedY: baseY - tremorSign * tremorAmp,
          isInsideCapture: true
        )
      )
    }

    // Off-grid click timestamps (between 30Hz poll ticks!) targeting exact UI buttons
    let clickA = RecordedClick(time: 1.011, button: .left, phase: .down, normalizedX: 0.824, normalizedY: 0.762)
    let clickAUp = RecordedClick(time: 1.065, button: .left, phase: .up, normalizedX: 0.824, normalizedY: 0.762)
    let clickB = RecordedClick(time: 2.019, button: .left, phase: .down, normalizedX: 0.302, normalizedY: 0.648)
    let clickBUp = RecordedClick(time: 2.080, button: .left, phase: .up, normalizedX: 0.302, normalizedY: 0.648)
    let capture = RecordingCursorCapture(clicks: [clickA, clickAUp, clickB, clickBUp])

    var smoothSettings = VideoEditorCursorSettings.default
    smoothSettings.smoothing = 0.75
    let smoothResolver = VideoEditorCursorResolver(samples: rawSamples, capture: capture, settings: smoothSettings)

    var rawSettings = VideoEditorCursorSettings.default
    rawSettings.smoothing = 0
    let rawResolver = VideoEditorCursorResolver(samples: rawSamples, capture: capture, settings: rawSettings)

    // 1. Exact click coordinate anchoring (`error == 0pt` at click moments!)
    for click in [clickA, clickAUp, clickB, clickBUp] {
      let frame = try XCTUnwrap(smoothResolver.resolve(sourceTime: click.time))
      let errPx = hypot(
        (frame.position.x - click.normalizedX) * frameSize.width,
        (frame.position.y - click.normalizedY) * frameSize.height
      )
      XCTAssertEqual(
        Double(errPx),
        0.0,
        accuracy: 1e-4,
        "Smoothed cursor must hit exact recorded click target (0.0pt error) at t=\(click.time)"
      )
    }

    // Ripple pulse origin at mouse-down also matches exact click coordinate
    let rippleFrame = try XCTUnwrap(smoothResolver.resolve(sourceTime: clickA.time + 0.05))
    let pulse = try XCTUnwrap(rippleFrame.pulses.first)
    XCTAssertEqual(Double(pulse.point.x), Double(clickA.normalizedX), accuracy: 1e-6)
    XCTAssertEqual(Double(pulse.point.y), Double(clickA.normalizedY), accuracy: 1e-6)

    // 2. Micro-tremor suppression along the movement arc [0.25s ... 0.75s]
    func secondDifferenceRoughness(_ resolver: VideoEditorCursorResolver) -> Double {
      var sum: Double = 0
      let steps = 40
      let tStart = 0.25
      let dt = 0.50 / Double(steps)
      for k in 1 ..< steps {
        guard let p0 = resolver.resolve(sourceTime: tStart + Double(k - 1) * dt)?.position,
              let p1 = resolver.resolve(sourceTime: tStart + Double(k) * dt)?.position,
              let p2 = resolver.resolve(sourceTime: tStart + Double(k + 1) * dt)?.position
        else { continue }
        let ddX = p2.x - 2 * p1.x + p0.x
        let ddY = p2.y - 2 * p1.y + p0.y
        sum += Double(hypot(ddX, ddY))
      }
      return sum
    }

    let rawRoughness = secondDifferenceRoughness(rawResolver)
    let smoothRoughness = secondDifferenceRoughness(smoothResolver)
    XCTAssertLessThan(
      smoothRoughness,
      rawRoughness * 0.35,
      "Velocity-adaptive Gaussian + Catmull-Rom glide must eliminate >65% of hand micro-tremor"
    )
  }

  // ============================================================
  // MARK: - 3. Coupled Pan + Zoom Velocity Motion Blur & Preview Budget
  // ============================================================

  func testMotionBlurEngine_couplesPanAndZoomVelocityAndHonorsInteractivePreviewBudget() {
    let frameSize = CGSize(width: 3840, height: 2160)
    let segment = ZoomSegment(
      startTime: 1.0,
      duration: 3.5,
      zoomLevel: 3.0,
      zoomCenter: CGPoint(x: 0.18, y: 0.22),
      zoomType: .manual
    )
    let settings = VideoEditorMotionBlurSettings(isEnabled: true, shutterStrength: 0.85, cursorBlurEnabled: true)

    // Fast push-in + off-center pan at t = 1.16s
    let previewPlan = VideoEditorMotionBlurEngine.shutterPlan(
      at: 1.16,
      frameDuration: 1.0 / 30.0,
      frameSize: frameSize,
      segments: [segment],
      autoFocusPaths: [:],
      transitionDuration: 0.42,
      settings: settings,
      budget: .interactive
    )
    let exportPlan = VideoEditorMotionBlurEngine.shutterPlan(
      at: 1.16,
      frameDuration: 1.0 / 30.0,
      frameSize: frameSize,
      segments: [segment],
      autoFocusPaths: [:],
      transitionDuration: 0.42,
      settings: settings,
      budget: .export
    )

    XCTAssertTrue(previewPlan.isActive)
    XCTAssertTrue(exportPlan.isActive)
    XCTAssertLessThanOrEqual(previewPlan.taps.count, 15, "Interactive preview tap count must stay strictly bounded")
    XCTAssertGreaterThan(exportPlan.taps.count, previewPlan.taps.count, "Export unlocks denser cinema shutter sampling")

    // Positive signedZoomVelocity during push-in; coupled pan + zoom both active
    XCTAssertGreaterThan(previewPlan.signedZoomVelocity, 0.5)
    XCTAssertGreaterThan(hypot(previewPlan.panVelocityPx.dx, previewPlan.panVelocityPx.dy), 5.0)
    XCTAssertGreaterThan(previewPlan.zoomDeltaRatio, 0.02)

    // Focus of Expansion sits in the top-left quadrant near the stationary target rather than (0.5, 0.5)
    XCTAssertLessThan(previewPlan.zoomCenterNormalized.x, 0.35)
    XCTAssertLessThan(previewPlan.zoomCenterNormalized.y, 0.35)

    // Opposite corner experiences significantly stronger coupled optical flow than the stationary focus corner
    let flowNearTarget = VideoEditorMotionBlurEngine.coupledOpticalFlowPx(
      atNormalizedScreenPoint: previewPlan.zoomCenterNormalized,
      frameSize: frameSize,
      plan: previewPlan
    )
    let flowOppositeCorner = VideoEditorMotionBlurEngine.coupledOpticalFlowPx(
      atNormalizedScreenPoint: CGPoint(x: 0.95, y: 0.95),
      frameSize: frameSize,
      plan: previewPlan
    )
    XCTAssertGreaterThan(
      hypot(flowOppositeCorner.dx, flowOppositeCorner.dy),
      hypot(flowNearTarget.dx, flowNearTarget.dy) * 1.5
    )

    // Pull-out near segment end has negative signedZoomVelocity
    let pullOutPlan = VideoEditorMotionBlurEngine.shutterPlan(
      at: 4.18,
      frameDuration: 1.0 / 30.0,
      frameSize: frameSize,
      segments: [segment],
      autoFocusPaths: [:],
      transitionDuration: 0.42,
      settings: settings,
      budget: .export
    )
    XCTAssertLessThan(pullOutPlan.signedZoomVelocity, -0.2)
  }

  // ============================================================
  // MARK: - 4. 1-Click Studio Polish & 1-Step Undo / Redo Transaction
  // ============================================================

  @MainActor
  func testStudioPolish_appliesAllFourEnhancementsAndUndoesInSingleStep() async throws {
    let videoURL = try await VideoEditorActivityFixture.makeVideoFile(
      in: tempDirectory,
      duration: 12.0,
      audio: false
    )

    // Recording telemetry:
    // - 0.0...2.2s: cursor moves to (0.28, 0.32) and clicks at t = 1.6s
    // - 2.2...6.8s: 4.6s idle stretch (>= 3.0s -> must speed up to 3.0x!)
    // - 6.8...8.5s: cursor glides to (0.74, 0.68) and clicks at t = 7.5s
    // - 8.5...12.0s: 3.5s trailing idle stretch (>= 3.0s -> must speed up to 3.0x!)
    var samples: [RecordedMouseSample] = []
    for i in 0 ... 360 {
      let t = Double(i) / 30.0
      let pt: CGPoint
      if t < 1.5 {
        let u = CGFloat(t / 1.5)
        pt = CGPoint(x: 0.12 + 0.16 * u, y: 0.18 + 0.14 * u)
      } else if t < 6.8 {
        pt = CGPoint(x: 0.28, y: 0.32)
      } else if t < 7.5 {
        let u = CGFloat((t - 6.8) / 0.7)
        pt = CGPoint(x: 0.28 + 0.46 * u, y: 0.32 + 0.36 * u)
      } else {
        pt = CGPoint(x: 0.74, y: 0.68)
      }
      samples.append(RecordedMouseSample(time: t, normalizedX: pt.x, normalizedY: pt.y, isInsideCapture: true))
    }

    let clicks: [RecordedClick] = [
      RecordedClick(time: 1.60, button: .left, phase: .down, normalizedX: 0.28, normalizedY: 0.32),
      RecordedClick(time: 1.66, button: .left, phase: .up, normalizedX: 0.28, normalizedY: 0.32),
      RecordedClick(time: 7.50, button: .left, phase: .down, normalizedX: 0.74, normalizedY: 0.68),
      RecordedClick(time: 7.56, button: .left, phase: .up, normalizedX: 0.74, normalizedY: 0.68),
    ]
    let metadata = RecordingMetadata(
      captureSize: CGSize(width: 1920, height: 1080),
      samplesPerSecond: 30,
      mouseSamples: samples,
      cursorCapture: RecordingCursorCapture(clicks: clicks),
      isCursorBaked: false
    )

    let state = VideoEditorState(
      url: videoURL,
      sessionData: VideoEditorSessionData(
        sourceSnapshotURL: videoURL,
        recordingMetadata: metadata,
        clips: [TimelineClip(source: .primary, sourceDuration: 12.0)]
      )
    )
    await state.loadMetadata()

    // Baseline assertions before Studio Polish
    XCTAssertTrue(state.zoomSegments.isEmpty)
    XCTAssertTrue(state.speedSegments.isEmpty)
    XCTAssertEqual(state.backgroundStyle, .none)
    XCTAssertEqual(state.backgroundPadding, 0)
    XCTAssertFalse(state.cursorSettings.hideWhenIdle)
    XCTAssertFalse(state.motionBlurSettings.isEnabled)
    XCTAssertFalse(state.canUndo)
    XCTAssertFalse(state.hasUnsavedChanges)

    // Execute 1-Click Studio Polish
    let result = state.applyStudioPolish()
    XCTAssertTrue(result.didApplyAnyChange)
    XCTAssertGreaterThanOrEqual(result.addedZoomCount, 2)
    XCTAssertTrue(result.didConfigureCursorGlide)
    XCTAssertTrue(result.didEnableMotionBlur)
    XCTAssertGreaterThanOrEqual(result.addedIdleSpeedCount, 2)
    XCTAssertTrue(result.didApplySilkBackdrop)

    // ① Smart Auto-Zoom + Motion Blur
    XCTAssertGreaterThanOrEqual(state.zoomSegments.count, 2)
    XCTAssertTrue(state.zoomSegments.allSatisfy(\.isSmartAutoZoom))
    XCTAssertTrue(state.motionBlurSettings.isEnabled)

    // ② Smooth Cursor Glide & Idle Cursor Auto-Hide
    XCTAssertTrue(state.cursorSettings.hideWhenIdle)
    XCTAssertGreaterThanOrEqual(state.cursorSettings.smoothing, VideoEditorState.studioPolishCursorSmoothing)

    // ③ Long Idle Stretches (≥3s -> 3x)
    XCTAssertGreaterThanOrEqual(state.speedSegments.count, 2)
    for seg in state.speedSegments {
      XCTAssertEqual(seg.rate, 3.0, accuracy: 1e-4, "Idle stretches >=3s must speed up to 3.0x")
    }

    // ④ Silk Auto Backdrop with Concentric Corner Radius & Soft Shadow
    if case .gradient(let preset) = state.backgroundStyle {
      XCTAssertNotNil(preset.spec.flow, "Studio Polish must apply a Silk fluid backdrop")
    } else {
      XCTFail("Expected Silk gradient backdrop, got \(state.backgroundStyle)")
    }
    XCTAssertGreaterThan(state.backgroundPadding, 0)
    XCTAssertGreaterThanOrEqual(state.backgroundCornerRadius, 12)
    XCTAssertGreaterThan(state.backgroundShadowIntensity, 0.3)
    XCTAssertTrue(state.isStudioPolishApplied)
    XCTAssertTrue(state.hasUnsavedChanges)
    XCTAssertTrue(state.canUndo)

    // SINGLE-STEP UNDO: one `undo()` must revert ALL 4 subsystems and drain the undo stack!
    state.undo()

    XCTAssertFalse(state.canUndo, "Entire Studio Polish must revert in ONE single undo step")
    XCTAssertTrue(state.canRedo)
    XCTAssertTrue(state.zoomSegments.isEmpty)
    XCTAssertFalse(state.motionBlurSettings.isEnabled)
    XCTAssertFalse(state.cursorSettings.hideWhenIdle)
    XCTAssertEqual(state.cursorSettings.smoothing, VideoEditorCursorSettings.default.smoothing, accuracy: 1e-6)
    XCTAssertTrue(state.speedSegments.isEmpty)
    XCTAssertEqual(state.backgroundStyle, .none)
    XCTAssertEqual(state.backgroundPadding, 0)
    XCTAssertEqual(state.backgroundCornerRadius, 0)
    XCTAssertEqual(state.backgroundShadowIntensity, 0)
    XCTAssertFalse(state.hasUnsavedChanges)

    // SINGLE-STEP REDO: one `redo()` restores all 4 enhancements!
    state.redo()
    XCTAssertTrue(state.isStudioPolishApplied)
    XCTAssertGreaterThanOrEqual(state.zoomSegments.count, 2)
    XCTAssertGreaterThanOrEqual(state.speedSegments.count, 2)
    XCTAssertNotEqual(state.backgroundStyle, .none)

    // Undo again and verify the async `performStudioPolish()` UI pathway also commits as 1 undo step
    state.undo()
    XCTAssertFalse(state.canUndo)
    let asyncResult = await state.performStudioPolish()
    XCTAssertTrue(asyncResult.didApplyAnyChange)
    XCTAssertTrue(state.isStudioPolishApplied)
    state.undo()
    XCTAssertFalse(state.canUndo)
    XCTAssertTrue(state.zoomSegments.isEmpty)
    XCTAssertTrue(state.speedSegments.isEmpty)
    XCTAssertEqual(state.backgroundStyle, .none)
  }

  @MainActor
  func testStudioPolish_preservesExistingCustomBackdropWhenNotBare() async throws {
    let videoURL = try await VideoEditorActivityFixture.makeVideoFile(
      in: tempDirectory,
      duration: 6.0,
      audio: false
    )
    let state = VideoEditorState(url: videoURL)
    await state.loadMetadata()

    var customFrame = state.frameSettings
    customFrame.style = .gradient(.ember)
    customFrame.padding = 42
    customFrame.cornerRadius = 16
    customFrame.shadowIntensity = 0.25
    state.setFrameSettings(customFrame)

    let summary = state.applyStudioPolish()
    XCTAssertFalse(summary.didApplySilkBackdrop, "Existing user backdrop must not be overwritten")
    XCTAssertEqual(state.backgroundStyle, .gradient(.ember))
    XCTAssertEqual(state.backgroundPadding, 42)
  }
}
