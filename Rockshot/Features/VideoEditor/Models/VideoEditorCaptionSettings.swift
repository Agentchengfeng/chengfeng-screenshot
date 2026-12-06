//
//  VideoEditorCaptionSettings.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、AppKit、AnnotateTextFont（内置开源字体注册与本机字体族枚举）及 VideoEditorRGBAColor
 * [OUTPUT]: 提供 CaptionStylePreset、CaptionFontCatalog、VideoEditorCaptionSettings 与 VideoEditorCaptions
 * [POS]: 视频字幕样式配置与序列化契约，统一驱动 SwiftUI 实时预览与 CoreImage 烧录导出的预设配色、开源字体、双语主副层级及边距位置
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import Foundation

/// Visual style presets modeled directly on SubCast (`videoClipCanvas.ts`).
nonisolated enum CaptionStylePreset: String, Codable, CaseIterable, Hashable, Sendable {
  case cinema
  case amber
  case pill
  case paper
  case custom

  /// Presets shown as 1-click visual chips in `VideoEditorCaptionsPanel`.
  static let presetChips: [CaptionStylePreset] = [.cinema, .amber, .pill, .paper]

  var title: String {
    switch self {
    case .cinema: L10n.VideoEditor.captionStyleCinema
    case .amber: L10n.VideoEditor.captionStyleAmber
    case .pill: L10n.VideoEditor.captionStylePill
    case .paper: L10n.VideoEditor.captionStylePaper
    case .custom: L10n.VideoEditor.captionStyleCustom
    }
  }
}

/// Curated SubCast + open-source CJK priority fonts and safe system font resolution (never `STSongti-SC`).
nonisolated enum CaptionFontCatalog {
  struct Option: Identifiable, Equatable, Sendable {
    let postScriptName: String
    let chineseName: String
    let latinName: String
    let isSystemDefault: Bool

    var id: String { postScriptName }

    func displayName(preferredLanguage: String? = Locale.preferredLanguages.first) -> String {
      if isSystemDefault {
        return L10n.VideoEditor.captionFontSystemUI
      }
      return (preferredLanguage?.hasPrefix("zh") ?? false) ? chineseName : latinName
    }
  }

  static let notoSansSCPostScript = "NotoSansSC-Bold"
  static let lxgwWenKaiPostScript = "LXGWWenKaiLite-Medium"
  static let notoSerifSCPostScript = "NotoSerifSC-Bold"
  static let smileySansPostScript = "SmileySans-Oblique"
  static let systemUIPostScript = AnnotateTextFont.systemFontName
  static let jetBrainsMonoPostScript = "JetBrainsMono-Medium"

  /// Priority order matching SubCast + user CJK font rules:
  /// 1. 思源黑体 (Noto Sans SC)
  /// 2. 霞鹜文楷 (LXGW WenKai)
  /// 3. 思源宋体 (Noto Serif SC)
  /// 4. 得意黑 (SmileySans)
  /// 5. 系统默认 (System UI)
  /// 6. 等宽代码 (JetBrains Mono)
  static let priorityOptions: [Option] = [
    Option(
      postScriptName: notoSansSCPostScript,
      chineseName: "思源黑体",
      latinName: "Noto Sans SC",
      isSystemDefault: false
    ),
    Option(
      postScriptName: lxgwWenKaiPostScript,
      chineseName: "霞鹜文楷",
      latinName: "LXGW WenKai",
      isSystemDefault: false
    ),
    Option(
      postScriptName: notoSerifSCPostScript,
      chineseName: "思源宋体",
      latinName: "Noto Serif SC",
      isSystemDefault: false
    ),
    Option(
      postScriptName: smileySansPostScript,
      chineseName: "得意黑",
      latinName: "SmileySans",
      isSystemDefault: false
    ),
    Option(
      postScriptName: systemUIPostScript,
      chineseName: "系统默认",
      latinName: "System UI",
      isSystemDefault: true
    ),
    Option(
      postScriptName: jetBrainsMonoPostScript,
      chineseName: "等宽代码 (JetBrains Mono)",
      latinName: "JetBrains Mono",
      isSystemDefault: false
    ),
  ]

  /// Strictly blocks `STSongti-SC` / classic Songti variants per global typography rules.
  static func isForbiddenSongti(_ raw: String) -> Bool {
    let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard !normalized.isEmpty else { return false }
    if normalized.contains("notoserif") || normalized.contains("noto serif") || normalized.contains("思源宋体") {
      return false
    }
    return normalized.contains("stsongti")
      || normalized.contains("songti")
      || normalized == "stsong"
      || normalized.contains("华文宋体")
      || normalized.contains("宋体-简")
      || normalized.contains("宋体-繁")
  }

  /// Canonicalizes friendly family names, aliases, or PostScript names while blocking `STSongti-SC`.
  static func sanitizedPostScriptName(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return systemUIPostScript }
    if isForbiddenSongti(trimmed) {
      return notoSerifSCPostScript
    }
    switch trimmed.lowercased() {
    case "noto sans sc", "notosanssc", "notosanssc-bold", "noto-sans", "思源黑体":
      return notoSansSCPostScript
    case "lxgw wenkai", "lxgw wenkai lite", "lxgwwenkai", "lxgwwenkailite-medium", "wenkai", "霞鹜文楷":
      return lxgwWenKaiPostScript
    case "noto serif sc", "notoserifsc", "notoserifsc-bold", "noto-serif", "思源宋体":
      return notoSerifSCPostScript
    case "smileysans", "smiley sans", "smileysans-oblique", "得意黑":
      return smileySansPostScript
    case "system ui", "system", "sf pro", ".applesystemuifont":
      return systemUIPostScript
    case "jetbrains mono", "jetbrainsmono", "jetbrainsmono-medium", "等宽代码":
      return jetBrainsMonoPostScript
    default:
      return trimmed
    }
  }

  /// Installed macOS font families excluding hidden faces, bundled faces, and forbidden `STSongti-SC`.
  @MainActor
  static func installedSystemFamilies() -> [AnnotateTextFont.InstalledFamily] {
    let prioritySet = Set(priorityOptions.map(\.postScriptName))
    return AnnotateTextFont.installedFamilies().filter { family in
      !prioritySet.contains(family.postScriptName)
        && !isForbiddenSongti(family.familyName)
        && !isForbiddenSongti(family.displayName)
        && !isForbiddenSongti(family.postScriptName)
    }
  }

  @MainActor
  static func displayName(forStoredName raw: String) -> String {
    let canonical = sanitizedPostScriptName(raw)
    if let match = priorityOptions.first(where: { $0.postScriptName == canonical }) {
      return match.displayName()
    }
    return AnnotateTextFont.displayName(
      forStoredName: canonical,
      systemTitle: L10n.VideoEditor.captionFontSystemUI
    )
  }
}

nonisolated struct VideoEditorCaptionSettings: Codable, Hashable, Sendable {
  typealias StylePreset = CaptionStylePreset

  enum Position: String, Codable, CaseIterable, Hashable, Sendable {
    case bottom
    case top
  }

  static let fontSizeRange: ClosedRange<CGFloat> = 0.025 ... 0.1
  static let marginRange: ClosedRange<CGFloat> = 0.01 ... 0.45

  // MARK: - SubCast Palette Constants

  static let whiteColor = VideoEditorRGBAColor(red: 1, green: 1, blue: 1, alpha: 1)
  static let subCastSecondaryLight = VideoEditorRGBAColor(
    red: 0xEC / 255.0, green: 0xEC / 255.0, blue: 0xEF / 255.0, alpha: 1
  )
  static let subCastAmberPrimary = VideoEditorRGBAColor(
    red: 1.0, green: 0xD8 / 255.0, blue: 0x4D / 255.0, alpha: 1
  )
  static let subCastPillBackground = VideoEditorRGBAColor(
    red: 14.0 / 255.0, green: 14.0 / 255.0, blue: 18.0 / 255.0, alpha: 1
  )
  static let subCastPaperBackground = VideoEditorRGBAColor(red: 1, green: 1, blue: 1, alpha: 1)
  static let subCastPaperPrimaryInk = VideoEditorRGBAColor(
    red: 0x14 / 255.0, green: 0x14 / 255.0, blue: 0x16 / 255.0, alpha: 1
  )
  static let subCastPaperSecondaryInk = VideoEditorRGBAColor(
    red: 0x52 / 255.0, green: 0x52 / 255.0, blue: 0x5B / 255.0, alpha: 1
  )

  /// Captions are drawn on the video (preview and burned into the export).
  var isEnabled: Bool = true
  /// Speech language (`Locale.identifier`); `nil` = app language, then system locale.
  var languageIdentifier: String?
  /// Which text layers are rendered on video and exported to SRT/VTT (`original`, `bilingual`, `translation`).
  var displayMode: CaptionDisplayMode = .original
  /// Primary/secondary stacking order in bilingual mode (`translationFirst` vs `originalFirst`).
  var bilingualOrder: CaptionBilingualOrder = .translationFirst
  /// Target language identifier for 1-click bilingual subtitle translation (`nil` = auto zh-Hans / en).
  var translationLanguageIdentifier: String?
  /// Active SubCast visual preset (`cinema`, `amber`, `pill`, `paper`, or `custom`).
  var stylePreset: CaptionStylePreset = .pill {
    didSet {
      guard stylePreset != .custom else { return }
      syncColorsAndBackground(for: stylePreset)
    }
  }
  /// PostScript name (or canonical identifier) of the selected caption font; never `STSongti-SC`.
  var fontPostScriptName: String = CaptionFontCatalog.notoSansSCPostScript {
    didSet {
      let clean = CaptionFontCatalog.sanitizedPostScriptName(fontPostScriptName)
      if clean != fontPostScriptName { fontPostScriptName = clean }
    }
  }
  /// Convenience alias accepting family names or PostScript names.
  var fontFamily: String {
    get { fontPostScriptName }
    set { fontPostScriptName = CaptionFontCatalog.sanitizedPostScriptName(newValue) }
  }
  /// Primary font size as a fraction of the video height (secondary bilingual line uses `~66%`).
  var fontSize: CGFloat = 0.045
  var isBold: Bool = true
  var textColor: VideoEditorRGBAColor = VideoEditorCaptionSettings.whiteColor
  var secondaryTextColor: VideoEditorRGBAColor = VideoEditorCaptionSettings.subCastSecondaryLight
  var backgroundColor: VideoEditorRGBAColor = VideoEditorCaptionSettings.subCastPillBackground
  /// Opacity of the capsule/card behind the text (0 = outline only).
  var backgroundOpacity: CGFloat = 0.78
  var position: Position = .bottom
  /// Distance from the top/bottom edge as a fraction of the video height.
  var margin: CGFloat = 0.06
  var maxCharsPerLine: Int = 42
  var maxLines: Int = 2
  /// Hide captions while a speed segment plays faster than 2×.
  var hideDuringFastSpeed: Bool = true

  static let `default` = VideoEditorCaptionSettings()

  static func preset(_ preset: CaptionStylePreset) -> VideoEditorCaptionSettings {
    var settings = VideoEditorCaptionSettings.default
    settings.applyPreset(preset)
    return settings
  }

  mutating func applyPreset(_ preset: CaptionStylePreset) {
    stylePreset = preset
    if preset != .custom {
      syncColorsAndBackground(for: preset)
    }
  }

  private mutating func syncColorsAndBackground(for preset: CaptionStylePreset) {
    switch preset {
    case .cinema:
      textColor = Self.whiteColor
      secondaryTextColor = Self.subCastSecondaryLight
      backgroundColor = Self.subCastPillBackground
      backgroundOpacity = 0
      isBold = true
    case .amber:
      textColor = Self.subCastAmberPrimary
      secondaryTextColor = Self.whiteColor
      backgroundColor = Self.subCastPillBackground
      backgroundOpacity = 0
      isBold = true
    case .pill:
      textColor = Self.whiteColor
      secondaryTextColor = Self.subCastSecondaryLight
      backgroundColor = Self.subCastPillBackground
      backgroundOpacity = 0.78
      isBold = true
    case .paper:
      textColor = Self.subCastPaperPrimaryInk
      secondaryTextColor = Self.subCastPaperSecondaryInk
      backgroundColor = Self.subCastPaperBackground
      backgroundOpacity = 0.94
      isBold = true
    case .custom:
      break
    }
  }

  var segmenterOptions: VideoEditorCaptionSegmenterOptions {
    var options = VideoEditorCaptionSegmenterOptions()
    options.maxCharsPerLine = maxCharsPerLine
    options.maxLines = maxLines
    return options
  }

  var textCGColor: CGColor {
    CGColor(srgbRed: textColor.red, green: textColor.green, blue: textColor.blue, alpha: textColor.alpha)
  }

  var secondaryTextCGColor: CGColor {
    CGColor(
      srgbRed: secondaryTextColor.red,
      green: secondaryTextColor.green,
      blue: secondaryTextColor.blue,
      alpha: secondaryTextColor.alpha
    )
  }

  var backgroundFillCGColor: CGColor {
    let clampedAlpha = min(max(backgroundOpacity, 0), 1) * backgroundColor.alpha
    return CGColor(
      srgbRed: backgroundColor.red,
      green: backgroundColor.green,
      blue: backgroundColor.blue,
      alpha: clampedAlpha
    )
  }

  /// Matches SubCast's `const outline = config.subStyle !== "pill" && !paper`:
  /// `cinema` and `amber` always draw crisp dark rounded strokes; `pill` and `paper` stay clean;
  /// `custom` uses outline when background opacity is low (`< 0.2`).
  var usesTextOutline: Bool {
    switch stylePreset {
    case .cinema, .amber:
      return true
    case .pill, .paper:
      return false
    case .custom:
      return backgroundOpacity < 0.2
    }
  }

  private enum CodingKeys: String, CodingKey {
    case isEnabled, languageIdentifier, displayMode, bilingualOrder, translationLanguageIdentifier
    case stylePreset, fontPostScriptName, fontFamily
    case fontSize, isBold, textColor, secondaryTextColor, backgroundColor, backgroundOpacity
    case position, margin, maxCharsPerLine, maxLines, hideDuringFastSpeed
  }

  init() {}

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    let d = VideoEditorCaptionSettings.default
    isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? d.isEnabled
    languageIdentifier = try c.decodeIfPresent(String.self, forKey: .languageIdentifier)
    displayMode = try c.decodeIfPresent(CaptionDisplayMode.self, forKey: .displayMode) ?? d.displayMode
    bilingualOrder = try c.decodeIfPresent(CaptionBilingualOrder.self, forKey: .bilingualOrder) ?? d.bilingualOrder
    translationLanguageIdentifier = try c.decodeIfPresent(String.self, forKey: .translationLanguageIdentifier)

    let decodedPreset = try c.decodeIfPresent(CaptionStylePreset.self, forKey: .stylePreset)
    let rawFont = try c.decodeIfPresent(String.self, forKey: .fontPostScriptName)
      ?? c.decodeIfPresent(String.self, forKey: .fontFamily)
      ?? d.fontPostScriptName
    fontPostScriptName = CaptionFontCatalog.sanitizedPostScriptName(rawFont)

    fontSize = try c.decodeIfPresent(CGFloat.self, forKey: .fontSize) ?? d.fontSize
    isBold = try c.decodeIfPresent(Bool.self, forKey: .isBold) ?? d.isBold
    textColor = try c.decodeIfPresent(VideoEditorRGBAColor.self, forKey: .textColor) ?? d.textColor
    secondaryTextColor = try c.decodeIfPresent(VideoEditorRGBAColor.self, forKey: .secondaryTextColor) ?? d.secondaryTextColor
    backgroundColor = try c.decodeIfPresent(VideoEditorRGBAColor.self, forKey: .backgroundColor) ?? d.backgroundColor
    backgroundOpacity = try c.decodeIfPresent(CGFloat.self, forKey: .backgroundOpacity) ?? d.backgroundOpacity
    if let decodedPreset {
      stylePreset = decodedPreset
    } else if backgroundOpacity < 0.2
      || textColor != d.textColor
      || !isBold
      || (c.contains(.backgroundOpacity) && abs(backgroundOpacity - d.backgroundOpacity) > 0.001) {
      stylePreset = .custom
    } else {
      stylePreset = d.stylePreset
    }

    position = try c.decodeIfPresent(Position.self, forKey: .position) ?? d.position
    margin = try c.decodeIfPresent(CGFloat.self, forKey: .margin) ?? d.margin
    maxCharsPerLine = try c.decodeIfPresent(Int.self, forKey: .maxCharsPerLine) ?? d.maxCharsPerLine
    maxLines = try c.decodeIfPresent(Int.self, forKey: .maxLines) ?? d.maxLines
    hideDuringFastSpeed = try c.decodeIfPresent(Bool.self, forKey: .hideDuringFastSpeed) ?? d.hideDuringFastSpeed
  }

  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(isEnabled, forKey: .isEnabled)
    try c.encodeIfPresent(languageIdentifier, forKey: .languageIdentifier)
    try c.encode(displayMode, forKey: .displayMode)
    try c.encode(bilingualOrder, forKey: .bilingualOrder)
    try c.encodeIfPresent(translationLanguageIdentifier, forKey: .translationLanguageIdentifier)
    try c.encode(stylePreset, forKey: .stylePreset)
    try c.encode(fontPostScriptName, forKey: .fontPostScriptName)
    try c.encode(fontSize, forKey: .fontSize)
    try c.encode(isBold, forKey: .isBold)
    try c.encode(textColor, forKey: .textColor)
    try c.encode(secondaryTextColor, forKey: .secondaryTextColor)
    try c.encode(backgroundColor, forKey: .backgroundColor)
    try c.encode(backgroundOpacity, forKey: .backgroundOpacity)
    try c.encode(position, forKey: .position)
    try c.encode(margin, forKey: .margin)
    try c.encode(maxCharsPerLine, forKey: .maxCharsPerLine)
    try c.encode(maxLines, forKey: .maxLines)
    try c.encode(hideDuringFastSpeed, forKey: .hideDuringFastSpeed)
  }
}

/// Everything the caption feature edits, undone as one value.
nonisolated struct VideoEditorCaptions: Codable, Equatable, Sendable {
  /// Sorted by start, in SOURCE time of the primary recording.
  var segments: [CaptionSegment] = []
  var settings = VideoEditorCaptionSettings.default

  static let empty = VideoEditorCaptions()

  var isEmpty: Bool { segments.isEmpty }

  private enum CodingKeys: String, CodingKey { case segments, settings }

  init(segments: [CaptionSegment] = [], settings: VideoEditorCaptionSettings = .default) {
    self.segments = segments
    self.settings = settings
  }

  init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    segments = try c.decodeIfPresent([CaptionSegment].self, forKey: .segments) ?? []
    settings = try c.decodeIfPresent(VideoEditorCaptionSettings.self, forKey: .settings) ?? .default
  }
}
