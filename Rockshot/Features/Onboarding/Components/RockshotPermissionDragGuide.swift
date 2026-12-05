//
//  RockshotPermissionDragGuide.swift
//  Rockshot
//
//  [INPUT]: CGWindowListCopyWindowInfo（找系统设置窗口，无需屏幕录制权限）；NSDraggingSource（拖出 .app）
//  [OUTPUT]: RockshotPermissionDragGuide（start(for:) / stop）
//  [POS]: 引导第 4 步的辅助浮窗。系统设置停在「屏幕录制」或「辅助功能」时，浮在它下方，
//         里面的 Rockshot 图标可直接拖进列表。解决 app 不在列表里、或签名变化后列表项失效的情况。
//         由 RockshotPermissionCenter 启停；参照 Capwise permission_guide。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI

@MainActor
final class RockshotPermissionDragGuide {
  static let shared = RockshotPermissionDragGuide()

  private(set) var kind: RockshotPermissionKind?

  private static let settingsBundleID = "com.apple.systempreferences"
  private static let panelSize = NSSize(width: 380, height: 96)
  private static let sidebarWidth: CGFloat = 230
  private static let tick: TimeInterval = 0.15
  private static let giveUpUnseen: TimeInterval = 20
  private static let giveUpAfterClose: TimeInterval = 8
  private static let lifetime: TimeInterval = 5 * 60

  private var panel: NSPanel?
  private var timer: Timer?
  private var startedAt = Date()
  private var lastSeenAt: Date?
  private var placedFrame: NSRect?

  /// 同一权限重复调用无副作用；换权限时替换浮窗。
  func start(for kind: RockshotPermissionKind) {
    guard kind.supportsDragGuide, Bundle.main.bundleURL.pathExtension == "app" else { return }
    if self.kind == kind, timer != nil { return }
    stop()
    self.kind = kind
    startedAt = Date()
    lastSeenAt = nil
    panel = makePanel(for: kind)
    let timer = Timer(timeInterval: Self.tick, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.track() }
    }
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
  }

  func stop() {
    timer?.invalidate()
    timer = nil
    panel?.orderOut(nil)
    panel = nil
    placedFrame = nil
    kind = nil
  }

  // ------------------------------------------------------------
  // MARK: Tracking
  // ------------------------------------------------------------

  private func track() {
    guard let panel else { return stop() }
    if Date().timeIntervalSince(startedAt) > Self.lifetime { return stop() }

    let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Self.settingsBundleID
    guard let settings = Self.settingsWindowFrame(), frontmost else {
      if placedFrame != nil {
        panel.orderOut(nil)
        placedFrame = nil
      }
      let gone: Bool
      if let lastSeenAt {
        gone = Self.settingsWindowFrame() == nil && Date().timeIntervalSince(lastSeenAt) > Self.giveUpAfterClose
      } else {
        gone = Date().timeIntervalSince(startedAt) > Self.giveUpUnseen
      }
      if gone { stop() }
      return
    }

    lastSeenAt = Date()
    let frame = Self.panelFrame(below: settings)
    if placedFrame != frame {
      panel.setFrame(frame, display: true)
      panel.orderFrontRegardless()
      placedFrame = frame
    }
  }

  /// 系统设置主窗口，换算成 AppKit 坐标（左下原点）。
  private static func settingsWindowFrame() -> NSRect? {
    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: settingsBundleID).first?.processIdentifier,
          let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
    else { return nil }
    let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
    let frames: [NSRect] = list.compactMap { info in
      guard (info[kCGWindowOwnerPID as String] as? pid_t) == pid,
            (info[kCGWindowLayer as String] as? Int) == 0,
            let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
            let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"],
            w > 300, h > 200
      else { return nil }
      return NSRect(x: x, y: primaryHeight - y - h, width: w, height: h)
    }
    return frames.max { $0.width * $0.height < $1.width * $1.height }
  }

  /// 居中于右侧内容区（侧栏右边）；屏幕下方放不下时收进窗口底边内侧。
  private static func panelFrame(below settings: NSRect) -> NSRect {
    let size = panelSize
    let sidebar = settings.width > 640 ? sidebarWidth : 0
    let x = (settings.minX + sidebar + (settings.width - sidebar - size.width) / 2).rounded()
    var y = settings.minY - size.height - 10
    let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
    if let visible = screen?.visibleFrame, y < visible.minY + 4 {
      y = settings.minY + 14
    }
    return NSRect(x: x, y: y.rounded(), width: size.width, height: size.height)
  }

  // ------------------------------------------------------------
  // MARK: Panel
  // ------------------------------------------------------------

  private func makePanel(for kind: RockshotPermissionKind) -> NSPanel {
    let panel = NSPanel(
      contentRect: NSRect(origin: .zero, size: Self.panelSize),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    // 高于系统设置，低于它弹出的授权表单。
    panel.level = .floating
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]

    let message = kind == .accessibility
      ? L10n.RockshotSetup.guideAccessibilityBody
      : L10n.RockshotSetup.guideScreenBody
    let content = NSHostingView(rootView: DragGuideContent(message: message))
    let dragView = AppBundleDragView(frame: NSRect(origin: .zero, size: Self.panelSize))
    content.frame = dragView.bounds
    content.autoresizingMask = [.width, .height]
    dragView.addSubview(content)
    panel.contentView = dragView
    return panel
  }
}

// ============================================================
// MARK: - Drag source
// ============================================================

/// 整块浮窗都是拖拽把手：按下即拖出 Rockshot.app。
private final class AppBundleDragView: NSView, NSDraggingSource {
  override func hitTest(_ point: NSPoint) -> NSView? {
    bounds.contains(convert(point, from: superview)) ? self : nil
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: .openHand)
  }

  override func mouseDown(with event: NSEvent) {
    let url = Bundle.main.bundleURL as NSURL
    let item = NSDraggingItem(pasteboardWriter: url)
    let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    let location = convert(event.locationInWindow, from: nil)
    let side: CGFloat = 56
    item.setDraggingFrame(
      NSRect(x: location.x - side / 2, y: location.y - side / 2, width: side, height: side),
      contents: icon
    )
    beginDraggingSession(with: [item], event: event, source: self)
  }

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    context == .outsideApplication ? [.copy, .link, .generic] : []
  }
}

private struct DragGuideContent: View {
  let message: String
  @State private var bob = false

  var body: some View {
    HStack(spacing: 14) {
      ZStack(alignment: .top) {
        Image(nsImage: NSApp.applicationIconImage)
          .resizable()
          .frame(width: 52, height: 52)
        Image(systemName: "arrow.up")
          .font(.system(size: 11, weight: .bold))
          .foregroundStyle(.secondary)
          .offset(y: bob ? -14 : -9)
      }
      .frame(width: 56)

      VStack(alignment: .leading, spacing: 3) {
        Text(L10n.RockshotSetup.guideTitle)
          .font(.system(size: 13, weight: .semibold))
        Text(message)
          .font(.system(size: 11.5))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 18)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
    )
    .onAppear {
      withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) { bob = true }
    }
  }
}
