//
//  L10n+SubCastCaptions.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift 的 L10n.string 与 Resources/Localization/Features/VideoEditor.xcstrings
 * [OUTPUT]: 扩展 L10n.VideoEditor，提供 SubCast 风格字幕预设、开源中文字体目录、双语主副层级顺序与上下边距拖拽的本地化文案
 * [POS]: Features/VideoEditor 模块内的局部本地化辅助层，避免修改共享 L10n.swift
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

extension L10n.VideoEditor {
  static let captionStylePresetLabel = L10n.string(
    "video-editor.caption-style-preset-label",
    defaultValue: "Style Preset",
    comment: "Video editor captions panel label for SubCast visual style presets"
  )

  static let captionStyleCinema = L10n.string(
    "video-editor.caption-style-cinema",
    defaultValue: "Cinema",
    comment: "SubCast caption preset: white text with clean dark outline"
  )

  static let captionStyleAmber = L10n.string(
    "video-editor.caption-style-amber",
    defaultValue: "Amber",
    comment: "SubCast caption preset: warm amber-gold primary text with white secondary"
  )

  static let captionStylePill = L10n.string(
    "video-editor.caption-style-pill",
    defaultValue: "Frosted Pill",
    comment: "SubCast caption preset: dark translucent rounded capsule"
  )

  static let captionStylePaper = L10n.string(
    "video-editor.caption-style-paper",
    defaultValue: "Paper Card",
    comment: "SubCast caption preset: warm white card with dark ink"
  )

  static let captionStyleCustom = L10n.string(
    "video-editor.caption-style-custom",
    defaultValue: "Custom",
    comment: "Caption preset state when colors or opacity are manually customized"
  )

  static let captionFontFamilyLabel = L10n.string(
    "video-editor.caption-font-family-label",
    defaultValue: "Font",
    comment: "Video editor captions panel font family selector label"
  )

  static let captionFontSystemUI = L10n.string(
    "video-editor.caption-font-system-ui",
    defaultValue: "System UI",
    comment: "System UI font option in video editor captions panel"
  )

  static let captionFontJetBrainsMono = L10n.string(
    "video-editor.caption-font-jetbrains-mono",
    defaultValue: "JetBrains Mono",
    comment: "Monospace code font option in video editor captions panel"
  )

  static let captionFontMoreSystem = L10n.string(
    "video-editor.caption-font-more-system",
    defaultValue: "More System Fonts",
    comment: "Submenu title listing installed macOS font families for captions"
  )

  static let captionBilingualOrderLabel = L10n.string(
    "video-editor.caption-bilingual-order-label",
    defaultValue: "Bilingual Order",
    comment: "Video editor captions panel segmented toggle label for bilingual line order"
  )

  static let captionOrderTranslationFirst = L10n.string(
    "video-editor.caption-order-translation-first",
    defaultValue: "Translation Top",
    comment: "Bilingual caption order placing translated primary line above original"
  )

  static let captionOrderOriginalFirst = L10n.string(
    "video-editor.caption-order-original-first",
    defaultValue: "Original Top",
    comment: "Bilingual caption order placing original primary line above translation"
  )

  static let captionsVerticalOffset = L10n.string(
    "video-editor.captions-vertical-offset",
    defaultValue: "Vertical Offset",
    comment: "Slider controlling caption distance from bottom or top edge of the video"
  )

  static let captionsSecondaryTextColor = L10n.string(
    "video-editor.captions-secondary-text-color",
    defaultValue: "Secondary Color",
    comment: "Color picker for secondary bilingual subtitle line"
  )

  static let captionsDragPreviewHint = L10n.string(
    "video-editor.captions-drag-preview-hint",
    defaultValue: "Drag captions up or down directly in the video preview.",
    comment: "Hint explaining direct vertical caption dragging in the preview player"
  )
}
