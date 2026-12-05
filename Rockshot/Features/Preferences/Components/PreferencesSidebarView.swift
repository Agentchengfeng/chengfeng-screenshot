//
//  PreferencesSidebarView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 PreferencesNavigationState 的 selectedSection；依赖 PreferencesUpdateStatus 的 hasUpdate
 * [OUTPUT]: 对外提供 PreferencesSidebarView
 * [POS]: 设置窗口左栏。只列 7 个分区，不做搜索。↑↓ 切换分区；有新版本时「关于」后面亮一个小点。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

struct PreferencesSidebarView: View {
  @ObservedObject var navigationState: PreferencesNavigationState
  @ObservedObject private var updateStatus = PreferencesUpdateStatus.shared

  static let width: CGFloat = 188

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(PreferencesSection.allCases) { section in
        if section.startsGroup {
          Spacer().frame(height: 12)
        }
        PreferencesSidebarRow(
          section: section,
          isSelected: navigationState.selectedSection == section,
          showsDot: section == .about && updateStatus.hasUpdate
        ) {
          navigationState.select(section: section)
        }
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, 10)
    // 红绿灯下方留出标题栏高度。
    .padding(.top, 44)
    .padding(.bottom, 12)
    .frame(width: Self.width)
    .frame(maxHeight: .infinity, alignment: .top)
    .focusable()
    .modifier(SidebarFocusEffectDisabledModifier())
    .onMoveCommand(perform: move)
  }

  private func move(_ direction: MoveCommandDirection) {
    let order = PreferencesSection.allCases
    guard let index = order.firstIndex(of: navigationState.selectedSection) else { return }
    switch direction {
    case .up: navigationState.select(section: order[max(index - 1, 0)])
    case .down: navigationState.select(section: order[min(index + 1, order.count - 1)])
    default: break
    }
  }
}

// ============================================================
// MARK: - 行
// ============================================================

private struct PreferencesSidebarRow: View {
  let section: PreferencesSection
  let isSelected: Bool
  let showsDot: Bool
  let action: () -> Void

  @State private var isHovering = false

  private static let height: CGFloat = 30

  var body: some View {
    Button(action: action) {
      HStack(spacing: 9) {
        Image(systemName: section.symbol)
          .font(.system(size: 13, weight: .regular))
          .frame(width: 18)
          .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        Text(section.title)
          .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
          .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.8))
          .lineLimit(1)
        if showsDot {
          Circle()
            .fill(Color.accentColor)
            .frame(width: 6, height: 6)
            .accessibilityLabel(L10n.PreferencesShell.updateAvailable)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, 10)
      .frame(height: Self.height)
      .background {
        Radius.controlRect(forHeight: Self.height)
          .fill(Color.primary.opacity(isSelected ? 0.07 : (isHovering ? 0.04 : 0)))
      }
      .contentShape(Radius.controlRect(forHeight: Self.height))
    }
    .buttonStyle(.plain)
    .onHover { isHovering = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// ============================================================
// MARK: - macOS 13 兼容
// ============================================================

private struct SidebarFocusEffectDisabledModifier: ViewModifier {
  func body(content: Content) -> some View {
    if #available(macOS 14.0, *) {
      content.focusEffectDisabled()
    } else {
      content
    }
  }
}
