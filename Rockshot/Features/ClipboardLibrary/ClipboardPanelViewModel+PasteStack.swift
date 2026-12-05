//
//  ClipboardPanelViewModel+PasteStack.swift
//  Rockshot
//
//  [INPUT]: ClipboardPanelViewModel（selectedItems / focusedItem / flatItems / markCopied / closeRequests）；
//           PasteQueueManager（enqueue / toggleCollecting）；PasteQueuePanelController（HUD 激活）；
//           ClipPasteService（copyAIOptimizedImage / copyMarkdown）；AppToastManager
//  [OUTPUT]: 视图模型扩展：addToPasteStack、toggleLiveCollect、copyAIOptimizedImage、copyMarkdown、canCopyAIImage
//  [POS]: 面板到粘贴栈与 AI 复制的唯一入口层。ClipboardPanelViewModel 本体已近 800 行，
//         这些动作按「面板意图 → 服务」拆出来，菜单、多选栏、⌘⇧S / ⌘⇧C / ⌘⇧M 都只调这里。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Combine
import Foundation

extension ClipboardPanelViewModel {
  /// 粘贴栈的目标：给了条目且它在多选里 → 整个多选；给了条目 → 该条目；没给 → 多选，没有多选取焦点。
  /// 顺序始终是面板当前显示顺序（从新到旧）。
  func pasteStackTargets(for item: ClipFeedItem? = nil) -> [ClipFeedItem] {
    if let item {
      return selectedIDs.contains(item.id) && selectedIDs.count > 1 ? selectedItems : [item]
    }
    if !selectedIDs.isEmpty { return selectedItems }
    return focusedItem.map { [$0] } ?? []
  }

  /// 加入粘贴栈。栈按「加入顺序」粘贴：多选时按从旧到新入栈，贴出来与时间顺序一致。
  func addToPasteStack(_ item: ClipFeedItem? = nil) {
    let targets = pasteStackTargets(for: item).sorted { $0.date < $1.date }
    guard !targets.isEmpty else { return }
    let added = PasteQueueManager.shared.enqueue(targets)
    PasteQueuePanelController.shared.activate()
    if added > 0 {
      AppToastManager.shared.show(
        message: L10n.ClipboardLibrary.stackAdded(added),
        style: .success,
        duration: 1.6,
        variant: .compact
      )
    }
    clearSelection()
    if !isPinned { closeRequests.send() }
  }

  /// 连续收集开关：开启后新复制的内容和截图自动入栈。
  func toggleLiveCollect() {
    PasteQueuePanelController.shared.activate()
    PasteQueueManager.shared.toggleCollecting()
  }

  var isLiveCollecting: Bool { PasteQueueManager.shared.isCollecting }

  func canCopyAIImage(_ item: ClipFeedItem) -> Bool {
    ClipPasteService.canCopyAsAIImage(item)
  }

  /// 复制长边 ≤ 1568px 的 PNG。大图在后台线程缩放，结果出来前面板不卡。
  func copyAIOptimizedImage(_ item: ClipFeedItem? = nil) {
    guard let target = item ?? focusedItem, ClipPasteService.canCopyAsAIImage(target) else { return }
    Task { [weak self] in
      let result = await ClipPasteService.copyAIOptimizedImage(target)
      guard let self else { return }
      if let result {
        markCopied(target)
        AppToastManager.shared.show(
          message: L10n.ClipboardLibrary.aiImageCopied(result.width, result.height),
          style: .success,
          duration: 1.8,
          variant: .compact
        )
      } else {
        AppToastManager.shared.show(
          message: L10n.ClipboardLibrary.aiCopyFailed,
          style: .warning,
          duration: 1.8,
          variant: .compact
        )
      }
    }
  }

  func copyMarkdown(_ item: ClipFeedItem? = nil) {
    guard let target = item ?? focusedItem else { return }
    if ClipPasteService.copyMarkdown(target) {
      markCopied(target)
      AppToastManager.shared.show(
        message: L10n.ClipboardLibrary.aiMarkdownCopied,
        style: .success,
        duration: 1.4,
        variant: .compact
      )
    } else {
      AppToastManager.shared.show(
        message: L10n.ClipboardLibrary.aiCopyFailed,
        style: .warning,
        duration: 1.8,
        variant: .compact
      )
    }
  }
}
