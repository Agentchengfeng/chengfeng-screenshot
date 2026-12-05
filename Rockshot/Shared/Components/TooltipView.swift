//
//  TooltipView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit 的 NSPanel / NSHostingView / NSEvent；依赖 Radius 圆角刻度；
 *          依赖 CaptureChromeWindowRegistry.configureAppWindow 让提示层跟随「截图里是否包含本应用」设置。
 * [OUTPUT]: 提供 View.tip(_:)（全产品统一的悬停提示，替代系统 .help）与 View.hint(_:variant:)（行内或 ⓘ 图标提示）。
 * [POS]: 全产品唯一的 tooltip 实现。系统 .help 要等约 1 秒、样式不可控；这里 0.35 秒出现，
 *        刚关掉一个提示后 0.6 秒内移到下一个控件则立即出现（与 macOS 菜单栏手感一致）。
 *        提示层是不抢焦点、不接收鼠标的浮层，按下鼠标或移出控件即消失。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================
// MARK: - Public API
// ============================================================

enum HintIconStyle {
  case info

  var systemImage: String {
    switch self {
    case .info: return "info.circle.fill"
    }
  }
}

enum HintVariant {
  /// Tooltip appears when hovering the view itself
  case inline
  /// Appends a small icon next to the view; tooltip appears on icon hover
  case icon(HintIconStyle)
}

extension View {
  /// 悬停提示。用法同系统 `.tip(_:)`，但出现更快、样式统一，并保留读屏说明。
  func tip(_ text: String) -> some View {
    modifier(TipModifier(text: text))
  }

  /// Adds a hint tooltip to the view.
  func hint(_ text: String, variant: HintVariant = .inline) -> some View {
    modifier(HintModifier(text: text, variant: variant))
  }
}

// ============================================================
// MARK: - Modifiers
// ============================================================

private struct TipModifier: ViewModifier {
  let text: String
  @State private var token = UUID()

  func body(content: Content) -> some View {
    content
      .accessibilityHint(text)
      .onHover { hovering in
        if hovering {
          TooltipController.shared.schedule(text, token: token)
        } else {
          TooltipController.shared.cancel(token: token)
        }
      }
      .onDisappear { TooltipController.shared.cancel(token: token) }
  }
}

private struct HintModifier: ViewModifier {
  let text: String
  let variant: HintVariant

  func body(content: Content) -> some View {
    switch variant {
    case .inline:
      content.tip(text)
    case .icon(let style):
      HStack(spacing: 6) {
        content
        // Filled disc with the glyph knocked out, so it reads as a quiet badge, not a line icon.
        Image(systemName: style.systemImage)
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
          .tip(text)
      }
    }
  }
}

// ============================================================
// MARK: - Controller
// ============================================================

/// 全局只有一个提示层。每个 `.tip` 用 token 认领它，移出时只能取消自己的那次。
@MainActor
final class TooltipController {
  static let shared = TooltipController()

  static let showDelay: TimeInterval = 0.35
  /// 刚关掉一个提示后，在这段时间内悬停到下一个控件，提示立即出现。
  static let warmWindow: TimeInterval = 0.6
  /// 提示框左上角相对鼠标的位置（屏幕点，向右下）。
  static let cursorOffset = CGSize(width: 10, height: 18)

  private var panel: NSPanel?
  private var hostingView: NSHostingView<TooltipBubble>?
  private var pending: DispatchWorkItem?
  private var activeToken: UUID?
  private var lastHiddenAt: Date = .distantPast
  private var mouseDownMonitor: Any?

  private init() {}

  func schedule(_ text: String, token: UUID) {
    guard !text.isEmpty else { return }
    pending?.cancel()
    activeToken = token
    let isWarm = panel?.isVisible == true || Date().timeIntervalSince(lastHiddenAt) < Self.warmWindow
    let work = DispatchWorkItem { [weak self] in
      guard let self, self.activeToken == token else { return }
      self.show(text)
    }
    pending = work
    DispatchQueue.main.asyncAfter(deadline: .now() + (isWarm ? 0 : Self.showDelay), execute: work)
  }

  func cancel(token: UUID) {
    guard activeToken == token else { return }
    hide()
  }

  func hide() {
    pending?.cancel()
    pending = nil
    activeToken = nil
    if panel?.isVisible == true {
      panel?.orderOut(nil)
      lastHiddenAt = Date()
    }
    removeMouseDownMonitor()
  }

  // ------------------------------------------------------------
  // 显示
  // ------------------------------------------------------------

  private func show(_ text: String) {
    let mouse = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }

    let panel = self.panel ?? makePanel()
    let bubble = TooltipBubble(text: text)
    if let hostingView {
      hostingView.rootView = bubble
    } else {
      let view = NSHostingView(rootView: bubble)
      hostingView = view
      panel.contentView = view
    }
    let size = hostingView?.fittingSize ?? .zero
    panel.setFrame(Self.frame(size: size, mouse: mouse, visible: screen.visibleFrame), display: true)
    panel.level = Self.level(above: mouse)
    panel.orderFrontRegardless()
    installMouseDownMonitor()
  }

  /// 默认放在鼠标右下；超出屏幕右边或底边时翻到另一侧。
  static func frame(size: CGSize, mouse: CGPoint, visible: CGRect) -> CGRect {
    var origin = CGPoint(x: mouse.x + cursorOffset.width, y: mouse.y - cursorOffset.height - size.height)
    if origin.x + size.width > visible.maxX { origin.x = max(visible.minX, mouse.x - size.width - cursorOffset.width) }
    if origin.y < visible.minY { origin.y = mouse.y + cursorOffset.height }
    origin.x = max(origin.x, visible.minX)
    origin.y = min(origin.y, visible.maxY - size.height)
    return CGRect(origin: origin, size: size)
  }

  /// 浮在鼠标下方那个窗口之上；截图覆盖层、快速访问卡片等高层级窗口里的提示也看得见。
  private static func level(above mouse: CGPoint) -> NSWindow.Level {
    let number = NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0)
    let hoveredLevel = NSApp.window(withWindowNumber: number)?.level.rawValue ?? 0
    return NSWindow.Level(rawValue: max(NSWindow.Level.popUpMenu.rawValue, hoveredLevel + 1))
  }

  private func makePanel() -> NSPanel {
    let panel = NSPanel(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: true
    )
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.becomesKeyOnlyIfNeeded = true
    panel.animationBehavior = .none
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
    CaptureChromeWindowRegistry.configureAppWindow(panel)
    self.panel = panel
    return panel
  }

  // 按下鼠标即收起，避免提示盖住刚点开的菜单或弹窗。
  private func installMouseDownMonitor() {
    guard mouseDownMonitor == nil else { return }
    mouseDownMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .keyDown, .scrollWheel]
    ) { event in
      MainActor.assumeIsolated { TooltipController.shared.hide() }
      return event
    }
  }

  private func removeMouseDownMonitor() {
    if let mouseDownMonitor {
      NSEvent.removeMonitor(mouseDownMonitor)
      self.mouseDownMonitor = nil
    }
  }
}

// ============================================================
// MARK: - Bubble
// ============================================================

struct TooltipBubble: View {
  let text: String

  private static let fontSize: CGFloat = 11
  private static let maxTextWidth: CGFloat = 260

  var body: some View {
    // 先量出文字的真实宽度（有上限），再按这个宽度排版，长文本自动换行而不是被压成细条（#730）。
    Text(text)
      .font(.system(size: Self.fontSize))
      .foregroundColor(.primary)
      .lineLimit(nil)
      .frame(width: Self.textWidth(for: text), alignment: .leading)
      .fixedSize(horizontal: false, vertical: true)
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .background(.regularMaterial, in: Radius.rect(Radius.tile))
      .overlay(Radius.rect(Radius.tile).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
      .padding(1)
      .fixedSize()
  }

  static func textWidth(for text: String) -> CGFloat {
    let rect = (text as NSString).boundingRect(
      with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: fontSize)]
    )
    // Small slack so SwiftUI never wraps a line AppKit measured as fitting.
    return min(ceil(rect.width) + 2, maxTextWidth)
  }
}
