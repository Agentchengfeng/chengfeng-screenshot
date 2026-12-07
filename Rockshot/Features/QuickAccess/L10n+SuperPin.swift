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
      defaultValue: "Tuck into right shelf (E)",
      comment: "Pinned screenshot tooltip: tuck the pin into the right-edge shelf stack"
    )
    static let expand = L10n.string(
      "quick-access.super-pin.expand",
      defaultValue: "Show pinned screenshot",
      comment: "Accessibility label of the shelf item that restores a tucked pin"
    )
    static var liveTextToggle: String {
      L10n.string(
        "quick-access.super-pin.live-text-toggle",
        defaultValue: "Select text on pin (L, or hold ⌘)",
        comment: "Pinned screenshot tooltip: toggle Live Text selection mode"
      )
    }
    static var liveTextActiveHUD: String {
      L10n.string(
        "quick-access.super-pin.live-text-active",
        defaultValue: "Text selection · Esc to exit",
        comment: "HUD shown when Live Text selection mode is enabled on a pin"
      )
    }
    static var quickAnnotateToggle: String {
      L10n.string(
        "quick-access.super-pin.quick-annotate",
        defaultValue: "Annotate on pin (A)",
        comment: "Pinned screenshot tooltip: draw quick annotations directly on the pin"
      )
    }
    static var annotatedHUD: String {
      L10n.string(
        "quick-access.super-pin.annotated-hud",
        defaultValue: "Pin updated",
        comment: "HUD shown after committing quick annotations onto a pin"
      )
    }
    static var copyImage: String {
      L10n.string(
        "quick-access.super-pin.copy-image",
        defaultValue: "Copy Image",
        comment: "Context menu item on a pinned window to copy the pinned image"
      )
    }
    static var copiedImageHUD: String {
      L10n.string(
        "quick-access.super-pin.copied-image-hud",
        defaultValue: "Image copied",
        comment: "HUD shown after copying a pinned image to clipboard"
      )
    }
    static var savedImageHUD: String {
      L10n.string(
        "quick-access.super-pin.saved-image-hud",
        defaultValue: "Saved",
        comment: "HUD shown after saving a pinned image to disk"
      )
    }
    static var openInAnnotate: String {
      L10n.string(
        "quick-access.super-pin.open-in-annotate",
        defaultValue: "Open in Annotate",
        comment: "Context menu item on a pinned window to open it in the full Annotate editor"
      )
    }
    static var moveBarHelp: String {
      L10n.string(
        "quick-access.super-pin.move-bar-help",
        defaultValue: "Drag to move window (or hold Space anywhere)",
        comment: "Tooltip for the dedicated move handle on the pinned window top control bar"
      )
    }
    static var moreToolsHelp: String {
      L10n.string(
        "quick-access.super-pin.more-tools-help",
        defaultValue: "More tools",
        comment: "Tooltip for the compact overflow menu button on a small pinned window"
      )
    }
    static var restoreActualSizeHelp: String {
      L10n.string(
        "quick-access.super-pin.restore-actual-size",
        defaultValue: "Restore 100% size (⌘0)",
        comment: "Tooltip for the quick restore button on a micro-sized pinned thumbnail"
      )
    }
    static var shelfBentoShort: String {
      L10n.string(
        "quick-access.super-pin.shelf-bento-short",
        defaultValue: "Bento",
        comment: "Short footer pill button title in pin shelf to open Bento Studio"
      )
    }
    static var colorRed: String {
      L10n.string(
        "quick-access.super-pin.color-red",
        defaultValue: "Red",
        comment: "Quick annotate color swatch tooltip"
      )
    }
    static var colorOrange: String {
      L10n.string(
        "quick-access.super-pin.color-orange",
        defaultValue: "Orange",
        comment: "Quick annotate color swatch tooltip"
      )
    }
    static var colorGreen: String {
      L10n.string(
        "quick-access.super-pin.color-green",
        defaultValue: "Green",
        comment: "Quick annotate color swatch tooltip"
      )
    }
    static var colorBlue: String {
      L10n.string(
        "quick-access.super-pin.color-blue",
        defaultValue: "Blue",
        comment: "Quick annotate color swatch tooltip"
      )
    }
    static var colorWhite: String {
      L10n.string(
        "quick-access.super-pin.color-white",
        defaultValue: "White",
        comment: "Quick annotate color swatch tooltip"
      )
    }
    static var liveTextSettingTitle: String {
      L10n.string(
        "preferences-quick-access.pin-live-text-title",
        defaultValue: "Enable Live Text on Pinned Screenshots",
        comment: "Setting title for enabling VisionKit Live Text selection on pinned screenshots"
      )
    }
    static var liveTextSettingDescription: String {
      L10n.string(
        "preferences-quick-access.pin-live-text-description",
        defaultValue: "Select partial text or click links directly on pinned images (toggle with L or hold ⌘ while dragging).",
        comment: "Setting description for Live Text on pinned screenshots"
      )
    }

    // 边框美化开关
    static let beautifyOn = L10n.string(
      "quick-access.super-pin.beautify-on",
      defaultValue: "Enable border beautify (B)",
      comment: "Pinned screenshot tooltip: apply border beautify frame to the pinned card"
    )
    static let beautifyOff = L10n.string(
      "quick-access.super-pin.beautify-off",
      defaultValue: "Disable border beautify (B)",
      comment: "Pinned screenshot tooltip: remove border beautify frame from the pinned card"
    )
    static let beautifyEnabledHUD = L10n.string(
      "quick-access.super-pin.beautify-enabled-hud",
      defaultValue: "Border beautify on",
      comment: "Pinned screenshot HUD when border beautify is turned on"
    )
    static let beautifyDisabledHUD = L10n.string(
      "quick-access.super-pin.beautify-disabled-hud",
      defaultValue: "Border beautify off",
      comment: "Pinned screenshot HUD when border beautify is turned off"
    )
    static let beautifyMenuTitle = L10n.string(
      "quick-access.super-pin.beautify-menu-title",
      defaultValue: "Border Beautify",
      comment: "Context menu submenu title for pinned screenshot border beautify options"
    )
    static let beautifyPaddingCompact = L10n.string(
      "quick-access.super-pin.beautify-padding-compact",
      defaultValue: "Compact Border",
      comment: "Compact border padding option for pin beautify"
    )
    static let beautifyPaddingStandard = L10n.string(
      "quick-access.super-pin.beautify-padding-standard",
      defaultValue: "Standard Border",
      comment: "Standard border padding option for pin beautify"
    )
    static let beautifyPaddingSpacious = L10n.string(
      "quick-access.super-pin.beautify-padding-spacious",
      defaultValue: "Spacious Border",
      comment: "Spacious border padding option for pin beautify"
    )
    static let beautifySettingTitle = L10n.string(
      "quick-access.super-pin.beautify-setting-title",
      defaultValue: "Pinned card border beautify",
      comment: "Preferences toggle title for enabling border beautify on pinned cards"
    )
    static let beautifySettingDescription = L10n.string(
      "quick-access.super-pin.beautify-setting-description",
      defaultValue: "Off by default; remembers your last toggle on pinned screenshots",
      comment: "Preferences toggle description for pinned card border beautify"
    )
    static let beautifyStyleSettingTitle = L10n.string(
      "quick-access.super-pin.beautify-style-setting-title",
      defaultValue: "Beautify style",
      comment: "Preferences row title for selecting shared beautify gradient and border padding"
    )
    static let beautifyStyleSettingDescription = L10n.string(
      "quick-access.super-pin.beautify-style-setting-description",
      defaultValue: "Shared by pinned cards, Quick Access Beautify, and the editor's default backdrop",
      comment: "Preferences row description explaining the shared beautify style"
    )

    // 右侧收纳栈与多图同画布
    static func shelfExpandAccessibility(_ count: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.shelf-expand-a11y",
          defaultValue: "Open pin shelf (%d items)",
          comment: "Accessibility label for the collapsed right-edge pin shelf"
        ),
        count
      )
    }
    static func shelfTooltip(_ count: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.shelf-tooltip",
          defaultValue: "Pin shelf · %d tucked",
          comment: "Tooltip on the collapsed right-edge pin shelf"
        ),
        count
      )
    }
    static func shelfHeaderCount(_ count: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.shelf-header-count",
          defaultValue: "Shelf · %d",
          comment: "Expanded pin shelf header when no subset is selected"
        ),
        count
      )
    }
    static func shelfHeaderSelected(_ selected: Int, _ total: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.shelf-header-selected",
          defaultValue: "Selected %d / %d",
          comment: "Expanded pin shelf header showing selected count out of total"
        ),
        selected,
        total
      )
    }
    static let shelfSelectAll = L10n.string(
      "quick-access.super-pin.shelf-select-all",
      defaultValue: "Select all",
      comment: "Tooltip for select all button in pin shelf"
    )
    static let shelfDeselectAll = L10n.string(
      "quick-access.super-pin.shelf-deselect-all",
      defaultValue: "Clear selection",
      comment: "Tooltip for deselect all button in pin shelf"
    )
    static let shelfPinOpen = L10n.string(
      "quick-access.super-pin.shelf-pin-open",
      defaultValue: "Keep shelf open",
      comment: "Tooltip for keeping the pin shelf drawer open"
    )
    static let shelfUnpinOpen = L10n.string(
      "quick-access.super-pin.shelf-unpin-open",
      defaultValue: "Auto-hide shelf",
      comment: "Tooltip for allowing the pin shelf drawer to auto-collapse on pointer leave"
    )
    static let shelfRestoreAll = L10n.string(
      "quick-access.super-pin.shelf-restore-all",
      defaultValue: "Restore all to desktop",
      comment: "Tooltip for restoring all tucked pins back to desktop"
    )
    static let shelfRestoreSingle = L10n.string(
      "quick-access.super-pin.shelf-restore-single",
      defaultValue: "Restore to desktop",
      comment: "Tooltip for restoring a single tucked pin back to desktop"
    )
    static func shelfDragOutCount(_ count: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.shelf-drag-out-count",
          defaultValue: "Drag %d",
          comment: "Bottom drag handle label for dragging selected or all tucked pins to another app"
        ),
        count
      )
    }
    static let shelfDragOutHelp = L10n.string(
      "quick-access.super-pin.shelf-drag-out-help",
      defaultValue: "Drag images into X, chat, Finder, or an editing canvas",
      comment: "Tooltip for the multi-image drag handle in the pin shelf"
    )
    static let shelfCombineCanvas = L10n.string(
      "quick-access.super-pin.shelf-combine-canvas",
      defaultValue: "Edit on Canvas",
      comment: "Primary action button in pin shelf to combine selected images onto one free canvas"
    )
    static let shelfCombineCanvasHelp = L10n.string(
      "quick-access.super-pin.shelf-combine-canvas-help",
      defaultValue: "Place images on one canvas to arrange, annotate, and beautify together",
      comment: "Tooltip for combining shelf images on one canvas"
    )
    static let shelfEditSingle = L10n.string(
      "quick-access.super-pin.shelf-edit-single",
      defaultValue: "Edit",
      comment: "Primary action button in pin shelf when a single image is targeted"
    )
    static let shelfOpenBento = L10n.string(
      "quick-access.super-pin.shelf-open-bento",
      defaultValue: "Open in Bento Studio",
      comment: "Tooltip for opening 2-5 shelf images in Bento & Before/After Studio"
    )
    static func combineAllPinsToCanvas(_ count: Int) -> String {
      String(
        format: L10n.string(
          "quick-access.super-pin.combine-all-pins",
          defaultValue: "Combine All %d Pins on Canvas",
          comment: "Context menu item on a pinned window to open all active pins in one canvas"
        ),
        count
      )
    }
  }
}
