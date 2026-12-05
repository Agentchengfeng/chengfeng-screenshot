//
//  AnnotateToolFamilyButton.swift
//  Rockshot
//
//  [INPUT]: 依赖 AnnotateToolFamily 的成员与记忆键；依赖 ToolbarButton、MenuAnchor、ClosureMenuItem
//  [OUTPUT]: 提供 AnnotateToolFamilyButton（一族工具合用的槽位）与 AnnotateToolbarHelp（带快捷键的工具提示）
//  [POS]: AnnotateToolbarView 的工具槽位。单击用上次的变体；已选中时再点弹出变体菜单
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI

// ============================================================
// MARK: 工具提示
// ============================================================

enum AnnotateToolbarHelp {
  /// 工具提示带上单键快捷键（如「矩形  R」），用户悬停时顺手学会键盘操作。
  static func text(_ title: String, tool: AnnotationToolType) -> String {
    let shortcuts = AnnotateShortcutManager.shared
    guard shortcuts.isShortcutEnabled(for: tool),
          let key = shortcuts.shortcut(for: tool) else { return title }
    return "\(title)  \(String(key).uppercased())"
  }

  /// 菜单项右侧显示的单键快捷键；已停用时为空。
  static func menuKey(for tool: AnnotationToolType) -> String {
    let shortcuts = AnnotateShortcutManager.shared
    guard shortcuts.isShortcutEnabled(for: tool) else { return "" }
    return shortcuts.shortcut(for: tool).map(String.init) ?? ""
  }

  /// 一个工具的原生菜单项：图标、快捷键、勾选态。
  static func menuItem(
    for tool: AnnotationToolType,
    state: AnnotateState,
    isEnabled: Bool = true
  ) -> NSMenuItem {
    let item = ClosureMenuItem(title: tool.displayName, keyEquivalent: menuKey(for: tool)) { [weak state] in
      state?.activateTool(tool)
    }
    item.keyEquivalentModifierMask = []
    item.image = NSImage.glyph(tool.icon)
    item.state = state.selectedTool == tool ? .on : .off
    item.isEnabled = isEnabled
    return item
  }
}

// ============================================================
// MARK: 家族槽位
// ============================================================

/// 一族工具合用一个按钮。图标是正在用或上次用过的变体；右下角小三角提示还有别的变体。
/// 单击：用这个变体。已选中时再单击：弹出全部变体。单键快捷键仍直达每个变体。
struct AnnotateToolFamilyButton: View {
  /// 不观察：选中态来自工具栏快照，菜单打开时再读实时状态。
  let state: AnnotateState
  let family: AnnotateToolFamily
  let selectedTool: AnnotationToolType
  let isEnabled: Bool

  @AppStorage private var rememberedTool: String
  @State private var anchor = MenuAnchor()

  init(state: AnnotateState, family: AnnotateToolFamily, selectedTool: AnnotationToolType, isEnabled: Bool) {
    self.state = state
    self.family = family
    self.selectedTool = selectedTool
    self.isEnabled = isEnabled
    _rememberedTool = AppStorage(wrappedValue: family.tools[0].rawValue, family.lastToolDefaultsKey)
  }

  private var tool: AnnotationToolType {
    family.representative(selected: selectedTool, remembered: rememberedTool)
  }

  private var isSelected: Bool { family.contains(selectedTool) }

  var body: some View {
    ToolbarButton(icon: tool.icon, isSelected: isSelected, activeGlassTint: nil) {
      if isSelected && family.hasVariants {
        presentVariants()
      } else {
        state.activateTool(tool)
      }
    }
    .overlay(alignment: .bottomTrailing) {
      if family.hasVariants {
        VariantCornerMark()
          .padding(.trailing, 4)
          .padding(.bottom, 4)
          .allowsHitTesting(false)
      }
    }
    .background(MenuAnchorView(anchor: anchor))
    .help(helpText)
    .accessibilityLabel(tool.displayName)
    .disabled(!isEnabled)
    .onChange(of: selectedTool) { newTool in
      // 用键盘或菜单选中家族成员时，槽位记住它。
      if family.contains(newTool), newTool.rawValue != rememberedTool {
        rememberedTool = newTool.rawValue
      }
    }
  }

  private var helpText: String {
    let base = AnnotateToolbarHelp.text(tool.displayName, tool: tool)
    return family.hasVariants ? "\(base)\n\(L10n.AnnotateUI.toolFamilySwitchHint)" : base
  }

  private func presentVariants() {
    guard let view = anchor.view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false
    for member in family.tools {
      menu.addItem(AnnotateToolbarHelp.menuItem(for: member, state: state))
    }
    let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4)
    menu.popUp(positioning: nil, at: origin, in: view)
  }
}

/// 右下角的小三角，表示这个槽位还有其他变体（Keynote / Photoshop 的惯例）。
private struct VariantCornerMark: View {
  var body: some View {
    Path { path in
      path.move(to: CGPoint(x: 4, y: 0))
      path.addLine(to: CGPoint(x: 4, y: 4))
      path.addLine(to: CGPoint(x: 0, y: 4))
      path.closeSubpath()
    }
    .fill(Color.primary.opacity(0.45))
    .frame(width: 4, height: 4)
  }
}
