//
//  AnnotateToolbarView.swift
//  Rockshot
//
//  [INPUT]: 依赖 AnnotateState（只读快照 + 动作）；依赖 AnnotateToolFamily、AnnotateToolFamilyButton、
//           AnnotateImageToolbarMenuButton、ToolbarButton
//  [OUTPUT]: 提供 AnnotateToolbarView、AnnotateToolbarSnapshot、AnnotateToolbarCollapsibleItem
//  [POS]: 标注窗口顶栏。左：裁剪 / 背景 / 图像菜单；中：选择 + 工具家族 + 更多；右：撤销重做与完成。
//         宽度不够时工具家族从末尾折进「更多」
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

private enum AnnotateToolbarActionRegistration: Equatable {
  case annotateDefault
  case crop
  case cutOut
}

/// Everything the toolbar displays, captured as plain values.
///
/// `AnnotateState` publishes far more often than the toolbar changes — during a live window
/// resize the canvas updates `fitScale`/`baseCanvasDisplaySize` every frame. Rendering from this
/// snapshot through `.equatable()` turns each of those publishes into one cheap comparison
/// instead of re-evaluating ~15 glass buttons.
nonisolated struct AnnotateToolbarSnapshot: Equatable {
  var selectedTool: AnnotationToolType
  var editorMode: AnnotateState.EditorMode
  var showSidebar: Bool
  var canUndo: Bool
  var canRedo: Bool
  var isCombineMode: Bool
  var isCropActive: Bool
  var isCutOutActive: Bool
  var cutOutMode: CutOutMode
  var hasCutOutPreview: Bool

  @MainActor
  init(_ state: AnnotateState) {
    selectedTool = state.selectedTool
    editorMode = state.editorMode
    showSidebar = state.showSidebar
    canUndo = state.canUndo
    canRedo = state.canRedo
    isCombineMode = state.isCombineMode
    isCropActive = state.isCropActive
    isCutOutActive = state.isCutOutActive
    cutOutMode = state.cutOutMode
    hasCutOutPreview = state.cutOutPreviewStrip != nil
  }
}

/// Top toolbar containing all annotation tools
struct AnnotateToolbarView: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    AnnotateToolbarContent(state: state, snapshot: AnnotateToolbarSnapshot(state))
      .equatable()
      .alert(
        L10n.AnnotateUI.backgroundCutoutTitle,
        isPresented: Binding(
          get: { state.cutoutErrorMessage != nil },
          set: { if !$0 { state.cutoutErrorMessage = nil } }
        )
      ) {
        Button(L10n.Common.ok, role: .cancel) {}
      } message: {
        Text(state.cutoutErrorMessage ?? L10n.AnnotateUI.unableToRemoveBackground)
      }
  }
}

/// Toolbar body. Reads only from `snapshot`; `state` is used for actions and is deliberately not
/// observed, so this view re-renders only when the snapshot changes.
private struct AnnotateToolbarContent: View, Equatable {
  let state: AnnotateState
  let snapshot: AnnotateToolbarSnapshot

  nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
    lhs.state === rhs.state && lhs.snapshot == rhs.snapshot
  }

  var body: some View {
    HStack(spacing: WindowSpacingConfiguration.default.toolbarItemSpacing) {
      // Crop / sidebar / cut out / transform stay pinned on the left and the actions on the
      // right. Drawing tools that do not fit collapse, from the end, into a "More" menu.
      captureToolsGroup
        .fixedSize()
        .layoutPriority(1)

      ToolbarDivider()

      // Width tracking lives inside the row: resizing re-renders only the row, and only when
      // the number of visible tools actually changes.
      AnnotateToolbarCollapsibleRow(
        state: state,
        items: collapsibleItems,
        selectedTool: snapshot.selectedTool,
        leading: { annotationToolButton(for: .selection) },
        item: { collapsibleItemButton($0) },
        trailing: { undoRedoGroup }
      )

      registeredActionButtons
        .fixedSize()
        .layoutPriority(1)
    }
    .liquidGlassGroup(spacing: Spacing.xs)
    .windowTrafficLightsInset()
    .windowToolbarPadding()
    .animation(.easeInOut(duration: 0.16), value: activeActionRegistration)
  }

  // MARK: - Tool Groups

  /// 整图操作：裁剪与背景高频，常驻；其余（添加图片、剪切、旋转翻转、移除背景）收进「图像」菜单。
  private var captureToolsGroup: some View {
    HStack(spacing: 4) {
      ToolbarButton(
        icon: AnnotationToolType.crop.icon,
        isSelected: snapshot.selectedTool == .crop,
        activeGlassTint: nil
      ) {
        state.beginCropInteraction()
      }
      .tip(AnnotateToolbarHelp.text(L10n.AnnotateUI.crop, tool: .crop))
      .accessibilityLabel(L10n.AnnotateUI.crop)

      ToolbarButton(
        // 相框图标：外框是背景，里面是图。一眼看出「给图加画框或背景」。
        icon: "lucide.image-framed",
        isSelected: snapshot.showSidebar,
        activeGlassTint: nil
      ) {
        state.toggleSidebarVisibility()
      }
      .tip(L10n.AnnotateBackdrop.backgroundTool)
      .accessibilityLabel(L10n.AnnotateBackdrop.backgroundTool)

      AnnotateImageToolbarMenuButton(state: state, isCutOutSelected: snapshot.selectedTool == .cutOut)
        .tip(L10n.AnnotateUI.imageMenu)
        .accessibilityLabel(L10n.AnnotateUI.imageMenu)
    }
  }

  /// Tools after Selection, in the order they collapse from (last item first).
  private var collapsibleItems: [AnnotateToolbarCollapsibleItem] {
    snapshot.isCombineMode ? AnnotateToolbarCollapsibleItem.combineItems : AnnotateToolbarCollapsibleItem.standardItems
  }

  @ViewBuilder
  private func collapsibleItemButton(_ item: AnnotateToolbarCollapsibleItem) -> some View {
    switch item {
    case .family(let family):
      AnnotateToolFamilyButton(
        state: state,
        family: family,
        selectedTool: snapshot.selectedTool,
        isEnabled: snapshot.editorMode != .mockup
      )
    case .tool(let tool):
      annotationToolButton(for: tool)
    }
  }

  @ViewBuilder
  private func annotationToolButton(for tool: AnnotationToolType) -> some View {
    ToolbarButton(
      icon: tool.icon,
      isSelected: snapshot.selectedTool == tool,
      activeGlassTint: nil
    ) {
      state.activateTool(tool)
    }
    .tip(AnnotateToolbarHelp.text(tool.displayName, tool: tool))
    .accessibilityLabel(tool.displayName)
    .disabled(snapshot.editorMode == .mockup && tool != .selection)
    .opacity(snapshot.editorMode == .mockup && tool != .selection ? 0.4 : 1)
  }

  private var undoRedoGroup: some View {
    HStack(spacing: 4) {
      ToolbarButton(icon: "lucide.undo-2", isSelected: false) {
        state.undo()
      }
      .tip("\(L10n.Common.undo)  ⌘Z")
      .accessibilityLabel(L10n.Common.undo)
      .disabled(!snapshot.canUndo)

      ToolbarButton(icon: "lucide.redo-2", isSelected: false) {
        state.redo()
      }
      .tip("\(L10n.Common.redo)  ⇧⌘Z")
      .accessibilityLabel(L10n.Common.redo)
      .disabled(!snapshot.canRedo)
    }
  }

  private var activeActionRegistration: AnnotateToolbarActionRegistration {
    if snapshot.selectedTool == .crop && snapshot.isCropActive {
      return .crop
    }
    if snapshot.selectedTool == .cutOut && snapshot.isCutOutActive {
      return .cutOut
    }

    return .annotateDefault
  }

  @ViewBuilder
  private var registeredActionButtons: some View {
    switch activeActionRegistration {
    case .annotateDefault:
      annotateActionButtons
        .transition(.move(edge: .trailing))
    case .crop:
      cropActionButtons
        .transition(.move(edge: .trailing))
    case .cutOut:
      cutOutActionButtons
        .transition(.move(edge: .trailing))
    }
  }

  private var annotateActionButtons: some View {
    HStack(spacing: 8) {
      Button(L10n.Common.saveAs) {
        saveAs()
      }
      .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))

      Button(L10n.Common.done) {
        done()
      }
      .buttonStyle(.liquidGlass(emphasis: .primary, capsule: true))
    }
  }

  private var cropActionButtons: some View {
    HStack(spacing: 8) {
      Button("\(L10n.Common.restore) \(L10n.Common.original)") {
        state.revertCropToOriginalBounds()
      }
      .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))
      .tip("\(L10n.Common.restore) \(L10n.Common.original)")

      Button(L10n.Common.cancel) {
        state.cancelCrop()
      }
      .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))

      Button(L10n.Common.apply) {
        state.confirmCropInteraction()
      }
      .buttonStyle(.liquidGlass(emphasis: .primary, capsule: true))
    }
  }

  private var cutOutActionButtons: some View {
    HStack(spacing: 8) {
      Button(L10n.Common.cancel) {
        state.cancelCutOut()
      }
      .buttonStyle(.liquidGlass(emphasis: .secondary, capsule: true))

      Button(snapshot.cutOutMode == .remove ? L10n.AnnotateUI.cutOut : L10n.AnnotateUI.cutOutInsert) {
        state.commitCutOut()
      }
      .buttonStyle(.liquidGlass(emphasis: .primary, capsule: true))
      .disabled(!snapshot.hasCutOutPreview)
      .opacity(!snapshot.hasCutOutPreview ? 0.4 : 1)
    }
  }

  // MARK: - Actions

  private func saveAs() {
    if snapshot.isCombineMode {
      guard let window = NSApp.keyWindow else { return }
      NotificationCenter.default.post(name: .annotateSave, object: window)
    } else {
      AnnotateExporter.saveAs(state: state, closeWindow: true)
    }
  }

  private func done() {
    // Post save notification — controller handles silent save + cache + QA refresh + close
    guard let window = NSApp.keyWindow else { return }
    NotificationCenter.default.post(name: .annotateSave, object: window)
  }
}

// MARK: - Collapsible Tools

/// A toolbar slot that may collapse into the "More" menu when space runs out.
enum AnnotateToolbarCollapsibleItem: Hashable, Identifiable {
  /// 一族工具合用的槽位（形状、线条、遮挡、画笔……）。
  case family(AnnotateToolFamily)
  /// 单个工具，只用于「更多」里的进阶工具。
  case tool(AnnotationToolType)

  var id: Self { self }

  /// Built once: the row diffs these on every render, so avoid rebuilding them per frame.
  /// 常用工具家族：宽度不够时从末尾折进「更多」。
  static let standardItems: [Self] = AnnotateToolFamily.toolbarFamilies.map(Self.family)
  static let combineItems: [Self] = standardItems
  /// 进阶工具：始终在「更多」菜单里，排在被折叠的常用工具之后。
  static let advancedItems: [Self] = AnnotationToolType.advancedTools.map(Self.tool)

  /// 这个槽位里的全部工具。
  var tools: [AnnotationToolType] {
    switch self {
    case .family(let family): return family.tools
    case .tool(let tool): return [tool]
    }
  }

  static func postAddImage() {
    guard let window = NSApp.keyWindow else { return }
    NotificationCenter.default.post(name: .annotateAddImage, object: window)
  }

  static func postAddImageFromClipboard() {
    guard let window = NSApp.keyWindow else { return }
    NotificationCenter.default.post(name: .annotateAddImageFromClipboard, object: window)
  }
}

/// Width math for the collapsible row. Toolbar buttons have fixed sizes, so the visible count is
/// computed arithmetically instead of measuring each button (no layout feedback, no flicker).
enum AnnotateToolbarCollapseLayout {
  static let itemSpacing: CGFloat = 4

  private static let button = ControlMetrics.toolbarButton
  /// `ToolbarButton` with `showsMenuIndicator`: glyph (button - 4) + leading 2 + chevron + trailing 4.
  private static let overflowButton = (button - 4) + 2 + ToolbarButton.menuIndicatorWidth + 4
  /// Toolbar item spacing + divider (1 + 2×4 padding) + spacing + undo/redo pair.
  private static let trailingGroups: CGFloat = {
    let spacing = WindowSpacingConfiguration.default.toolbarItemSpacing
    return spacing + 9 + spacing + (button * 2 + itemSpacing)
  }()

  static func visibleCount(items: [AnnotateToolbarCollapsibleItem], availableWidth: CGFloat) -> Int {
    func rowWidth(_ count: Int, withOverflow: Bool) -> CGFloat {
      // Selection button is always shown.
      var width = button + trailingGroups
      width += CGFloat(count) * (itemSpacing + button)
      if withOverflow { width += itemSpacing + overflowButton }
      return width
    }

    // 「更多」按钮常驻（进阶工具住在里面），所以宽度一律按带它计算。
    if rowWidth(items.count, withOverflow: true) <= availableWidth {
      return items.count
    }
    var count = items.count - 1
    while count > 0 && rowWidth(count, withOverflow: true) > availableWidth {
      count -= 1
    }
    return count
  }
}

/// The collapsible middle section of the toolbar. It owns the width tracking: geometry changes
/// on every resize frame, but state is written only when the visible-tool count crosses a
/// threshold, so the parent toolbar never re-renders during a resize and this row re-renders
/// only a handful of times across the whole drag.
private struct AnnotateToolbarCollapsibleRow<Leading: View, Item: View, Trailing: View>: View {
  let state: AnnotateState
  let items: [AnnotateToolbarCollapsibleItem]
  let selectedTool: AnnotationToolType
  @ViewBuilder let leading: () -> Leading
  @ViewBuilder let item: (AnnotateToolbarCollapsibleItem) -> Item
  @ViewBuilder let trailing: () -> Trailing

  /// Latest measured width. A reference box, so writing it on every frame invalidates nothing.
  @State private var widthBox = WidthBox()
  /// `nil` until first measured: everything is shown.
  @State private var visibleCount: Int?

  var body: some View {
    let count = min(visibleCount ?? items.count, items.count)
    let visible = items.prefix(count)
    let collapsed = Array(items.dropFirst(count))
    let overflow = collapsed + AnnotateToolbarCollapsibleItem.advancedItems

    Color.clear
      .frame(maxWidth: .infinity)
      .frame(height: ControlMetrics.toolbarButton)
      .background(
        GeometryReader { proxy in
          Color.clear
            .onAppear { widthDidChange(proxy.size.width) }
            .onChange(of: proxy.size.width) { widthDidChange($0) }
        }
      )
      // Overlay so the row's content never feeds back into the measured width.
      .overlay(alignment: .leading) {
        HStack(spacing: WindowSpacingConfiguration.default.toolbarItemSpacing) {
          HStack(spacing: AnnotateToolbarCollapseLayout.itemSpacing) {
            leading()

            ForEach(visible) { entry in
              item(entry)
            }

            AnnotateToolbarOverflowButton(
              state: state,
              items: overflow,
              collapsedCount: collapsed.count,
              selectedTool: selectedTool
            )
            .tip(L10n.Common.more)
            .accessibilityLabel(L10n.Common.more)
          }

          ToolbarDivider()

          trailing()
        }
        .fixedSize()
      }
      // Combine mode adds/removes an item: re-derive the count from the last width.
      .onChange(of: items) { _ in updateVisibleCount() }
  }

  private func widthDidChange(_ width: CGFloat) {
    widthBox.value = width
    updateVisibleCount()
  }

  private func updateVisibleCount() {
    let newCount = AnnotateToolbarCollapseLayout.visibleCount(items: items, availableWidth: widthBox.value)
    guard newCount != visibleCount else { return }
    // Snap rather than animate: an animated change would run glass morphing mid-resize.
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction) {
      visibleCount = newCount
    }
  }

  private final class WidthBox {
    var value: CGFloat = .greatestFiniteMagnitude
  }
}

/// "More" pull-down holding collapsed tools. When the active tool lives in the menu, the button
/// takes that tool's glyph and selected state so the current tool stays visible.
private struct AnnotateToolbarOverflowButton: View {
  /// Not observed: the glyph depends only on `selectedTool`, and the menu reads live state when
  /// it opens.
  let state: AnnotateState
  let items: [AnnotateToolbarCollapsibleItem]
  /// 前 collapsedCount 项是因宽度折叠的常用工具，其后是进阶工具；两段之间画分隔线。
  let collapsedCount: Int
  let selectedTool: AnnotationToolType

  @State private var anchor = MenuAnchor()
  @State private var isMenuOpen = false

  private var collapsedSelectedTool: AnnotationToolType? {
    items.contains { $0.tools.contains(selectedTool) } ? selectedTool : nil
  }

  var body: some View {
    ToolbarButton(
      icon: collapsedSelectedTool?.icon ?? "lucide.ellipsis",
      isSelected: collapsedSelectedTool != nil || isMenuOpen,
      activeGlassTint: nil,
      showsMenuIndicator: true
    ) {
      presentMenu()
    }
    .background(MenuAnchorView(anchor: anchor))
  }

  private func presentMenu() {
    guard let view = anchor.view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false

    for (index, item) in items.enumerated() {
      // 每个折叠的家族自成一段；进阶工具前再隔一道。
      let startsSection = index > 0 && index <= collapsedCount
      if startsSection {
        menu.addItem(.separator())
      }
      for tool in item.tools {
        menu.addItem(AnnotateToolbarHelp.menuItem(
          for: tool,
          state: state,
          isEnabled: !(state.editorMode == .mockup && tool != .selection)
        ))
      }
    }

    isMenuOpen = true
    let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4)
    menu.popUp(positioning: nil, at: origin, in: view)
    isMenuOpen = false
  }
}
