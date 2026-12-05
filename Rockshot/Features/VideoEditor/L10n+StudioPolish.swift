//
//  L10n+StudioPolish.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation 与 Shared/Localization/L10n.swift 的 `video-editor.` 分片映射。
 * [OUTPUT]: 提供 L10n.StudioPolish 本地化文案入口（按钮标题、悬浮提示与精修完成摘要）。
 * [POS]: VideoEditor 模块的一键大片精修（Studio Polish）本地化扩展，无需改动全局 L10n.swift。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum StudioPolish {
    static var buttonTitle: String {
      L10n.string(
        "video-editor.studio-polish.title",
        defaultValue: "Studio Polish",
        comment: "Toolbar button label for 1-click Studio Polish in Video Editor"
      )
    }

    static var tooltip: String {
      L10n.string(
        "video-editor.studio-polish.tooltip",
        defaultValue: "Studio Polish — One-click smart zoom, smooth cursor glide, 3× idle speedup & silk backdrop",
        comment: "Tooltip explaining the 1-click Studio Polish toolbar action"
      )
    }

    static var runningTooltip: String {
      L10n.string(
        "video-editor.studio-polish.running",
        defaultValue: "Analyzing recording for Studio Polish…",
        comment: "Tooltip shown while Studio Polish analyzes audio and visual outcomes"
      )
    }
  }
}
