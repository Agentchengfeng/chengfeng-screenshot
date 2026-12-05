//
//  Glyph.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Resources/Assets.xcassets/Glyphs 里的 Lucide 模板图（scripts/import-lucide-glyphs.py 生成）；依赖 SF Symbols。
 * [OUTPUT]: 提供 GlyphView、Image.glyph(_:)、NSImage.glyph(_:)。
 * [POS]: 界面图标的唯一解析入口。名字以 "lucide." 开头时取资源目录，否则按 SF Symbol 处理，
 *        所以工具枚举只需返回一个名字，工具栏、菜单、偏好设置都能显示同一个图标。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

nonisolated enum Glyph {
  static let lucidePrefix = "lucide."

  static func isLucide(_ name: String) -> Bool {
    name.hasPrefix(lucidePrefix)
  }

  /// Lucide 的 24 网格画在 SF Symbol 的 em 框里显得偏小。按字号放大 1.15 倍，两者视觉等大。
  static func lucideSide(forPointSize pointSize: CGFloat) -> CGFloat {
    (pointSize * 1.15).rounded()
  }

  /// 资源名不是给人听的。"lucide.image-plus" 读作 "image plus"，与 SF Symbol 的自动朗读同一水平；
  /// 调用方有更准确的名字时，应再给按钮加 accessibilityLabel。
  static func spokenName(_ name: String) -> String {
    String(name.dropFirst(lucidePrefix.count)).replacingOccurrences(of: "-", with: " ")
  }
}

extension Image {
  /// 固有尺寸的图标：Lucide 为 16pt，SF Symbol 跟随字体。
  static func glyph(_ name: String) -> Image {
    Glyph.isLucide(name)
      ? Image(name, label: Text(Glyph.spokenName(name))).renderingMode(.template)
      : Image(systemName: name)
  }
}

extension NSImage {
  /// 菜单项等 AppKit 位置用。Lucide 图标缩到 16pt，与系统菜单图标等大。
  static func glyph(_ name: String, accessibilityDescription: String? = nil) -> NSImage? {
    guard Glyph.isLucide(name) else {
      return NSImage(systemSymbolName: name, accessibilityDescription: accessibilityDescription)
    }
    guard let image = NSImage(named: name)?.copy() as? NSImage else { return nil }
    image.size = NSSize(width: 16, height: 16)
    image.isTemplate = true
    image.accessibilityDescription = accessibilityDescription ?? Glyph.spokenName(name)
    return image
  }
}

/// 按字号显示一个图标。SF Symbol 用字体定尺寸，Lucide 用边长定尺寸，调用方不必区分。
struct GlyphView: View {
  let name: String
  var pointSize: CGFloat = 14
  var weight: Font.Weight = .medium

  var body: some View {
    if Glyph.isLucide(name) {
      let side = Glyph.lucideSide(forPointSize: pointSize)
      Image(name, label: Text(Glyph.spokenName(name)))
        .renderingMode(.template)
        .resizable()
        .interpolation(.high)
        .frame(width: side, height: side)
    } else {
      Image(systemName: name)
        .font(.system(size: pointSize, weight: weight))
    }
  }
}
