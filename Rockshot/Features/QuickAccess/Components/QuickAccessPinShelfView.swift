/**
 * [INPUT]: 依赖 QuickAccessPinShelfModels（状态与条目）、LiquidGlassTokens / liquidGlassChrome、
 *          L10n.SuperPin 文案与 AppKit NSDraggingSource 多文件拖拽桥。
 * [OUTPUT]: 提供 QuickAccessPinShelfView（右侧收起态堆叠胶囊 + 展开态多选抽屉）与
 *           PinShelfDragSourceNSView（原生多图 NSDraggingSession 拖出到 X / 微信 / 画布）。
 * [POS]: 右侧边钉图收纳栈的界面与拖拽源层。QuickAccessPinShelfController 把它挂进无边框浮窗并承接动作回调。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================================
// MARK: - 根视图：收起堆叠胶囊 / 展开抽屉
// ============================================================================

struct QuickAccessPinShelfView: View {
  @ObservedObject var store: QuickAccessPinShelfStore

  let onExpandDrawer: () -> Void
  let onRestoreItem: (UUID) -> Void
  let onRestoreAll: () -> Void
  let onCloseItem: (UUID) -> Void
  let onOpenInCanvas: ([QuickAccessPinShelfItem]) -> Void
  let onOpenInBento: ([QuickAccessPinShelfItem]) -> Void
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Group {
      if store.isExpanded {
        expandedDrawer
      } else {
        collapsedDeck
      }
    }
    .environment(\.usesNonActivatingHoverTracking, true)
    .animation(reduceMotion ? nil : LiquidGlassTokens.hoverSpring, value: store.isExpanded)
  }

  // ==========================================================================
  // MARK: - 收起态：右侧错层叠卡胶囊
  // ==========================================================================

  private var collapsedDeck: some View {
    let previewItems = Array(store.items.prefix(3))
    return Button(action: onExpandDrawer) {
      VStack(spacing: 5) {
        ZStack {
          ForEach(Array(previewItems.enumerated().reversed()), id: \.element.id) { index, item in
            let offsetY = CGFloat(index) * 5
            let offsetX = CGFloat(index) * 1.5
            let angle = index == 0 ? 0.0 : (index == 1 ? -4.5 : 4.5)
            Image(nsImage: item.thumbnail)
              .resizable()
              .aspectRatio(contentMode: .fill)
              .frame(width: 28, height: 34)
              .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
              .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                  .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
              )
              .shadow(color: Color.black.opacity(0.22), radius: 3, x: 0, y: 1.5)
              .rotationEffect(.degrees(angle))
              .offset(x: offsetX, y: offsetY)
          }
        }
        .frame(width: 34, height: 46)

        HStack(spacing: 2) {
          Image(systemName: "chevron.left")
            .font(.system(size: 8, weight: .bold))
            .opacity(0.7)
          Text("\(store.count)")
            .font(.system(size: 11, weight: .bold))
            .monospacedDigit()
        }
        .foregroundStyle(LiquidGlassTokens.inkOverlay)
      }
      .padding(.vertical, 8)
      .padding(.leading, 7)
      .padding(.trailing, 5)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        LeftRoundedTabShape(radius: 14)
          .fill(.ultraThinMaterial)
      )
      .overlay(
        LeftRoundedTabShape(radius: 14)
          .strokeBorder(Color.white.opacity(0.32), lineWidth: 1)
      )
      .clipShape(LeftRoundedTabShape(radius: 14))
      .shadow(color: Color.black.opacity(0.24), radius: 10, x: -2, y: 3)
      .contentShape(LeftRoundedTabShape(radius: 14))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(L10n.SuperPin.shelfExpandAccessibility(store.count))
    .tip(L10n.SuperPin.shelfTooltip(store.count))
  }

  // ==========================================================================
  // MARK: - 展开态：多选 + 批量拖出 + 合入画布抽屉
  // ==========================================================================

  private var expandedDrawer: some View {
    let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    let targets = store.actionTargetItems
    let canBento = CombineImagesLayout.composerImageCountRange.contains(targets.count)

    return VStack(spacing: 0) {
      headerBar
      Divider().opacity(0.18)

      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(spacing: 8) {
          ForEach(store.items) { item in
            PinShelfCardRow(
              item: item,
              isSelected: store.selectedIDs.contains(item.id),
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
        .padding(.vertical, 8)
      }

      Divider().opacity(0.18)
      footerBar(targets: targets, canBento: canBento)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(shape.fill(.regularMaterial))
    .overlay(shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
    .clipShape(shape)
    .shadow(color: Color.black.opacity(0.28), radius: 18, x: -2, y: 6)
  }

  private var headerBar: some View {
    HStack(spacing: 6) {
      Image(systemName: "square.stack.3d.up.fill")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Color.accentColor)

      Text(
        store.selectedIDs.isEmpty
          ? L10n.SuperPin.shelfHeaderCount(store.count)
          : L10n.SuperPin.shelfHeaderSelected(store.selectedIDs.count, store.count)
      )
      .font(.system(size: 12, weight: .semibold))
      .foregroundStyle(LiquidGlassTokens.inkBody)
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
    .padding(.horizontal, 10)
    .frame(height: 40)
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
        Button {
          onOpenInBento(targets)
        } label: {
          Image(systemName: "square.grid.2x2")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(LiquidGlassTokens.inkBody)
            .frame(width: 28, height: 28)
            .liquidGlassControl(isActive: false, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .tip(L10n.SuperPin.shelfOpenBento)
      }

      Button {
        onOpenInCanvas(targets)
      } label: {
        HStack(spacing: 4) {
          Image(systemName: targets.count > 1 ? "rectangle.on.rectangle" : "pencil")
            .font(.system(size: 11, weight: .semibold))
          Text(targets.count > 1 ? L10n.SuperPin.shelfCombineCanvas : L10n.SuperPin.shelfEditSingle)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
        }
        .foregroundStyle(LiquidGlassTokens.inkOnAccent)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(Color.accentColor)
        )
      }
      .buttonStyle(.plain)
      .disabled(targets.isEmpty)
      .tip(targets.count > 1 ? L10n.SuperPin.shelfCombineCanvasHelp : L10n.SuperPin.shelfEditSingle)
    }
    .padding(.horizontal, 10)
    .frame(height: 48)
  }
}

// ============================================================================
// MARK: - 单张收纳卡片行
// ============================================================================

private struct PinShelfCardRow: View {
  let item: QuickAccessPinShelfItem
  let isSelected: Bool
  let dragItemsProvider: () -> [QuickAccessPinShelfItem]
  let onPrepareDragURLs: ([QuickAccessPinShelfItem]) -> [URL]
  let onDragStateChanged: (Bool) -> Void
  let onToggleSelect: (_ shift: Bool) -> Void
  let onRestore: () -> Void
  let onClose: () -> Void

  @State private var isHovering = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
    ZStack {
      HStack(spacing: 8) {
        Button {
          onToggleSelect(NSEvent.modifierFlags.contains(.shift))
        } label: {
          Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.65))
            .frame(width: 20, height: 20)
        }
        .buttonStyle(.plain)

        Image(nsImage: item.thumbnail)
          .resizable()
          .aspectRatio(contentMode: .fill)
          .frame(width: 52, height: 52)
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
          .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
          )

        VStack(alignment: .leading, spacing: 3) {
          Text(item.url.deletingPathExtension().lastPathComponent)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(LiquidGlassTokens.inkBody)
            .lineLimit(1)
            .truncationMode(.middle)

          HStack(spacing: 5) {
            if !item.pixelDimensionsText.isEmpty {
              Text(item.pixelDimensionsText)
                .font(.system(size: 10, weight: .regular))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            if item.isBeautifyEnabled {
              Image(systemName: "photo.artframe")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(Color.accentColor)
            }
          }
        }

        Spacer(minLength: 4)

        if isHovering {
          HStack(spacing: 4) {
            PinShelfIconButton(
              systemName: "arrow.up.left.square",
              help: L10n.SuperPin.shelfRestoreSingle,
              action: onRestore
            )
            PinShelfIconButton(
              systemName: "xmark",
              help: L10n.PreferencesQuickAccess.unpinAction,
              action: onClose
            )
          }
        }
      }
      .padding(.horizontal, 8)
      .frame(height: 68)
      .background(
        shape.fill(
          isSelected
            ? Color.accentColor.opacity(0.14)
            : (isHovering ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03))
        )
      )
      .overlay(
        shape.strokeBorder(
          isSelected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08),
          lineWidth: isSelected ? 1.25 : 0.75
        )
      )
      .clipShape(shape)

      // 覆盖中间缩略图+信息区，不遮挡左侧勾选与右侧按钮：
      // 单击选、双击还原、拖动 >= 4pt 发起多图原生拖拽。
      PinShelfDragBridge(
        dragItemsProvider: dragItemsProvider,
        onPrepareDragURLs: onPrepareDragURLs,
        onDragStateChanged: onDragStateChanged,
        onSingleClick: onToggleSelect,
        onDoubleClick: onRestore
      )
      .padding(.leading, 30)
      .padding(.trailing, isHovering ? 58 : 8)
    }
    .frame(height: 68)
    .onHover { isHovering = $0 }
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
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    ZStack {
      HStack(spacing: 5) {
        Image(systemName: "hand.draw")
          .font(.system(size: 11, weight: .semibold))
        Text(L10n.SuperPin.shelfDragOutCount(count))
          .font(.system(size: 11, weight: .semibold))
          .monospacedDigit()
          .lineLimit(1)
      }
      .foregroundStyle(LiquidGlassTokens.inkBody)
      .padding(.horizontal, 9)
      .frame(height: 28)
      .background(
        shape.fill(isHovering ? Color.primary.opacity(0.12) : Color.primary.opacity(0.06))
      )
      .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))

      PinShelfDragBridge(
        dragItemsProvider: itemsProvider,
        onPrepareDragURLs: onPrepareDragURLs,
        onDragStateChanged: onDragStateChanged,
        onSingleClick: nil,
        onDoubleClick: nil
      )
    }
    .fixedSize()
    .onHover { isHovering = $0 }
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
        .foregroundStyle(isActive ? Color.accentColor : LiquidGlassTokens.inkBody.opacity(isHovering ? 1 : 0.75))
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
    .onHover { isHovering = $0 }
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
  }
}

final class PinShelfDragSourceNSView: NSView, NSDraggingSource {
  var dragItemsProvider: (() -> [QuickAccessPinShelfItem])?
  var onPrepareDragURLs: (([QuickAccessPinShelfItem]) -> [URL])?
  var onDragStateChanged: ((Bool) -> Void)?
  var onSingleClick: ((_ shift: Bool) -> Void)?
  var onDoubleClick: (() -> Void)?

  private var mouseDownEvent: NSEvent?
  private var mouseDownPoint: NSPoint = .zero
  private var didStartDrag = false

  override var acceptsFirstResponder: Bool { false }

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
    let previewSize = NSSize(width: 96, height: 72)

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
      fraction: 0.94
    )
    NSColor.white.withAlphaComponent(0.75).setStroke()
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
