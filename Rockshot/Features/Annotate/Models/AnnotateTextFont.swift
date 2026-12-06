//
//  AnnotateTextFont.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreText 的 CTFontManagerRegisterFontsForURL、AppKit NSFontManager 与 Services/AnnotateLocalFontIndex.swift；依赖 app bundle 里 Resources/Fonts 的 .ttf。
 * [OUTPUT]: 提供 AnnotateTextFont：文字工具的字体目录（系统字体 + 6 款内置开源字体）、registerBundledFonts()、
 *           resolveFont(named:size:)、installedFamilies() / invalidateInstalledFamiliesCache()（「更多字体」：本机已装字体族，热重载）、
 *           displayName(forStoredName:systemTitle:) 与 activeCustomFaceDisplayName(forStoredName:)。
 * [POS]: 文字字体的唯一来源。AnnotateTextLayout.font 与译文排版取字体前先注册；
 *        浮动检查器的字体菜单读 menuOptions 与 installedFamilies。fontName 存 PostScript 名，序列化与导出都用它。
 *        字体只注册到本进程（.process），不装进系统。许可证见 Resources/Fonts/FONT-LICENSES.txt。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreText

nonisolated struct AnnotateTextFont: Identifiable, Equatable, Sendable {
  /// 存进 AnnotationProperties.fontName 的值。系统字体用旧值 "SF Pro"，旧会话无需迁移。
  let postScriptName: String
  /// 中文界面显示的名字。
  let chineseName: String
  /// 其他语言界面显示的名字。
  let latinName: String
  /// bundle 里的文件名（不含扩展名）。nil 为系统字体。
  let resourceName: String?

  var id: String { postScriptName }
  var isBundled: Bool { resourceName != nil }

  func displayName(preferredLanguage: String? = Locale.preferredLanguages.first) -> String {
    (preferredLanguage?.hasPrefix("zh") ?? false) ? chineseName : latinName
  }

  // ------------------------------------------------------------
  // 目录
  // ------------------------------------------------------------

  static let systemFontName = "SF Pro"

  static let system = AnnotateTextFont(
    postScriptName: systemFontName,
    chineseName: "系统",
    latinName: "System",
    resourceName: nil
  )

  /// 内置字体，顺序即菜单顺序：先中文，后英文。
  static let bundled: [AnnotateTextFont] = [
    AnnotateTextFont(
      postScriptName: "LXGWWenKaiLite-Medium",
      chineseName: "霞鹜文楷",
      latinName: "LXGW WenKai",
      resourceName: "LXGWWenKaiLite-Medium"
    ),
    AnnotateTextFont(
      postScriptName: "NotoSansSC-Bold",
      chineseName: "思源黑体",
      latinName: "Noto Sans SC",
      resourceName: "NotoSansSC-Bold"
    ),
    AnnotateTextFont(
      postScriptName: "NotoSerifSC-Bold",
      chineseName: "思源宋体",
      latinName: "Noto Serif SC",
      resourceName: "NotoSerifSC-Bold"
    ),
    AnnotateTextFont(
      postScriptName: "SmileySans-Oblique",
      chineseName: "得意黑",
      latinName: "Smiley Sans",
      resourceName: "SmileySans-Oblique"
    ),
    AnnotateTextFont(
      postScriptName: "Caveat-Regular",
      chineseName: "Caveat 手写",
      latinName: "Caveat",
      resourceName: "Caveat-Variable"
    ),
    AnnotateTextFont(
      postScriptName: "JetBrainsMono-Medium",
      chineseName: "JetBrains Mono",
      latinName: "JetBrains Mono",
      resourceName: "JetBrainsMono-Medium"
    ),
  ]

  /// 字体菜单的全部项：系统字体在首位。
  static let menuOptions: [AnnotateTextFont] = [system] + bundled

  /// 按存储值查目录项。未知名字（旧会话或用户自装字体）返回 nil。
  static func option(named postScriptName: String) -> AnnotateTextFont? {
    menuOptions.first { $0.postScriptName == postScriptName }
  }

  // ------------------------------------------------------------
  // 本机字体（「更多字体」）
  // ------------------------------------------------------------

  /// 本机已装的一个字体族。选中时存它的常规字重 PostScript 名。
  struct InstalledFamily: Identifiable, Equatable, Sendable {
    let familyName: String
    let displayName: String
    let postScriptName: String
    var id: String { familyName }
  }

  /// 本机字体族，按显示名排序。首次调用时读取并缓存；收到字体注册变更通知时自动失效重读。
  /// 跳过隐藏族（以 "." 开头）、符号/禁用族与已在内置目录里的族。
  @MainActor
  static func installedFamilies() -> [InstalledFamily] {
    _ = AnnotateLocalFontIndex.shared
    if let cachedInstalledFamilies { return cachedInstalledFamilies }
    registerBundledFonts()
    let manager = NSFontManager.shared
    let bundledFamilies = Set(bundled.compactMap { NSFont(name: $0.postScriptName, size: 12)?.familyName })
    let families = manager.availableFontFamilies.compactMap { family -> InstalledFamily? in
      guard !family.hasPrefix("."),
            !bundledFamilies.contains(family),
            let postScriptName = regularMember(of: family, manager: manager),
            !AnnotateLocalFontIndex.isExcludedFontName(postScriptName: postScriptName, familyName: family) else {
        return nil
      }
      return InstalledFamily(
        familyName: family,
        displayName: manager.localizedName(forFamily: family, face: nil),
        postScriptName: postScriptName
      )
    }
    .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    cachedInstalledFamilies = families
    return families
  }

  @MainActor
  static func invalidateInstalledFamiliesCache() {
    cachedInstalledFamilies = nil
  }

  @MainActor private static var cachedInstalledFamilies: [InstalledFamily]?

  /// 族内最接近常规体的成员：非斜体、字重最接近 5（Regular）。
  @MainActor
  private static func regularMember(of family: String, manager: NSFontManager) -> String? {
    let members = manager.availableMembers(ofFontFamily: family) ?? []
    let candidates = members.compactMap { member -> (name: String, weight: Int, italic: Bool)? in
      guard member.count >= 4, let name = member[0] as? String else { return nil }
      let weight = (member[2] as? Int) ?? 5
      let traits = NSFontTraitMask(rawValue: (member[3] as? UInt) ?? 0)
      return (name, weight, traits.contains(.italicFontMask))
    }
    return candidates
      .min { lhs, rhs in
        (lhs.italic ? 100 : 0) + abs(lhs.weight - 5) < (rhs.italic ? 100 : 0) + abs(rhs.weight - 5)
      }?
      .name
  }

  /// 存储值的显示名：目录项用目录名；本机字体用本地化族名（无族名时回退到 CoreText 可读显示名）；找不到的字体原样返回。
  @MainActor
  static func displayName(forStoredName name: String, systemTitle: String) -> String {
    if let option = option(named: name) {
      return option.isBundled ? option.displayName() : systemTitle
    }
    if isSystemUIFontToken(name) {
      return systemTitle
    }
    if isSystemMonospacedToken(name) {
      return "SF Mono"
    }
    registerBundledFonts()
    guard let font = resolveFont(named: name, size: 12) else { return name }
    if let family = font.familyName, !family.isEmpty, !family.hasPrefix(".") {
      let localized = NSFontManager.shared.localizedName(forFamily: family, face: nil)
      if !localized.isEmpty {
        return localized
      }
    }
    let ctDisplay = (CTFontCopyDisplayName(font as CTFont) as String).trimmingCharacters(in: .whitespacesAndNewlines)
    return ctDisplay.isEmpty ? name : ctDisplay
  }

  /// 当前存储字体若为非预设的特定本机字重成员（如 Futura-Bold），返回其完整可读字面名称供菜单勾选展示。
  @MainActor
  static func activeCustomFaceDisplayName(forStoredName name: String) -> String? {
    guard option(named: name) == nil,
          !isSystemUIFontToken(name),
          !isSystemMonospacedToken(name),
          let font = resolveFont(named: name, size: 12) else {
      return nil
    }
    let regularMatches = installedFamilies().contains { $0.postScriptName == name }
    guard !regularMatches else { return nil }
    let fullDisplay = (CTFontCopyDisplayName(font as CTFont) as String).trimmingCharacters(in: .whitespacesAndNewlines)
    return fullDisplay.isEmpty ? font.displayName : fullDisplay
  }

  /// 解析任意 PostScript 字体名（含内置 OFL 字体、系统各字重与等宽字体别名、本机已安装字体）。
  /// 严禁回退或解析 STSongti-SC。
  static func resolveFont(named fontName: String?, size: CGFloat) -> NSFont? {
    let resolvedSize = max(size, 1)
    registerBundledFonts()
    let legacySongti = "ST" + "Songti"
    guard let rawName = fontName?.trimmingCharacters(in: .whitespacesAndNewlines),
          !rawName.isEmpty,
          !rawName.hasPrefix(legacySongti),
          !AnnotateLocalFontIndex.isExcludedFontName(postScriptName: rawName, familyName: rawName) else {
      return nil
    }

    if rawName == systemFontName {
      return NSFont.systemFont(ofSize: resolvedSize, weight: .regular)
    }

    if let weight = systemUIWeight(for: rawName) {
      return NSFont.systemFont(ofSize: resolvedSize, weight: weight)
    }

    if let monoWeight = systemMonospacedWeight(for: rawName) {
      return NSFont.monospacedSystemFont(ofSize: resolvedSize, weight: monoWeight)
    }

    if rawName == "Caveat-Bold" {
      return NSFont(name: "CaveatRoman-Bold", size: resolvedSize)
        ?? NSFont(name: "Caveat-Regular", size: resolvedSize)
    }

    if let direct = NSFont(name: rawName, size: resolvedSize) {
      return direct
    }

    let ctFont = CTFontCreateWithName(rawName as CFString, resolvedSize, nil)
    let actualPS = CTFontCopyPostScriptName(ctFont) as String
    if actualPS.caseInsensitiveCompare(rawName) == .orderedSame {
      return ctFont as NSFont
    }
    return nil
  }

  private static func isSystemUIFontToken(_ name: String) -> Bool {
    systemUIWeight(for: name) != nil || name == systemFontName
  }

  private static func isSystemMonospacedToken(_ name: String) -> Bool {
    systemMonospacedWeight(for: name) != nil
  }

  private static func systemUIWeight(for name: String) -> NSFont.Weight? {
    switch name {
    case ".AppleSystemUIFontUltralight", ".SFNS-Ultralight": return .ultraLight
    case ".AppleSystemUIFontThin", ".SFNS-Thin": return .thin
    case ".AppleSystemUIFontLight", ".SFNS-Light": return .light
    case ".AppleSystemUIFont", ".SFNS-Regular": return .regular
    case ".AppleSystemUIFontMedium", ".SFNS-Medium": return .medium
    case ".AppleSystemUIFontDemi", ".AppleSystemUIFontSemibold", ".SFNS-Semibold": return .semibold
    case ".AppleSystemUIFontBold", ".SFNS-Bold": return .bold
    case ".AppleSystemUIFontHeavy", ".SFNS-Heavy": return .heavy
    case ".AppleSystemUIFontBlack", ".SFNS-Black": return .black
    default: return nil
    }
  }

  private static func systemMonospacedWeight(for name: String) -> NSFont.Weight? {
    switch name {
    case ".AppleSystemUIFontMonospaced-Regular", "SFMono-Regular": return .regular
    case ".AppleSystemUIFontMonospaced-Medium", "SFMono-Medium": return .medium
    case ".AppleSystemUIFontMonospaced-Semibold", "SFMono-Semibold": return .semibold
    case ".AppleSystemUIFontMonospaced-Bold", "SFMono-Bold": return .bold
    default: return nil
    }
  }

  // ------------------------------------------------------------
  // 注册
  // ------------------------------------------------------------

  /// 把内置字体注册到本进程。首次调用时注册，之后为空操作，任意线程可调。
  static func registerBundledFonts() {
    _ = registration
  }

  private static let registration: Void = {
    for font in bundled {
      guard let url = bundledFontURL(for: font) else { continue }
      var error: Unmanaged<CFError>?
      // 已注册（例如测试宿主重复加载）返回 false，不影响使用。
      _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
    }
  }()

  /// Xcode 同步文件夹会把资源平铺到 Resources/，也兼容保留 Fonts/ 子目录的构建。
  static func bundledFontURL(for font: AnnotateTextFont, in bundle: Bundle = .main) -> URL? {
    guard let name = font.resourceName else { return nil }
    return bundle.url(forResource: name, withExtension: "ttf")
      ?? bundle.url(forResource: name, withExtension: "ttf", subdirectory: "Fonts")
  }
}
