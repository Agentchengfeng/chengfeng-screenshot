//
//  QuickAccessIconButton.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 QuickAccessOverlayStyle 的按钮规格；依赖 GlyphView 解析图标。
 * [OUTPUT]: 提供 QuickAccessIconButton。
 * [POS]: 快捷访问卡片四角的圆钮（关闭、删除、编辑、上传等）。浅色实底配深色图标，
 *        与中央文字按钮同一套颜色。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

struct QuickAccessIconButton: View {
  let icon: String
  let action: () -> Void
  var helpText: String? = nil

  @Environment(\.isEnabled) private var isEnabled
  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      GlyphView(name: icon, pointSize: QuickAccessOverlayStyle.cornerButtonGlyph, weight: .bold)
        .foregroundColor(QuickAccessOverlayStyle.buttonInk)
        .frame(width: QuickAccessOverlayStyle.cornerButtonSize, height: QuickAccessOverlayStyle.cornerButtonSize)
        .background(Circle().fill(fill))
        .contentShape(Circle())
    }
    .buttonStyle(QuickAccessPressStyle())
    .onHover { hovering in
      withAnimation(.easeOut(duration: 0.12)) { isHovering = isEnabled && hovering }
      if isEnabled, hovering { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }
    .help(helpText ?? "")
  }

  private var fill: Color {
    guard isEnabled else { return QuickAccessOverlayStyle.buttonFillDisabled }
    return isHovering ? QuickAccessOverlayStyle.buttonFillHover : QuickAccessOverlayStyle.buttonFill
  }
}
