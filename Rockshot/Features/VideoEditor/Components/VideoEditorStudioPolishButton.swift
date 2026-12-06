//
//  VideoEditorStudioPolishButton.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 SwiftUI，以及 VideoEditorState、VideoEditorState+StudioPolish、L10n+StudioPolish、GlyphView 与 LiquidGlass 样式令牌。
 * [OUTPUT]: 提供 VideoEditorStudioPolishButton（视频编辑器顶部工具栏「一键大片精修」胶囊按钮）。
 * [POS]: VideoEditor/Components 的旗舰一键精修交互入口，遵循无闪烁星星图标审美与自定义玻璃悬浮提示规范。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

struct VideoEditorStudioPolishButton: View {
  @ObservedObject var state: VideoEditorState
  @Environment(\.isEnabled) private var isEnabled

  @State private var isHovering = false
  @State private var isRunningPolish = false

  /// Editorial cinema stack glyph (never AI star/wand clichés).
  static let iconName = "film.stack"
  static let activeIconName = "film.stack.fill"

  var body: some View {
    let isHighlighted = state.isStudioPolishApplied || isRunningPolish
    let canTrigger = isEnabled && !isRunningPolish && !state.isExporting && !state.clips.isEmpty

    Button {
      guard canTrigger else { return }
      isRunningPolish = true
      Task { @MainActor in
        defer { isRunningPolish = false }
        _ = await state.performStudioPolish()
      }
    } label: {
      HStack(spacing: 5) {
        if isRunningPolish {
          ProgressView()
            .controlSize(.mini)
            .frame(width: 13, height: 13)
        } else {
          GlyphView(
            name: isHighlighted ? Self.activeIconName : Self.iconName,
            pointSize: 12,
            weight: .semibold
          )
        }

        Text(L10n.StudioPolish.buttonTitle)
          .font(.system(size: 11.5, weight: .semibold))
          .lineLimit(1)
          .fixedSize(horizontal: true, vertical: false)
      }
      .foregroundColor(foregroundColor(isHighlighted: isHighlighted, canTrigger: canTrigger))
      .padding(.horizontal, 10)
      .frame(height: ControlMetrics.toolbarButton)
      .contentShape(Rectangle())
      .controlHoverFill(
        Radius.controlRect(forHeight: ControlMetrics.toolbarButton),
        isVisible: canTrigger && isHovering && !isHighlighted
      )
      .liquidGlassChrome(
        shape: Radius.controlRect(forHeight: ControlMetrics.toolbarButton),
        isVisible: canTrigger && isHighlighted,
        isActive: isHighlighted,
        glassTint: isHighlighted ? ZoomColors.primary : nil
      )
    }
    .buttonStyle(.plain)
    .disabled(!canTrigger)
    .onHover { hovering in
      withAnimation(LiquidGlassTokens.hoverFade) {
        isHovering = canTrigger && hovering
      }
    }
    .tip(isRunningPolish ? L10n.StudioPolish.runningTooltip : L10n.StudioPolish.tooltip)
    .accessibilityLabel(L10n.StudioPolish.buttonTitle)
  }

  private func foregroundColor(isHighlighted: Bool, canTrigger: Bool) -> Color {
    guard canTrigger else {
      return Color.primary.opacity(0.4)
    }
    guard isHighlighted else {
      return .primary
    }
    return LiquidGlassTokens.ink(onTint: ZoomColors.primary)
  }
}
