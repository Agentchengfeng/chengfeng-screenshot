//
//  OCRPendingResultPrompt.swift
//  Rockshot
//
//  Floating card for OCR results that need a click. A late result stays until clicked or
//  closed; a structured result (table, code) offers one-click copy actions and fades after
//  a short while. It needs no notification permission and keeps the text in memory only.
//
/**
 * [INPUT]: 依赖 L10n.OCR 与 L10n.SmartOCR 的文案；依赖 OCRNotificationContent.preview；依赖 OCRDelivery.swift 的 OCRStructuredAction
 * [OUTPUT]: 导出 OCRPendingResultPrompt.shared（showCopy、showTranslation、showStructured）
 * [POS]: Features/Capture 的 OCR 结果卡。同一块面板承载「迟到结果」与「结构化结果」两种场景，由 Action 列表决定按钮；纯文本快路径从不经过这里。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

@MainActor
final class OCRPendingResultPrompt {
  static let shared = OCRPendingResultPrompt()

  /// One button on the card. The first action is the primary one.
  struct Action {
    let title: String
    let systemImage: String?
    let handler: () -> Void
  }

  fileprivate static let panelWidth: CGFloat = 380
  /// Same slot as the OCR link prompt, above the bottom-center toasts.
  private static let bottomMargin: CGFloat = 100
  /// A structured card sits above the link prompt so the two never overlap.
  private static let structuredBottomMargin: CGFloat = 230
  static let structuredLifetime: TimeInterval = 10

  private var panel: NSPanel?
  private var dismissTask: Task<Void, Never>?

  private init() {}

  func showCopy(text: String, onCopy: @escaping () -> Void) {
    show(
      title: L10n.OCR.pendingTitle,
      message: L10n.OCR.pendingCopyMessage,
      preview: OCRNotificationContent.preview(text),
      actions: [Action(title: L10n.OCR.pendingCopyAction, systemImage: nil, handler: onCopy)]
    )
  }

  func showTranslation(sourceText: String, onTranslate: @escaping () -> Void) {
    show(
      title: L10n.OCR.pendingTitle,
      message: L10n.OCR.pendingTranslateMessage,
      preview: OCRNotificationContent.preview(sourceText),
      actions: [Action(title: L10n.OCR.pendingTranslateAction, systemImage: nil, handler: onTranslate)]
    )
  }

  /// Offers the one-click copies for a detected table or code block.
  func showStructured(
    content: OCRStructuredContent,
    previewText: String,
    onAction: @escaping (OCRStructuredAction) -> Void
  ) {
    let actions = content.actions.map { action in
      Action(title: action.title, systemImage: action.systemImage) { onAction(action) }
    }
    show(
      title: content.cardTitle,
      message: content.cardSummary,
      headerIcon: content.headerIcon,
      preview: Self.structuredPreview(previewText),
      usesMonospacedPreview: true,
      actions: actions,
      bottomMargin: Self.structuredBottomMargin,
      autoDismissAfter: Self.structuredLifetime
    )
  }

  private static func structuredPreview(_ text: String) -> String {
    let lines = text
      .split(separator: "\n", omittingEmptySubsequences: true)
      .prefix(3)
      .map { String($0.prefix(80)) }
    return lines.joined(separator: "\n")
  }

  private func show(
    title: String,
    message: String,
    headerIcon: String? = nil,
    preview: String,
    usesMonospacedPreview: Bool = false,
    actions: [Action],
    bottomMargin: CGFloat? = nil,
    autoDismissAfter: TimeInterval? = nil
  ) {
    let mouseLocation = NSEvent.mouseLocation
    guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })
      ?? NSScreen.main ?? NSScreen.screens.first
    else { return }

    close()

    let view = OCRPendingResultView(
      title: title,
      message: message,
      headerIcon: headerIcon,
      preview: preview,
      usesMonospacedPreview: usesMonospacedPreview,
      actions: actions.map { action in
        Action(title: action.title, systemImage: action.systemImage) { [weak self] in
          self?.close()
          action.handler()
        }
      },
      onClose: { [weak self] in self?.close() }
    )
    let hostingView = NSHostingView(rootView: view)
    let size = CGSize(width: Self.panelWidth, height: hostingView.fittingSize.height)
    let visibleFrame = screen.visibleFrame
    let frame = CGRect(
      x: visibleFrame.midX - size.width / 2,
      y: visibleFrame.minY + (bottomMargin ?? Self.bottomMargin),
      width: size.width,
      height: size.height
    )

    let newPanel = NSPanel(
      contentRect: frame,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    newPanel.level = .statusBar
    newPanel.isOpaque = false
    newPanel.backgroundColor = .clear
    newPanel.hasShadow = true
    newPanel.hidesOnDeactivate = false
    newPanel.isMovableByWindowBackground = true
    newPanel.becomesKeyOnlyIfNeeded = true
    newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    CaptureChromeWindowRegistry.configureAppWindow(newPanel)
    newPanel.contentView = hostingView
    newPanel.orderFrontRegardless()
    panel = newPanel
    DiagnosticLogger.shared.log(.info, .ocr, "OCR pending result prompt shown")

    if let autoDismissAfter {
      dismissTask = Task { [weak self, weak newPanel] in
        try? await Task.sleep(nanoseconds: UInt64(autoDismissAfter * 1_000_000_000))
        guard !Task.isCancelled, let self, let newPanel, self.panel === newPanel else { return }
        self.close()
      }
    }
  }

  private func close() {
    dismissTask?.cancel()
    dismissTask = nil
    panel?.orderOut(nil)
    panel = nil
  }
}

private struct OCRPendingResultView: View {
  let title: String
  let message: String
  let headerIcon: String?
  let preview: String
  let usesMonospacedPreview: Bool
  let actions: [OCRPendingResultPrompt.Action]
  let onClose: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 8) {
        if let headerIcon {
          Image(systemName: headerIcon)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.accentColor)
            .frame(width: 24, height: 24)
            .background(Color.accentColor.opacity(0.12), in: Radius.rect(Radius.tile))
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(title)
            .font(.system(size: 13, weight: .semibold))
          Text(message)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 6)
        Button(action: onClose) {
          Image(systemName: "xmark")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.secondary)
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.Common.close)
      }

      if usesMonospacedPreview {
        Text(verbatim: preview)
          .font(.system(size: 11, design: .monospaced))
          .lineLimit(3)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 8)
          .padding(.vertical, 6)
          .background(Color.primary.opacity(0.05), in: Radius.rect(Radius.tile))
      } else {
        Text(verbatim: preview)
          .font(.system(size: 12))
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
      }

      if actions.count > 1 {
        VStack(spacing: 6) {
          ForEach(Array(actions.enumerated()), id: \.offset) { index, action in
            actionButton(action, isPrimary: index == 0, fillsWidth: true)
          }
        }
      } else if let action = actions.first {
        HStack {
          Spacer()
          actionButton(action, isPrimary: true, fillsWidth: false)
        }
      }
    }
    .padding(12)
    .frame(width: OCRPendingResultPrompt.panelWidth, alignment: .leading)
    .background(.regularMaterial, in: Radius.rect(Radius.panel))
    .overlay(Radius.rect(Radius.panel).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
  }

  @ViewBuilder
  private func actionButton(
    _ action: OCRPendingResultPrompt.Action,
    isPrimary: Bool,
    fillsWidth: Bool
  ) -> some View {
    let button = Button(action: action.handler) {
      HStack(spacing: 6) {
        if let systemImage = action.systemImage {
          Image(systemName: systemImage)
        }
        Text(action.title)
      }
      .frame(maxWidth: fillsWidth ? .infinity : nil)
    }
    .controlSize(.small)
    if isPrimary {
      button.buttonStyle(.borderedProminent)
    } else {
      button.buttonStyle(.bordered)
    }
  }
}
