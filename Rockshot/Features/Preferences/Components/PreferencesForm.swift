//
//  PreferencesForm.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Styles 的 Radius；依赖 SwiftUI 私有 _VariadicView 拆分子视图（macOS 13 无 Group(subviews:)）
 * [OUTPUT]: 对外提供 PrefForm、PrefSection、PrefSwitchToggleStyle
 * [POS]: 设置页的排版层，取代 SwiftUI Form(.grouped)。
 *        Form 在 macOS 上由 NSTableView 承载，行多时切页和滚动都卡；这里只用 VStack 画卡片。
 *        PrefSection 的构造器与 SwiftUI Section 一一对应，各设置页只需替换类型名。
 *        外层 ScrollView 由 PreferencesView 提供，所以 PrefForm 自己不滚动，可以多个叠在一页里。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// ============================================================
// MARK: - PrefForm：一个设置块的全部分组
// ============================================================

struct PrefForm<Content: View>: View {
  @ViewBuilder let content: () -> Content

  init(@ViewBuilder content: @escaping () -> Content) {
    self.content = content
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 20) {
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    // Form 里的开关默认是 switch；离开 Form 后要显式指定，否则会变成复选框。
    .toggleStyle(PrefSwitchToggleStyle())
  }
}

/// 小号 switch。Toggle 带标题时保留标题在左侧。
struct PrefSwitchToggleStyle: ToggleStyle {
  func makeBody(configuration: Configuration) -> some View {
    Toggle(configuration)
      .toggleStyle(.switch)
      .controlSize(.small)
  }
}

// ============================================================
// MARK: - PrefSection：标题 + 卡片 + 脚注
// ============================================================

struct PrefSection<Content: View, Header: View, Footer: View>: View {
  private let content: Content
  private let header: Header
  private let footer: Footer

  init(
    @ViewBuilder content: () -> Content,
    @ViewBuilder header: () -> Header,
    @ViewBuilder footer: () -> Footer
  ) {
    self.content = content()
    self.header = header()
    self.footer = footer()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      header
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(.secondary)
        .textCase(nil)
        .padding(.horizontal, 4)

      _VariadicView.Tree(PrefCardLayout()) {
        content
      }

      footer
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 4)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension PrefSection where Header == Text, Footer == EmptyView {
  init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) {
    self.init(content: content, header: { Text(title) }, footer: { EmptyView() })
  }
}

extension PrefSection where Header == EmptyView, Footer == EmptyView {
  init(@ViewBuilder content: () -> Content) {
    self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
  }
}

extension PrefSection where Footer == EmptyView {
  init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
    self.init(content: content, header: header, footer: { EmptyView() })
  }
}

extension PrefSection where Header == EmptyView {
  init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
    self.init(content: content, header: { EmptyView() }, footer: footer)
  }
}

// ============================================================
// MARK: - 卡片：子视图之间加分隔线
// ============================================================

/// 把 Section 内容拆成行，每行加内边距，行间加细线。没有行时不画卡片。
private struct PrefCardLayout: _VariadicView_MultiViewRoot {
  @ViewBuilder
  func body(children: _VariadicView.Children) -> some View {
    if !children.isEmpty {
      let lastID = children.last?.id
      VStack(alignment: .leading, spacing: 0) {
        ForEach(children) { child in
          child
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
          if child.id != lastID {
            Divider().padding(.leading, 14)
          }
        }
      }
      .background(Radius.rect(Radius.controlM).fill(Color.primary.opacity(0.035)))
      .overlay(Radius.rect(Radius.controlM).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
    }
  }
}

// ============================================================
// MARK: - 高级折叠面板：收纳低频选项，默认折叠保持清爽
// ============================================================

struct PrefAdvancedDisclosure<Content: View>: View {
  let title: String
  @ViewBuilder let content: () -> Content

  @State private var isExpanded = false
  @State private var isHovering = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Button {
        withAnimation(.easeInOut(duration: 0.18)) {
          isExpanded.toggle()
        }
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "slider.horizontal.3")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
          Text(title)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(
          Radius.rect(Radius.controlM)
            .fill(Color.primary.opacity(isHovering ? 0.055 : 0.03))
        )
        .overlay(
          Radius.rect(Radius.controlM)
            .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .contentShape(Radius.rect(Radius.controlM))
      }
      .buttonStyle(.plain)
      .onHover { isHovering = $0 }

      if isExpanded {
        VStack(alignment: .leading, spacing: 18) {
          content()
        }
        .padding(.leading, 4)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
