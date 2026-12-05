//
//  AnnotateTextFont.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreText 的 CTFontManagerRegisterFontsForURL；依赖 app bundle 里 Resources/Fonts 的 .ttf。
 * [OUTPUT]: 提供 AnnotateTextFont：文字工具的字体目录（系统字体 + 6 款内置开源字体）、registerBundledFonts()、
 *           installedFamilies()（「更多字体」：本机已装字体族）与 displayName(forStoredName:)。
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

  /// 本机字体族，按显示名排序。首次调用时读取并缓存，新装字体重启后出现。
  /// 跳过隐藏族（以 "." 开头）与已在内置目录里的族。
  @MainActor
  static func installedFamilies() -> [InstalledFamily] {
    if let cachedInstalledFamilies { return cachedInstalledFamilies }
    registerBundledFonts()
    let manager = NSFontManager.shared
    let bundledFamilies = Set(bundled.compactMap { NSFont(name: $0.postScriptName, size: 12)?.familyName })
    let families = manager.availableFontFamilies.compactMap { family -> InstalledFamily? in
      guard !family.hasPrefix("."), !bundledFamilies.contains(family),
            let postScriptName = regularMember(of: family, manager: manager) else { return nil }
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

  /// 存储值的显示名：目录项用目录名；本机字体用本地化族名；找不到的字体原样返回。
  @MainActor
  static func displayName(forStoredName name: String, systemTitle: String) -> String {
    if let option = option(named: name) {
      return option.isBundled ? option.displayName() : systemTitle
    }
    registerBundledFonts()
    guard let family = NSFont(name: name, size: 12)?.familyName else { return name }
    return NSFontManager.shared.localizedName(forFamily: family, face: nil)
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
