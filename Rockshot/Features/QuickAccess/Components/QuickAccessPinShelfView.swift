/**
 * [INPUT]: 依赖 QuickAccessPinShelfModels（状态与条目）、ThemeManager、L10n.SuperPin 文案
 *          与 AppKit NSDraggingSource 多文件拖拽桥。
 * [OUTPUT]: 提供 QuickAccessPinShelfView（物理弹簧滑出式右侧磁吸叠卡胶囊 + 视觉画廊多选抽屉）
 *           与 PinShelfDragSourceNSView（原生多图 NSDraggingSession 拖出到 X / 微信 / 画布 / 拼图）。
 * [POS]: 右侧边钉图收纳栈的界面与拖拽源层。固定透明包络内以临界阻尼物理弹簧从右屏边缘
 *        丝滑滑出/收回；画廊卡片优先展示清晰画面预览、带顺序编号徽章且严守零悬停抖动原则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================================
// MARK: - 根视图：固定包络内物理弹簧滑出
// ============================================================================

struct QuickAccessPinShelfView: View {
  @ObservedObject var store: QuickAccessPinShelfStore
  @ObservedObject private var themeManager = ThemeManager.shared

  let onExpandDrawer: () -> Void
  let onRestoreItem: (UUID) -> Void
  let onRestoreAll: () -> Void
  let onCloseItem: (UUID) -> Void
  let onOpenInCanvas: ([QuickAccessPinShelfItem]) -> Void
  let onOpenInBento: ([QuickAccessPinShelfItem]) -> Void
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// 临界阻尼弹簧：物理感扎实、顺滑贴边、无冗余回弹抖动。
  private var shelfSpring: Animation {
    .spring(response: 0.34, dampingFraction: 0.86, blendDuration: 0)
  }

  private var collapsedSize: CGSize {
    QuickAccessPinShelfLayout.collapsedSize(itemCount: store.count)
  }

  private var expandedHeight: CGFloat {
    store.expandedHeight
  }

  var body: some View {
    ZStack(alignment: .trailing) {
      Color.clear
        .allowsHitTesting(false)

      // 收起态磁吸叠卡：展开时平滑退入右屏边缘，垂直位置与命中框精确对齐
      collapsedDock
        .frame(width: collapsedSize.width, height: collapsedSize.height)
        .offset(x: store.isExpanded ? collapsedSize.width + 12 : 0, y: store.collapsedOffsetY)
        .opacity(store.isExpanded ? 0 : 1)
        .allowsHitTesting(!store.isExpanded)

      // 展开态画廊抽屉：从右屏边缘物理滑出，留 12pt 呼吸感边距
      expandedDrawer
        .frame(width: QuickAccessPinShelfLayout.expandedWidth, height: expandedHeight)
        .padding(.trailing, QuickAccessPinShelfLayout.expandedRightInset)
        .offset(
          x: store.isExpanded ? 0 : QuickAccessPinShelfLayout.expandedWidth + QuickAccessPinShelfLayout.expandedRightInset + 18,
          y: store.expandedOffsetY
        )
        .opacity(store.isExpanded ? 1 : 0)
        .scaleEffect(store.isExpanded ? 1 : 0.96, anchor: .trailing)
        .allowsHitTesting(store.isExpanded)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
    .preferredColorScheme(themeManager.systemAppearance)
    .environment(\.usesNonActivatingHoverTracking, true)
    .animation(reduceMotion ? .easeOut(duration: 0.16) : shelfSpring, value: store.isExpanded)
  }

  // ==========================================================================
  // MARK: - 收起态：右侧磁吸精致叠卡胶囊
  // ==========================================================================

  private var collapsedDock: some View {
    let previewItems = Array(store.items.prefix(3))
    let shape = LeftRoundedTabShape(radius: 16)

    return Button(action: onExpandDrawer) {
      HStack(spacing: 3) {
        // 极细磁吸握把线，隐喻「从边缘拉出」
        Capsule(style: .continuous)
          .fill(Color.primary.opacity(0.22))
          .frame(width: 2.5, height: 18)

        VStack(spacing: 6) {
          ZStack {
            ForEach(Array(previewItems.enumerated().reversed()), id: \.element.id) { index, item in
              let scale: CGFloat = index == 0 ? 1.0 : (index == 1 ? 0.92 : 0.84)
              let offsetY: CGFloat = CGFloat(index) * -5.5
              let offsetX: CGFloat = index == 0 ? 0 : (index == 1 ? -2.5 : 2.5)
              let angle: Double = index == 0 ? 0 : (index == 1 ? -5.0 : 5.0)
              Image(nsImage: item.thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 34, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                  RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(Color.white.opacity(index == 0 ? 0.85 : 0.55), lineWidth: 1.2)
                )
                .shadow(color: Color.black.opacity(0.20), radius: 3, x: 0, y: 1.5)
                .scaleEffect(scale)
                .rotationEffect(.degrees(angle))
                .offset(x: offsetX, y: offsetY)
            }
          }
          .frame(width: 38, height: 50, alignment: .bottom)

          Text("\(store.count)")
            .font(.system(size: 10.5, weight: .bold).monospacedDigit())
            .foregroundStyle(.primary.opacity(0.85))
            .padding(.horizontal, 7)
            .frame(height: 17)
            .background(Capsule(style: .continuous).fill(Color.primary.opacity(0.08)))
        }
      }
      .padding(.leading, 5)
      .padding(.trailing, 6)
      .padding(.vertical, 9)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(shape.fill(.ultraThinMaterial))
      .background(shape.fill(Color(nsColor: .windowBackgroundColor).opacity(0.32)))
      .overlay(shape.strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
      .clipShape(shape)
      .shadow(color: Color.black.opacity(0.22), radius: 12, x: -3, y: 4)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.SuperPin.shelfExpandAccessibility(store.count))
    .tip(L10n.SuperPin.shelfTooltip(store.count))
  }

  // ==========================================================================
  // MARK: - 展开态：视觉画廊暂存抽屉
  // ==========================================================================

  private var expandedDrawer: some View {
    let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
    let targets = store.actionTargetItems
    let canBento = CombineImagesLayout.composerImageCountRange.contains(targets.count)

    return VStack(spacing: 0) {
      headerBar
      Rectangle()
        .fill(Color.primary.opacity(0.08))
        .frame(height: 0.5)

      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(spacing: 10) {
          ForEach(store.items) { item in
            PinShelfGalleryCard(
              item: item,
              selectionNumber: store.selectionNumber(for: item.id),
              isAnySelected: !store.selectedIDs.isEmpty,
              dragItemsProvider: { store.dragItems(startingFrom: item.id) },
              onPrepareDragURLs: onPrepareDragURLs,
              onDragStateChanged: { store.isDraggingOut = $0 },
              onToggleSelect: { shift in store.handleSelection(id: item.id, shift: shift) },
              onRestore: { onRestoreItem(item.id) },
              onClose: { onCloseItem(item.id) }
            )
          }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
      }

      Rectangle()
        .fill(Color.primary.opacity(0.08))
        .frame(height: 0.5)
      footerBar(targets: targets, canBento: canBento)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(shape.fill(.regularMaterial))
    .background(shape.fill(Color(nsColor: .windowBackgroundColor).opacity(0.45)))
    .overlay(shape.strokeBorder(Color.primary.opacity(0.13), lineWidth: 0.75))
    .clipShape(shape)
    .shadow(color: Color.black.opacity(0.24), radius: 20, x: -4, y: 8)
  }

  private var headerBar: some View {
    HStack(spacing: 6) {
      Image(systemName: "square.stack.3d.up.fill")
        .font(.system(size: 11.5, weight: .semibold))
        .foregroundStyle(Color.accentColor)

      Text(
        store.selectedIDs.isEmpty
          ? L10n.SuperPin.shelfHeaderCount(store.count)
          : L10n.SuperPin.shelfHeaderSelected(store.selectedIDs.count, store.count)
      )
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(.primary.opacity(0.9))
      .lineLimit(1)

      Spacer(minLength: 4)

      if store.count > 1 {
        PinShelfIconButton(
          systemName: store.areAllSelected ? "checkmark.circle.fill" : "checkmark.circle",
          help: store.areAllSelected ? L10n.SuperPin.shelfDeselectAll : L10n.SuperPin.shelfSelectAll,
          isActive: store.areAllSelected
        ) {
          store.toggleSelectAll()
        }
      }

      PinShelfIconButton(
        systemName: store.isPinnedOpen ? "pin.fill" : "pin",
        help: store.isPinnedOpen ? L10n.SuperPin.shelfUnpinOpen : L10n.SuperPin.shelfPinOpen,
        isActive: store.isPinnedOpen
      ) {
        store.isPinnedOpen.toggle()
      }

      PinShelfIconButton(
        systemName: "arrow.up.left.and.arrow.down.right",
        help: L10n.SuperPin.shelfRestoreAll,
        action: onRestoreAll
      )
    }
    .padding(.horizontal, 12)
    .frame(height: 42)
  }

  private func footerBar(targets: [QuickAccessPinShelfItem], canBento: Bool) -> some View {
    HStack(spacing: 6) {
      PinShelfBatchDragHandle(
        count: targets.count,
        itemsProvider: { store.actionTargetItems },
        onPrepareDragURLs: onPrepareDragURLs,
        onDragStateChanged: { store.isDraggingOut = $0 }
      )
      .tip(L10n.SuperPin.shelfDragOutHelp)

      Spacer(minLength: 4)

      if canBento {
        PinShelfFooterPill(
          icon: "rectangle.grid.2x2",
          title: L10n.SuperPin.shelfBentoShort,
          isProminent: false
        ) {
          onOpenInBento(targets)
        }
        .tip(L10n.SuperPin.shelfOpenBento)
      }

      PinShelfFooterPill(
        icon: targets.count > 1 ? "rectangle.on.rectangle" : "pencil",
        title: targets.count > 1 ? L10n.SuperPin.shelfCombineCanvas : L10n.SuperPin.shelfEditSingle,
        isProminent: true
      ) {
        onOpenInCanvas(targets)
      }
      .disabled(targets.isEmpty)
      .tip(targets.count > 1 ? L10n.SuperPin.shelfCombineCanvasHelp : L10n.SuperPin.shelfEditSingle)
    }
    .padding(.horizontal, 10)
    .frame(height: 48)
  }
}

// ============================================================================
// MARK: - 视觉画廊单卡（大图预览 + 序号勾选 + 零悬停抖动）
// ============================================================================

private struct PinShelfGalleryCard: View {
  let item: QuickAccessPinShelfItem
  let selectionNumber: Int?
  let isAnySelected: Bool
  let dragItemsProvider: () -> [QuickAccessPinShelfItem]
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]
  let onDragStateChanged: (Bool) -> Void
  let onToggleSelect: (_ shift: Bool) -> Void
  let onRestore: () -> Void
  let onClose: () -> Void

  @State private var isHovering = false

  private var isSelected: Bool { selectionNumber != nil }
  private var showsSelectRing: Bool { isSelected || isAnySelected || isHovering }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    ZStack {
      // 底层：模糊氛围衬底 + 清晰整图预览
      Color.clear
        .overlay {
          Image(nsImage: item.thumbnail)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .blur(radius: 14)
            .scaleEffect(1.15)
            .opacity(0.45)
        }
        .overlay {
          Color(nsColor: .controlBackgroundColor).opacity(0.42)
        }
        .overlay {
          Image(nsImage: item.thumbnail)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .shadow(color: .black.opacity(0.24), radius: 6, y: 2)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .clipShape(shape)

      // 拖拽与点击交互层（自动避开顶部左右操作按钮热区，不劫持还原/关闭/勾选点击）
      PinShelfDragBridge(
        dragItemsProvider: dragItemsProvider,
        onPrepareDragURLs: onPrepareDragURLs,
        onDragStateChanged: onDragStateChanged,
        onSingleClick: onToggleSelect,
        onDoubleClick: onRestore,
        excludesTopOverlayCorners: true
      )

      // 固定四角的微件浮层（全部常驻占位，只改 opacity，杜绝任何布局抖动）
      VStack {
        HStack {
          // 左上角：序号选择徽章
          Button {
            onToggleSelect(NSEvent.modifierFlags.contains(.shift))
          } label: {
            ZStack {
              if let selectionNumber {
                Circle()
                  .fill(Color.accentColor)
                  .frame(width: 21, height: 21)
                Text("\(selectionNumber)")
                  .font(.system(size: 11, weight: .bold).monospacedDigit())
                  .foregroundStyle(.white)
              } else {
                Circle()
                  .fill(Color.black.opacity(0.42))
                  .frame(width: 21, height: 21)
                Circle()
                  .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.5)
                  .frame(width: 21, height: 21)
              }
            }
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
          }
          .buttonStyle(.plain)
          .opacity(showsSelectRing ? 1 : 0)
          .allowsHitTesting(showsSelectRing)

          Spacer()

          // 右上角：放回桌面 + 关闭
          HStack(spacing: 5) {
            PinShelfOverlayCircleButton(
              systemName: "arrow.up.left",
              help: L10n.SuperPin.shelfRestoreSingle,
              action: onRestore
            )
            PinShelfOverlayCircleButton(
              systemName: "xmark",
              help: L10n.PreferencesQuickAccess.unpinAction,
              isDestructive: true,
              action: onClose
            )
          }
          .opacity(isHovering ? 1 : 0)
          .allowsHitTesting(isHovering)
        }

        Spacer()

        // 底部：像素尺寸与边框美化状态微胶囊
        HStack(spacing: 4) {
          if !item.pixelDimensionsText.isEmpty || item.isBeautifyEnabled {
            HStack(spacing: 4) {
              if !item.pixelDimensionsText.isEmpty {
                Text(item.pixelDimensionsText)
                  .font(.system(size: 9.5, weight: .semibold).monospacedDigit())
              }
              if item.isBeautifyEnabled {
                Image(systemName: "photo.artframe")
                  .font(.system(size: 9, weight: .semibold))
              }
            }
            .foregroundStyle(.white.opacity(0.92))
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Capsule(style: .continuous).fill(Color.black.opacity(0.52)))
          }
          Spacer()
        }
        .allowsHitTesting(false)
      }
      .padding(7)
    }
    .frame(height: 106)
    .overlay(
      shape.strokeBorder(
        isSelected
          ? Color.accentColor
          : Color.primary.opacity(isHovering ? 0.22 : 0.10),
        lineWidth: isSelected ? 2 : 0.75
      )
    )
    .clipShape(shape)
    .animation(.easeOut(duration: 0.12), value: isHovering)
    .animation(.easeOut(duration: 0.12), value: isSelected)
    .alwaysHover { isHovering = $0 }
  }
}

private struct PinShelfOverlayCircleButton: View {
  let systemName: String
  let help: String
  var isDestructive = false
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 9.5, weight: .bold))
        .foregroundStyle(.white)
        .frame(width: 22, height: 22)
        .background(
          Circle().fill(
            isHovering
              ? (isDestructive ? Color.red.opacity(0.88) : Color.black.opacity(0.78))
              : Color.black.opacity(0.56)
          )
        )
        .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
    }
    .buttonStyle(.plain)
    .alwaysHover { isHovering = $0 }
    .tip(help)
  }
}

private struct PinShelfFooterPill: View {
  let icon: String
  let title: String
  let isProminent: Bool
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Image(systemName: icon)
          .font(.system(size: 10.5, weight: .semibold))
        Text(title)
          .font(.system(size: 11, weight: .semibold))
          .lineLimit(1)
      }
      .foregroundStyle(isProminent ? .white : .primary.opacity(isHovering ? 1 : 0.85))
      .padding(.horizontal, 10)
      .frame(height: 28)
      .background(
        Capsule(style: .continuous).fill(
          isProminent
            ? (isHovering ? Color.accentColor.opacity(0.9) : Color.accentColor)
            : Color.primary.opacity(isHovering ? 0.11 : 0.06)
        )
      )
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(isProminent ? Color.clear : Color.primary.opacity(0.10), lineWidth: 0.75)
      )
    }
    .buttonStyle(.plain)
    .alwaysHover { isHovering = $0 }
  }
}

// ============================================================================
// MARK: - 底部批量拖拽把手
// ============================================================================

private struct PinShelfBatchDragHandle: View {
  let count: Int
  let itemsProvider: () -> [QuickAccessPinShelfItem]
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]
  let onDragStateChanged: (Bool) -> Void

  @State private var isHovering = false

  var body: some View {
    let shape = Capsule(style: .continuous)
    ZStack {
      HStack(spacing: 4) {
        Image(systemName: "hand.draw")
          .font(.system(size: 10.5, weight: .semibold))
        Text(L10n.SuperPin.shelfDragOutCount(count))
          .font(.system(size: 11, weight: .semibold))
          .monospacedDigit()
          .lineLimit(1)
      }
      .foregroundStyle(.primary.opacity(isHovering ? 1 : 0.82))
      .padding(.horizontal, 10)
      .frame(height: 28)
      .background(
        shape.fill(Color.primary.opacity(isHovering ? 0.12 : 0.06))
      )
      .overlay(shape.strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.75))

      PinShelfDragBridge(
        dragItemsProvider: itemsProvider,
        onPrepareDragURLs: onPrepareDragURLs,
        onDragStateChanged: onDragStateChanged,
        onSingleClick: nil,
        onDoubleClick: nil
      )
    }
    .fixedSize()
    .alwaysHover { isHovering = $0 }
  }
}

// ============================================================================
// MARK: - 小图标按钮与左侧圆角贴边形状
// ============================================================================

private struct PinShelfIconButton: View {
  let systemName: String
  let help: String
  var isActive = false
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(isActive ? Color.accentColor : Color.primary.opacity(isHovering ? 0.95 : 0.65))
        .frame(width: 24, height: 24)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(
              isActive
                ? Color.accentColor.opacity(0.15)
                : (isHovering ? Color.primary.opacity(0.08) : Color.clear)
            )
        )
    }
    .buttonStyle(.plain)
    .alwaysHover { isHovering = $0 }
    .tip(help)
  }
}

/// 仅左侧圆角、右侧贴齐屏幕边缘的形状（兼容 macOS 13+）。
private struct LeftRoundedTabShape: InsettableShape {
  let radius: CGFloat
  var insetAmount: CGFloat = 0

  func inset(by amount: CGFloat) -> Self {
    var copy = self
    copy.insetAmount += amount
    return copy
  }

  func path(in rect: CGRect) -> Path {
    let r = rect.insetBy(dx: insetAmount, dy: insetAmount)
    let cr = min(radius, min(r.width, r.height) / 2)
    var path = Path()
    path.move(to: CGPoint(x: r.maxX, y: r.minY))
    path.addLine(to: CGPoint(x: r.minX + cr, y: r.minY))
    path.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY + cr), control: CGPoint(x: r.minX, y: r.minY))
    path.addLine(to: CGPoint(x: r.minX, y: r.maxY - cr))
    path.addQuadCurve(to: CGPoint(x: r.minX + cr, y: r.maxY), control: CGPoint(x: r.minX, y: r.maxY))
    path.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    path.closeSubpath()
    return path
  }
}

// ============================================================================
// MARK: - AppKit 多文件原生拖拽源桥
// ============================================================================

private struct PinShelfDragBridge: NSViewRepresentable {
  let dragItemsProvider: () -> [QuickAccessPinShelfItem]
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]
  let onDragStateChanged: (Bool) -> Void
  let onSingleClick: ((_ shift: Bool) -> Void)?
  let onDoubleClick: (() -> Void)?
  var excludesTopOverlayCorners: Bool = false

  func makeNSView(context _: Context) -> PinShelfDragSourceNSView {
    let view = PinShelfDragSourceNSView()
    configure(view)
    return view
  }

  func updateNSView(_ nsView: PinShelfDragSourceNSView, context _: Context) {
    configure(nsView)
  }

  private func configure(_ view: PinShelfDragSourceNSView) {
    view.dragItemsProvider = dragItemsProvider
    view.onPrepareDragURLs = onPrepareDragURLs
    view.onDragStateChanged = onDragStateChanged
    view.onSingleClick = onSingleClick
    view.onDoubleClick = onDoubleClick
    view.excludesTopOverlayCorners = excludesTopOverlayCorners
  }
}

final class PinShelfDragSourceNSView: NSView, NSDraggingSource {
  var dragItemsProvider: (() -> [QuickAccessPinShelfItem])?
  var onPrepareDragURLs: (([QuickAccessPinShelfItem]) -> [URL])?
  var onDragStateChanged: ((Bool) -> Void)?
  var onSingleClick: ((_ shift: Bool) -> Void)?
  var onDoubleClick: (() -> Void)?
  var excludesTopOverlayCorners: Bool = false

  private var mouseDownEvent: NSEvent?
  private var mouseDownPoint: NSPoint = .zero
  private var didStartDrag = false

  override var acceptsFirstResponder: Bool { false }

  override func hitTest(_ point: NSPoint) -> NSView? {
    let local = convert(point, from: superview)
    guard bounds.contains(local) else { return nil }
    if excludesTopOverlayCorners {
      // AppKit 坐标原点在左下角，顶部角标/操作按钮区域位于 bounds.maxY - 34 ... bounds.maxY。
      let topBandMinY = bounds.maxY - 34
      if local.y >= topBandMinY {
        if local.x <= 34 || local.x >= bounds.maxX - 64 {
          return nil
        }
      }
    }
    return self
  }

  override func resetCursorRects() {
    addCursorRect(bounds, cursor: onSingleClick == nil ? .openHand : .pointingHand)
  }

  override func mouseDown(with event: NSEvent) {
    mouseDownEvent = event
    mouseDownPoint = convert(event.locationInWindow, from: nil)
    didStartDrag = false
  }

  override func mouseDragged(with event: NSEvent) {
    guard !didStartDrag, let startEvent = mouseDownEvent else { return }
    let current = convert(event.locationInWindow, from: nil)
    let distance = hypot(current.x - mouseDownPoint.x, current.y - mouseDownPoint.y)
    guard distance >= 4 else { return }
    didStartDrag = true
    startMultiFileDrag(with: startEvent)
  }

  override func mouseUp(with event: NSEvent) {
    defer {
      mouseDownEvent = nil
      didStartDrag = false
    }
    guard !didStartDrag else { return }
    if event.clickCount >= 2, let onDoubleClick {
      onDoubleClick()
    } else if let onSingleClick {
      onSingleClick(event.modifierFlags.contains(.shift))
    }
  }

  func draggingSession(
    _: NSDraggingSession,
    sourceOperationMaskFor _: NSDraggingContext
  ) -> NSDragOperation {
    .copy
  }

  func draggingSession(
    _: NSDraggingSession,
    endedAt _: NSPoint,
    operation _: NSDragOperation
  ) {
    onDragStateChanged?(false)
  }

  private func startMultiFileDrag(with event: NSEvent) {
    guard let items = dragItemsProvider?(), !items.isEmpty,
          let urls = onPrepareDragURLs?(items), !urls.isEmpty
    else { return }

    onDragStateChanged?(true)
    let localPoint = convert(event.locationInWindow, from: nil)
    let previewSize = NSSize(width: 104, height: 74)

    var draggingItems: [NSDraggingItem] = []
    for (index, pair) in zip(items, urls).enumerated() {
      let (item, url) = pair
      let dragItem = NSDraggingItem(pasteboardWriter: url as NSURL)
      let preview = Self.makeDragPreview(
        thumbnail: item.thumbnail,
        size: previewSize,
        badgeCount: index == 0 && urls.count > 1 ? urls.count : nil
      )
      let stagger = CGFloat(min(index, 3)) * 5
      dragItem.setDraggingFrame(
        NSRect(
          x: localPoint.x - previewSize.width / 2 + stagger,
          y: localPoint.y - previewSize.height / 2 - stagger,
          width: previewSize.width,
          height: previewSize.height
        ),
        contents: preview
      )
      draggingItems.append(dragItem)
    }

    let session = beginDraggingSession(with: draggingItems, event: event, source: self)
    session.animatesToStartingPositionsOnCancelOrFail = true
    session.draggingFormation = .pile
  }

  private static func makeDragPreview(thumbnail: NSImage, size: NSSize, badgeCount: Int?) -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()
    let rect = NSRect(origin: .zero, size: size)
    let clip = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 10, yRadius: 10)
    clip.addClip()
    thumbnail.draw(
      in: rect.insetBy(dx: 2, dy: 2),
      from: .zero,
      operation: .sourceOver,
      fraction: 0.96
    )
    NSColor.white.withAlphaComponent(0.8).setStroke()
    clip.lineWidth = 1.5
    clip.stroke()

    if let badgeCount {
      let badgeText = "\(badgeCount)" as NSString
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12, weight: .bold),
        .foregroundColor: NSColor.white,
      ]
      let textSize = badgeText.size(withAttributes: attrs)
      let badgeWidth = max(22, textSize.width + 12)
      let badgeRect = NSRect(x: size.width - badgeWidth - 4, y: size.height - 24, width: badgeWidth, height: 20)
      let badgePath = NSBezierPath(roundedRect: badgeRect, xRadius: 10, yRadius: 10)
      NSColor.controlAccentColor.setFill()
      badgePath.fill()
      badgeText.draw(
        at: NSPoint(
          x: badgeRect.midX - textSize.width / 2,
          y: badgeRect.midY - textSize.height / 2
        ),
        withAttributes: attrs
      )
    }

    image.unlockFocus()
    return image
  }
}
