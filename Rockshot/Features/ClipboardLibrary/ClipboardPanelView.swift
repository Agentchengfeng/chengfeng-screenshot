//
//  ClipboardPanelView.swift
//  Rockshot
//
//  [INPUT]: ClipboardPanelViewModel；ClipCardView / ClipRowView / ClipPreviewView / ClipLightboxView / ClipTagEditorView；
//           PreferencesWindowController（打开设置）；ClipboardMonitor.readAccess + ClipboardAccess（授权横幅）
//  [OUTPUT]: ClipboardPanelView（面板根视图）
//  [POS]: 剪贴板面板的布局层：顶栏（搜索框 + 来源筛选 + 多选开关 + 工具按钮）、左侧分组分类与标签、
//         按天分组（含全选当天）的网格或列表、底部多选操作栏与快捷键循环提示、
//         预览 / 灯箱 / 标签编辑 / 自定义确认弹窗浮层。
//         收藏、标签、来源都靠点选筛选，界面不提示搜索语法。
//         键盘事件不在这里处理，由 ClipboardPanel 统一转发给视图模型。
//         卡片/行的主单击与拖拽在各自内部兄弟层处理，不在容器外包 onTapGesture / onDrag。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine
import SwiftUI

struct ClipboardPanelView: View {
  @ObservedObject var viewModel: ClipboardPanelViewModel
  @FocusState private var searchFocused: Bool
  @ObservedObject private var monitor = ClipboardMonitor.shared

  var body: some View {
    VStack(spacing: 0) {
      header
      Divider().opacity(0.4)
      if !monitor.readAccess.canCapture {
        accessBanner
        Divider().opacity(0.4)
      }
      HStack(spacing: 0) {
        sidebar
        Divider().opacity(0.4)
        content
          .overlay(alignment: .bottom) { bottomOverlayBar }
          .animation(.easeOut(duration: 0.16), value: viewModel.isSelectionActive)
          .animation(.easeOut(duration: 0.14), value: viewModel.isHotkeyCycling)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(.ultraThinMaterial)
    .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.1)))
    .overlay { overlays }
    .onAppear { searchFocused = true }
    .onReceive(NotificationCenter.default.publisher(for: .clipboardPanelDidShow)) { _ in
      searchFocused = true
      monitor.refreshReadAccess()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      monitor.refreshReadAccess()
    }
  }

  // ============================================================
  // MARK: - Access banner
  // ============================================================

  /// 未获「始终允许」时，监视器不读剪贴板；这里给出唯一的修复入口。
  private var accessBanner: some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
      Text(L10n.RockshotSetup.bannerNeedsAccess)
        .font(.system(size: 13.5))
        .lineLimit(1)
      Spacer(minLength: 8)
      Button(L10n.RockshotSetup.bannerAction) { ClipboardAccess.requestOrOpenSettings() }
        .controlSize(.small)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(Color.orange.opacity(0.10))
  }

  // ============================================================
  // MARK: - Header
  // ============================================================

  private var header: some View {
    HStack(spacing: 10) {
      searchField
      sourceMenu
      if viewModel.isPaused {
        Text(L10n.ClipboardLibrary.paused)
          .font(.system(size: 11.5, weight: .semibold))
          .padding(.horizontal, 7)
          .padding(.vertical, 2)
          .background(Color.orange.opacity(0.2), in: Capsule())
          .foregroundStyle(.orange)
      }
      toolbarButton(
        "checklist",
        help: viewModel.isSelectionActive ? L10n.ClipboardLibrary.exitMultiSelect : L10n.ClipboardLibrary.multiSelect,
        isOn: viewModel.isSelectionActive
      ) { viewModel.toggleSelectionMode() }
      toolbarButton(
        viewModel.isPaused ? "play.fill" : "pause.fill",
        help: viewModel.isPaused ? L10n.ClipboardLibrary.resume : L10n.ClipboardLibrary.pause,
        isOn: viewModel.isPaused
      ) { viewModel.togglePause() }
      toolbarButton("pin.fill", help: L10n.ClipboardLibrary.pin, isOn: viewModel.isPinned) {
        viewModel.isPinned.toggle()
      }
      HStack(spacing: 2) {
        toolbarButton("square.grid.2x2.fill", help: L10n.ClipboardLibrary.layoutGrid, isOn: viewModel.layout == .grid) {
          viewModel.layout = .grid
        }
        toolbarButton("list.bullet", help: L10n.ClipboardLibrary.layoutList, isOn: viewModel.layout == .list) {
          viewModel.layout = .list
        }
      }
      Menu {
        Button(L10n.ClipboardLibrary.settings) {
          viewModel.closeRequests.send()
          PreferencesWindowController.shared.show(tab: .clipboard)
        }
        Divider()
        Button(L10n.ClipboardLibrary.clearHistory, role: .destructive) { viewModel.requestClearHistory() }
      } label: {
        Image(systemName: "gearshape.fill").font(.system(size: 13.5))
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .tip(L10n.ClipboardLibrary.settings)
    }
    .padding(.horizontal, 12)
    .frame(height: 52)
    // 按钮叠在拖动区上面，照常响应点击；空白处拖动移窗，双击复位。
    .background(ClipboardPanelDragArea(onDoubleClick: { ClipboardPanelController.shared.resetFrame() }))
  }

  private func toolbarButton(_ symbol: String, help: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12.5, weight: .semibold))
        .frame(width: 30, height: 26)
        .foregroundStyle(isOn ? Color.white : Color.secondary)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(isOn ? Color.accentColor : Color.primary.opacity(0.06))
        )
    }
    .buttonStyle(ClipPressStyle())
    .tip(help)
  }

  // ============================================================
  // MARK: - Sidebar
  // ============================================================

  /// 侧栏：资料库（全部、收藏、截图）、内容、媒体、文件（子类缩进、为 0 隐藏）、标签。
  private var sidebar: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 2) {
        let visible = viewModel.visibleCategories
        ForEach(ClipFeedCategory.Group.allCases, id: \.self) { group in
          if let title = ClipVisualStyle.title(for: group) {
            sidebarHeader(title)
          }
          ForEach(visible.filter { $0.group == group }) { category in
            sidebarRow(
              icon: category.systemIconName,
              tint: ClipVisualStyle.tint(for: category),
              title: ClipVisualStyle.title(for: category),
              count: viewModel.categoryCounts[category] ?? 0,
              isOn: viewModel.category == category,
              indent: category.isFileSubcategory
            ) { viewModel.category = category }
          }
        }
        if !viewModel.tagFacets.isEmpty {
          sidebarHeader(L10n.ClipboardLibrary.groupTags)
          ForEach(viewModel.tagFacets.prefix(30)) { facet in
            sidebarRow(
              icon: "number", tint: .accentColor, title: facet.value, count: facet.count,
              isOn: viewModel.tagFilter == facet.value, indent: false
            ) {
              viewModel.tagFilter = viewModel.tagFilter == facet.value ? nil : facet.value
            }
          }
        }
      }
      .padding(8)
    }
    .frame(width: 184)
  }

  private func sidebarHeader(_ title: String) -> some View {
    Text(title)
      .font(.system(size: 11.5, weight: .semibold))
      .foregroundStyle(.tertiary)
      .padding(.horizontal, 10)
      .padding(.top, 10)
      .padding(.bottom, 2)
  }

  private func sidebarRow(
    icon: String, tint: Color, title: String, count: Int, isOn: Bool, indent: Bool,
    action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: icon)
          .font(.system(size: indent ? 11.5 : 12.5, weight: .semibold))
          .foregroundStyle(tint)
          .frame(width: 16)
        Text(title)
          .font(.system(size: indent ? 13 : 13.5, weight: isOn ? .semibold : .regular))
          .lineLimit(1)
        Spacer(minLength: 4)
        Text("\(count)")
          .font(.system(size: 11.5, weight: .medium).monospacedDigit())
          .foregroundStyle(.secondary)
      }
      .padding(.leading, indent ? 22 : 10)
      .padding(.trailing, 10)
      .padding(.vertical, indent ? 5 : 6)
      .background(
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(isOn ? Color.accentColor.opacity(0.18) : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(ClipPressStyle(pressedScale: 0.97))
  }

  // ============================================================
  // MARK: - Content
  // ============================================================

  @ViewBuilder
  private var content: some View {
    if viewModel.flatItems.isEmpty {
      emptyState
    } else {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 10, pinnedViews: [.sectionHeaders]) {
            ForEach(viewModel.sections) { section in
              Section {
                sectionBody(section)
              } header: {
                ClipSectionHeader(section: section, viewModel: viewModel)
              }
            }
          }
          .padding(12)
          // 多选栏或循环提示浮在底部，留出位置，最后一行不被盖住。
          .padding(.bottom, (viewModel.isSelectionActive || viewModel.isHotkeyCycling) ? 56 : 0)
        }
        .onChange(of: viewModel.focusedID) { id in
          guard let id else { return }
          withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(id) }
        }
      }
      .background(
        GeometryReader { geometry in
          Color.clear
            .onAppear { updateColumns(for: geometry.size.width) }
            .onChange(of: geometry.size.width) { updateColumns(for: $0) }
        }
      )
    }
  }

  /// 内容区宽度减去左右内边距 24，按卡片最小宽度切列。
  private func updateColumns(for width: CGFloat) {
    let columns = ClipboardPanelGeometry.columns(forContentWidth: width - 24)
    if columns != viewModel.gridColumns { viewModel.gridColumns = columns }
  }

  @ViewBuilder
  private func sectionBody(_ section: ClipDaySection) -> some View {
    switch viewModel.layout {
    case .grid:
      LazyVGrid(
        columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: viewModel.gridColumns),
        spacing: 10
      ) {
        ForEach(section.items) { item in
          ClipCardView(
            item: item,
            isFocused: viewModel.focusedID == item.id,
            isSelected: viewModel.selectedIDs.contains(item.id),
            isSelectionActive: viewModel.isSelectionActive,
            isJustCopied: viewModel.lastCopiedID == item.id,
            shortcutIndex: shortcutIndex(of: item),
            actions: itemActions(for: item)
          )
          .id(item.id)
          .contextMenu { ClipItemContextMenu(item: item, viewModel: viewModel) }
        }
      }
    case .list:
      VStack(spacing: 2) {
        ForEach(section.items) { item in
          ClipRowView(
            item: item,
            isFocused: viewModel.focusedID == item.id,
            isSelected: viewModel.selectedIDs.contains(item.id),
            isSelectionActive: viewModel.isSelectionActive,
            isJustCopied: viewModel.lastCopiedID == item.id,
            shortcutIndex: shortcutIndex(of: item),
            actions: itemActions(for: item)
          )
          .id(item.id)
          .contextMenu { ClipItemContextMenu(item: item, viewModel: viewModel) }
        }
      }
    }
  }

  private func itemActions(for item: ClipFeedItem) -> ClipCardActions {
    ClipCardActions(
      primaryTap: { modifiers, clickCount in
        if clickCount == 2, modifiers.isEmpty, !viewModel.isSelectionActive {
          viewModel.activate(item)
        } else {
          viewModel.click(item, modifiers: modifiers)
        }
      },
      toggleSelect: { extend in
        viewModel.toggleSelection(item, extend: extend)
      },
      copy: { viewModel.copy(item) },
      favorite: { viewModel.toggleFavorite(item) },
      delete: { viewModel.requestDelete(item) },
      enlarge: { viewModel.openLightbox(item) }
    )
  }

  private func shortcutIndex(of item: ClipFeedItem) -> Int? {
    guard let index = viewModel.flatItems.prefix(9).firstIndex(where: { $0.id == item.id }) else { return nil }
    return index + 1
  }

  /// 整个库为空才显示欢迎文案；否则是筛选或搜索没有命中。
  private var emptyState: some View {
    let libraryIsEmpty = (viewModel.categoryCounts[.all] ?? 0) == 0
    return VStack(spacing: 8) {
      Image(systemName: libraryIsEmpty ? "doc.on.clipboard" : "magnifyingglass")
        .font(.system(size: 30, weight: .light))
        .foregroundStyle(.secondary)
      Text(libraryIsEmpty ? L10n.ClipboardLibrary.emptyTitle : L10n.ClipboardLibrary.noMatches)
        .font(.system(size: 14.5, weight: .semibold))
      if libraryIsEmpty {
        Text(L10n.ClipboardLibrary.emptyMessage)
          .font(.system(size: 12.5))
          .foregroundStyle(.secondary)
      } else if viewModel.hasActiveFilter {
        Button(L10n.ClipboardLibrary.clearFilters) { viewModel.clearFilters() }
          .controlSize(.small)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }

  // ============================================================
  // MARK: - Search
  // ============================================================

  /// 顶栏搜索框。标签筛选以胶囊显示在框内，点 × 取消；右侧是结果数与清除按钮。
  private var searchField: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.secondary)
      if let tag = viewModel.tagFilter {
        filterChip("#" + tag) { viewModel.tagFilter = nil }
      }
      TextField(L10n.ClipboardLibrary.searchPlaceholder, text: $viewModel.queryText)
        .textFieldStyle(.plain)
        .font(.system(size: 14))
        .focused($searchFocused)
      if viewModel.hasActiveFilter {
        Text("\(viewModel.flatItems.count)")
          .font(.system(size: 11.5, weight: .medium).monospacedDigit())
          .foregroundStyle(.tertiary)
        Button { viewModel.clearFilters() } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 13))
            .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .tip(L10n.ClipboardLibrary.clearFilters)
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 32)
    .frame(minWidth: 220, maxWidth: .infinity)
    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
    .overlay(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .strokeBorder(searchFocused ? Color.accentColor.opacity(0.6) : Color.primary.opacity(0.06))
    )
  }

  private func filterChip(_ title: String, onRemove: @escaping () -> Void) -> some View {
    HStack(spacing: 3) {
      Text(title).lineLimit(1)
      Button(action: onRemove) {
        Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
      }
      .buttonStyle(.plain)
    }
    .font(.system(size: 12, weight: .semibold))
    .foregroundStyle(Color.accentColor)
    .padding(.horizontal, 7)
    .frame(height: 20)
    .background(Capsule().fill(Color.accentColor.opacity(0.16)))
  }

  /// 来源 App 筛选。选中后按钮显示该 App 图标与名字。
  private var sourceMenu: some View {
    Menu {
      Button(L10n.ClipboardLibrary.filterAllApps) { viewModel.appFilter = nil }
      Divider()
      ForEach(viewModel.appFacets.prefix(30)) { facet in
        Button {
          viewModel.appFilter = facet.value
        } label: {
          if let icon = ClipThumbnailCache.shared.appIcon(bundleID: facet.value) {
            Image(nsImage: Self.menuIcon(icon))
          }
          Text("\(facet.title)  \(facet.count)")
        }
      }
    } label: {
      HStack(spacing: 5) {
        if let key = viewModel.appFilter, let icon = ClipThumbnailCache.shared.appIcon(bundleID: key) {
          Image(nsImage: icon).resizable().frame(width: 15, height: 15)
        } else {
          Image(systemName: "app.dashed").font(.system(size: 12.5, weight: .medium))
        }
        Text(selectedAppTitle).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
        Image(systemName: "chevron.down").font(.system(size: 8.5, weight: .bold)).foregroundStyle(.secondary)
      }
      .padding(.horizontal, 9)
      .frame(height: 30)
      .background(
        RoundedRectangle(cornerRadius: 7, style: .continuous)
          .fill(viewModel.appFilter == nil ? Color.primary.opacity(0.06) : Color.accentColor.opacity(0.18))
      )
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
    .fixedSize()
    .tip(L10n.ClipboardLibrary.filterSource)
  }

  private var selectedAppTitle: String {
    guard let key = viewModel.appFilter else { return L10n.ClipboardLibrary.filterSource }
    return viewModel.appFacets.first { $0.value == key }?.title ?? key
  }

  /// 菜单项图标须是 16pt 的 NSImage，SwiftUI 的 resizable 在 NSMenu 里不生效。
  private static func menuIcon(_ icon: NSImage) -> NSImage {
    let small = icon.copy() as? NSImage ?? icon
    small.size = NSSize(width: 16, height: 16)
    return small
  }

  // ============================================================
  // MARK: - Selection bar
  // ============================================================

  @ViewBuilder
  private var bottomOverlayBar: some View {
    if viewModel.isSelectionActive {
      selectionBar
    } else if viewModel.isHotkeyCycling {
      hotkeyCyclingBar
    }
  }

  /// 多选时浮在内容区底部：引导或数量、全选/取消全选、收藏、删除、完成。
  private var selectionBar: some View {
    let allSelected = !viewModel.flatItems.isEmpty && viewModel.selectedIDs.count == viewModel.flatItems.count
    let count = viewModel.selectedIDs.count
    return HStack(spacing: 8) {
      if count == 0 {
        Label(L10n.ClipboardLibrary.selectionHint, systemImage: "checklist")
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(.secondary)
          .padding(.leading, 4)
      } else {
        Text(L10n.ClipboardLibrary.selectionCount(count))
          .font(.system(size: 13, weight: .semibold).monospacedDigit())
          .padding(.leading, 4)
      }
      Spacer(minLength: 12)
      Button(allSelected ? L10n.ClipboardLibrary.deselectAll : L10n.ClipboardLibrary.selectAll) {
        viewModel.toggleSelectAll()
      }
      .disabled(viewModel.flatItems.isEmpty)
      Button { viewModel.toggleFavoriteSelection() } label: {
        Label(L10n.ClipboardLibrary.favorite, systemImage: "star")
      }
      .disabled(count == 0)
      Button(role: .destructive) { viewModel.requestDelete() } label: {
        Label(
          count == 0 ? L10n.ClipboardLibrary.delete : L10n.ClipboardLibrary.deleteCount(count),
          systemImage: "trash"
        )
      }
      .tint(.red)
      .disabled(count == 0)
      Button(L10n.ClipboardLibrary.done) { viewModel.clearSelection() }
        .buttonStyle(.borderedProminent)
    }
    .controlSize(.small)
    .padding(.horizontal, 10)
    .frame(height: 40)
    .background(.regularMaterial, in: Radius.rect(Radius.card))
    .overlay(Radius.rect(Radius.card).stroke(Color.primary.opacity(0.1)))
    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    .padding(10)
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  /// 快捷键按住/连按循环选中时显示的操作提示胶囊。
  private var hotkeyCyclingBar: some View {
    HStack(spacing: 8) {
      Image(systemName: "keyboard")
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Color.accentColor)
      Text(L10n.ClipboardLibrary.hotkeyCyclingHint)
        .font(.system(size: 12.5, weight: .medium))
        .lineLimit(1)
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(.regularMaterial, in: Capsule(style: .continuous))
    .overlay(Capsule(style: .continuous).stroke(Color.primary.opacity(0.12)))
    .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
    .padding(12)
    .transition(.move(edge: .bottom).combined(with: .opacity))
  }

  // ============================================================
  // MARK: - Overlays
  // ============================================================

  @ViewBuilder
  private var overlays: some View {
    if let preview = viewModel.previewItem {
      ClipPreviewView(item: preview, viewModel: viewModel)
        .padding(EdgeInsets(top: 60, leading: 196, bottom: 12, trailing: 12))
        .transition(.opacity)
    }
    if let image = viewModel.lightboxItem {
      ClipLightboxView(item: image, viewModel: viewModel)
        .transition(.opacity)
    }
    if let item = viewModel.tagEditorItem {
      ZStack {
        Color.black.opacity(0.2)
        ClipTagEditorView(item: item, viewModel: viewModel)
      }
    }
    if let targets = viewModel.pendingDeletion {
      ClipConfirmDialog(
        title: L10n.ClipboardLibrary.deleteSelectionTitle(targets.count),
        message: L10n.ClipboardLibrary.deleteSelectionMessage,
        confirmTitle: L10n.ClipboardLibrary.delete,
        onConfirm: { viewModel.confirmPendingDeletion() },
        onCancel: { viewModel.pendingDeletion = nil }
      )
    } else if viewModel.isConfirmingClear {
      ClipConfirmDialog(
        title: L10n.ClipboardLibrary.clearConfirmTitle,
        message: L10n.ClipboardLibrary.clearConfirmMessage,
        confirmTitle: L10n.ClipboardLibrary.clearConfirm,
        onConfirm: { viewModel.clearHistory() },
        onCancel: { viewModel.isConfirmingClear = false }
      )
    }
  }
}

// ============================================================
// MARK: - Section header & confirm dialog
// ============================================================

private struct ClipSectionHeader: View {
  let section: ClipDaySection
  @ObservedObject var viewModel: ClipboardPanelViewModel
  @State private var isHovering = false

  var body: some View {
    let allSelected = viewModel.isSectionFullySelected(section)
    HStack(spacing: 8) {
      Text(section.title)
        .font(.system(size: 12.5, weight: .semibold))
        .foregroundStyle(.secondary)
      Spacer(minLength: 0)
      if viewModel.isSelectionActive || isHovering {
        Button {
          viewModel.toggleSectionSelection(section)
        } label: {
          Text(allSelected ? L10n.ClipboardLibrary.deselectDay : L10n.ClipboardLibrary.selectDay)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(allSelected ? Color.accentColor : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(
              Capsule()
                .fill(allSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.06))
            )
        }
        .buttonStyle(ClipPressStyle())
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 6)
    .padding(.vertical, 4)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 6))
    .onHover { isHovering = $0 }
  }
}

/// 面板内自定义确认弹窗，替代原生 `.alert`，确保高窗口层级浮层内交互一致。
private struct ClipConfirmDialog: View {
  let title: String
  let message: String
  let confirmTitle: String
  let onConfirm: () -> Void
  let onCancel: () -> Void

  var body: some View {
    ZStack {
      Color.black.opacity(0.28)
        .contentShape(Rectangle())
        .onTapGesture(perform: onCancel)

      VStack(alignment: .leading, spacing: 12) {
        HStack(spacing: 8) {
          Image(systemName: "trash.circle.fill")
            .font(.system(size: 20))
            .foregroundStyle(.red)
          Text(title)
            .font(.system(size: 14.5, weight: .semibold))
        }
        Text(message)
          .font(.system(size: 12.5))
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 8) {
          Spacer()
          Button(L10n.ClipboardLibrary.cancel, action: onCancel)
          Button(confirmTitle, role: .destructive, action: onConfirm)
            .buttonStyle(.borderedProminent)
            .tint(.red)
        }
        .controlSize(.small)
      }
      .padding(16)
      .frame(width: 320)
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.12)))
      .shadow(color: .black.opacity(0.28), radius: 18, y: 6)
    }
    .transition(.opacity)
  }
}

// ============================================================
// MARK: - Context menu
// ============================================================

private struct ClipItemContextMenu: View {
  let item: ClipFeedItem
  @ObservedObject var viewModel: ClipboardPanelViewModel

  var body: some View {
    let isSelected = viewModel.selectedIDs.contains(item.id)
    let batchDeleteCount = (isSelected && viewModel.selectedIDs.count > 1) ? viewModel.selectedIDs.count : nil

    Button(L10n.ClipboardLibrary.paste) { viewModel.activate(item) }
    if ClipVisualStyle.isImage(item) {
      Button(L10n.ClipboardLibrary.viewLarge) { viewModel.openLightbox(item) }
    }
    Button(L10n.ClipboardLibrary.pastePlain) { viewModel.activate(item, plainText: true) }
    Divider()
    Button(L10n.ClipboardLibrary.copy) { viewModel.copy(item) }
    Button(L10n.ClipboardLibrary.copyPlain) { viewModel.copy(item, plainText: true) }
    if ClipPasteService.plainText(of: item)?.isEmpty == false {
      Menu(L10n.ClipboardLibrary.transform) {
        ForEach(ClipTextTransform.allCases) { transform in
          Button(transform.title) { viewModel.copy(item, transform: transform) }
        }
      }
    }
    Divider()
    Button(isSelected ? L10n.ClipboardLibrary.deselect : L10n.ClipboardLibrary.select) {
      viewModel.toggleSelection(item)
    }
    Button(item.isFavorite ? L10n.ClipboardLibrary.unfavorite : L10n.ClipboardLibrary.favorite) {
      viewModel.toggleFavorite(item)
    }
    if case .clip(let record) = item {
      Button(L10n.ClipboardLibrary.editTags) { viewModel.tagEditorItem = item }
      if record.kind == .image {
        Button(L10n.ClipboardLibrary.openInEditor) { viewModel.openInEditor(item) }
      }
      if record.kind == .link {
        Button(L10n.ClipboardLibrary.openLink) { viewModel.openLink(item) }
      }
      if !record.fileURLs.isEmpty {
        Button(L10n.ClipboardLibrary.revealInFinder) { viewModel.reveal(item) }
      }
    }
    if case .capture = item {
      Button(L10n.ClipboardLibrary.openInEditor) { viewModel.openInEditor(item) }
      Button(L10n.ClipboardLibrary.revealInFinder) { viewModel.reveal(item) }
    }
    Divider()
    // 右键落在多选内时删整组（同 Finder），先确认。
    Button(
      batchDeleteCount.map(L10n.ClipboardLibrary.deleteCount) ?? L10n.ClipboardLibrary.delete,
      role: .destructive
    ) {
      viewModel.requestDelete(item)
    }
  }
}

// ============================================================
// MARK: - Drag area
// ============================================================

/// 顶栏背后的 AppKit 拖动区。面板关掉了整窗背景拖动，只有这里能移窗。
private struct ClipboardPanelDragArea: NSViewRepresentable {
  let onDoubleClick: () -> Void

  func makeNSView(context: Context) -> DragView {
    let view = DragView()
    view.onDoubleClick = onDoubleClick
    return view
  }

  func updateNSView(_ view: DragView, context: Context) {
    view.onDoubleClick = onDoubleClick
  }

  final class DragView: NSView {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
      if event.clickCount == 2 {
        onDoubleClick?()
      } else {
        window?.performDrag(with: event)
      }
    }
  }
}
