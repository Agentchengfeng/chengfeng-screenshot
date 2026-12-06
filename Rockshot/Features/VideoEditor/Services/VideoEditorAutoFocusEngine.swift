//
//  VideoEditorAutoFocusEngine.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、Foundation，以及 RecordingMetadata、ZoomSegment、TimelineSequence 与 VideoEditorSpringKinematics。
 * [OUTPUT]: 提供 VideoEditorAutoFocusEngine 与 VideoEditorAutoFocusWorker（智能跟随路径二阶弹簧生成、时间轴重映射与跨段相机状态解析）。
 * [POS]: VideoEditor/Services 的智能镜头路径构建器与相机状态统一查询入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum VideoEditorAutoFocusEngine {
  struct AutoFocusAccuracyMetrics {
    let sampleCount: Int
    let lockAccuracy: Double
    let visibilityRate: Double
    let meanError: Double
  }

  static func buildPath(
    from metadata: RecordingMetadata,
    segment: ZoomSegment
  ) -> [AutoFocusCameraSample] {
    guard segment.isAutoMode else { return [] }

    if let smartKeyframes = segment.smartKeyframes, !smartKeyframes.isEmpty {
      return buildSmartSplinePath(from: smartKeyframes, zoomLevel: segment.zoomLevel)
    }

    let settings = segment.autoFocusSettings
    let samples = canonicalSamples(from: metadata)
    guard samples.count >= 2 else { return [] }

    let zoomLevel = settings.zoomLevel.clamped(to: AutoFocusSettings.zoomRange)
    let cropHalfWidth = 0.5 / zoomLevel
    let cropHalfHeight = 0.5 / zoomLevel
    let safeHalfWidth = max(cropHalfWidth * settings.focusMargin.clamped(to: AutoFocusSettings.focusMarginRange), 0.02)
    let safeHalfHeight = max(
      cropHalfHeight * settings.focusMargin.clamped(to: AutoFocusSettings.focusMarginRange),
      0.02
    )

    var lastVisiblePoint = samples.first(where: \.isInsideCapture)?.point.clampedToUnitRect
      ?? CGPoint(x: 0.5, y: 0.5)
    var currentCenter = clampCenter(
      lastVisiblePoint,
      cropHalfWidth: cropHalfWidth,
      cropHalfHeight: cropHalfHeight
    )

    let minimumDelta = 1.0 / Double(max(metadata.samplesPerSecond, 1))
    let maxResampleStep: TimeInterval = 1.0 / 60.0
    var spring2D = VideoEditorSpringKinematics.SpringState2D(point: currentCenter, velocity: .zero)
    var path: [AutoFocusCameraSample] = [
      AutoFocusCameraSample(time: samples[0].time, center: currentCenter),
    ]

    var previousTime = samples[0].time
    var previousCursorPoint = samples[0].point.clampedToUnitRect
    let clampedFollowSpeed = settings.followSpeed.clamped(to: AutoFocusSettings.followSpeedRange)

    for sample in samples.dropFirst() {
      if Task.isCancelled { return [] }
      let cursorPoint = sample.point.clampedToUnitRect
      if sample.isInsideCapture {
        lastVisiblePoint = cursorPoint
      }

      let cursorTarget = sample.isInsideCapture ? cursorPoint : lastVisiblePoint
      let deltaTime = max(sample.time - previousTime, minimumDelta)
      let filteredCursorTarget = clampedCursorPoint(
        from: previousCursorPoint,
        to: cursorTarget,
        deltaTime: deltaTime
      )
      let stepCount = max(1, Int(ceil(deltaTime / maxResampleStep)))
      let motion = motionIntensity(
        from: previousCursorPoint,
        to: filteredCursorTarget,
        deltaTime: deltaTime
      )
      let stepDt = deltaTime / Double(stepCount)
      let springParams = VideoEditorSpringParameters.forCursorFollow(
        followSpeed: clampedFollowSpeed,
        motionIntensity: motion
      )

      for step in 1 ... stepCount {
        let progress = CGFloat(step) / CGFloat(stepCount)
        let interpolatedCursor = interpolate(
          from: previousCursorPoint,
          to: filteredCursorTarget,
          progress: progress
        )
        let adaptiveSafeHalfWidth = max(safeHalfWidth * (1 - 0.45 * motion), 0.015)
        let adaptiveSafeHalfHeight = max(safeHalfHeight * (1 - 0.45 * motion), 0.015)

        let targetCenter = deadZoneAdjustedCenter(
          currentCenter: currentCenter,
          cursorPoint: interpolatedCursor,
          safeHalfWidth: adaptiveSafeHalfWidth,
          safeHalfHeight: adaptiveSafeHalfHeight,
          cropHalfWidth: cropHalfWidth,
          cropHalfHeight: cropHalfHeight
        )

        spring2D = spring2D.advanced(by: stepDt, target: targetCenter, parameters: springParams)
        let softClamped = VideoEditorSpringKinematics.softClampViewportCenter(
          spring2D.point,
          zoomLevel: zoomLevel,
          velocity: spring2D.velocity,
          kneeRatio: springParams.edgeSoftKnee
        )
        currentCenter = softClamped.center
        spring2D = VideoEditorSpringKinematics.SpringState2D(
          point: currentCenter,
          velocity: softClamped.velocity
        )

        path.append(
          AutoFocusCameraSample(
            time: previousTime + (deltaTime * Double(step) / Double(stepCount)),
            center: currentCenter
          )
        )
      }

      previousTime = sample.time
      previousCursorPoint = filteredCursorTarget
    }

    return deduplicated(path)
  }

  static func evaluatePathQuality(
    metadata: RecordingMetadata,
    segment: ZoomSegment,
    path: [AutoFocusCameraSample],
    lockThreshold: CGFloat = 0.08
  ) -> AutoFocusAccuracyMetrics {
    let samples = canonicalSamples(from: metadata)
      .filter { $0.time >= segment.startTime && $0.time <= segment.endTime }
    guard !samples.isEmpty else {
      return AutoFocusAccuracyMetrics(sampleCount: 0, lockAccuracy: 0, visibilityRate: 0, meanError: 0)
    }

    let zoomLevel = segment.zoomLevel.clamped(to: AutoFocusSettings.zoomRange)
    let cropHalfWidth = 0.5 / zoomLevel
    let cropHalfHeight = 0.5 / zoomLevel

    var lockedSamples = 0
    var visibleSamples = 0
    var totalError: Double = 0

    for sample in samples {
      let centerPoint = path.isEmpty ? segment.zoomCenter : center(at: sample.time, in: path)
      let dx = sample.point.x - centerPoint.x
      let dy = sample.point.y - centerPoint.y
      let distance = sqrt(dx * dx + dy * dy)
      totalError += distance

      if distance <= lockThreshold {
        lockedSamples += 1
      }

      if abs(dx) <= cropHalfWidth, abs(dy) <= cropHalfHeight {
        visibleSamples += 1
      }
    }

    let totalCount = samples.count
    return AutoFocusAccuracyMetrics(
      sampleCount: totalCount,
      lockAccuracy: Double(lockedSamples) / Double(totalCount),
      visibilityRate: Double(visibleSamples) / Double(totalCount),
      meanError: totalError / Double(totalCount)
    )
  }

  static func cameraState(
    at time: TimeInterval,
    segment: ZoomSegment,
    path: [AutoFocusCameraSample],
    transitionDuration: TimeInterval
  ) -> VideoEditorCameraState {
    VideoEditorSpringKinematics.evaluateCamera(
      at: time,
      segments: [segment],
      autoFocusPaths: path.isEmpty ? [:] : [segment.id: path],
      transitionDuration: transitionDuration,
      edgeSoftKnee: 0
    ).cameraState
  }

  static func resolvedCameraState(
    at time: TimeInterval,
    segments: [ZoomSegment],
    autoFocusPaths: [UUID: [AutoFocusCameraSample]],
    transitionDuration: TimeInterval
  ) -> VideoEditorCameraState {
    resolvedCameraKinematics(
      at: time,
      segments: segments,
      autoFocusPaths: autoFocusPaths,
      transitionDuration: transitionDuration
    ).cameraState
  }

  static func resolvedCameraKinematics(
    at time: TimeInterval,
    segments: [ZoomSegment],
    autoFocusPaths: [UUID: [AutoFocusCameraSample]],
    transitionDuration: TimeInterval,
    dampingRatio: Double? = nil,
    edgeSoftKnee: CGFloat = 0.16
  ) -> VideoEditorSpringKinematics.CameraKinematicsSample {
    VideoEditorSpringKinematics.evaluateCamera(
      at: time,
      segments: segments,
      autoFocusPaths: autoFocusPaths,
      transitionDuration: transitionDuration,
      dampingRatio: dampingRatio,
      edgeSoftKnee: edgeSoftKnee
    )
  }

  static func trimmedPath(
    _ path: [AutoFocusCameraSample],
    trimStart: TimeInterval,
    trimEnd: TimeInterval
  ) -> [AutoFocusCameraSample] {
    guard !path.isEmpty, trimEnd > trimStart else { return [] }

    let startSample = sampleState(at: trimStart, in: path)
    let endSample = sampleState(at: trimEnd, in: path)

    var trimmed = path
      .filter { $0.time > trimStart && $0.time < trimEnd }
      .map { sample in
        AutoFocusCameraSample(
          time: sample.time - trimStart,
          center: sample.center,
          zoomMultiplier: sample.zoomMultiplier
        )
      }

    trimmed.insert(
      AutoFocusCameraSample(time: 0, center: startSample.center, zoomMultiplier: startSample.zoomMultiplier),
      at: 0
    )
    trimmed.append(
      AutoFocusCameraSample(time: trimEnd - trimStart, center: endSample.center, zoomMultiplier: endSample.zoomMultiplier)
    )

    return deduplicated(trimmed)
  }

  /// Remap a SEQUENCE-relative path onto the output (speed-scaled) timeline.
  /// `toOutput` is monotonic increasing so sample order is preserved.
  static func scaledPath(
    _ path: [AutoFocusCameraSample],
    map: TimelineSequenceMap
  ) -> [AutoFocusCameraSample] {
    guard !path.isEmpty else { return [] }
    let scaled = path.map { sample in
      AutoFocusCameraSample(
        time: map.toOutput(sample.time),
        center: sample.center,
        zoomMultiplier: sample.zoomMultiplier
      )
    }
    return deduplicated(scaled)
  }

  /// Remap an absolute source-time path onto the structural timeline. This is used
  /// by live preview, where the playhead remains on the stable structural axis.
  /// Primary placements contribute source samples; inserted clips hold the last
  /// known center so an auto segment does not jump while crossing an inserted clip.
  static func timelinePath(
    _ path: [AutoFocusCameraSample],
    placements: [TimelineSequence.Placement]
  ) -> [AutoFocusCameraSample] {
    guard !path.isEmpty else { return [] }

    var adjusted: [AutoFocusCameraSample] = []
    for placement in placements where placement.duration > 0.0001 {
      if Task.isCancelled { return [] }
      if placement.clip.isPrimary {
        let sourceStart = placement.clip.sourceStart
        let sourceEnd = placement.clip.sourceEnd
        let startState = sampleState(at: sourceStart, in: path)
        adjusted.append(
          AutoFocusCameraSample(
            time: placement.activeStart,
            center: startState.center,
            zoomMultiplier: startState.zoomMultiplier
          )
        )

        adjusted.append(contentsOf: path.compactMap { sample in
          guard sample.time > sourceStart, sample.time < sourceEnd else { return nil }
          return AutoFocusCameraSample(
            time: placement.sequenceTime(atSource: sample.time),
            center: sample.center,
            zoomMultiplier: sample.zoomMultiplier
          )
        })

        let endState = sampleState(at: sourceEnd, in: path)
        adjusted.append(
          AutoFocusCameraSample(
            time: placement.activeEnd,
            center: endState.center,
            zoomMultiplier: endState.zoomMultiplier
          )
        )
      } else {
        let fallback = sampleState(at: 0, in: path)
        let holdCenter = adjusted.last?.center ?? fallback.center
        let holdZoom = adjusted.last?.zoomMultiplier ?? fallback.zoomMultiplier
        adjusted.append(AutoFocusCameraSample(time: placement.start, center: holdCenter, zoomMultiplier: holdZoom))
        adjusted.append(AutoFocusCameraSample(time: placement.end, center: holdCenter, zoomMultiplier: holdZoom))
      }
    }

    return deduplicated(adjusted.sorted { $0.time < $1.time })
  }

  /// Remap a trim-relative path onto the SEQUENCE timeline.
  ///
  /// Primary samples follow their hosting clip after cuts/reorders. Inserted clips do
  /// not have cursor metadata, so the last known camera center is held across them
  /// instead of interpolating between unrelated source frames.
  static func sequencePath(
    _ path: [AutoFocusCameraSample],
    placements: [TimelineSequence.Placement],
    trimStart: TimeInterval
  ) -> [AutoFocusCameraSample] {
    guard !path.isEmpty else { return [] }
    var adjusted: [AutoFocusCameraSample] = []
    for placement in placements where placement.duration > 0.0001 {
      if placement.clip.isPrimary {
        let relativeStart = placement.clip.sourceStart - trimStart
        let relativeEnd = placement.clip.sourceEnd - trimStart
        let startState = sampleState(at: relativeStart, in: path)
        adjusted.append(
          AutoFocusCameraSample(
            time: placement.start,
            center: startState.center,
            zoomMultiplier: startState.zoomMultiplier
          )
        )
        adjusted.append(contentsOf: path.compactMap { sample in
          guard sample.time > relativeStart, sample.time < relativeEnd else { return nil }
          let absolute = trimStart + sample.time
          return AutoFocusCameraSample(
            time: placement.sequenceTime(atSource: absolute),
            center: sample.center,
            zoomMultiplier: sample.zoomMultiplier
          )
        })
        let endState = sampleState(at: relativeEnd, in: path)
        adjusted.append(
          AutoFocusCameraSample(
            time: placement.end,
            center: endState.center,
            zoomMultiplier: endState.zoomMultiplier
          )
        )
      } else {
        let fallback = sampleState(at: 0, in: path)
        let holdCenter = adjusted.last?.center ?? fallback.center
        let holdZoom = adjusted.last?.zoomMultiplier ?? fallback.zoomMultiplier
        adjusted.append(AutoFocusCameraSample(time: placement.start, center: holdCenter, zoomMultiplier: holdZoom))
        adjusted.append(AutoFocusCameraSample(time: placement.end, center: holdCenter, zoomMultiplier: holdZoom))
      }
    }
    guard !adjusted.isEmpty else { return [] }
    adjusted.sort { $0.time < $1.time }

    return deduplicated(adjusted)
  }

  /// Upsamples sparse Smart Auto-Zoom keyframes through a 120Hz exact critically-damped
  /// physical spring camera rig (`ζ = 1.0`, zero overshoot, C² continuous velocity) with
  /// subtle look-ahead anticipation so pans, arc pullbacks, and outcome reframes flow as
  /// one unbroken cinema-gimbal motion with zero velocity kinks.
  static func buildSmartSplinePath(
    from keyframes: [AutoFocusCameraSample],
    zoomLevel: CGFloat
  ) -> [AutoFocusCameraSample] {
    let sorted = deduplicated(keyframes.sorted { $0.time < $1.time })
    guard !sorted.isEmpty else { return [] }

    let clampedZoom = zoomLevel.clamped(to: AutoFocusSettings.zoomRange)
    func clampedSample(time: TimeInterval, center: CGPoint, multiplier: CGFloat) -> AutoFocusCameraSample {
      let safeMultiplier = multiplier.clamped(to: 0 ... 1.5)
      let effectiveZoom = (1.0 + (clampedZoom - 1.0) * safeMultiplier).clamped(to: AutoFocusSettings.zoomRange)
      let halfW = 0.5 / max(effectiveZoom, 1.0)
      let halfH = 0.5 / max(effectiveZoom, 1.0)
      return AutoFocusCameraSample(
        time: time,
        center: clampCenter(center.clampedToUnitRect, cropHalfWidth: halfW, cropHalfHeight: halfH),
        zoomMultiplier: safeMultiplier
      )
    }

    guard sorted.count >= 2 else {
      let only = sorted[0]
      return [clampedSample(time: only.time, center: only.center, multiplier: only.zoomMultiplier)]
    }

    // Evaluate the C² smootherstep guide curve at any timestamp t.
    func guideState(at time: TimeInterval) -> (x: Double, y: Double, mult: Double) {
      if time <= sorted[0].time {
        return (Double(sorted[0].center.x), Double(sorted[0].center.y), Double(sorted[0].zoomMultiplier))
      }
      let last = sorted[sorted.count - 1]
      if time >= last.time {
        return (Double(last.center.x), Double(last.center.y), Double(last.zoomMultiplier))
      }
      var low = 0
      var high = sorted.count - 1
      while low + 1 < high {
        let mid = (low + high) / 2
        if sorted[mid].time <= time { low = mid } else { high = mid }
      }
      let a = sorted[low]
      let b = sorted[high]
      let span = max(b.time - a.time, 0.0001)
      let u = ((time - a.time) / span).clamped(to: 0 ... 1)
      let e = ZoomCalculator.smootherstep(u)
      return (
        x: Double(a.center.x) + Double(b.center.x - a.center.x) * e,
        y: Double(a.center.y) + Double(b.center.y - a.center.y) * e,
        mult: Double(a.zoomMultiplier) + Double(b.zoomMultiplier - a.zoomMultiplier) * e
      )
    }

    let startTime = sorted[0].time
    let endTime = sorted[sorted.count - 1].time
    let totalDuration = max(endTime - startTime, 0.0001)
    let dt: TimeInterval = 1.0 / 120.0
    let totalSteps = max(1, Int(ceil(totalDuration / dt)))

    // Look-ahead compensates spring phase lag so the gimbal lands precisely on action beats.
    let lookAhead: TimeInterval = 0.11
    let posParams = VideoEditorSpringParameters(response: (2.0 * .pi) / 9.2, dampingRatio: 0.98, edgeSoftKnee: 0.14)
    let zoomParams = VideoEditorSpringParameters(response: (2.0 * .pi) / 7.8, dampingRatio: 1.0, edgeSoftKnee: 0)

    var xState = VideoEditorSpringKinematics.SpringState1D(position: Double(sorted[0].center.x))
    var yState = VideoEditorSpringKinematics.SpringState1D(position: Double(sorted[0].center.y))
    var multState = VideoEditorSpringKinematics.SpringState1D(position: Double(sorted[0].zoomMultiplier))

    var result: [AutoFocusCameraSample] = []
    result.reserveCapacity(totalSteps + 2)
    result.append(
      clampedSample(
        time: startTime,
        center: CGPoint(x: xState.position, y: yState.position),
        multiplier: CGFloat(multState.position)
      )
    )

    for step in 1 ... totalSteps {
      let t = min(endTime, startTime + Double(step) * dt)
      let stepDt = max(t - (startTime + Double(step - 1) * dt), 0.0001)
      let target = guideState(at: min(endTime, t + lookAhead))

      xState = xState.advanced(by: stepDt, target: target.x, parameters: posParams)
      yState = yState.advanced(by: stepDt, target: target.y, parameters: posParams)
      multState = multState.advanced(by: stepDt, target: target.mult, parameters: zoomParams)

      let safeMult = CGFloat(multState.position).clamped(to: 0 ... 1.5)
      let effectiveZoom = (1.0 + (clampedZoom - 1.0) * safeMult).clamped(to: AutoFocusSettings.zoomRange)
      let softCenter = VideoEditorSpringKinematics.softClampViewportCenter(
        CGPoint(x: xState.position, y: yState.position),
        zoomLevel: effectiveZoom,
        kneeRatio: posParams.edgeSoftKnee
      ).center

      result.append(
        AutoFocusCameraSample(
          time: t,
          center: softCenter,
          zoomMultiplier: safeMult
        )
      )
    }

    return deduplicated(result)
  }

  private static func center(at time: TimeInterval, in path: [AutoFocusCameraSample]) -> CGPoint {
    sampleState(at: time, in: path).center
  }

  private static func sampleState(
    at time: TimeInterval,
    in path: [AutoFocusCameraSample]
  ) -> (center: CGPoint, zoomMultiplier: CGFloat) {
    guard let firstSample = path.first else {
      return (CGPoint(x: 0.5, y: 0.5), 1.0)
    }
    guard let lastSample = path.last else {
      return (firstSample.center, firstSample.zoomMultiplier)
    }

    if time <= firstSample.time {
      return (firstSample.center, firstSample.zoomMultiplier)
    }
    if time >= lastSample.time {
      return (lastSample.center, lastSample.zoomMultiplier)
    }

    var low = 0
    var high = path.count - 1

    while low + 1 < high {
      let mid = (low + high) / 2
      if path[mid].time <= time {
        low = mid
      } else {
        high = mid
      }
    }

    let previous = path[low]
    let next = path[high]
    let duration = max(next.time - previous.time, 0.0001)
    let progress = ((time - previous.time) / duration).clamped(to: 0 ... 1)

    return (
      center: CGPoint(
        x: previous.center.x + (next.center.x - previous.center.x) * progress,
        y: previous.center.y + (next.center.y - previous.center.y) * progress
      ),
      zoomMultiplier: previous.zoomMultiplier + (next.zoomMultiplier - previous.zoomMultiplier) * progress
    )
  }

  private static func deadZoneAdjustedCenter(
    currentCenter: CGPoint,
    cursorPoint: CGPoint,
    safeHalfWidth: CGFloat,
    safeHalfHeight: CGFloat,
    cropHalfWidth: CGFloat,
    cropHalfHeight: CGFloat
  ) -> CGPoint {
    var target = currentCenter

    if cursorPoint.x < currentCenter.x - safeHalfWidth {
      target.x = cursorPoint.x + safeHalfWidth
    } else if cursorPoint.x > currentCenter.x + safeHalfWidth {
      target.x = cursorPoint.x - safeHalfWidth
    }

    if cursorPoint.y < currentCenter.y - safeHalfHeight {
      target.y = cursorPoint.y + safeHalfHeight
    } else if cursorPoint.y > currentCenter.y + safeHalfHeight {
      target.y = cursorPoint.y - safeHalfHeight
    }

    return clampCenter(
      target,
      cropHalfWidth: cropHalfWidth,
      cropHalfHeight: cropHalfHeight
    )
  }

  private static func clampCenter(
    _ center: CGPoint,
    cropHalfWidth: CGFloat,
    cropHalfHeight: CGFloat
  ) -> CGPoint {
    CGPoint(
      x: center.x.clamped(to: cropHalfWidth ... (1 - cropHalfWidth)),
      y: center.y.clamped(to: cropHalfHeight ... (1 - cropHalfHeight))
    )
  }

  private static func deduplicated(_ path: [AutoFocusCameraSample]) -> [AutoFocusCameraSample] {
    var deduplicatedPath: [AutoFocusCameraSample] = []

    for sample in path {
      if let lastSample = deduplicatedPath.last,
         abs(lastSample.time - sample.time) < 0.0001 {
        deduplicatedPath[deduplicatedPath.count - 1] = sample
      } else {
        deduplicatedPath.append(sample)
      }
    }

    return deduplicatedPath
  }

  private struct CanonicalCursorSample {
    var time: TimeInterval
    var point: CGPoint
    var isInsideCapture: Bool
  }

  private static func canonicalSamples(from metadata: RecordingMetadata) -> [CanonicalCursorSample] {
    let sortedSamples = metadata.mouseSamples.sorted { $0.time < $1.time }
    guard !sortedSamples.isEmpty else { return [] }

    var canonical: [CanonicalCursorSample] = []
    canonical.reserveCapacity(sortedSamples.count)

    for sample in sortedSamples {
      let point = canonicalPoint(for: sample, coordinateSpace: metadata.coordinateSpace)
      let canonicalSample = CanonicalCursorSample(
        time: sample.time,
        point: point.clampedToUnitRect,
        isInsideCapture: sample.isInsideCapture
      )

      if let last = canonical.last, abs(last.time - canonicalSample.time) < 0.0001 {
        canonical[canonical.count - 1] = canonicalSample
      } else {
        canonical.append(canonicalSample)
      }
    }

    return canonical
  }

  private static func canonicalPoint(
    for sample: RecordedMouseSample,
    coordinateSpace: RecordingCoordinateSpace
  ) -> CGPoint {
    switch coordinateSpace {
    case .topLeftNormalized:
      sample.normalizedPoint
    case .bottomLeftNormalized:
      CGPoint(
        x: sample.normalizedX,
        y: 1 - sample.normalizedY
      )
    }
  }

  private static func clampedCursorPoint(
    from previous: CGPoint,
    to current: CGPoint,
    deltaTime: TimeInterval
  ) -> CGPoint {
    let maxSpeed: CGFloat = 4.0 // normalized units per second
    let minDelta = max(deltaTime, 0.0001)
    let maxDistance = maxSpeed * CGFloat(minDelta)
    let distance = hypot(current.x - previous.x, current.y - previous.y)
    guard distance > maxDistance, distance > 0.0001 else {
      return current.clampedToUnitRect
    }

    let progress = (maxDistance / distance).clamped(to: 0 ... 1)
    return interpolate(from: previous, to: current, progress: progress).clampedToUnitRect
  }

  private static func motionIntensity(
    from previous: CGPoint,
    to current: CGPoint,
    deltaTime: TimeInterval
  ) -> CGFloat {
    let minDelta = max(deltaTime, 0.0001)
    let speed = hypot(current.x - previous.x, current.y - previous.y) / CGFloat(minDelta)
    return (speed / 1.2).clamped(to: 0 ... 1)
  }

  private static func interpolate(from start: CGPoint, to end: CGPoint, progress: CGFloat) -> CGPoint {
    CGPoint(
      x: start.x + (end.x - start.x) * progress,
      y: start.y + (end.y - start.y) * progress
    )
  }
}

private nonisolated extension CGPoint {
  var clampedToUnitRect: CGPoint {
    CGPoint(
      x: x.clamped(to: 0 ... 1),
      y: y.clamped(to: 0 ... 1)
    )
  }
}

private nonisolated extension CGFloat {
  func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
    Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
  }
}

private nonisolated extension Double {
  func clamped(to range: ClosedRange<Double>) -> Double {
    Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
  }
}


/// Serial CPU worker. Actor isolation keeps path generation off the main actor,
/// while cancelled queued requests return before doing work. Paths keep the full
/// source history: timeline ranges intentionally are not part of the cache key.
actor VideoEditorAutoFocusWorker {
  private struct Input: Hashable {
    let zoomType: String
    let zoomLevel: CGFloat
    let followSpeed: Double
    let focusMargin: CGFloat
    let smartKeyframes: [AutoFocusCameraSample]?

    init(_ segment: ZoomSegment) {
      zoomType = segment.zoomType.rawValue
      zoomLevel = segment.zoomLevel
      followSpeed = segment.followSpeed
      focusMargin = segment.focusMargin
      smartKeyframes = segment.smartKeyframes
    }
  }

  private var metadataRevision: UUID?
  private var cachedMetadata: RecordingMetadata?
  private var cached: [Input: [AutoFocusCameraSample]] = [:]

  func timelinePaths(
    _ paths: [UUID: [AutoFocusCameraSample]], placements: [TimelineSequence.Placement]
  ) -> [UUID: [AutoFocusCameraSample]] {
    let interval = PerfSignpost.VideoEditor.beginInterval("AutoFocusRemap")
    defer { PerfSignpost.VideoEditor.endInterval(interval) }
    var result: [UUID: [AutoFocusCameraSample]] = [:]
    for (id, path) in paths {
      guard !Task.isCancelled else { return [:] }
      result[id] = VideoEditorAutoFocusEngine.timelinePath(path, placements: placements)
    }
    return result
  }

  func paths(
    for segments: [ZoomSegment], metadata: RecordingMetadata, metadataRevision: UUID
  ) -> [UUID: [AutoFocusCameraSample]] {
    guard !Task.isCancelled else { return [:] }
    if self.metadataRevision != metadataRevision || cachedMetadata != metadata {
      cached = [:]
      self.metadataRevision = metadataRevision
      cachedMetadata = metadata
    }
    var result: [UUID: [AutoFocusCameraSample]] = [:]
    for segment in segments where segment.isAutoMode {
      guard !Task.isCancelled else { return [:] }
      let input = Input(segment)
      if let path = cached[input] {
        result[segment.id] = path
      } else {
        let interval = PerfSignpost.VideoEditor.beginInterval("AutoFocusBuild")
        let path = VideoEditorAutoFocusEngine.buildPath(from: metadata, segment: segment)
        PerfSignpost.VideoEditor.endInterval(interval)
        guard !Task.isCancelled else { return [:] }
        cached[input] = path
        result[segment.id] = path
      }
    }
    // Source paths depend only on camera settings, not segment identity or range.
    // Sharing their array storage avoids rebuilding full source history for every
    // segment with identical settings. Retain only this completed recipe's keys.
    let inputs = Set(segments.filter(\.isAutoMode).map(Input.init))
    cached = cached.filter { inputs.contains($0.key) }
    return result
  }
}
