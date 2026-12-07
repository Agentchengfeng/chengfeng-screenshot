/**
 * [INPUT]: 依赖 QuickAccessPinWindowState 的缩放与平移状态；依赖 QuickAccessSuperPinModels 的
 *          QuickAccessPinScrollZoom（滚轮步进）、QuickAccessPinOpacity（⌥ 滚轮透明度）与 QuickAccessPinLoupe（像素网格）。
 * [OUTPUT]: 提供 QuickAccessPinImageViewport（SwiftUI 桥）、QuickAccessPinImageScrollView（缩放/平移视口）
 *           与 QuickAccessPinImageDocumentView（画图；≥300% 最近邻插值并叠像素网格）。
 * [POS]: 钉图图像的唯一渲染与滚轮入口。QuickAccessPinWindow 把捏合与滚轮转给它，
 *        它把视口变化与透明度调整写回 QuickAccessPinWindowState。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import QuartzCore
import SwiftUI
import VisionKit

struct QuickAccessPinImageViewport: NSViewRepresentable {
  @ObservedObject var state: QuickAccessPinWindowState

  func makeNSView(context _: Context) -> QuickAccessPinImageScrollView {
    let scrollView = QuickAccessPinImageScrollView()
    scrollView.isLockedProvider = { [weak state] in
      state?.isLocked ?? true
    }
    scrollView.onViewportChange = { [weak state] magnification, panOffset in
      state?.updateViewport(magnification: magnification, panOffset: panOffset)
    }
    scrollView.onOpacityScroll = { [weak state] delta in
      state?.adjustOpacity(by: delta)
    }
    scrollView.stateResizeRequest = { [weak state] size, fraction in state?.onWindowResize?(size, fraction) }
    scrollView.update(
      image: state.image,
      viewportSize: state.displaySize,
      imageSize: state.baseSize,
      zoomMode: state.zoomMode,
      magnification: state.zoomFactor,
      panOffset: state.panOffset,
      isLiveTextInteractive: state.isLiveTextInteractive,
      isQuickAnnotating: state.isQuickAnnotating
    )
    return scrollView
  }

  func updateNSView(_ scrollView: QuickAccessPinImageScrollView, context _: Context) {
    scrollView.stateResizeRequest = { [weak state] size, fraction in state?.onWindowResize?(size, fraction) }
    scrollView.update(
      image: state.image,
      viewportSize: state.displaySize,
      imageSize: state.baseSize,
      zoomMode: state.zoomMode,
      magnification: state.zoomFactor,
      panOffset: state.panOffset,
      isLiveTextInteractive: state.isLiveTextInteractive,
      isQuickAnnotating: state.isQuickAnnotating
    )
  }
}

@MainActor
final class QuickAccessPinImageScrollView: NSScrollView {
  typealias ViewportChangeHandler = (_ magnification: CGFloat, _ panOffset: CGPoint) -> Void

  enum ScrollAction: Equatable {
    case magnify
    case pan
    /// ⌥ + 纵向滚轮：调整钉图透明度。
    case adjustOpacity
    case reject(String)
  }

  var onViewportChange: ViewportChangeHandler?
  /// 透明度增量回调，取值见 QuickAccessPinOpacity.scrollDelta。
  var onOpacityScroll: ((Double) -> Void)?
  var isLockedProvider: () -> Bool = { false } {
    didSet {
      imageView.isLockedProvider = isLockedProvider
    }
  }

  private let imageView = QuickAccessPinImageDocumentView()
  private var configuredImage: NSImage?
  private var configuredViewportSize: CGSize = .zero
  private var configuredImageSize: CGSize = .zero
  private var zoomMode: QuickAccessPinZoomMode = .defaultMode
  private var requestedMagnification: CGFloat = 1
  private var requestedPanOffset: CGPoint = .zero
  private var stateApplicationDepth = 0
  private var pendingFocalAnchor: CGPoint?
  private var boundsObserver: NSObjectProtocol?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    configure()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    configure()
  }

  deinit {
    if let boundsObserver {
      NotificationCenter.default.removeObserver(boundsObserver)
    }
  }

  override var mouseDownCanMoveWindow: Bool {
    !imageView.isInteractiveOverlayActive
  }

  /// 当前生效的缩放倍率：窗口随图模式由 `requestedMagnification` 驱动（scrollView.magnification 恒为 1），
  /// 固定视口模式由 `NSScrollView.magnification` 驱动。
  var effectiveZoomFactor: CGFloat {
    zoomMode == .windowFollowsImage ? requestedMagnification : magnification
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    guard zoomMode == .windowFollowsImage, configuredImage != nil else { return }
    let viewportSize = contentSize
    guard viewportSize.width > 0, viewportSize.height > 0,
          viewportSize != configuredViewportSize
    else { return }
    performStateApplication {
      configuredViewportSize = viewportSize
      resizeDocumentForViewport()
      applyViewport(magnification: requestedMagnification, panOffset: .zero)
    }
  }

  override func layout() {
    stateApplicationDepth += 1
    defer { stateApplicationDepth -= 1 }
    super.layout()
    let viewportSize = contentSize
    guard viewportSize.width > 0, viewportSize.height > 0,
          viewportSize != configuredViewportSize
    else { return }
    configuredViewportSize = viewportSize
    resizeDocumentForViewport()
    applyViewport(magnification: requestedMagnification, panOffset: requestedPanOffset)
  }

  func update(
    image: NSImage,
    viewportSize: CGSize,
    imageSize: CGSize,
    zoomMode: QuickAccessPinZoomMode,
    magnification: CGFloat,
    panOffset: CGPoint,
    isLiveTextInteractive: Bool = false,
    isQuickAnnotating: Bool = false
  ) {
    requestedMagnification = magnification
    requestedPanOffset = panOffset
    performStateApplication {
      let imageChanged = configuredImage !== image
      let viewportChanged = configuredViewportSize != viewportSize || configuredImageSize != imageSize || self.zoomMode != zoomMode
      configuredImage = image
      self.zoomMode = zoomMode
      configuredImageSize = imageSize
      imageView.image = image
      imageView.isLiveTextInteractive = isLiveTextInteractive
      imageView.isQuickAnnotating = isQuickAnnotating
      imageView.onMagnify = { [weak self] event in self?.handleMagnify(event) }

      if imageChanged || viewportChanged {
        configuredViewportSize = viewportSize
        resizeDocumentForViewport()
      }

      applyViewport(magnification: magnification, panOffset: panOffset)
    }
  }

  private func handleMagnify(_ event: NSEvent) {
    let windowPoint = event.locationInWindow
    let viewportPoint = convert(windowPoint, from: nil)
    let contentPoint = contentView.convert(windowPoint, from: nil)
    guard !isLockedProvider() else { return }
    let delta = event.magnification
    guard delta.isFinite else { return }
    applyMagnificationDelta(delta, centeredAtContentPoint: contentPoint, windowPoint: viewportPoint)
  }

  override func magnify(with event: NSEvent) {
    handleMagnify(event)
  }

  override func scrollWheel(with event: NSEvent) {
    switch scrollAction(for: event) {
    case .reject(_):
      return
    case .magnify:
      let localPoint = convert(event.locationInWindow, from: nil)
      let contentPoint = contentView.convert(event.locationInWindow, from: nil)
      let delta = QuickAccessPinScrollZoom.magnificationDelta(
        deltaY: event.scrollingDeltaY,
        isPrecise: event.hasPreciseScrollingDeltas
      )
      applyMagnificationDelta(delta, centeredAtContentPoint: contentPoint, windowPoint: localPoint)
    case .adjustOpacity:
      onOpacityScroll?(QuickAccessPinOpacity.scrollDelta(
        deltaY: event.scrollingDeltaY,
        isPrecise: event.hasPreciseScrollingDeltas
      ))
    case .pan:
      applyScrollPan(for: event) { super.scrollWheel(with: event) }
    }
  }

  func scrollAction(for event: NSEvent) -> ScrollAction {
    let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
    guard !isLockedProvider() else { return .reject("locked") }
    let isVerticalScroll = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) && abs(event.scrollingDeltaY) > 0
    if modifiers == .option {
      return isVerticalScroll ? .adjustOpacity : .reject("horizontalOrZeroDelta")
    }
    if modifiers == .command {
      return isVerticalScroll ? .magnify : .reject("horizontalOrZeroDelta")
    }
    guard modifiers.isEmpty else { return .reject("modifiers") }
    if zoomMode == .windowFollowsImage {
      return isVerticalScroll ? .magnify : .reject("horizontalOrZeroDelta")
    }
    // 鼠标滚轮没有捏合手势可用，滚轮就是它的缩放；触控板双指继续负责平移。
    guard event.hasPreciseScrollingDeltas else {
      return isVerticalScroll ? .magnify : .reject("horizontalOrZeroDelta")
    }
    guard contentOverflowsViewport else { return .reject("noOverflow") }
    return .pan
  }

  func applyScrollPan(for _: NSEvent, performPan: () -> Void) {
    performPan()
    publishViewportChange()
  }

  var currentPanOffset: CGPoint {
    guard let documentView, magnification > 0 else { return .zero }
    return QuickAccessPinImageGeometry.panOffset(
      documentSize: documentView.bounds.size,
      visibleRect: documentView.visibleRect,
      magnification: magnification
    )
  }

  private var contentOverflowsViewport: Bool {
    let scaledSize = CGSize(
      width: imageView.bounds.width * magnification,
      height: imageView.bounds.height * magnification
    )
    return scaledSize.width > contentSize.width + 0.001
      || scaledSize.height > contentSize.height + 0.001
  }

  private var isApplyingState: Bool {
    stateApplicationDepth > 0
  }

  private func configure() {
    let centeringClipView = QuickAccessPinCenteringClipView()
    centeringClipView.drawsBackground = false
    contentView = centeringClipView
    drawsBackground = true
    backgroundColor = NSColor.black.withAlphaComponent(0.03)
    borderType = .noBorder
    hasHorizontalScroller = false
    hasVerticalScroller = false
    autohidesScrollers = true
    horizontalScrollElasticity = .none
    verticalScrollElasticity = .none
    allowsMagnification = false
    minMagnification = QuickAccessPinWindowState.minimumZoomFactor
    maxMagnification = QuickAccessPinWindowState.maximumZoomFactor
    contentView.postsBoundsChangedNotifications = true
    documentView = imageView
    imageView.isLockedProvider = isLockedProvider

    boundsObserver = NotificationCenter.default.addObserver(
      forName: NSView.boundsDidChangeNotification,
      object: contentView,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, !self.isApplyingState else { return }
        self.publishViewportChange()
      }
    }
  }

  private func resizeDocumentForViewport() {
    guard let image = configuredImage else {
      imageView.frame = .zero
      return
    }
    let viewportSize = configuredViewportSize == .zero ? contentSize : configuredViewportSize
    let fittedSize: CGSize
    if zoomMode == .windowFollowsImage {
      // 窗口随图缩放模式下，整张截图始终 1:1 铺满当前窗口尺寸，不再叠加 NSScrollView 二次缩放，
      // 彻底消除窗口与截图不同步或被裁剪的问题。
      fittedSize = QuickAccessPinImageGeometry.fittedContentSize(imageSize: image.size, viewportSize: viewportSize)
    } else {
      let scale = min(1, viewportSize.width / max(image.size.width, 1))
      fittedSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    }
    imageView.frame = NSRect(origin: .zero, size: fittedSize)
    imageView.needsDisplay = true
  }

  private func applyViewport(magnification requestedMagnification: CGFloat, panOffset: CGPoint) {
    guard imageView.bounds.width > 0, imageView.bounds.height > 0 else { return }
    let clampedMagnification = min(
      max(requestedMagnification, minMagnification),
      maxMagnification
    )

    if zoomMode == .windowFollowsImage {
      performStateApplication {
        if abs(magnification - 1) > 0.000_1 {
          setMagnification(1, centeredAt: CGPoint(x: imageView.bounds.midX, y: imageView.bounds.midY))
        }
        if contentView.bounds.origin != .zero {
          contentView.setBoundsOrigin(.zero)
          reflectScrolledClipView(contentView)
        }
      }
      imageView.loupeMagnification = clampedMagnification
      return
    }

    let clampedPan = QuickAccessPinImageGeometry.clampedPanOffset(
      panOffset,
      viewportSize: configuredViewportSize,
      contentSize: CGSize(
        width: imageView.bounds.width * clampedMagnification,
        height: imageView.bounds.height * clampedMagnification
      )
    )

    let zoomChanged = abs(magnification - clampedMagnification) > 0.000_1
    let panChanged = !pointsAreEqual(currentPanOffset, clampedPan)
    guard zoomChanged || panChanged else { return }

    performStateApplication {
      if zoomChanged {
        let anchor: CGPoint
        if let focal = pendingFocalAnchor {
          anchor = focal
          pendingFocalAnchor = nil
        } else {
          let visibleRect = documentView?.visibleRect ?? imageView.bounds
          anchor = CGPoint(x: visibleRect.midX, y: visibleRect.midY)
        }
        setMagnification(clampedMagnification, centeredAt: anchor)
      }

      let visibleSize = CGSize(
        width: contentSize.width / clampedMagnification,
        height: contentSize.height / clampedMagnification
      )
      let origin = QuickAccessPinImageGeometry.visibleRectOrigin(
        panOffset: clampedPan,
        documentSize: imageView.bounds.size,
        visibleSize: visibleSize,
        magnification: clampedMagnification
      )
      contentView.setBoundsOrigin(origin)
      reflectScrolledClipView(contentView)
    }
    imageView.loupeMagnification = magnification
  }

  private func performStateApplication(_ body: () -> Void) {
    stateApplicationDepth += 1
    defer { stateApplicationDepth -= 1 }
    body()
  }

  func applyMagnificationDelta(_ delta: CGFloat, centeredAtContentPoint point: CGPoint, windowPoint: CGPoint) {
    let baseMagnification = zoomMode == .windowFollowsImage ? requestedMagnification : magnification
    let lowerBound = zoomMode == .windowFollowsImage
      ? max(minMagnification, QuickAccessPinWindowState.effectiveMinimumZoomFactor(baseSize: configuredImageSize))
      : minMagnification
    let target = min(max(baseMagnification * (1 + delta), lowerBound), maxMagnification)
    guard abs(target - baseMagnification) > 0.000_1 else { return }

    if zoomMode == .windowFollowsImage {
      requestedMagnification = target
      requestedPanOffset = .zero
      imageView.loupeMagnification = target
      onViewportChange?(target, .zero)
      stateResizeRequest?(displaySizeForZoom(target), liveAnchorFraction(windowPoint: windowPoint))
      return
    }

    pendingFocalAnchor = point
    performStateApplication {
      setMagnification(target, centeredAt: point)
    }
    publishViewportChange()
  }

  var stateResizeRequest: ((CGSize, CGPoint) -> Void)?

  private func displaySizeForZoom(_ target: CGFloat) -> CGSize {
    QuickAccessPinWindowState.windowFollowsImageDisplaySize(
      baseSize: configuredImageSize,
      zoomFactor: target
    )
  }

  private func liveAnchorFraction(windowPoint: CGPoint) -> CGPoint {
    guard let window else {
      return CGPoint(x: bounds.width > 0 ? windowPoint.x / bounds.width : 0.5, y: bounds.height > 0 ? windowPoint.y / bounds.height : 0.5)
    }
    let pointInWindow = convert(windowPoint, to: nil)
    let frame = window.frame
    return CGPoint(
      x: frame.width > 0 ? pointInWindow.x / frame.width : 0.5,
      y: frame.height > 0 ? pointInWindow.y / frame.height : 0.5
    )
  }

  private func publishViewportChange() {
    guard zoomMode == .fixedViewport else { return }
    requestedMagnification = magnification
    requestedPanOffset = currentPanOffset
    imageView.loupeMagnification = magnification
    onViewportChange?(requestedMagnification, requestedPanOffset)
  }

  private func pointsAreEqual(_ lhs: CGPoint, _ rhs: CGPoint) -> Bool {
    abs(lhs.x - rhs.x) < 0.000_1 && abs(lhs.y - rhs.y) < 0.000_1
  }

}

private final class QuickAccessPinCenteringClipView: NSClipView {
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var constrainedBounds = super.constrainBoundsRect(proposedBounds)
    guard let documentView else { return constrainedBounds }

    if documentView.frame.width < proposedBounds.width {
      constrainedBounds.origin.x = (documentView.frame.width - proposedBounds.width) / 2
    }
    if documentView.frame.height < proposedBounds.height {
      constrainedBounds.origin.y = (documentView.frame.height - proposedBounds.height) / 2
    }
    return constrainedBounds
  }
}

final class QuickAccessPinImageDocumentView: NSView {
  var isLockedProvider: () -> Bool = { false }
  var onMagnify: ((NSEvent) -> Void)?

  var image: NSImage? {
    didSet {
      guard oldValue !== image else { return }
      pixelWidth = Self.pixelWidth(of: image)
      cachedCGImage = Self.makeCGImage(from: image)
      syncImageLayer()
      syncPixelGridLayer()
      scheduleLiveTextAnalysisIfNeeded()
    }
  }

  var isLiveTextInteractive: Bool = false {
    didSet {
      guard oldValue != isLiveTextInteractive else { return }
      updateLiveTextOverlayVisibility()
    }
  }

  var isQuickAnnotating: Bool = false

  var isInteractiveOverlayActive: Bool {
    isLiveTextInteractive || isQuickAnnotating
  }

  /// 检测窗口坐标点是否正好落在 Live Text 可交互文本或数据检测器（链接/二维码等）上。
  /// 非文本区域返回 false，让钉图窗在默认开启划词取字时仍可直接拖拽移动。
  func hasLiveTextInteractiveItem(atWindowPoint windowPoint: NSPoint) -> Bool {
    guard isLiveTextInteractive,
          let overlay = liveTextOverlay,
          !overlay.isHidden
    else { return false }
    let localPoint = overlay.convert(windowPoint, from: nil)
    guard overlay.bounds.contains(localPoint) else { return false }
    return overlay.hasInteractiveItem(at: localPoint)
      || overlay.hasText(at: localPoint)
      || overlay.hasDataDetector(at: localPoint)
  }

  var hasActiveLiveTextSelection: Bool {
    liveTextOverlay?.hasActiveTextSelection ?? false
  }

  func clearLiveTextSelection() {
    guard let overlay = liveTextOverlay, overlay.hasActiveTextSelection else { return }
    let previous = overlay.preferredInteractionTypes
    overlay.preferredInteractionTypes = []
    overlay.preferredInteractionTypes = previous
  }

  private var liveTextOverlay: ImageAnalysisOverlayView?
  private var liveTextAnalysisTask: Task<Void, Never>?
  private var analyzedImageID: ObjectIdentifier?

  private func ensureLiveTextOverlay() -> ImageAnalysisOverlayView {
    if let existing = liveTextOverlay { return existing }
    let overlay = ImageAnalysisOverlayView(frame: bounds)
    overlay.autoresizingMask = [.width, .height]
    overlay.preferredInteractionTypes = [.textSelection, .dataDetectors]
    overlay.isSupplementaryInterfaceHidden = true
    overlay.isHidden = !isLiveTextInteractive
    addSubview(overlay)
    liveTextOverlay = overlay
    return overlay
  }

  private func updateLiveTextOverlayVisibility() {
    if isLiveTextInteractive {
      let overlay = ensureLiveTextOverlay()
      overlay.isHidden = false
      scheduleLiveTextAnalysisIfNeeded()
    } else {
      liveTextOverlay?.isHidden = true
    }
  }

  private func scheduleLiveTextAnalysisIfNeeded() {
    let prefEnabled = UserDefaults.standard.object(forKey: PreferencesKeys.quickAccessPinLiveTextEnabled) as? Bool ?? true
    guard prefEnabled, ImageAnalyzer.isSupported, let image else {
      liveTextAnalysisTask?.cancel()
      liveTextAnalysisTask = nil
      liveTextOverlay?.analysis = nil
      analyzedImageID = nil
      return
    }
    let currentID = ObjectIdentifier(image)
    guard analyzedImageID != currentID else { return }
    analyzedImageID = currentID

    let overlay = ensureLiveTextOverlay()
    overlay.isHidden = !isLiveTextInteractive
    liveTextAnalysisTask?.cancel()
    liveTextAnalysisTask = Task { @MainActor [weak self, weak overlay] in
      let analyzer = ImageAnalyzer()
      let configuration = ImageAnalyzer.Configuration([.text, .machineReadableCode])
      guard let analysis = try? await analyzer.analyze(image, orientation: .up, configuration: configuration),
            !Task.isCancelled,
            let self,
            self.analyzedImageID == currentID
      else { return }
      overlay?.analysis = analysis
    }
  }

  /// 滚动视图的当前放大倍率。跨过像素模式或网格阈值时更新图层滤波与网格。
  var loupeMagnification: CGFloat = 1 {
    didSet {
      guard abs(oldValue - loupeMagnification) > 0.000_1 else { return }
      let beforePixel = QuickAccessPinLoupe.isPixelMode(zoomFactor: oldValue)
      let afterPixel = QuickAccessPinLoupe.isPixelMode(zoomFactor: loupeMagnification)
      let beforeGrid = showsGrid(at: oldValue)
      let afterGrid = showsGrid(at: loupeMagnification)
      if beforePixel != afterPixel {
        syncLayerFiltering()
      }
      if beforeGrid != afterGrid || afterGrid {
        syncPixelGridLayer()
      }
    }
  }

  private let imageLayer = CALayer()
  private let gridLayer = CAShapeLayer()
  private var cachedCGImage: CGImage?
  private var pixelWidth = 0
  private var lastGridBounds: CGRect = .zero
  private var lastGridCell: CGFloat = 0

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    configureLayers()
  }

  required init?(coder: NSCoder) {
    super.init(coder: coder)
    configureLayers()
  }

  private func configureLayers() {
    wantsLayer = true
    imageLayer.contentsGravity = .resize
    imageLayer.minificationFilter = .trilinear
    imageLayer.magnificationFilter = .trilinear
    imageLayer.zPosition = 0

    gridLayer.fillColor = nil
    gridLayer.strokeColor = NSColor(white: 0.5, alpha: 0.3).cgColor
    gridLayer.isHidden = true
    gridLayer.zPosition = 1

    layer?.addSublayer(imageLayer)
    layer?.addSublayer(gridLayer)
  }

  private static func pixelWidth(of image: NSImage?) -> Int {
    guard let image else { return 0 }
    let widest = image.representations.map(\.pixelsWide).max() ?? 0
    return widest > 0 ? widest : Int(image.size.width.rounded())
  }

  private static func makeCGImage(from image: NSImage?) -> CGImage? {
    guard let image else { return nil }
    var rect = NSRect(origin: .zero, size: image.size)
    return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
  }

  private func showsGrid(at magnification: CGFloat) -> Bool {
    QuickAccessPinLoupe.showsGrid(
      zoomFactor: magnification,
      cellPoints: QuickAccessPinLoupe.cellPoints(
        documentWidth: bounds.width,
        pixelWidth: pixelWidth,
        magnification: magnification
      )
    )
  }

  override var isFlipped: Bool {
    true
  }

  override var mouseDownCanMoveWindow: Bool {
    !isInteractiveOverlayActive
  }

  override var needsPanelToBecomeKey: Bool {
    !isLockedProvider()
  }

  override var acceptsFirstResponder: Bool {
    needsPanelToBecomeKey
  }

  override func magnify(with event: NSEvent) {
    onMagnify?(event)
  }

  override func setFrameSize(_ newSize: NSSize) {
    super.setFrameSize(newSize)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = bounds
    gridLayer.frame = bounds
    CATransaction.commit()
    if !gridLayer.isHidden || showsGrid(at: loupeMagnification) {
      syncPixelGridLayer()
    }
  }

  override func layout() {
    super.layout()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.frame = bounds
    gridLayer.frame = bounds
    CATransaction.commit()
  }

  override func draw(_ dirtyRect: NSRect) {
    // 常规位图全部由 GPU imageLayer + gridLayer 合成；仅在极少数无 CGImage 的矢量图时回退。
    guard cachedCGImage == nil, let image else { return }
    let isPixelMode = QuickAccessPinLoupe.isPixelMode(zoomFactor: loupeMagnification)
    let interpolation: NSImageInterpolation = isPixelMode ? .none : .high
    NSGraphicsContext.current?.imageInterpolation = interpolation
    image.draw(
      in: bounds,
      from: NSRect(origin: .zero, size: image.size),
      operation: .sourceOver,
      fraction: 1,
      respectFlipped: true,
      hints: [.interpolation: interpolation]
    )
  }

  private func syncImageLayer() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.contents = cachedCGImage
    imageLayer.frame = bounds
    imageLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    syncLayerFiltering()
    CATransaction.commit()
    if cachedCGImage == nil {
      needsDisplay = true
    }
  }

  private func syncLayerFiltering() {
    let isPixelMode = QuickAccessPinLoupe.isPixelMode(zoomFactor: loupeMagnification)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    imageLayer.magnificationFilter = isPixelMode ? .nearest : .trilinear
    imageLayer.minificationFilter = .trilinear
    CATransaction.commit()
  }

  /// 每个图像像素一格的细网格（仅在 >=300% 且格子 >=5pt 时生成矢量路径，平时完全隐藏零开销）。
  private func syncPixelGridLayer() {
    guard showsGrid(at: loupeMagnification), pixelWidth > 0, bounds.width > 0, bounds.height > 0 else {
      if !gridLayer.isHidden {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gridLayer.isHidden = true
        gridLayer.path = nil
        CATransaction.commit()
      }
      return
    }

    let cell = bounds.width / CGFloat(pixelWidth)
    guard cell > 0 else { return }
    if !gridLayer.isHidden, lastGridBounds == bounds, abs(lastGridCell - cell) < 0.001 {
      return
    }
    lastGridBounds = bounds
    lastGridCell = cell

    let backingScale = window?.backingScaleFactor ?? 2
    let lineWidth = 1 / max(loupeMagnification * backingScale, 1)
    let path = CGMutablePath()
    var x: CGFloat = 0
    while x <= bounds.width {
      path.move(to: CGPoint(x: x, y: 0))
      path.addLine(to: CGPoint(x: x, y: bounds.height))
      x += cell
    }
    var y: CGFloat = 0
    while y <= bounds.height {
      path.move(to: CGPoint(x: 0, y: y))
      path.addLine(to: CGPoint(x: bounds.width, y: y))
      y += cell
    }

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    gridLayer.frame = bounds
    gridLayer.lineWidth = lineWidth
    gridLayer.path = path
    gridLayer.isHidden = false
    CATransaction.commit()
  }
}
