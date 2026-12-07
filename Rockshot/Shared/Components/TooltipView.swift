//
//  TooltipView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit 的 NSPanel / NSHostingView / NSEvent / NSTrackingArea；依赖 Radius 圆角刻度；
 *          依赖 CaptureChromeWindowRegistry.configureAppWindow 让提示层跟随「截图里是否包含本应用」设置。
 * [OUTPUT]: 提供 View.tip(_:)（极速悬停提示，自动渲染快捷键键帽）、View.hint(_:variant:)、
 *           View.alwaysHover(perform:) 及 EnvironmentValues.usesNonActivatingHoverTracking。
 * [POS]: 全产品唯一的自定义 Tooltip 与全天候悬停追踪实现。100ms 极速响应，0.85s 热窗口内零延迟切换，
 *        支持 `.nonactivatingPanel` 后台悬浮窗（选区即时标注、快速访问卡片、桌面钉图）在不激活应用时正常触发悬停与提示。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================
// MARK: - Non-Activating Panel Hover Support
// ============================================================

private struct UsesNonActivatingHoverTrackingKey: EnvironmentKey {
  static let defaultValue = false
}

extension EnvironmentValues {
  /// Set to `true` on root views hosted inside `.nonactivatingPanel` windows so hover & tooltips
  /// fire via AppKit `.activeAlways` tracking areas even when `NSApp.isActive` is `false`.
  var usesNonActivatingHoverTracking: Bool {
    get { self[UsesNonActivatingHoverTrackingKey.self] }
    set { self[UsesNonActivatingHoverTrackingKey.self] = newValue }
  }
}

extension View {
  /// Hover handler that uses standard SwiftUI `.onHover` in normal windows (preserving `.drawingGroup()`
  /// compatibility) and automatically switches to `.activeAlways` AppKit tracking in `.nonactivatingPanel` overlays.
  func alwaysHover(perform action: @escaping (Bool) -> Void) -> some View {
    modifier(AlwaysActiveHoverModifier(onHoverChange: action))
  }
}

private struct AlwaysActiveHoverModifier: ViewModifier {
  let onHoverChange: (Bool) -> Void
  @Environment(\.usesNonActivatingHoverTracking) private var usesNonActivatingTracking

  func body(content: Content) -> some View {
    if usesNonActivatingTracking {
      content.background(AlwaysActiveHoverRepresentable(onHoverChange: onHoverChange))
    } else {
      content.onHover(perform: onHoverChange)
    }
  }
}

private struct AlwaysActiveHoverRepresentable: NSViewRepresentable {
  let onHoverChange: (Bool) -> Void

  func makeNSView(context: Context) -> AlwaysActiveHoverNSView {
    let view = AlwaysActiveHoverNSView()
    view.onHoverChange = onHoverChange
    return view
  }

  func updateNSView(_ nsView: AlwaysActiveHoverNSView, context: Context) {
    nsView.onHoverChange = onHoverChange
  }
}

private final class AlwaysActiveHoverNSView: NSView {
  var onHoverChange: ((Bool) -> Void)?
  private var trackingAreaRef: NSTrackingArea?
  private var isCurrentlyInside = false

  override func hitTest(_ point: NSPoint) -> NSView? {
    nil
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingAreaRef {
      removeTrackingArea(trackingAreaRef)
    }
    let area = NSTrackingArea(
      rect: .zero,
      options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self,
      userInfo: nil
    )
    addTrackingArea(area)
    trackingAreaRef = area
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let window else {
      if isCurrentlyInside {
        isCurrentlyInside = false
        onHoverChange?(false)
      }
      return
    }
    let localPoint = convert(window.mouseLocationOutsideOfEventStream, from: nil)
    let inside = bounds.contains(localPoint)
    if inside != isCurrentlyInside {
      isCurrentlyInside = inside
      onHoverChange?(inside)
    }
  }

  override func mouseEntered(with event: NSEvent) {
    guard !isCurrentlyInside else { return }
    isCurrentlyInside = true
    onHoverChange?(true)
  }

  override func mouseExited(with event: NSEvent) {
    guard isCurrentlyInside else { return }
    isCurrentlyInside = false
    onHoverChange?(false)
  }
}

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
      .alwaysHover { hovering in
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

  static let showDelay: TimeInterval = 0.10
  /// 刚关掉一个提示后，在这段时间内悬停到下一个控件，提示立即出现。
  static let warmWindow: TimeInterval = 0.85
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

struct TooltipParsedContent: Equatable {
  let label: String
  let shortcut: String?
  let detail: String?

  static func parse(_ raw: String) -> TooltipParsedContent {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      return TooltipParsedContent(label: "", shortcut: nil, detail: nil)
    }

    let lines = trimmed.components(separatedBy: "\n")
    let firstLine = lines[0].trimmingCharacters(in: .whitespaces)
    let detail = lines.count > 1
      ? lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
      : nil

    // Pattern 1: "矩形  R" or "撤销  ⌘Z" (double-space separator)
    if let range = firstLine.range(of: "  ", options: .backwards) {
      let head = String(firstLine[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
      let tail = String(firstLine[range.upperBound...]).trimmingCharacters(in: .whitespaces)
      if !head.isEmpty, isLikelyShortcut(tail) {
        return TooltipParsedContent(label: head, shortcut: tail, detail: detail)
      }
    }

    // Pattern 2: "完成 (⌘S)" or "完成（⌘S）" (from L10n.Common.withShortcut)
    for (open, close) in [("(", ")"), ("（", "）")] {
      if firstLine.hasSuffix(close),
         let openRange = firstLine.range(of: open, options: .backwards) {
        let head = String(firstLine[..<openRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let innerStart = openRange.upperBound
        let innerEnd = firstLine.index(firstLine.endIndex, offsetBy: -close.count)
        if innerStart < innerEnd {
          let candidate = String(firstLine[innerStart..<innerEnd]).trimmingCharacters(in: .whitespaces)
          if !head.isEmpty, isLikelyShortcut(candidate) {
            return TooltipParsedContent(label: head, shortcut: candidate, detail: detail)
          }
        }
      }
    }

    return TooltipParsedContent(label: firstLine, shortcut: nil, detail: detail)
  }

  private static func isLikelyShortcut(_ token: String) -> Bool {
    guard !token.isEmpty, token.count <= 10 else { return false }
    let modifierSymbols: Set<Character> = ["⌘", "⇧", "⌥", "⌃", "↩", "⎋", "⌫", "⇥"]
    if token.contains(where: { modifierSymbols.contains($0) }) {
      return true
    }
    let namedKeys: Set<String> = ["space", "esc", "tab", "return", "enter", "delete"]
    if namedKeys.contains(token.lowercased()) {
      return true
    }
    if token.count == 1, let scalar = token.unicodeScalars.first, scalar.isASCII {
      return true
    }
    return false
  }
}

struct TooltipBubble: View {
  let text: String

  private static let fontSize: CGFloat = 11.5
  private static let maxTextWidth: CGFloat = 260

  var body: some View {
    let parsed = TooltipParsedContent.parse(text)
    Group {
      if let shortcut = parsed.shortcut, parsed.label.count <= 36 {
        VStack(alignment: .leading, spacing: 3) {
          HStack(spacing: 7) {
            Text(parsed.label)
              .font(.system(size: Self.fontSize, weight: .medium))
              .foregroundStyle(Color.white.opacity(0.96))
              .lineLimit(1)
              .fixedSize(horizontal: true, vertical: false)

            Text(shortcut)
              .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
              .foregroundStyle(Color.white.opacity(0.90))
              .padding(.horizontal, 5)
              .padding(.vertical, 1.5)
              .background(
                Radius.rect(Radius.ornament)
                  .fill(Color.white.opacity(0.14))
                  .overlay(
                    Radius.rect(Radius.ornament)
                      .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5)
                  )
              )
              .fixedSize()
          }

          if let detail = parsed.detail, !detail.isEmpty {
            Text(detail)
              .font(.system(size: 10.5))
              .foregroundStyle(Color.white.opacity(0.66))
              .lineLimit(2)
              .fixedSize(horizontal: false, vertical: true)
          }
        }
      } else {
        // 先量出文字的真实宽度（有上限），再按这个宽度排版，长文本自动换行而不是被压成细条（#730）。
        Text(text)
          .font(.system(size: Self.fontSize, weight: .medium))
          .foregroundStyle(Color.white.opacity(0.96))
          .lineLimit(nil)
          .frame(width: Self.textWidth(for: text), alignment: .leading)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(.horizontal, 9)
    .padding(.vertical, 5.5)
    .background(
      Radius.rect(Radius.tile)
        .fill(Color(nsColor: NSColor(calibratedWhite: 0.11, alpha: 0.94)))
    )
    .overlay(
      Radius.rect(Radius.tile)
        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
    )
    .padding(1)
    .fixedSize()
    .environment(\.colorScheme, .dark)
  }

  static func textWidth(for text: String) -> CGFloat {
    let rect = (text as NSString).boundingRect(
      with: CGSize(width: maxTextWidth, height: .greatestFiniteMagnitude),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: [.font: NSFont.systemFont(ofSize: fontSize, weight: .medium)]
    )
    // Small slack so SwiftUI never wraps a line AppKit measured as fitting.
    return min(ceil(rect.width) + 2, maxTextWidth)
  }
}
