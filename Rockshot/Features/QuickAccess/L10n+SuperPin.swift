/**
 * [INPUT]: 依赖 L10n.string 的分片查表；键前缀 quick-access. 落在 Features/QuickAccess.xcstrings。
 * [OUTPUT]: 提供 L10n.SuperPin：穿透临摹、像素放大镜、钉图 OCR、边缘折叠的界面文案。
 * [POS]: 超级钉图的本地文案入口。不改共享的 L10n.swift，钉图视图、折叠条与 HUD 都从这里取字。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

extension L10n {
  nonisolated enum SuperPin {
    static let ghostEnter = L10n.string(
      "quick-access.super-pin.ghost-enter",
      defaultValue: "Click-through overlay (T)",
      comment: "Pinned screenshot tooltip: make the pin translucent and let clicks pass through to the app below"
    )
    static let ghostExit = L10n.string(
      "quick-access.super-pin.ghost-exit",
      defaultValue: "Exit click-through (T, or hold ⌥)",
      comment: "Pinned screenshot tooltip on the corner pill that leaves click-through mode"
    )
    static let ghostShort = L10n.string(
      "quick-access.super-pin.ghost-short",
      defaultValue: "Click-through",
      comment: "Short HUD suffix shown after the opacity percent while the pin lets clicks pass through"
    )
    static let pixelShort = L10n.string(
      "quick-access.super-pin.pixel-short",
      defaultValue: "Pixels",
      comment: "Short HUD suffix shown after the zoom percent when the pin renders crisp pixels"
    )
    static let recognizeText = L10n.string(
      "quick-access.super-pin.ocr",
      defaultValue: "Copy text (O)",
      comment: "Pinned screenshot tooltip: recognize the text in the pinned image and copy it"
    )
    static let recognizing = L10n.string(
      "quick-access.super-pin.recognizing",
      defaultValue: "Recognizing…",
      comment: "Pinned screenshot HUD while text recognition runs"
    )
    static let copiedText = L10n.string(
      "quick-access.super-pin.copied-text",
      defaultValue: "Text copied",
      comment: "Pinned screenshot HUD after recognized text was copied to the clipboard"
    )
    static let noText = L10n.string(
      "quick-access.super-pin.no-text",
      defaultValue: "No text found",
      comment: "Pinned screenshot HUD when text recognition found nothing"
    )
    static let collapse = L10n.string(
      "quick-access.super-pin.collapse",
      defaultValue: "Tuck to screen edge (E)",
      comment: "Pinned screenshot tooltip: collapse the pin into a small tab on the nearest screen edge"
    )
    static let expand = L10n.string(
      "quick-access.super-pin.expand",
      defaultValue: "Show pinned screenshot",
      comment: "Accessibility label of the screen-edge tab that restores a collapsed pin"
    )
  }
}
