//
//  QuickAccessTextButton.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 QuickAccessOverlayStyle 的按钮规格。
 * [OUTPUT]: 提供 QuickAccessTextButton。
 * [POS]: 快捷访问卡片悬停层中央的文字按钮（复制、保存等）。浅色胶囊配深色字。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

struct QuickAccessTextButton: View {
  let label: String
  let action: () -> Void

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Text(label)
        .font(QuickAccessOverlayStyle.textButtonFont)
        .foregroundColor(QuickAccessOverlayStyle.buttonInk)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(minWidth: QuickAccessOverlayStyle.textButtonMinWidth)
        .frame(height: QuickAccessOverlayStyle.textButtonHeight)
        .background(Capsule(style: .continuous).fill(fill))
        .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(QuickAccessPressStyle())
    .onHover { hovering in
      withAnimation(.easeOut(duration: 0.12)) { isHovering = isEnabled && hovering }
    }
  }

  private var fill: Color {
    guard isEnabled else { return QuickAccessOverlayStyle.buttonFillDisabled }
    return isHovering ? QuickAccessOverlayStyle.buttonFillHover : QuickAccessOverlayStyle.buttonFill
  }
}

/// 按下时轻微缩小并变暗。两个快捷访问按钮共用。
struct QuickAccessPressStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? 0.94 : 1)
      .brightness(configuration.isPressed ? -0.08 : 0)
      .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
  }
}
