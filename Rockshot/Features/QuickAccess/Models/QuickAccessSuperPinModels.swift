/**
 * [INPUT]: 依赖 CoreGraphics 的 CGRect/CGPoint 与 AppKit 的 NSEvent.ModifierFlags；不依赖任何窗口或视图。
 * [OUTPUT]: 提供 QuickAccessPinOpacity、QuickAccessPinGhostSession、QuickAccessPinLoupe、
 *           QuickAccessPinScrollZoom、QuickAccessPinEdge、QuickAccessPinEdgeLayout、
 *           QuickAccessPinKeyCommand、QuickAccessPinHUD 与 QuickAccessPinGhostMetrics。
 * [POS]: 超级钉图的纯规则层。QuickAccessPinWindowState、QuickAccessPinWindow、
 *        QuickAccessSuperPinController 与钉图视图都从这里取数值与判定，测试只测这一层即可锁住行为。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics

// ============================================================================
// MARK: - 透明度
// ============================================================================

/// 钉图透明度的唯一规则：范围、步长、取整。
nonisolated enum QuickAccessPinOpacity {
  static let minimum: Double = 0.15
  static let maximum: Double = 1
  /// `[` / `]` 与鼠标滚轮每格的步长。
  static let step: Double = 0.05
  /// 进入穿透模式时，满不透明的钉图降到这个值。
  static let ghostDefault: Double = 0.5

  static func clamped(_ value: Double) -> Double {
    guard value.isFinite else { return maximum }
    return min(max(value, minimum), maximum)
  }

  /// 按步长调整并吸附到 1% 刻度，避免 HUD 上出现 64.999%。
  static func adjusted(_ value: Double, by delta: Double) -> Double {
    clamped(((value + delta) * 100).rounded() / 100)
  }

  static func percent(_ value: Double) -> Int {
    Int((clamped(value) * 100).rounded())
  }

  /// 滚轮换算成透明度增量。触控板给连续像素量，鼠标滚轮给离散格数。
  static func scrollDelta(deltaY: CGFloat, isPrecise: Bool) -> Double {
    guard deltaY.isFinite, deltaY != 0 else { return 0 }
    if isPrecise {
      return min(max(Double(deltaY) * 0.005, -0.2), 0.2)
    }
    return deltaY > 0 ? step : -step
  }
}

// ============================================================================
// MARK: - 穿透临摹会话
// ============================================================================

/// 穿透临摹模式的进出账本：进入时记住原透明度，退出时原样归还。
nonisolated struct QuickAccessPinGhostSession: Equatable {
  private(set) var restoreOpacity: Double?

  var isActive: Bool { restoreOpacity != nil }

  /// 进入穿透。返回进入后应使用的透明度：满不透明降到 50%，已调低的保持原值。
  mutating func enter(currentOpacity: Double) -> Double {
    let current = QuickAccessPinOpacity.clamped(currentOpacity)
    if restoreOpacity == nil { restoreOpacity = current }
    return current >= 0.999 ? QuickAccessPinOpacity.ghostDefault : current
  }

  /// 退出穿透。返回进入前的透明度；未处于穿透时原样返回当前值。
  mutating func exit(currentOpacity: Double) -> Double {
    defer { restoreOpacity = nil }
    return restoreOpacity ?? QuickAccessPinOpacity.clamped(currentOpacity)
  }
}

/// 穿透模式下右上角解锁药丸的热区。窗口在热区内不穿透，药丸画在热区里。
nonisolated enum QuickAccessPinGhostMetrics {
  static let hotZone = CGSize(width: 72, height: 40)
  static let pillInset: CGFloat = 8

  /// 热区在屏幕坐标中的位置（AppKit 原点在左下）。
  static func hotZoneRect(inWindowFrame frame: CGRect) -> CGRect {
    CGRect(
      x: frame.maxX - hotZone.width,
      y: frame.maxY - hotZone.height,
      width: hotZone.width,
      height: hotZone.height
    )
  }
}

// ============================================================================
// MARK: - 像素放大镜
// ============================================================================

/// 高倍缩放时的像素渲染规则。
nonisolated enum QuickAccessPinLoupe {
  /// 达到该缩放倍率后改用最近邻插值，像素边缘不再被柔化。
  static let pixelModeZoomFactor: CGFloat = 3
  /// 单个图像像素在屏幕上至少占这么多点才画网格。更密的网格只会变成摩尔纹。
  static let minimumGridCellPoints: CGFloat = 5

  static func isPixelMode(zoomFactor: CGFloat) -> Bool {
    zoomFactor >= pixelModeZoomFactor - 0.000_1
  }

  /// 一个图像像素在屏幕上的边长（点）。
  /// - Parameters:
  ///   - documentWidth: 文档视图宽度（点，未放大）。
  ///   - pixelWidth: 图像真实像素宽度。
  ///   - magnification: 滚动视图当前放大倍率。
  static func cellPoints(documentWidth: CGFloat, pixelWidth: Int, magnification: CGFloat) -> CGFloat {
    guard pixelWidth > 0, documentWidth > 0, magnification > 0 else { return 0 }
    return documentWidth / CGFloat(pixelWidth) * magnification
  }

  static func showsGrid(zoomFactor: CGFloat, cellPoints: CGFloat) -> Bool {
    isPixelMode(zoomFactor: zoomFactor) && cellPoints >= minimumGridCellPoints
  }
}

// ============================================================================
// MARK: - 滚轮缩放
// ============================================================================

nonisolated enum QuickAccessPinScrollZoom {
  /// 鼠标滚轮每格的缩放比。对数对称：放大一格再缩小一格回到原值。
  static let wheelStepRatio: CGFloat = 1.12
  /// 单个滚轮事件最多计入的格数，加速滚轮不会一下跳到边界。
  static let maximumWheelNotches: CGFloat = 3

  /// 把一次滚轮事件换算成相对放大量（`target = current * (1 + delta)`）。
  /// 触控板保持原有线性手感；鼠标滚轮按格做对数步进。
  static func magnificationDelta(deltaY: CGFloat, isPrecise: Bool) -> CGFloat {
    guard deltaY.isFinite, deltaY != 0 else { return 0 }
    if isPrecise {
      return -deltaY * 0.01
    }
    let notches = min(max(deltaY, -maximumWheelNotches), maximumWheelNotches)
    return pow(wheelStepRatio, -notches) - 1
  }
}

// ============================================================================
// MARK: - 边缘磁吸折叠
// ============================================================================

nonisolated enum QuickAccessPinEdge: String, Equatable, CaseIterable {
  case left
  case right
  case top

  var isVertical: Bool { self != .top }
}

/// 边缘折叠的几何规则。全部使用 AppKit 屏幕坐标（原点左下）。
nonisolated enum QuickAccessPinEdgeLayout {
  /// 窗口边距屏幕边缘不超过这个值即算贴边。
  static let flushTolerance: CGFloat = 6
  /// 顶边折叠要求指针推到可见区顶部以内这么近。
  static let topPushTolerance: CGFloat = 6
  /// 折叠条静止尺寸：贴左右边时 8×72，贴顶边时 72×8。
  static let tabThickness: CGFloat = 8
  static let tabLength: CGFloat = 72
  /// 悬停时探出的预览最大尺寸。
  static let peekMaximum = CGSize(width: 132, height: 96)
  /// 展开后窗口离开屏幕边缘的距离，避免松手就再次折叠。
  static let restoreInset: CGFloat = 16
  /// 折叠条与可见区边界保持的间距。
  static let tabMargin: CGFloat = 8

  /// 拖拽结束时判断是否折叠到某条边。
  /// - Parameters:
  ///   - frame: 窗口当前框。
  ///   - screenFrame: 窗口所在屏幕的完整框。
  ///   - visibleFrame: 去掉菜单栏与 Dock 的可见框。
  ///   - otherScreenFrames: 其他屏幕。与之相邻的边不是屏幕边缘。
  ///   - pointer: 松手时的指针位置。顶边只有指针推到顶部才折叠。
  static func collapseEdge(
    for frame: CGRect,
    screenFrame: CGRect,
    visibleFrame: CGRect,
    otherScreenFrames: [CGRect] = [],
    pointer: CGPoint? = nil
  ) -> QuickAccessPinEdge? {
    // 几乎铺满屏幕的钉图贴哪边都是常态，不当作折叠手势。
    guard frame.width < visibleFrame.width * 0.9 else { return nil }

    var candidates: [(edge: QuickAccessPinEdge, overshoot: CGFloat)] = []
    let leftOvershoot = screenFrame.minX + flushTolerance - frame.minX
    if leftOvershoot >= 0, !hasNeighbor(.left, of: screenFrame, along: frame, in: otherScreenFrames) {
      candidates.append((.left, leftOvershoot))
    }
    let rightOvershoot = frame.maxX - (screenFrame.maxX - flushTolerance)
    if rightOvershoot >= 0, !hasNeighbor(.right, of: screenFrame, along: frame, in: otherScreenFrames) {
      candidates.append((.right, rightOvershoot))
    }
    if frame.height < visibleFrame.height * 0.85,
       frame.maxY >= visibleFrame.maxY - flushTolerance,
       let pointer, pointer.y >= visibleFrame.maxY - topPushTolerance,
       !hasNeighbor(.top, of: screenFrame, along: frame, in: otherScreenFrames) {
      candidates.append((.top, max(0, pointer.y - visibleFrame.maxY) + topPushTolerance))
    }
    // 角落同时贴两边时取压得更深的一边；并列时左右优先，竖条更不挡内容。
    return candidates.max { lhs, rhs in
      if abs(lhs.overshoot - rhs.overshoot) < 0.5 { return lhs.edge == .top && rhs.edge != .top }
      return lhs.overshoot < rhs.overshoot
    }?.edge
  }

  /// `E` 键折叠：取离窗口最近的一条边。
  static func nearestEdge(for frame: CGRect, visibleFrame: CGRect) -> QuickAccessPinEdge {
    let distances: [(QuickAccessPinEdge, CGFloat)] = [
      (.left, frame.minX - visibleFrame.minX),
      (.right, visibleFrame.maxX - frame.maxX),
      (.top, (visibleFrame.maxY - frame.maxY) + 1),
    ]
    return distances.min { $0.1 < $1.1 }?.0 ?? .right
  }

  static func restingTabSize(for edge: QuickAccessPinEdge) -> CGSize {
    edge.isVertical
      ? CGSize(width: tabThickness, height: tabLength)
      : CGSize(width: tabLength, height: tabThickness)
  }

  /// 悬停探出的尺寸：缩略图按比例装进 `peekMaximum`，并且不短于静止条。
  static func peekTabSize(for edge: QuickAccessPinEdge, imageSize: CGSize) -> CGSize {
    guard imageSize.width > 0, imageSize.height > 0 else { return peekMaximum }
    let scale = min(peekMaximum.width / imageSize.width, peekMaximum.height / imageSize.height)
    var size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
    if edge.isVertical {
      size.height = max(size.height, tabLength)
      size.width = max(size.width, 40)
    } else {
      size.width = max(size.width, tabLength)
      size.height = max(size.height, 40)
    }
    return CGSize(width: size.width.rounded(), height: size.height.rounded())
  }

  /// 折叠条的屏幕框：贴住屏幕边缘，沿边居中于钉图，并夹在可见区内。
  static func tabFrame(
    edge: QuickAccessPinEdge,
    size: CGSize,
    anchoredTo pinFrame: CGRect,
    screenFrame: CGRect,
    visibleFrame: CGRect
  ) -> CGRect {
    switch edge {
    case .left, .right:
      let lowerY = visibleFrame.minY + tabMargin
      let upperY = max(lowerY, visibleFrame.maxY - size.height - tabMargin)
      let y = min(max(pinFrame.midY - size.height / 2, lowerY), upperY)
      let x = edge == .left ? screenFrame.minX : screenFrame.maxX - size.width
      return CGRect(x: x, y: y, width: size.width, height: size.height).integral
    case .top:
      let lowerX = visibleFrame.minX + tabMargin
      let upperX = max(lowerX, visibleFrame.maxX - size.width - tabMargin)
      let x = min(max(pinFrame.midX - size.width / 2, lowerX), upperX)
      return CGRect(x: x, y: visibleFrame.maxY - size.height, width: size.width, height: size.height).integral
    }
  }

  /// 展开后的钉图框：离开被折叠的边 `restoreInset`，整体留在可见区内。
  static func restoredFrame(
    _ pinFrame: CGRect,
    from edge: QuickAccessPinEdge,
    visibleFrame: CGRect
  ) -> CGRect {
    var frame = pinFrame
    switch edge {
    case .left: frame.origin.x = visibleFrame.minX + restoreInset
    case .right: frame.origin.x = visibleFrame.maxX - frame.width - restoreInset
    case .top: frame.origin.y = visibleFrame.maxY - frame.height - restoreInset
    }
    let maxX = max(visibleFrame.minX, visibleFrame.maxX - frame.width)
    let maxY = max(visibleFrame.minY, visibleFrame.maxY - frame.height)
    frame.origin.x = min(max(frame.origin.x, visibleFrame.minX), maxX)
    frame.origin.y = min(max(frame.origin.y, visibleFrame.minY), maxY)
    return frame
  }

  /// 该边外侧是否紧挨另一块屏幕，并且与窗口在沿边方向上有重叠。
  private static func hasNeighbor(
    _ edge: QuickAccessPinEdge,
    of screen: CGRect,
    along frame: CGRect,
    in others: [CGRect]
  ) -> Bool {
    others.contains { other in
      switch edge {
      case .left:
        return abs(other.maxX - screen.minX) <= 1 && other.maxY > frame.minY && other.minY < frame.maxY
      case .right:
        return abs(other.minX - screen.maxX) <= 1 && other.maxY > frame.minY && other.minY < frame.maxY
      case .top:
        return abs(other.minY - screen.maxY) <= 1 && other.maxX > frame.minX && other.minX < frame.maxX
      }
    }
  }
}

// ============================================================================
// MARK: - 快捷键
// ============================================================================

/// 钉图获得焦点时的单键命令。
nonisolated enum QuickAccessPinKeyCommand: Equatable {
  case toggleGhost
  case opacityDown
  case opacityUp
  case collapse
  case recognizeText
  case toggleLiveText
  case toggleQuickAnnotate

  /// - Parameters:
  ///   - characters: `charactersIgnoringModifiers`。
  ///   - modifiers: 事件修饰键。
  static func resolve(characters: String?, modifiers: NSEvent.ModifierFlags) -> Self? {
    guard let key = characters?.lowercased(), key.count == 1 else { return nil }
    let flags = modifiers.intersection([.command, .shift, .option, .control])
    if flags == [.command, .shift] {
      return key == "t" ? .toggleGhost : nil
    }
    guard flags.isEmpty else { return nil }
    switch key {
    case "t": return .toggleGhost
    case "[": return .opacityDown
    case "]": return .opacityUp
    case "e": return .collapse
    case "o": return .recognizeText
    case "l": return .toggleLiveText
    case "a": return .toggleQuickAnnotate
    default: return nil
    }
  }

  /// 钉图未获焦点（穿透中）时，只有带修饰键的切换命令可以从全局监听生效，
  /// 单字母会同时打进前台应用，不能抢。
  var isSafeFromGlobalMonitor: Bool {
    self == .toggleGhost
  }
}

// ============================================================================
// MARK: - HUD
// ============================================================================

/// 钉图上方短暂出现的玻璃胶囊。
nonisolated enum QuickAccessPinHUD: Equatable {
  case opacity(percent: Int, isGhost: Bool)
  case zoom(percent: Int, isPixelMode: Bool)
  case recognizing
  case copiedText(lineCount: Int)
  case noText
  case liveTextActive
  case annotated

  /// 胶囊显示时长（秒）。识别中一直显示，直到结果替换它。
  var duration: TimeInterval? {
    switch self {
    case .recognizing: return nil
    case .copiedText, .noText, .liveTextActive, .annotated: return 1.6
    case .opacity, .zoom: return 1.1
    }
  }
}
