//
//  VideoEditorSpringKinematics.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、Foundation，以及 ZoomSegment、AutoFocusCameraSample、VideoEditorCameraState 与 ZoomCalculator。
 * [OUTPUT]: 提供 VideoEditorSpringKinematics（二阶解析阻尼弹簧求解器、连续重定目标运镜评估器与视口软膝边缘钳制）。
 * [POS]: VideoEditor/Services 的相机物理运动学核心，支撑单段/跨段连续弹簧运镜、鼠标跟随二阶平滑以及动态模糊瞬时速度耦合。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

// ============================================================
// MARK: - 弹簧预设与物理参数
// ============================================================

nonisolated enum VideoEditorSpringPreset: String, Codable, CaseIterable, Equatable, Sendable {
  case snappy
  case balanced
  case cinematic

  var parameters: VideoEditorSpringParameters {
    switch self {
    case .snappy:
      VideoEditorSpringParameters(response: 0.24, dampingRatio: 0.90, edgeSoftKnee: 0.16)
    case .balanced:
      VideoEditorSpringParameters(response: 0.36, dampingRatio: 0.95, edgeSoftKnee: 0.16)
    case .cinematic:
      VideoEditorSpringParameters(response: 0.50, dampingRatio: 1.00, edgeSoftKnee: 0.16)
    }
  }
}

nonisolated struct VideoEditorSpringParameters: Equatable, Sendable {
  static let dampingRange: ClosedRange<Double> = 0.88 ... 1.0
  static let responseRange: ClosedRange<Double> = 0.08 ... 1.20

  /// 自然响应周期（秒），越小越干脆，越大越具电影呼吸感。
  var response: Double
  /// 阻尼比 ζ（默认 0.88...1.0；1.0 为严格临界阻尼零超调）。
  var dampingRatio: Double
  /// 视口边缘软膝压缩比例（0 = 硬钳制，0.16 = 边缘 16% 区间 C² 双曲正切缓冲）。
  var edgeSoftKnee: CGFloat

  init(
    response: Double = 0.36,
    dampingRatio: Double = 0.95,
    edgeSoftKnee: CGFloat = 0.16
  ) {
    self.response = min(max(response, 0.05), 2.5)
    self.dampingRatio = min(max(dampingRatio, 0.5), 2.0)
    self.edgeSoftKnee = min(max(edgeSoftKnee, 0), 0.45)
  }

  /// 自然角频率 ω_n = 2π / response。
  var omega: Double {
    (2.0 * .pi) / max(response, 0.05)
  }

  /// 由编辑器过渡时长推导二阶弹簧参数，使过渡窗口结束时收敛约 99.8% 且保持 ζ ∈ [0.88, 1.0]。
  static func from(
    transitionDuration: TimeInterval,
    dampingRatio: Double? = nil,
    edgeSoftKnee: CGFloat = 0.16
  ) -> Self {
    let clampedDuration = ZoomCalculator.clampTransitionDuration(transitionDuration)
    let normalized = (clampedDuration - ZoomCalculator.transitionDurationRange.lowerBound)
      / (ZoomCalculator.transitionDurationRange.upperBound - ZoomCalculator.transitionDurationRange.lowerBound)
    let inferredZeta = 0.89 + 0.11 * min(max(normalized, 0), 1)
    let zeta = dampingRatio.map { min(max($0, 0.5), 2.0) } ?? inferredZeta
    // ω * T ≈ 9.2 => exp(-ζ ω T) < 1.5e-4，兼顾干脆起势与丝滑收尾。
    let targetOmega = 9.2 / max(clampedDuration, 0.10)
    let derivedResponse = (2.0 * .pi) / targetOmega
    return VideoEditorSpringParameters(
      response: derivedResponse,
      dampingRatio: zeta,
      edgeSoftKnee: edgeSoftKnee
    )
  }

  /// 由鼠标跟随速度（0.2...1.0）推导二阶平滑弹簧参数，消除一阶指数滤波的速度折角。
  static func forCursorFollow(
    followSpeed: Double,
    motionIntensity: CGFloat = 0,
    dampingRatio: Double = 0.96
  ) -> Self {
    let clampedSpeed = min(max(followSpeed, 0.2), 1.0)
    let boost = Double(min(max(motionIntensity, 0), 1)) * 0.12
    let response = max(0.14, 0.56 - clampedSpeed * 0.34 - boost)
    return VideoEditorSpringParameters(
      response: response,
      dampingRatio: dampingRatio,
      edgeSoftKnee: 0.14
    )
  }
}

// ============================================================
// MARK: - 解析二阶阻尼弹簧求解器
// ============================================================

nonisolated enum VideoEditorSpringKinematics {
  /// 一维二阶弹簧瞬时状态（位置 + 速度）。
  struct SpringState1D: Equatable, Sendable {
    var position: Double
    var velocity: Double

    init(position: Double, velocity: Double = 0) {
      self.position = position
      self.velocity = velocity
    }

    /// 闭式解析推进 `dt` 秒，求解 x'' + 2ζωx' + ω²(x - target) = 0。
    /// 对任意时间步长无数值漂移，在任意时刻切换 `target` 均严格保持 C¹ 位置与速度连续。
    func advanced(
      by dt: TimeInterval,
      target: Double,
      parameters: VideoEditorSpringParameters
    ) -> SpringState1D {
      guard dt > 1e-9 else { return self }

      let omega = parameters.omega
      let zeta = parameters.dampingRatio
      let x0 = position - target
      let v0 = velocity

      // 极大时间跨度直接落稳至目标，避免无意义指数下溢。
      if zeta * omega * dt > 42.0 {
        return SpringState1D(position: target, velocity: 0)
      }

      if abs(zeta - 1.0) <= 1e-5 {
        // 临界阻尼：x(t) = target + (c1 + c2 * t) * e^(-ωt)
        let decay = exp(-omega * dt)
        let c1 = x0
        let c2 = v0 + omega * x0
        let nextPos = target + (c1 + c2 * dt) * decay
        let nextVel = (v0 - omega * c2 * dt) * decay
        return SpringState1D(position: nextPos, velocity: nextVel)
      } else if zeta < 1.0 {
        // 轻微欠阻尼（如 ζ = 0.88...0.99）：x(t) = target + e^(-ζωt) * (c1 cos(ω_d t) + c2 sin(ω_d t))
        let omegaD = omega * sqrt(max(1.0 - zeta * zeta, 1e-10))
        let decay = exp(-zeta * omega * dt)
        let angle = omegaD * dt
        let cosA = cos(angle)
        let sinA = sin(angle)
        let c1 = x0
        let c2 = (v0 + zeta * omega * x0) / omegaD
        let nextPos = target + decay * (c1 * cosA + c2 * sinA)
        let nextVel = decay * ((c2 * omegaD - zeta * omega * c1) * cosA - (c1 * omegaD + zeta * omega * c2) * sinA)
        return SpringState1D(position: nextPos, velocity: nextVel)
      } else {
        // 过阻尼（ζ > 1.0）：双实根指数衰减
        let gamma = omega * sqrt(max(zeta * zeta - 1.0, 1e-10))
        let r1 = -omega * zeta + gamma
        let r2 = -omega * zeta - gamma
        let c1 = (v0 - r2 * x0) / (2.0 * gamma)
        let c2 = x0 - c1
        let e1 = exp(r1 * dt)
        let e2 = exp(r2 * dt)
        let nextPos = target + c1 * e1 + c2 * e2
        let nextVel = c1 * r1 * e1 + c2 * r2 * e2
        return SpringState1D(position: nextPos, velocity: nextVel)
      }
    }
  }

  /// 二维二阶弹簧瞬时状态（中心坐标 + 速度向量）。
  struct SpringState2D: Equatable, Sendable {
    var x: SpringState1D
    var y: SpringState1D

    init(point: CGPoint, velocity: CGVector = .zero) {
      x = SpringState1D(position: Double(point.x), velocity: Double(velocity.dx))
      y = SpringState1D(position: Double(point.y), velocity: Double(velocity.dy))
    }

    var point: CGPoint {
      CGPoint(x: x.position, y: y.position)
    }

    var velocity: CGVector {
      CGVector(dx: x.velocity, dy: y.velocity)
    }

    func advanced(
      by dt: TimeInterval,
      target: CGPoint,
      parameters: VideoEditorSpringParameters
    ) -> SpringState2D {
      var next = self
      next.x = x.advanced(by: dt, target: Double(target.x), parameters: parameters)
      next.y = y.advanced(by: dt, target: Double(target.y), parameters: parameters)
      return next
    }
  }

  /// 相机瞬时运动学采样：包含缩放倍率、视口中心以及供动态模糊耦合的解析平移/缩放速度。
  struct CameraKinematicsSample: Equatable, Sendable {
    static let identity = CameraKinematicsSample(
      zoomLevel: 1.0,
      center: CGPoint(x: 0.5, y: 0.5),
      zoomVelocity: 0,
      logZoomVelocity: 0,
      centerVelocity: .zero
    )

    var zoomLevel: CGFloat
    var center: CGPoint
    /// d(zoomLevel)/dt（倍率每秒，推近为正，拉远为负）。
    var zoomVelocity: CGFloat
    /// d(ln zoomLevel)/dt = -(ds/dt)/s（对数光学缩放角速度，秒⁻¹）。
    var logZoomVelocity: CGFloat
    /// 归一化左上坐标系下的相机中心平移速度（单位每秒）。
    var centerVelocity: CGVector

    var cameraState: VideoEditorCameraState {
      VideoEditorCameraState(zoomLevel: zoomLevel, center: center)
    }
  }

  /// 相邻缩放片段无缝桥接阈值：间隔不超过此值时直接重定目标平滑摇移，避免缩回 1x 再弹出的呼吸顿挫。
  static let seamlessBridgeGapLimit: TimeInterval = 0.22

  // ============================================================
  // MARK: - 归一化单段弹簧包络
  // ============================================================

  /// 将归一化进度 `u ∈ [0, 1]` 映射为解析二阶弹簧响应，两端精确锚定 `0 -> 0`、`1 -> 1` 且端点导数为 0。
  static func normalizedProgress(
    _ u: Double,
    dampingRatio: Double = 0.95
  ) -> Double {
    guard u > 0 else { return 0 }
    guard u < 1 else { return 1 }

    // 前置缓起力场（消除 u = 0 处一阶导数突变）并经二阶解析弹簧推进，末端做精确归一化收敛。
    let params = VideoEditorSpringParameters(response: 0.68, dampingRatio: dampingRatio, edgeSoftKnee: 0)
    let raw = SpringState1D(position: 0, velocity: 0)
      .advanced(by: u, target: 1.0, parameters: params)
      .position
    let endRef = SpringState1D(position: 0, velocity: 0)
      .advanced(by: 1.0, target: 1.0, parameters: params)
      .position
    let normalizedSpring = endRef > 1e-6 ? raw / endRef : u

    // 在起点极窄窗口融合二次起势，保证 v(0) = 0；主体完全遵循真实二阶阻尼弹簧动力学。
    let startRamp = min(1.0, u / 0.12)
    let easedStart = startRamp * startRamp * (3.0 - 2.0 * startRamp)
    return min(max(normalizedSpring * easedStart, 0), 1.08)
  }

  // ============================================================
  // MARK: - C² 视口软膝边缘钳制
  // ============================================================

  /// 单轴 C¹ 连续软膝边缘钳制：
  /// - 内部线性区 `|d| <= R - K`：1:1 无损透传，导数为 1；
  /// - 软膝过渡区 `R - K < |d| < R + K`：精确二次 Hermite 缓冲 `(R - K) + K * s * (2 - s)`，导数 `1 - s` 从 1 线性降至 0；
  /// - 边缘饱和区 `|d| >= R + K`：精确贴合画面几何极值 `±R`（角落 UI 零裁切），且触边瞬间速度导数平滑归零无折角。
  static func softClampAxis(
    _ value: CGFloat,
    halfSpan: CGFloat,
    kneeRatio: CGFloat = 0.16
  ) -> (position: CGFloat, derivativeScale: CGFloat) {
    let maxExcursion = max(0, 0.5 - halfSpan)
    guard maxExcursion > 1e-6 else {
      return (0.5, 0)
    }

    let d = value - 0.5
    let absD = abs(d)
    let clampedKnee = min(max(kneeRatio, 0), 0.45)

    guard clampedKnee > 1e-5 else {
      if absD <= maxExcursion {
        return (value, 1.0)
      }
      return (0.5 + (d >= 0 ? maxExcursion : -maxExcursion), 0)
    }

    let kneeSpan = maxExcursion * clampedKnee
    let linearThreshold = maxExcursion - kneeSpan
    if absD <= linearThreshold {
      return (value, 1.0)
    }
    let saturationThreshold = maxExcursion + kneeSpan
    if absD >= saturationThreshold {
      return (0.5 + (d >= 0 ? maxExcursion : -maxExcursion), 0)
    }

    let s = (absD - linearThreshold) / max(2.0 * kneeSpan, 1e-6)
    let compressedMagnitude = linearThreshold + kneeSpan * s * (2.0 - s)
    let derivativeScale = max(0, 1.0 - s)
    let signed = d >= 0 ? compressedMagnitude : -compressedMagnitude
    return (0.5 + signed, derivativeScale)
  }

  /// 二维视口中心软膝边缘钳制，同步按链式法则缩放瞬时平移速度向量。
  static func softClampViewportCenter(
    _ center: CGPoint,
    zoomLevel: CGFloat,
    velocity: CGVector = .zero,
    kneeRatio: CGFloat = 0.16
  ) -> (center: CGPoint, velocity: CGVector) {
    guard zoomLevel > 1.00005 else {
      return (ZoomCalculator.neutralCenter, .zero)
    }
    let halfSpan = 0.5 / zoomLevel
    let clampedX = softClampAxis(center.x, halfSpan: halfSpan, kneeRatio: kneeRatio)
    let clampedY = softClampAxis(center.y, halfSpan: halfSpan, kneeRatio: kneeRatio)
    return (
      center: CGPoint(x: clampedX.position, y: clampedY.position),
      velocity: CGVector(
        dx: velocity.dx * clampedX.derivativeScale,
        dy: velocity.dy * clampedY.derivativeScale
      )
    )
  }

  // ============================================================
  // MARK: - 跨片段连续重定目标弹簧时间轴求解
  // ============================================================

  private enum TargetRegimeKind: Equatable {
    case neutral
    case segment(Int)
  }

  private struct TargetRegime {
    var start: TimeInterval
    var end: TimeInterval
    var kind: TargetRegimeKind
    var transitionSpan: TimeInterval
  }

  private struct OpticalTargetSample {
    var span: Double
    var cx: Double
    var cy: Double
    var dSpan: Double
    var dCx: Double
    var dCy: Double

    static let neutral = OpticalTargetSample(span: 1.0, cx: 0.5, cy: 0.5, dSpan: 0, dCx: 0, dCy: 0)
  }

  /// 在任意时间戳解析完整多片段弹簧相机运动学状态（位置 + 速度）。
  /// 采用误差态二阶弹簧（Defect-Spring）闭式递推：
  /// `X(t) = P_active(t) + Δ(t)`，每次目标切换令 `Δ(t⁺) = X(t⁻) - P_new(t⁺)`、
  /// `Δ'(t⁺) = X'(t⁻) - P'_new(t⁺)`，从而在紧邻缩放、重叠打断与跟随摇移之间实现严格 C¹ 速度连续。
  static func evaluateCamera(
    at time: TimeInterval,
    segments: [ZoomSegment],
    autoFocusPaths: [UUID: [AutoFocusCameraSample]],
    transitionDuration: TimeInterval,
    dampingRatio: Double? = nil,
    edgeSoftKnee: CGFloat = 0.16
  ) -> CameraKinematicsSample {
    let enabledIndices = segments.indices.filter { segments[$0].isEnabled }
    guard !enabledIndices.isEmpty else { return .identity }

    let clampedTrans = ZoomCalculator.clampTransitionDuration(transitionDuration)
    let regimes = buildTargetRegimes(
      segments: segments,
      enabledIndices: enabledIndices,
      transitionDuration: clampedTrans
    )
    guard let firstActive = regimes.first(where: { $0.kind != .neutral }),
          time > firstActive.start
    else {
      return .identity
    }

    var defectSpan = SpringState1D(position: 0, velocity: 0)
    var defectCx = SpringState1D(position: 0, velocity: 0)
    var defectCy = SpringState1D(position: 0, velocity: 0)

    var prevRegimeKind: TargetRegimeKind = .neutral
    var currentTarget = OpticalTargetSample.neutral

    for regime in regimes {
      if regime.start >= time { break }

      if regime.kind != prevRegimeKind {
        // 切换前左极限真实光学状态 X(t⁻) 与 X'(t⁻)
        let prevTarget = evaluateOpticalTarget(
          kind: prevRegimeKind,
          at: regime.start,
          segments: segments,
          autoFocusPaths: autoFocusPaths
        )
        let actualSpanBefore = prevTarget.span + defectSpan.position
        let actualCxBefore = prevTarget.cx + defectCx.position
        let actualCyBefore = prevTarget.cy + defectCy.position
        let velSpanBefore = prevTarget.dSpan + defectSpan.velocity
        let velCxBefore = prevTarget.dCx + defectCx.velocity
        let velCyBefore = prevTarget.dCy + defectCy.velocity

        // 切换后右极限新目标 P_new(t⁺) 与 P'_new(t⁺)
        let nextTarget = evaluateOpticalTarget(
          kind: regime.kind,
          at: regime.start,
          segments: segments,
          autoFocusPaths: autoFocusPaths
        )

        defectSpan = SpringState1D(
          position: actualSpanBefore - nextTarget.span,
          velocity: velSpanBefore - nextTarget.dSpan
        )
        defectCx = SpringState1D(
          position: actualCxBefore - nextTarget.cx,
          velocity: velCxBefore - nextTarget.dCx
        )
        defectCy = SpringState1D(
          position: actualCyBefore - nextTarget.cy,
          velocity: velCyBefore - nextTarget.dCy
        )
        prevRegimeKind = regime.kind
      }

      let stepEnd = min(time, regime.end)
      let dt = stepEnd - regime.start
      if dt > 0 {
        let params = VideoEditorSpringParameters.from(
          transitionDuration: regime.transitionSpan,
          dampingRatio: dampingRatio,
          edgeSoftKnee: edgeSoftKnee
        )
        defectSpan = defectSpan.advanced(by: dt, target: 0, parameters: params)
        defectCx = defectCx.advanced(by: dt, target: 0, parameters: params)
        defectCy = defectCy.advanced(by: dt, target: 0, parameters: params)
      }

      if time <= regime.end {
        currentTarget = evaluateOpticalTarget(
          kind: regime.kind,
          at: time,
          segments: segments,
          autoFocusPaths: autoFocusPaths
        )
        break
      }
    }

    let rawSpan = currentTarget.span + defectSpan.position
    let rawSpanVel = currentTarget.dSpan + defectSpan.velocity
    let minSpan = 1.0 / Double(ZoomSegment.maxZoomLevel)
    let clampedSpan = min(max(rawSpan, minSpan), 1.0)
    let spanVel = (rawSpan > minSpan && rawSpan < 1.0) ? rawSpanVel : 0.0

    let zoomLevel = CGFloat(1.0 / clampedSpan)
    if zoomLevel <= 1.00005, abs(spanVel) < 1e-4 {
      return .identity
    }

    let rawCenter = CGPoint(
      x: currentTarget.cx + defectCx.position,
      y: currentTarget.cy + defectCy.position
    )
    let rawCenterVel = CGVector(
      dx: currentTarget.dCx + defectCx.velocity,
      dy: currentTarget.dCy + defectCy.velocity
    )

    let clamped = softClampViewportCenter(
      rawCenter,
      zoomLevel: zoomLevel,
      velocity: rawCenterVel,
      kneeRatio: edgeSoftKnee
    )

    let logZoomVel = CGFloat(-spanVel / max(clampedSpan, 1e-4))
    let zoomVel = zoomLevel * logZoomVel

    return CameraKinematicsSample(
      zoomLevel: zoomLevel,
      center: clamped.center,
      zoomVelocity: zoomVel,
      logZoomVelocity: logZoomVel,
      centerVelocity: clamped.velocity
    )
  }

  // ============================================================
  // MARK: - 内部目标区间构建与采样
  // ============================================================

  private static func buildTargetRegimes(
    segments: [ZoomSegment],
    enabledIndices: [Int],
    transitionDuration: TimeInterval
  ) -> [TargetRegime] {
    let bridgeGap = min(seamlessBridgeGapLimit, transitionDuration * 0.45)

    // 计算每段的名义入场/退场时长
    func edgeDurations(for seg: ZoomSegment) -> (inSpan: TimeInterval, outSpan: TimeInterval) {
      let maxEdge = max(seg.duration * 0.45, 0.05)
      let inSpan = min(transitionDuration, maxEdge)
      let outSpan = min(transitionDuration * 1.12, maxEdge)
      return (inSpan, outSpan)
    }

    // 查找 `time` 时刻按优先级生效的片段下标（后添加的片段优先，保持与 ZoomCalculator.activeSegment 一致）
    func winningSegmentIndex(at t: TimeInterval) -> Int? {
      for idx in enabledIndices.reversed() {
        let s = segments[idx]
        if t >= s.startTime && t < s.endTime {
          return idx
        }
      }
      return nil
    }

    // 判断片段 `idx` 结束时是否应直接桥接至下一紧邻片段（不缩回 1x）
    func nextBridgedSegment(after idx: Int) -> Int? {
      let end = segments[idx].endTime
      if let immediate = winningSegmentIndex(at: end + 1e-5), immediate != idx {
        return immediate
      }
      var bestIdx: Int?
      var bestStart = TimeInterval.greatestFiniteMagnitude
      for candidateIdx in enabledIndices where candidateIdx != idx {
        let cand = segments[candidateIdx]
        let gap = cand.startTime - end
        if gap >= 0, gap <= bridgeGap, cand.startTime < bestStart {
          bestStart = cand.startTime
          bestIdx = candidateIdx
        }
      }
      return bestIdx
    }

    var cutPoints: [TimeInterval] = [0]
    cutPoints.reserveCapacity(enabledIndices.count * 4 + 2)

    for idx in enabledIndices {
      let seg = segments[idx]
      let edges = edgeDurations(for: seg)
      let releaseTime = min(max(seg.endTime - edges.outSpan, seg.startTime + edges.inSpan), seg.endTime)
      cutPoints.append(seg.startTime)
      cutPoints.append(releaseTime)
      cutPoints.append(seg.endTime)
      if let nextIdx = nextBridgedSegment(after: idx) {
        let nextStart = segments[nextIdx].startTime
        if nextStart > seg.endTime {
          cutPoints.append(0.5 * (seg.endTime + nextStart))
        }
      }
    }

    cutPoints.sort()
    var uniquePoints: [TimeInterval] = []
    uniquePoints.reserveCapacity(cutPoints.count)
    for p in cutPoints where p.isFinite && p >= 0 {
      if let last = uniquePoints.last, abs(p - last) < 1e-6 { continue }
      uniquePoints.append(p)
    }
    uniquePoints.append(TimeInterval.greatestFiniteMagnitude)

    var elementary: [TargetRegime] = []
    elementary.reserveCapacity(uniquePoints.count)

    for i in 0 ..< (uniquePoints.count - 1) {
      let a = uniquePoints[i]
      let b = uniquePoints[i + 1]
      guard b - a > 1e-6 else { continue }
      let mid = b.isInfinite ? (a + 1.0) : (0.5 * (a + b))

      if let activeIdx = winningSegmentIndex(at: mid) {
        let seg = segments[activeIdx]
        let edges = edgeDurations(for: seg)
        let releaseTime = min(max(seg.endTime - edges.outSpan, seg.startTime + edges.inSpan), seg.endTime)
        let bridged = nextBridgedSegment(after: activeIdx) != nil
        if !bridged && mid >= releaseTime - 1e-7 {
          elementary.append(TargetRegime(start: a, end: b, kind: .neutral, transitionSpan: edges.outSpan))
        } else {
          elementary.append(TargetRegime(start: a, end: b, kind: .segment(activeIdx), transitionSpan: edges.inSpan))
        }
      } else {
        // 检查是否处于两紧邻片段的桥接缝隙内
        var bridgedKind: TargetRegimeKind = .neutral
        var bridgedSpan: TimeInterval = transitionDuration
        for idx in enabledIndices {
          let seg = segments[idx]
          if mid >= seg.endTime, let nextIdx = nextBridgedSegment(after: idx) {
            let nextSeg = segments[nextIdx]
            if nextSeg.startTime > seg.endTime, mid < nextSeg.startTime {
              let seamMid = 0.5 * (seg.endTime + nextSeg.startTime)
              if mid < seamMid {
                bridgedKind = .segment(idx)
                bridgedSpan = edgeDurations(for: seg).inSpan
              } else {
                bridgedKind = .segment(nextIdx)
                bridgedSpan = edgeDurations(for: nextSeg).inSpan
              }
              break
            }
          }
        }
        elementary.append(TargetRegime(start: a, end: b, kind: bridgedKind, transitionSpan: bridgedSpan))
      }
    }

    // 合并相邻同类型目标区间，消除冗余切换点
    var merged: [TargetRegime] = []
    merged.reserveCapacity(elementary.count)
    for item in elementary {
      if let last = merged.last, last.kind == item.kind {
        merged[merged.count - 1].end = item.end
      } else {
        merged.append(item)
      }
    }
    return merged
  }

  private static func evaluateOpticalTarget(
    kind: TargetRegimeKind,
    at time: TimeInterval,
    segments: [ZoomSegment],
    autoFocusPaths: [UUID: [AutoFocusCameraSample]]
  ) -> OpticalTargetSample {
    switch kind {
    case .neutral:
      return .neutral

    case .segment(let idx):
      let segment = segments[idx]
      let baseZoom = Double(max(ZoomSegment.minZoomLevel, min(segment.zoomLevel, ZoomSegment.maxZoomLevel)))

      if segment.zoomType == .manual {
        let clampedX = min(max(segment.zoomCenter.x, 0), 1)
        let clampedY = min(max(segment.zoomCenter.y, 0), 1)
        return OpticalTargetSample(
          span: 1.0 / max(baseZoom, 1.0),
          cx: Double(clampedX),
          cy: Double(clampedY),
          dSpan: 0,
          dCx: 0,
          dCy: 0
        )
      }

      let path = autoFocusPaths[segment.id] ?? []
      guard !path.isEmpty else {
        let clampedX = min(max(segment.zoomCenter.x, 0), 1)
        let clampedY = min(max(segment.zoomCenter.y, 0), 1)
        return OpticalTargetSample(
          span: 1.0 / max(baseZoom, 1.0),
          cx: Double(clampedX),
          cy: Double(clampedY),
          dSpan: 0,
          dCx: 0,
          dCy: 0
        )
      }

      let now = interpolatePath(at: time, in: path)
      let targetZoomNow = min(
        max(1.0 + (baseZoom - 1.0) * Double(now.zoomMultiplier), Double(ZoomSegment.minZoomLevel)),
        Double(ZoomSegment.maxZoomLevel)
      )
      let spanNow = 1.0 / max(targetZoomNow, 1.0)

      // 中心差分提取平滑路径导数，使自动跟随路径在跨段切换时速度完美承接
      let eps: TimeInterval = 1.0 / 120.0
      let t0 = max(path[0].time, time - eps)
      let t1 = min(path[path.count - 1].time, time + eps)
      let dt = t1 - t0
      guard dt > 1e-5 else {
        return OpticalTargetSample(
          span: spanNow,
          cx: Double(now.center.x),
          cy: Double(now.center.y),
          dSpan: 0,
          dCx: 0,
          dCy: 0
        )
      }

      let s0 = interpolatePath(at: t0, in: path)
      let s1 = interpolatePath(at: t1, in: path)
      let z0 = min(max(1.0 + (baseZoom - 1.0) * Double(s0.zoomMultiplier), 1.0), Double(ZoomSegment.maxZoomLevel))
      let z1 = min(max(1.0 + (baseZoom - 1.0) * Double(s1.zoomMultiplier), 1.0), Double(ZoomSegment.maxZoomLevel))
      let span0 = 1.0 / z0
      let span1 = 1.0 / z1

      return OpticalTargetSample(
        span: spanNow,
        cx: Double(now.center.x),
        cy: Double(now.center.y),
        dSpan: (span1 - span0) / dt,
        dCx: Double(s1.center.x - s0.center.x) / dt,
        dCy: Double(s1.center.y - s0.center.y) / dt
      )
    }
  }

  static func interpolatePath(
    at time: TimeInterval,
    in path: [AutoFocusCameraSample]
  ) -> (center: CGPoint, zoomMultiplier: CGFloat) {
    guard let first = path.first else {
      return (ZoomCalculator.neutralCenter, 1.0)
    }
    guard let last = path.last, path.count >= 2 else {
      return (first.center, first.zoomMultiplier)
    }
    if time <= first.time {
      return (first.center, first.zoomMultiplier)
    }
    if time >= last.time {
      return (last.center, last.zoomMultiplier)
    }

    var low = 0
    var high = path.count - 1
    while low + 1 < high {
      let mid = (low + high) / 2
      if path[mid].time <= time { low = mid } else { high = mid }
    }

    let a = path[low]
    let b = path[high]
    let span = max(b.time - a.time, 0.0001)
    let u = CGFloat(min(max((time - a.time) / span, 0), 1))
    return (
      center: CGPoint(
        x: a.center.x + (b.center.x - a.center.x) * u,
        y: a.center.y + (b.center.y - a.center.y) * u
      ),
      zoomMultiplier: a.zoomMultiplier + (b.zoomMultiplier - a.zoomMultiplier) * u
    )
  }
}
