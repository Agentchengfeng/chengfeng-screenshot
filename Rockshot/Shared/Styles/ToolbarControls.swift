//
//  ToolbarControls.swift
//  Rockshot
//
//
/**
 * [INPUT]: 依赖 GlyphView 解析图标；依赖 LiquidGlass 的 liquidGlassChrome 与 controlHoverFill；依赖 TooltipView 的 alwaysHover。
 * [OUTPUT]: 提供 ToolbarButton、BottomBarButton、ToolbarDivider。
 * [POS]: 编辑器、选区即时标注与视频编辑器工具栏的共用按钮。玻璃只标记选中工具；悬停通过 alwaysHover
 *        在激活与非激活悬浮面板下均提供即时高对比平涂反馈。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// MARK: - Toolbar Button

/// Toolbar icon button. Resting buttons stay bare so a row does not read as a wall of pills.
/// Glass marks the active tool; the pointer only gets a flat fill.
struct ToolbarButton: View {
  let icon: String
  var selectedIcon: String? = nil
  let isSelected: Bool
  /// Kept for optional selected badge icons; active surface tint is controlled separately below.
  var highlightColor: Color = .primary
  /// Optional tint for the selected surface. `nil` keeps the active glass neutral and translucent.
  var activeGlassTint: Color? = .accentColor
  var selectedForegroundColor: Color? = nil
  var selectedBadgeIcon: String? = nil
  /// Shows a small trailing chevron, marking the button as a pull-down that opens a menu.
  /// The glyph keeps its size; the button grows by `menuIndicatorWidth` and the glass covers both.
  var showsMenuIndicator: Bool = false
  /// Optional multi-hue fill for the glyph (e.g. the Apple Intelligence palette). Ignored while disabled.
  var glyphGradient: [Color]? = nil

  let action: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  static let menuIndicatorWidth: CGFloat = 10

  var body: some View {
    Button(action: action) {
      HStack(spacing: 0) {
        GlyphView(name: displayedIcon, pointSize: 14)
          // Tool glyphs are pictures, not words: keep SF Symbols' Latin variants so the
          // text tool shows "A" (as in CleanShot X) instead of a localized "字".
          .environment(\.locale, Locale(identifier: "en_US"))
          // With a chevron the glyph sits a little left of centre so the pair reads as one unit.
          .frame(width: showsMenuIndicator ? ControlMetrics.toolbarButton - 4 : ControlMetrics.toolbarButton)
          .padding(.leading, showsMenuIndicator ? 2 : 0)
          .overlay {
            if let glyphGradient, isEnabled {
              LinearGradient(colors: glyphGradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                .mask(GlyphView(name: displayedIcon, pointSize: 14))
                .allowsHitTesting(false)
            }
          }
        if showsMenuIndicator {
          Image(systemName: "chevron.down")
            .font(.system(size: 7, weight: .bold))
            .opacity(0.55)
            .frame(width: Self.menuIndicatorWidth)
            .padding(.trailing, 4)
        }
      }
      .foregroundColor(foregroundColor)
      .frame(height: ControlMetrics.toolbarButton)
      .contentShape(Rectangle())
        // Disabled buttons never show glass. Their dimming is applied to the glyph colour below,
        // never as an `.opacity()` around this surface — that would detach the backdrop (Rule 2).
        .controlHoverFill(
          Radius.controlRect(forHeight: ControlMetrics.toolbarButton),
          isVisible: isEnabled && isHovering && !isSelected
        )
        .liquidGlassChrome(
          // Derived from the frame, not picked: at 28pt the old 8pt corner read square next to
          // the capsule `Done` button sharing the toolbar. See `Radius`.
          shape: Radius.controlRect(forHeight: ControlMetrics.toolbarButton),
          isVisible: showsGlass,
          isActive: isSelected,
          glassTint: isSelected ? activeGlassTint : nil
        )
        .overlay(alignment: .topTrailing) {
          if let selectedBadgeIcon, isSelected {
            Image(systemName: selectedBadgeIcon)
              .font(.system(size: 7, weight: .bold))
              .foregroundColor(highlightColor)
              .frame(width: 12, height: 12)
              .background(Circle().fill(Color.white))
              .offset(x: 3, y: -3)
          }
        }
    }
    .buttonStyle(.plain)
    .alwaysHover { hovering in
      // Disabling a hovered button never delivers an exit event, so clear it explicitly.
      // Hover shows a flat fill, not glass: see `controlHoverFill`.
      withAnimation(LiquidGlassTokens.hoverFade) { isHovering = isEnabled && hovering }
    }
    .animation(LiquidGlassTokens.hoverSpring, value: isSelected)
  }

  /// Glass marks the selected tool only. Hover gets a flat fill, so it never merges with the
  /// selected neighbour's glass inside the toolbar's `GlassEffectContainer`.
  private var showsGlass: Bool {
    isEnabled && isSelected
  }

  private var displayedIcon: String {
    if isSelected {
      return selectedIcon ?? icon
    }
    return icon
  }

  /// Disabled dimming lives here rather than in a caller's `.opacity()`. An `.opacity()` wrapped
  /// around the button would enclose its glass surface, promoting it to an offscreen buffer and
  /// severing backdrop sampling (Rule 2).
  private var foregroundColor: Color {
    // A disabled button renders no glass (`showsGlass`), so there is no tint to resolve against
    // and the glyph keeps the adaptive ink, dimmed.
    guard isEnabled else { return Color.primary.opacity(Self.disabledInk) }

    // The tint is carried by the surface, so tinting the glyph too would put e.g. a blue icon on
    // blue glass. A neutral surface has no tint to resolve against, so its selected glyph stays
    // appearance-adaptive through `inkPrimary`.
    guard isSelected else { return .primary }
    return selectedForegroundColor ?? LiquidGlassTokens.ink(onTint: activeGlassTint)
  }

  fileprivate static let disabledInk: Double = 0.4
}

// MARK: - Bottom Bar Button

/// Bottom-bar icon button. Same chrome as `ToolbarButton` without the selected state, shared by
/// the Annotate and Video Editor bottom bars.
struct BottomBarButton: View {
  let icon: String
  let tooltip: String
  let action: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      GlyphView(name: icon, pointSize: 14, weight: .regular)
        .foregroundColor(isEnabled ? .primary : Color.primary.opacity(ToolbarButton.disabledInk))
        .frame(width: ControlMetrics.toolbarButton, height: ControlMetrics.toolbarButton)
        .controlHoverFill(
          Radius.controlRect(forHeight: ControlMetrics.toolbarButton),
          isVisible: isEnabled && isHovering
        )
    }
    .buttonStyle(.plain)
    .alwaysHover { hovering in
      withAnimation(LiquidGlassTokens.hoverFade) { isHovering = isEnabled && hovering }
    }
    .tip(tooltip)
    .accessibilityLabel(tooltip)
  }
}

// MARK: - Divider

struct ToolbarDivider: View {
  var body: some View {
    Rectangle()
      .fill(Color(nsColor: .separatorColor))
      .frame(width: 1, height: 20)
      .padding(.horizontal, 4)
  }
}
