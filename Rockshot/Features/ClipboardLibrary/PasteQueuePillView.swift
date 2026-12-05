//
//  PasteQueuePillView.swift
//  Rockshot
//
//  [INPUT]: PasteQueueManager（pending / position / order / isCollecting / armedItemID / lastOutcome）；
//           ClipImageThumbnail 与 ClipVisualStyle（下一项预览图标）；ClipPasteService.requestAccessibility；
//           LiquidGlassSurface 的 liquidGlassSurface 修饰器；L10n.ClipboardLibrary 粘贴栈文案
//  [OUTPUT]: PasteQueuePillView（粘贴栈胶囊内容）、PasteQueuePillView.size
//  [POS]: 粘贴栈浮动 HUD 的 SwiftUI 内容，由 PasteQueuePanelController 托管在非激活面板里。
//         布局：下一项预览 + [n/N] 进度与标题 + 顺序 / 逆序切换 + 粘贴下一项 / 跳过 / 清空 + 连续收集 + 关闭。
//         深色玻璃 + 浅色墨水，不随系统外观变化。视图只读 PasteQueueManager 并回调它的方法，自己不存状态。
//         每个动作都是独立 Button，没有手势包在按钮祖先上。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

struct PasteQueuePillView: View {
  static let size = CGSize(width: 660, height: 64)

  @ObservedObject var manager: PasteQueueManager
  let onClose: () -> Void

  private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22, style: .continuous) }

  var body: some View {
    HStack(spacing: 10) {
      previewTile
      summary
      Spacer(minLength: 4)
      orderToggle
      Button(action: { manager.pasteNext() }) {
        Text(manager.canSendPaste ? L10n.ClipboardLibrary.stackPasteNext : L10n.ClipboardLibrary.stackCopyNext)
      }
      .buttonStyle(PillButtonStyle(prominent: true))
      .disabled(manager.pending.isEmpty)
      Button(action: { manager.skip() }) {
        Label(L10n.ClipboardLibrary.stackSkip, systemImage: "forward.end.fill")
          .labelStyle(.titleAndIcon)
      }
      .buttonStyle(PillButtonStyle())
      .disabled(manager.pending.isEmpty)
      iconButton("trash", help: L10n.ClipboardLibrary.stackClear, isOn: false) { manager.clear() }
        .disabled(manager.pending.isEmpty)
      iconButton("square.stack.3d.up.fill", help: L10n.ClipboardLibrary.stackCollect, isOn: manager.isCollecting) {
        manager.toggleCollecting()
      }
      iconButton("xmark", help: L10n.ClipboardLibrary.stackClose, isOn: false, action: onClose)
    }
    .padding(.horizontal, 12)
    .frame(width: Self.size.width, height: Self.size.height)
    .clipShape(shape)
    .liquidGlassSurface(
      shape: shape,
      substrate: LiquidGlassTokens.baseDarkness,
      tint: 0.04,
      highlight: .none,
      withRimLighting: true
    )
    // 悬浮在任意内容之上，固定深色玻璃与浅色墨水。
    .environment(\.colorScheme, .dark)
    .foregroundStyle(LiquidGlassTokens.inkOverlay)
  }

  // ============================================================
  // MARK: - Pieces
  // ============================================================

  @ViewBuilder
  private var previewTile: some View {
    ZStack {
      if let next = manager.nextItem {
        if ClipVisualStyle.isImage(next) {
          ClipImageThumbnail(item: next, cornerRadius: 10, inset: 0)
        } else {
          RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ClipVisualStyle.tint(for: next).opacity(0.22))
          Image(systemName: ClipVisualStyle.icon(for: next))
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(ClipVisualStyle.tint(for: next))
        }
      } else {
        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1))
        Image(systemName: "square.stack.3d.up.fill")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(manager.isCollecting ? Color.accentColor : Color.white.opacity(0.7))
      }
    }
    .frame(width: 40, height: 40)
    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
  }

  private var summary: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let next = manager.nextItem {
        HStack(spacing: 6) {
          Text("\(manager.position)/\(manager.totalCount)")
            .font(.system(size: 12.5, weight: .bold).monospacedDigit())
            .padding(.horizontal, 6)
            .frame(height: 18)
            .background(Capsule().fill(Color.white.opacity(0.16)))
          Text(next.title)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
        }
        hintLine
      } else {
        Text(L10n.ClipboardLibrary.stackCollectingEmpty)
          .font(.system(size: 12.5, weight: .medium))
          .foregroundStyle(LiquidGlassTokens.inkOverlay.opacity(0.78))
          .lineLimit(2)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  /// 第二行提示：手动复制后提醒按 ⌘V；没有辅助功能权限时给授权入口；已上膛时提示直接按 ⌘V。
  @ViewBuilder
  private var hintLine: some View {
    if manager.lastOutcome.isManualCopy {
      hintText(L10n.ClipboardLibrary.stackHintManual)
    } else if !manager.canSendPaste {
      HStack(spacing: 6) {
        hintText(L10n.ClipboardLibrary.stackHintNeedsAccess)
        Button(L10n.ClipboardLibrary.stackHintAllow) { ClipPasteService.requestAccessibility() }
          .buttonStyle(.plain)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(Color.accentColor)
      }
    } else if manager.armedItemID != nil {
      hintText(L10n.ClipboardLibrary.stackHintArmed)
    }
  }

  private func hintText(_ text: String) -> some View {
    Text(text)
      .font(.system(size: 11, weight: .medium))
      .foregroundStyle(LiquidGlassTokens.inkOverlay.opacity(0.62))
      .lineLimit(1)
  }

  private var orderToggle: some View {
    Button(action: { manager.toggleOrder() }) {
      Label(
        manager.order == .fifo ? L10n.ClipboardLibrary.stackOrderFIFO : L10n.ClipboardLibrary.stackOrderLIFO,
        systemImage: manager.order == .fifo ? "arrow.down.to.line" : "arrow.up.to.line"
      )
      .labelStyle(.titleAndIcon)
    }
    .buttonStyle(PillButtonStyle())
    .tip(L10n.ClipboardLibrary.stackOrderTip)
  }

  private func iconButton(_ symbol: String, help: String, isOn: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .semibold))
    }
    .buttonStyle(PillButtonStyle(prominent: isOn, isCompact: true))
    .tip(help)
  }
}

// ============================================================
// MARK: - Button style
// ============================================================

private extension Optional where Wrapped == PasteQueueOutcome {
  var isManualCopy: Bool {
    if case .copiedForManualPaste = self { return true }
    return false
  }
}

/// 胶囊按钮：主按钮用强调色，其余是半透明白。按下缩放，禁用时变淡。
private struct PillButtonStyle: ButtonStyle {
  var prominent = false
  var isCompact = false

  @Environment(\.isEnabled) private var isEnabled

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 12.5, weight: .semibold))
      .padding(.horizontal, isCompact ? 0 : 11)
      .frame(width: isCompact ? 28 : nil, height: 28)
      .background(
        Capsule(style: .continuous)
          .fill(prominent ? Color.accentColor : Color.white.opacity(configuration.isPressed ? 0.24 : 0.13))
      )
      .contentShape(Capsule(style: .continuous))
      .scaleEffect(configuration.isPressed ? 0.96 : 1)
      .opacity(isEnabled ? 1 : 0.4)
      .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
  }
}
