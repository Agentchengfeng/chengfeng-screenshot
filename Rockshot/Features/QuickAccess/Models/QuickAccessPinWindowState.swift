/**
 * [INPUT]: 依赖 QuickAccessPinZoomMode、QuickAccessPinImageGeometry、QuickAccessPinWindowSizing 的尺寸规则；
 *          依赖 QuickAccessSuperPinModels 的透明度与穿透会话类型。
 * [OUTPUT]: 提供 QuickAccessPinWindowState（单个钉图的可观察状态：图像、缩放、平移、锁定、
 *           超级钉图的透明度 / 穿透 / 折叠 / HUD）。
 * [POS]: 钉图模块的唯一状态源。视图只读它，窗口与 QuickAccessSuperPinController 写它；
 *        超级钉图的行为方法在 QuickAccessPinWindowState+SuperPin.swift。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Combine
import Foundation

@MainActor
final class QuickAccessPinWindowState: ObservableObject {
  let id: UUID

  @Published private(set) var url: URL
  @Published private(set) var image: NSImage
  @Published private(set) var thumbnail: NSImage
  @Published var isLocked = false
  @Published var isMouseInside = false
  @Published private(set) var zoomFactor: CGFloat = 1
  @Published private(set) var panOffset: CGPoint = .zero
  @Published private(set) var zoomMode: QuickAccessPinZoomMode

  // ---- 超级钉图 ----
  /// 钉图图像的透明度，范围见 QuickAccessPinOpacity。
  @Published var opacity: Double = 1
  /// 穿透临摹模式：窗口整体放行鼠标，只有右上角药丸接收点击。
  @Published var isGhost = false
  /// 穿透中按住 ⌥ 且指针在钉图上：窗口临时可交互，并亮出全部控件。
  @Published var isGhostRevealed = false
  /// 已折叠到屏幕边缘。
  @Published var isCollapsed = false
  /// 显式开启钉图划词取字（Live Text）模式。
  @Published var isLiveTextActive = false
  /// 按住 ⌘ 临时进入划词取字模式，松开恢复拖图。
  @Published var isCommandHeldForLiveText = false
  /// 钉图表面原地快速标注模式。
  @Published var isQuickAnnotating = false
  /// 当前显示的玻璃 HUD 胶囊。
  @Published var hud: QuickAccessPinHUD?

  var isLiveTextInteractive: Bool {
    let prefEnabled = UserDefaults.standard.object(forKey: PreferencesKeys.quickAccessPinLiveTextEnabled) as? Bool ?? true
    guard prefEnabled, !isLocked, !isGhost, !isCollapsed, !isQuickAnnotating else { return false }
    return isLiveTextActive || isCommandHeldForLiveText
  }
  var ghostSession = QuickAccessPinGhostSession()
  var hudToken = 0

  private(set) var baseSize: CGSize
  var onWindowResize: ((CGSize, CGPoint) -> Void)?

  static let minimumZoomFactor: CGFloat = 0.25
  static let maximumZoomFactor: CGFloat = 4

  static func windowFollowsImageDisplaySize(baseSize: CGSize, zoomFactor: CGFloat) -> CGSize {
    let factor = min(max(zoomFactor, minimumZoomFactor), maximumZoomFactor)
    let minimumSize = QuickAccessPinWindowSizing.minimumInteractiveSize
    return CGSize(
      width: max(baseSize.width * factor, minimumSize.width),
      height: max(baseSize.height * factor, minimumSize.height)
    )
  }

  init(id: UUID, url: URL, image: NSImage, thumbnail: NSImage, baseSize: CGSize, zoomMode: QuickAccessPinZoomMode = .defaultMode) {
    self.id = id
    self.url = url
    self.image = image
    self.thumbnail = thumbnail
    self.baseSize = baseSize
    self.zoomMode = zoomMode
  }

  nonisolated deinit {}

  var displaySize: CGSize {
    zoomMode == .windowFollowsImage
      ? Self.windowFollowsImageDisplaySize(baseSize: baseSize, zoomFactor: zoomFactor)
      : baseSize
  }

  var imageDisplaySize: CGSize {
    if zoomMode == .windowFollowsImage {
      let fittedSize = QuickAccessPinImageGeometry.fittedContentSize(
        imageSize: image.size,
        viewportSize: baseSize
      )
      return CGSize(width: fittedSize.width * zoomFactor, height: fittedSize.height * zoomFactor)
    }
    return QuickAccessPinImageGeometry.fixedViewportContentSize(
      imageSize: image.size,
      viewportSize: baseSize,
      zoomFactor: zoomFactor
    )
  }

  var zoomPercent: Int {
    Int((zoomFactor * 100).rounded())
  }

  var zoomMenuPercents: [Int] {
    var percents = [25, 50, 75, 100, 150, 200, 300, 400].filter { percent in
      let factor = CGFloat(percent) / 100
      return factor >= Self.minimumZoomFactor - 0.001 && factor <= Self.maximumZoomFactor + 0.001
    }
    if !percents.contains(zoomPercent) {
      percents.append(zoomPercent)
      percents.sort()
    }
    return percents
  }

  func setZoomPercent(_ percent: Int) {
    updateZoomFactor(CGFloat(percent) / 100)
  }

  func resetZoom() {
    zoomFactor = 1
    panOffset = .zero
    if zoomMode == .windowFollowsImage { onWindowResize?(baseSize, CGPoint(x: 0.5, y: 0.5)) }
  }

  @discardableResult
  func setZoomMode(_ mode: QuickAccessPinZoomMode, baseSize: CGSize) -> Bool {
    guard zoomMode != mode else { return false }
    zoomMode = mode
    self.baseSize = baseSize
    zoomFactor = 1
    panOffset = .zero
    return true
  }

  func update(url: URL, image: NSImage, thumbnail: NSImage, baseSize: CGSize) -> CGSize {
    self.url = url
    self.image = image
    self.thumbnail = thumbnail
    return updateSizing(baseSize: baseSize)
  }

  /// 就地快速标注提交后，直接更新当前钉图画面与缩略图并写回磁盘（若可写）。
  func applyQuickAnnotatedImage(_ updatedImage: NSImage) {
    image = updatedImage
    thumbnail = updatedImage
    isQuickAnnotating = false
    if let tiff = updatedImage.tiffRepresentation,
       let rep = NSBitmapImageRep(data: tiff),
       let png = rep.representation(using: .png, properties: [:]) {
      try? png.write(to: url, options: .atomic)
    }
    flashHUD(.annotated)
  }

  func updateSizing(baseSize: CGSize) -> CGSize {
    self.baseSize = baseSize
    zoomFactor = clampedZoomFactor(zoomFactor)
    panOffset = clampedPanOffset(panOffset)
    return displaySize
  }

  func updateZoomFactor(_ factor: CGFloat) {
    guard factor.isFinite else { return }
    zoomFactor = clampedZoomFactor(factor)
    panOffset = clampedPanOffset(panOffset)
    if zoomMode == .windowFollowsImage {
      onWindowResize?(displaySize, CGPoint(x: 0.5, y: 0.5))
    }
  }

  func updateViewport(magnification: CGFloat, panOffset: CGPoint) {
    guard magnification.isFinite, panOffset.x.isFinite, panOffset.y.isFinite else { return }
    let clampedMagnification = clampedZoomFactor(magnification)
    if abs(zoomFactor - clampedMagnification) > 0.000_1 {
      zoomFactor = clampedMagnification
    }
    let newPanOffset = clampedPanOffset(panOffset)
    if abs(self.panOffset.x - newPanOffset.x) > 0.000_1
      || abs(self.panOffset.y - newPanOffset.y) > 0.000_1 {
      self.panOffset = newPanOffset
    }
  }

  private func clampedPanOffset(_ offset: CGPoint) -> CGPoint {
    guard zoomMode == .fixedViewport else { return .zero }
    return QuickAccessPinImageGeometry.clampedPanOffset(
      offset,
      viewportSize: baseSize,
      contentSize: imageDisplaySize
    )
  }

  func clampedZoomFactor(_ factor: CGFloat) -> CGFloat {
    min(max(factor, Self.minimumZoomFactor), Self.maximumZoomFactor)
  }
}
