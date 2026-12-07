/**
 * [INPUT]: 依赖 Foundation、CoreGraphics 与 AppKit 的 NSImage/CGRect；不依赖窗口或视图。
 * [OUTPUT]: 提供 QuickAccessPinShelfItem、QuickAccessPinShelfLayout（右侧边收起/展开可见矩形、
 *           透明物理滑出画布 envelopeFrame 与右缘吸附判定）与 QuickAccessPinShelfStore（收纳列表、顺序多选、批量拖出目标解析）。
 * [POS]: 右侧边钉图收纳堆叠栈（Pin Shelf）的纯规则与状态源。固定透明窗口包络让展开/收起完全由
 *        GPU 物理弹簧滑出驱动，不再逐帧重设 NSWindow 尺寸。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Combine
import CoreGraphics
import Foundation

// ============================================================================
// MARK: - 收纳条目
// ============================================================================

struct QuickAccessPinShelfItem: Identifiable {
  let id: UUID
  var url: URL
  /// 当前钉图展示的图像（受边框美化开关影响）。
  var displayImage: NSImage
  /// 去掉自动默认背景后的干净原图（用于多图合入同一画布，避免双重渐变边框）。
  var cleanImage: NSImage
  var thumbnail: NSImage
  var isBeautifyEnabled: Bool
  let tuckedAt: Date

  var pixelDimensionsText: String {
    let rep = displayImage.representations.first
    let width = rep?.pixelsWide ?? Int(displayImage.size.width.rounded())
    let height = rep?.pixelsHigh ?? Int(displayImage.size.height.rounded())
    guard width > 0, height > 0 else { return "" }
    return "\(width)×\(height)"
  }
}

// ============================================================================
// MARK: - 右侧收纳栈几何布局（纯函数，易于单测）
// ============================================================================

nonisolated enum QuickAccessPinShelfLayout {
  static let collapsedWidth: CGFloat = 54
  static let expandedWidth: CGFloat = 272
  static let expandedRightInset: CGFloat = 12
  /// 透明画布在抽屉左侧与上下预留的阴影安全边距，避免投影被 NSPanel 裁切。
  static let shadowLeadingMargin: CGFloat = 26
  static let shadowVerticalMargin: CGFloat = 20
  static let screenVerticalMargin: CGFloat = 14
  /// 拖拽钉图贴近右缘多少 pt 时触发收纳进右侧栈。
  static let rightSnapTolerance: CGFloat = 12
  /// 展开态鼠标退出迟滞边距，避免抽屉边界误收起。
  static let hoverExitHysteresis: CGFloat = 16

  private static let headerHeight: CGFloat = 42
  private static let footerHeight: CGFloat = 48
  private static let cardRowHeight: CGFloat = 106
  private static let cardRowSpacing: CGFloat = 10
  private static let listVerticalPadding: CGFloat = 18
  private static let maxExpandedHeight: CGFloat = 580

  static func collapsedSize(itemCount: Int) -> CGSize {
    let clampedCount = max(itemCount, 1)
    let extraLayers = CGFloat(min(clampedCount - 1, 2))
    let height = 96 + extraLayers * 8
    return CGSize(width: collapsedWidth, height: height)
  }

  static func expandedSize(itemCount: Int, visibleHeight: CGFloat) -> CGSize {
    let count = max(itemCount, 1)
    let listHeight = CGFloat(count) * cardRowHeight
      + CGFloat(max(count - 1, 0)) * cardRowSpacing
      + listVerticalPadding
    let desired = headerHeight + listHeight + footerHeight
    let maxAllowed = max(240, min(maxExpandedHeight, visibleHeight - screenVerticalMargin * 2))
    let height = min(max(desired, 224), maxAllowed)
    return CGSize(width: expandedWidth, height: height.rounded())
  }

  /// 返回收起态或展开态的「实际可见区域」屏幕坐标（供悬停命中测试与单测使用）。
  static func panelFrame(
    itemCount: Int,
    isExpanded: Bool,
    anchorY: CGFloat?,
    screenFrame: CGRect,
    visibleFrame: CGRect
  ) -> CGRect {
    let size = isExpanded
      ? expandedSize(itemCount: itemCount, visibleHeight: visibleFrame.height)
      : collapsedSize(itemCount: itemCount)

    let centerY = anchorY ?? visibleFrame.midY
    let minY = visibleFrame.minY + screenVerticalMargin
    let maxY = max(minY, visibleFrame.maxY - size.height - screenVerticalMargin)
    let y = min(max(centerY - size.height / 2, minY), maxY)
    let x = isExpanded
      ? screenFrame.maxX - size.width - expandedRightInset
      : screenFrame.maxX - size.width

    return CGRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
  }

  /// 返回透明 NSPanel 的固定包络画布（紧贴右屏边缘、覆盖收起态与展开态及其投影）。
  /// 展开/收起时不改窗口尺寸，只由 SwiftUI 弹簧在画布内平滑滑出/收回，实现 120fps 真实物理动画。
  static func envelopeFrame(
    itemCount: Int,
    anchorY: CGFloat?,
    screenFrame: CGRect,
    visibleFrame: CGRect
  ) -> CGRect {
    let expanded = panelFrame(
      itemCount: itemCount,
      isExpanded: true,
      anchorY: anchorY,
      screenFrame: screenFrame,
      visibleFrame: visibleFrame
    )
    let width = expandedWidth + expandedRightInset + shadowLeadingMargin
    let rawMinY = expanded.minY - shadowVerticalMargin
    let rawMaxY = expanded.maxY + shadowVerticalMargin
    let clampedMinY = max(visibleFrame.minY, rawMinY)
    let clampedMaxY = min(visibleFrame.maxY, rawMaxY)
    let height = max(expanded.height, clampedMaxY - clampedMinY)
    let x = screenFrame.maxX - width
    return CGRect(x: x.rounded(), y: clampedMinY.rounded(), width: width.rounded(), height: height.rounded())
  }

  /// 将 AppKit 屏幕坐标中的子矩形（收起态胶囊或展开态抽屉）换算为 SwiftUI `ZStack(alignment: .trailing)`
  /// 内相对 `envelope` 垂直中线的偏移量（向下为正），保证视觉胶囊与点击/悬停命中框 1:1 对齐。
  static func swiftUIVerticalOffset(for rect: CGRect, in envelope: CGRect) -> CGFloat {
    envelope.midY - rect.midY
  }

  /// 拖拽钉图结束时判断是否应磁吸收纳进右侧栈；若右侧紧挨副屏则不误触发。
  static func shouldSnapToRightShelf(
    windowFrame: CGRect,
    screenFrame: CGRect,
    visibleFrame: CGRect,
    otherScreenFrames: [CGRect] = []
  ) -> Bool {
    guard windowFrame.width < visibleFrame.width * 0.9 else { return false }
    let hasRightNeighbor = otherScreenFrames.contains { other in
      abs(other.minX - screenFrame.maxX) <= 1
        && other.maxY > windowFrame.minY
        && other.minY < windowFrame.maxY
    }
    guard !hasRightNeighbor else { return false }
    return windowFrame.maxX >= screenFrame.maxX - rightSnapTolerance
  }
}

// ============================================================================
// MARK: - 收纳栈状态源
// ============================================================================

@MainActor
final class QuickAccessPinShelfStore: ObservableObject {
  @Published private(set) var items: [QuickAccessPinShelfItem] = []
  @Published private(set) var selectedIDs: Set<UUID> = []
  /// 记录多选顺序，以便卡片展示 1/2/3 序号并按勾选顺序送入拼图与画布。
  @Published private(set) var selectedOrder: [UUID] = []
  @Published var isExpanded = false
  @Published var isPinnedOpen = false
  @Published var isDraggingOut = false
  /// 当前锚定屏幕算出的展开抽屉精确高度（多屏一致，不依赖 NSScreen.main）。
  @Published var expandedHeight: CGFloat = 224
  /// 收起态胶囊在透明包络画布内的 SwiftUI 垂直偏移（与 `visibleShelfRect(isExpanded: false)` 1:1 对齐）。
  @Published var collapsedOffsetY: CGFloat = 0
  /// 展开态抽屉在透明包络画布内的 SwiftUI 垂直偏移（与 `visibleShelfRect(isExpanded: true)` 1:1 对齐）。
  @Published var expandedOffsetY: CGFloat = 0

  private var lastSelectionAnchorID: UUID?

  var isEmpty: Bool { items.isEmpty }
  var count: Int { items.count }

  /// 当前批量操作（合并画布 / 拼图 / 底部拖拽把手）作用的条目：有勾选按勾选顺序，否则走全部。
  var actionTargetItems: [QuickAccessPinShelfItem] {
    guard !selectedIDs.isEmpty else { return items }
    let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
    let ordered = selectedOrder.compactMap { byID[$0] }
    if !ordered.isEmpty { return ordered }
    let selected = items.filter { selectedIDs.contains($0.id) }
    return selected.isEmpty ? items : selected
  }

  var areAllSelected: Bool {
    !items.isEmpty && selectedIDs.count == items.count
  }

  /// 返回条目在多选中的 1-based 序号；未选中返回 nil。
  func selectionNumber(for id: UUID) -> Int? {
    guard selectedIDs.contains(id) else { return nil }
    return selectedOrder.firstIndex(of: id).map { $0 + 1 }
  }

  func upsert(_ item: QuickAccessPinShelfItem) {
    if let existingIndex = items.firstIndex(where: { $0.id == item.id }) {
      items[existingIndex] = item
    } else {
      items.insert(item, at: 0)
    }
  }

  @discardableResult
  func remove(id: UUID) -> QuickAccessPinShelfItem? {
    guard let index = items.firstIndex(where: { $0.id == id }) else { return nil }
    let removed = items.remove(at: index)
    selectedIDs.remove(id)
    selectedOrder.removeAll { $0 == id }
    if lastSelectionAnchorID == id { lastSelectionAnchorID = nil }
    if items.isEmpty {
      isExpanded = false
      isPinnedOpen = false
    }
    return removed
  }

  func removeAll() {
    items.removeAll()
    selectedIDs.removeAll()
    selectedOrder.removeAll()
    lastSelectionAnchorID = nil
    isExpanded = false
    isPinnedOpen = false
  }

  /// 卡片点击选择：支持普通切换（多选友好）、⌘ 加减选与 ⇧ 区间连选。
  func handleSelection(id: UUID, shift: Bool = false) {
    guard items.contains(where: { $0.id == id }) else { return }
    if shift,
       let anchor = lastSelectionAnchorID,
       let anchorIndex = items.firstIndex(where: { $0.id == anchor }),
       let targetIndex = items.firstIndex(where: { $0.id == id }) {
      let lower = min(anchorIndex, targetIndex)
      let upper = max(anchorIndex, targetIndex)
      for idx in lower...upper {
        let candidate = items[idx].id
        if selectedIDs.insert(candidate).inserted {
          selectedOrder.append(candidate)
        }
      }
      return
    }

    if selectedIDs.contains(id) {
      selectedIDs.remove(id)
      selectedOrder.removeAll { $0 == id }
    } else {
      selectedIDs.insert(id)
      selectedOrder.append(id)
    }
    lastSelectionAnchorID = id
  }

  func toggleSelectAll() {
    if areAllSelected {
      selectedIDs.removeAll()
      selectedOrder.removeAll()
    } else {
      selectedOrder = items.map(\.id)
      selectedIDs = Set(selectedOrder)
    }
  }

  /// 从某张卡片发起拖拽时，解析实际打包拖出的条目：
  /// 若该卡片在多选集合中且多选数 >= 2，则按勾选顺序一次拖出全部已选；否则仅拖出当前卡片。
  func dragItems(startingFrom id: UUID) -> [QuickAccessPinShelfItem] {
    if selectedIDs.contains(id), selectedIDs.count > 1 {
      return actionTargetItems
    }
    return items.first(where: { $0.id == id }).map { [$0] } ?? []
  }
}
