//
//  ClipSmartTokenBar.swift
//  Rockshot
//
//  [INPUT]: ClipSmartQueryParser.slashSuggestions 给出的令牌列表；ClipPressStyle（面板按钮按压态）
//  [OUTPUT]: ClipSmartTokenBar（斜杠令牌补全条）
//  [POS]: 搜索框下方的一排令牌胶囊，仅在搜索词末尾是未敲完的 `/令牌` 时由 ClipboardPanelView 挂出。
//         每个胶囊是独立 Button，没有任何手势包在它们的祖先上；点击只回调令牌，替换搜索词由调用方完成。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

struct ClipSmartTokenBar: View {
  let suggestions: [String]
  let onPick: (String) -> Void

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(suggestions, id: \.self) { token in
          Button { onPick(token) } label: {
            Text(token)
              .font(.system(size: 12, weight: .semibold, design: .monospaced))
              .foregroundStyle(Color.accentColor)
              .padding(.horizontal, 9)
              .frame(height: 22)
              .background(Capsule().fill(Color.accentColor.opacity(0.14)))
          }
          .buttonStyle(ClipPressStyle())
        }
      }
      .padding(.horizontal, 14)
    }
    .frame(height: 34)
    .background(Color.primary.opacity(0.03))
  }
}
