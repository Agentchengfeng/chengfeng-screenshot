//
//  L10n+VideoBeautify.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation（Bundle.main.preferredLocalizations / Locale.preferredLanguages）。
 * [OUTPUT]: 提供 L10n.VideoBeautify 本地化文案（视频补边提示、外框圆角跟随视频提示、壁纸模糊开关）。
 * [POS]: VideoEditor 背景美化面板的局部文案辅助，避免改动共享 L10n.swift 与 VideoEditor.xcstrings。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum VideoBeautify {
    private static var isChineseLocale: Bool {
      let preferred = Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en"
      return preferred.hasPrefix("zh")
    }

    static var insetHelp: String {
      isChineseLocale
        ? "沿视频边缘主色向内补边，让画面与圆角边框之间留出均匀呼吸感"
        : "Fills an inner matte around the video frame using its perimeter edge color"
    }

    static var outerCornersMatchVideo: String {
      isChineseLocale ? "跟随视频" : "Match video"
    }

    static var outerCornersHelp: String {
      isChineseLocale
        ? "保持外框圆角与视频圆角及外边距同心"
        : "Keeps the backdrop corners concentric with the video frame and padding"
    }

    static var blurWallpaper: String {
      isChineseLocale ? "模糊壁纸" : "Blur wallpaper"
    }
  }
}
