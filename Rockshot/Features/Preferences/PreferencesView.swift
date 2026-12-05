//
//  PreferencesView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 PreferencesNavigationState（分区、折叠、跳转）；依赖各 *SettingsView 作为设置块内容
 * [OUTPUT]: 对外提供 PreferencesView
 * [POS]: 设置窗口的根视图。左栏选分区，右侧一页竖排该分区的设置块：
 *        首块常开，其余块折叠成一行（图标、标题、一句话），展开后才渲染内容，打开窗口不付其余块的成本。
 *        不用 NavigationSplitView：它带来侧栏折叠、工具栏、标题栏重排等额外布局，切页明显卡顿。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

struct PreferencesView: View {
  @ObservedObject private var themeManager = ThemeManager.shared
  @ObservedObject private var navigationState = PreferencesNavigationState.shared

  /// 内容列最大宽度。超过后行太长，开关离标题太远。
  private static let contentMaxWidth: CGFloat = 640

  var body: some View {
    HStack(spacing: 0) {
      PreferencesSidebarView(navigationState: navigationState)
        .background(.regularMaterial)

      Divider()

      detail
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .ignoresSafeArea(.container, edges: .top)
    .preferredColorScheme(themeManager.systemAppearance)
    .frame(
      minWidth: PreferencesWindowController.minimumContentSize.width,
      minHeight: PreferencesWindowController.minimumContentSize.height
    )
  }

  // ============================================================
  // MARK: - 右侧页面
  // ============================================================

  private var detail: some View {
    let section = navigationState.selectedSection
    return ScrollViewReader { proxy in
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
          if section != .about {
            Text(section.title)
              .font(.system(size: 22, weight: .bold))
              .padding(.bottom, 2)
          }

          ForEach(section.tabs) { tab in
            block(tab)
              .id(tab.anchor)
          }
        }
        .frame(maxWidth: Self.contentMaxWidth, alignment: .leading)
        .padding(.horizontal, 32)
        .padding(.top, 40)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      // 换分区时重建页面，滚动位置回到顶部，旧分区的视图立即释放。
      .id(section)
      .environment(\.preferencesHighlightedSetting, navigationState.highlightedSetting)
      .onChange(of: navigationState.revealRequest) { request in
        perform(request, with: proxy)
      }
      // 换分区会重建 ScrollView，新视图收不到 onChange 的初值，这里补处理一次。
      .onAppear { perform(navigationState.revealRequest, with: proxy) }
    }
  }

  private func perform(_ request: PreferencesRevealRequest?, with proxy: ScrollViewProxy) {
    guard let request else { return }
    // 等新分区或刚展开的块完成布局再滚动。
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
      withAnimation(.easeOut(duration: 0.2)) {
        proxy.scrollTo(request.setting ?? request.tab.anchor, anchor: request.setting == nil ? .top : .center)
      }
      navigationState.didReveal(request)
    }
  }

  // ============================================================
  // MARK: - 设置块
  // ============================================================

  @ViewBuilder
  private func block(_ tab: PreferencesTab) -> some View {
    if tab.isPrimary {
      blockContent(tab)
    } else {
      PreferencesFoldBlock(
        tab: tab,
        isExpanded: navigationState.isExpanded(tab),
        onToggle: { navigationState.toggle(tab) }
      ) {
        blockContent(tab)
      }
    }
  }

  @ViewBuilder
  private func blockContent(_ tab: PreferencesTab) -> some View {
    switch tab {
    case .general: GeneralSettingsView()
    case .menuBar: MenuBarSettingsView()
    case .capture: CaptureSettingsView()
    case .annotate: AnnotateSettingsView()
    case .ai: AISettingsView()
    case .translate: TranslateSettingsView()
    case .quickAccess: QuickAccessSettingsView()
    case .history: HistorySettingsView()
    case .clipboard: ClipboardSettingsView()
    case .shortcuts: ShortcutsSettingsView()
    case .automations: AutomationsSettingsView()
    case .permissions: PermissionsSettingsView()
    case .commandLine: CommandLineSettingsView()
    case .cloud: CloudSettingsView()
    case .advanced: AdvancedSettingsView()
    case .about: AboutSettingsView()
    }
  }
}

// ============================================================
// MARK: - 折叠块
// ============================================================

/// 一行标题（图标、名称、一句话、箭头），点开后在下方渲染设置内容。
private struct PreferencesFoldBlock<Content: View>: View {
  let tab: PreferencesTab
  let isExpanded: Bool
  let onToggle: () -> Void
  @ViewBuilder let content: () -> Content

  @State private var isHovering = false

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Button(action: onToggle) {
        HStack(spacing: 12) {
          Image(systemName: tab.symbol)
            .font(.system(size: 14))
            .foregroundStyle(.secondary)
            .frame(width: 22)
          VStack(alignment: .leading, spacing: 2) {
            Text(tab.title)
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(Color.primary)
            if !tab.summary.isEmpty {
              Text(tab.summary)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
          }
          Spacer(minLength: 8)
          Image(systemName: "chevron.right")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.tertiary)
            .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
          Radius.rect(Radius.controlM)
            .fill(Color.primary.opacity(isHovering ? 0.06 : 0.035))
        )
        .overlay(Radius.rect(Radius.controlM).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
        .contentShape(Radius.rect(Radius.controlM))
      }
      .buttonStyle(.plain)
      .onHover { isHovering = $0 }
      .accessibilityAddTraits(.isButton)
      .accessibilityValue(isExpanded ? L10n.PreferencesShell.expanded : L10n.PreferencesShell.collapsed)

      if isExpanded {
        content()
          .padding(.leading, 4)
      }
    }
  }
}
