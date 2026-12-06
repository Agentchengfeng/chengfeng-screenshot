/**
 * [INPUT]: 依赖 Foundation、CoreGraphics 与 AppKit 的 NSImage/CGRect；不依赖窗口或视图。
 * [OUTPUT]: 提供 QuickAccessPinShelfItem、QuickAccessPinShelfLayout（右侧边收起/展开几何与右缘吸附判定）
 *           与 QuickAccessPinShelfStore（收纳列表、多选、批量拖出目标解析）。
 * [POS]: 右侧边钉图收纳堆叠栈（Pin Shelf）的纯规则与状态源。替代原先散落三边的细条折叠，
 *        让多张收纳钉图汇聚到右侧一个统一堆叠栈，支持多选、批量拖出外部应用与一键合入画布。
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
  static let collapsedWidth: CGFloat = 46
  static let expandedWidth: CGFloat = 248
  static let expandedRightInset: CGFloat = 10
  static let screenVerticalMargin: CGFloat = 14
  /// 拖拽钉图贴近右缘多少 pt 时触发收纳进右侧栈。
  static let rightSnapTolerance: CGFloat = 12
  /// 展开态鼠标退出迟滞边距，避免抽屉边界抖动。
  static let hoverExitHysteresis: CGFloat = 14

  private static let headerHeight: CGFloat = 40
  private static let footerHeight: CGFloat = 48
  private static let cardRowHeight: CGFloat = 76
  private static let cardRowSpacing: CGFloat = 8
  private static let listVerticalPadding: CGFloat = 14
  private static let maxExpandedHeight: CGFloat = 540

  static func collapsedSize(itemCount: Int) -> CGSize {
    let clampedCount = max(itemCount, 1)
    let extraLayers = CGFloat(min(clampedCount - 1, 3))
    let height = 84 + extraLayers * 10
    return CGSize(width: collapsedWidth, height: height)
  }

  static func expandedSize(itemCount: Int, visibleHeight: CGFloat) -> CGSize {
    let count = max(itemCount, 1)
    let listHeight = CGFloat(count) * cardRowHeight
      + CGFloat(max(count - 1, 0)) * cardRowSpacing
      + listVerticalPadding
    let desired = headerHeight + listHeight + footerHeight
    let maxAllowed = max(220, min(maxExpandedHeight, visibleHeight - screenVerticalMargin * 2))
    let height = min(max(desired, 196), maxAllowed)
    return CGSize(width: expandedWidth, height: height.rounded())
  }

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
  @Published var isExpanded = false
  @Published var isPinnedOpen = false
  @Published var isDraggingOut = false

  private var lastSelectionAnchorID: UUID?

  var isEmpty: Bool { items.isEmpty }
  var count: Int { items.count }

  /// 当前批量操作（合并画布 / 底部拖拽把手 / 复制）作用的条目：有勾选走勾选，否则走全部。
  var actionTargetItems: [QuickAccessPinShelfItem] {
    guard !selectedIDs.isEmpty else { return items }
    let selected = items.filter { selectedIDs.contains($0.id) }
    return selected.isEmpty ? items : selected
  }

  var areAllSelected: Bool {
    !items.isEmpty && selectedIDs.count == items.count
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
        selectedIDs.insert(items[idx].id)
      }
      return
    }

    if selectedIDs.contains(id) {
      selectedIDs.remove(id)
    } else {
      selectedIDs.insert(id)
    }
    lastSelectionAnchorID = id
  }

  func toggleSelectAll() {
    if areAllSelected {
      selectedIDs.removeAll()
    } else {
      selectedIDs = Set(items.map(\.id))
    }
  }

  /// 从某张卡片发起拖拽时，解析实际打包拖出的条目：
  /// 若该卡片在多选集合中且多选数 >= 2，则一次拖出全部已选；否则仅拖出当前卡片。
  func dragItems(startingFrom id: UUID) -> [QuickAccessPinShelfItem] {
    if selectedIDs.contains(id), selectedIDs.count > 1 {
      return items.filter { selectedIDs.contains($0.id) }
    }
    return items.first(where: { $0.id == id }).map { [$0] } ?? []
  }
}
