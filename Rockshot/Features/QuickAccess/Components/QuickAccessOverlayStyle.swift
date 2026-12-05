//
//  QuickAccessOverlayStyle.swift
//  Rockshot
//
/**
 * [INPUT]: 无依赖，只用 SwiftUI 颜色。
 * [OUTPUT]: 提供 QuickAccessOverlayStyle 常量。
 * [POS]: 快捷访问卡片悬停层的唯一视觉规格。QuickAccessCardView、QuickAccessTextButton、
 *        QuickAccessIconButton 都读它。
 *        规则：深色蒙版盖住缩略图，按钮用浅色实底配深色字。截图内容千变万化，
 *        暗色半透明按钮压在截图上会发灰；浅色实底在任何截图上对比度都稳定。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

enum QuickAccessOverlayStyle {
  /// 悬停蒙版。足够深，让按钮成为唯一焦点。
  static let scrim = Color.black.opacity(0.72)

  /// 按钮实底：静止、悬停、按下、禁用。
  static let buttonFill = Color.white.opacity(0.9)
  static let buttonFillHover = Color.white
  static let buttonFillPressed = Color.white.opacity(0.75)
  static let buttonFillDisabled = Color.white.opacity(0.45)
  static let buttonInk = Color.black.opacity(0.82)

  /// 文字按钮。最小宽度让「复制」「保存」等宽对齐。
  static let textButtonFont = Font.system(size: 12, weight: .semibold)
  static let textButtonMinWidth: CGFloat = 56
  static let textButtonHeight: CGFloat = 24

  static let textButtonSpacing: CGFloat = 6

  /// 角落圆钮。
  static let cornerButtonSize: CGFloat = 22
  static let cornerButtonGlyph: CGFloat = 10
  static let cornerInset: CGFloat = 7

  /// 悬停时卡片描边，告诉用户快捷键作用在哪张卡片上。
  static let hoverRingWidth: CGFloat = 2
}
