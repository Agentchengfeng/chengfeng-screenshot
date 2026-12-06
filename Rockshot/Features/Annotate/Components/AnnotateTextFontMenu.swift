//
//  AnnotateTextFontMenu.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AnnotateTextFont 的字体目录（menuOptions、installedFamilies、displayName、activeCustomFaceDisplayName）；依赖 LiquidGlass 控件外观
 * [OUTPUT]: 提供 AnnotateTextFontMenu：字体菜单按钮（当前非预设本机字重勾选 + 系统 + 内置字体 +「更多字体」子菜单）
 * [POS]: 文字字体菜单的唯一实现。编辑器浮动检查器（AnnotateQuickPropertiesBar）与
 *        选区内标注工具条（InlineAreaAnnotateWindow）各自包一层分组标题后复用它。
 *        选择结果交给调用方的 onSelect，通常是 AnnotateState.setTextFont
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

struct AnnotateTextFontMenu: View {
  let selectedFontName: String
  let width: CGFloat
  let height: CGFloat
  let onSelect: (String) -> Void

  private func title(for option: AnnotateTextFont) -> String {
    option.isBundled ? option.displayName() : L10n.AnnotateUI.textFontSystem
  }

  private var selectedTitle: String {
    AnnotateTextFont.displayName(forStoredName: selectedFontName, systemTitle: L10n.AnnotateUI.textFontSystem)
  }

  /// 按钮文字用当前字体本身绘制，所见即所得；系统字体或找不到的字体用界面字体。
  private var labelFont: Font {
    guard selectedFontName != AnnotateTextFont.systemFontName,
          let resolved = AnnotateTextFont.resolveFont(named: selectedFontName, size: 12) else {
      return .system(size: 11, weight: .semibold)
    }
    return Font(resolved)
  }

  private func item(_ title: String, postScriptName: String) -> some View {
    Button {
      onSelect(postScriptName)
    } label: {
      if postScriptName == selectedFontName {
        Label(title, systemImage: "checkmark")
      } else {
        Text(title)
      }
    }
  }

  var body: some View {
    Menu {
      if let customFaceTitle = AnnotateTextFont.activeCustomFaceDisplayName(forStoredName: selectedFontName) {
        item(customFaceTitle, postScriptName: selectedFontName)
        Divider()
      }
      ForEach(AnnotateTextFont.menuOptions) { option in
        item(title(for: option), postScriptName: option.postScriptName)
        if !option.isBundled {
          Divider()
        }
      }
      Divider()
      Menu(L10n.AnnotateUI.textFontMore) {
        ForEach(AnnotateTextFont.installedFamilies()) { family in
          item(family.displayName, postScriptName: family.postScriptName)
        }
      }
    } label: {
      Text(selectedTitle)
        .font(labelFont)
        .foregroundColor(LiquidGlassTokens.inkPrimary)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(width: width, height: height)
        .liquidGlassControl(isActive: false, activeGlassTint: nil)
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .tip(L10n.AnnotateUI.textFont)
    .accessibilityLabel(L10n.AnnotateUI.textFont)
  }
}
