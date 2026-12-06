//
//  AnnotateLocalFontIndex.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、CoreText、Foundation 与 Models/AnnotateTextFont.swift。
 * [OUTPUT]: 提供 AnnotateLocalFontIndex 与 AnnotateLocalFontEntry（本机全量 CoreText 字体描述符发现、
 *           符号/盲文/Emoji/禁用字体过滤、特征与字重分级缓存、kCTFontManagerRegisteredFontsChangedNotification 热重载）。
 * [POS]: 「原位改字」本机字体目录索引层。为 AnnotateVisualFontMatcher 的第一阶段粗筛提供全量本机已装字体（系统、全局与用户 Font Book 字体）。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreText
import Foundation

nonisolated struct AnnotateLocalFontEntry: @unchecked Sendable {
  let postScriptName: String
  let familyGroup: String
  let category: AnnotateVisualFontCategory
  let weightTier: AnnotateVisualFontWeightTier
  /// Normalized CoreText weight trait in [-1.0, +1.0].
  let weightTrait: CGFloat
  /// Normalized CoreText slant trait in [-1.0, +1.0].
  let slantTrait: CGFloat
  /// Normalized CoreText width/condense trait in [-1.0, +1.0].
  let widthTrait: CGFloat
  let isItalic: Bool
  let isMonospace: Bool
  let isBundledOFL: Bool
  let isCuratedAnchor: Bool
  /// Pre-resolved 24pt reference font for fast Stage 1 cmap/hmtx/bbox queries and Stage 2 rendering.
  let refFont: NSFont
}

nonisolated final class AnnotateLocalFontIndex: @unchecked Sendable {
  static let shared = AnnotateLocalFontIndex()

  private let lock = NSLock()
  private var cachedEntries: [AnnotateLocalFontEntry]?
  private var notificationObserver: NSObjectProtocol?

  private init() {
    let changeName = kCTFontManagerRegisteredFontsChangedNotification as Notification.Name
    notificationObserver = NotificationCenter.default.addObserver(
      forName: changeName,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.invalidate()
      Task { @MainActor in
        AnnotateTextFont.invalidateInstalledFamiliesCache()
      }
    }
  }

  deinit {
    if let notificationObserver {
      NotificationCenter.default.removeObserver(notificationObserver)
    }
  }

  /// Clears cached font descriptors so newly installed or removed user fonts take effect immediately.
  func invalidate() {
    lock.lock()
    cachedEntries = nil
    lock.unlock()
  }

  /// Lazily builds and returns all eligible text fonts (curated OFL/system anchors + all local Mac fonts).
  func allEntries() -> [AnnotateLocalFontEntry] {
    lock.lock()
    if let existing = cachedEntries {
      lock.unlock()
      return existing
    }
    lock.unlock()

    let built = Self.buildEntries()

    lock.lock()
    if cachedEntries == nil {
      cachedEntries = built
    }
    let resolved = cachedEntries ?? built
    lock.unlock()
    return resolved
  }

  func entry(forPostScriptName postScriptName: String) -> AnnotateLocalFontEntry? {
    allEntries().first { $0.postScriptName.caseInsensitiveCompare(postScriptName) == .orderedSame }
  }

  // MARK: - Index Construction & Junk Filtering

  private static func buildEntries() -> [AnnotateLocalFontEntry] {
    AnnotateTextFont.registerBundledFonts()

    var seenPostScriptNames = Set<String>()
    var entries: [AnnotateLocalFontEntry] = []
    entries.reserveCapacity(512)

    // 1. Curated high-craft anchors (bundled OFL + system UI weights + classic editorial/code faces)
    let sysLight = NSFont.systemFont(ofSize: 24, weight: .light).fontName
    let sysRegular = NSFont.systemFont(ofSize: 24, weight: .regular).fontName
    let sysMedium = NSFont.systemFont(ofSize: 24, weight: .medium).fontName
    let sysSemibold = NSFont.systemFont(ofSize: 24, weight: .semibold).fontName
    let sysBold = NSFont.systemFont(ofSize: 24, weight: .bold).fontName
    let sysMonoRegular = NSFont.monospacedSystemFont(ofSize: 24, weight: .regular).fontName
    let sysMonoBold = NSFont.monospacedSystemFont(ofSize: 24, weight: .bold).fontName

    let anchorDefs: [(String, String, AnnotateVisualFontCategory, AnnotateVisualFontWeightTier, Bool)] = [
      ("PingFangSC-Light", "PingFangSC", .sans, .light, false),
      ("PingFangSC-Regular", "PingFangSC", .sans, .regular, false),
      ("PingFangSC-Medium", "PingFangSC", .sans, .medium, false),
      ("PingFangSC-Semibold", "PingFangSC", .sans, .semibold, false),
      ("NotoSansSC-Regular", "NotoSansSC", .sans, .regular, false),
      ("NotoSansSC-Medium", "NotoSansSC", .sans, .medium, false),
      ("NotoSansSC-Bold", "NotoSansSC", .sans, .bold, true),
      (sysLight, "SystemUI", .sans, .light, false),
      (sysRegular, "SystemUI", .sans, .regular, false),
      (sysMedium, "SystemUI", .sans, .medium, false),
      (sysSemibold, "SystemUI", .sans, .semibold, false),
      (sysBold, "SystemUI", .sans, .bold, false),
      ("NotoSerifSC-Regular", "NotoSerifSC", .serif, .regular, false),
      ("NotoSerifSC-Bold", "NotoSerifSC", .serif, .bold, true),
      ("Georgia", "Georgia", .serif, .regular, false),
      ("Georgia-Bold", "Georgia", .serif, .bold, false),
      ("TimesNewRomanPSMT", "TimesNewRoman", .serif, .regular, false),
      ("TimesNewRomanPS-BoldMT", "TimesNewRoman", .serif, .bold, false),
      ("LXGWWenKaiLite-Regular", "WenKai", .calligraphic, .regular, false),
      ("LXGWWenKaiLite-Medium", "WenKai", .calligraphic, .medium, true),
      ("STKaitiSC-Regular", "Kaiti", .calligraphic, .regular, false),
      ("STKaitiSC-Bold", "Kaiti", .calligraphic, .bold, false),
      ("Caveat-Regular", "Caveat", .calligraphic, .regular, true),
      ("CaveatRoman-Bold", "Caveat", .calligraphic, .bold, true),
      ("SmileySans-Oblique", "SmileySans", .condensedOblique, .semibold, true),
      ("JetBrainsMono-Regular", "JetBrainsMono", .monospace, .regular, false),
      ("JetBrainsMono-Medium", "JetBrainsMono", .monospace, .medium, true),
      ("JetBrainsMono-Bold", "JetBrainsMono", .monospace, .bold, false),
      ("Menlo-Regular", "Menlo", .monospace, .regular, false),
      ("Menlo-Bold", "Menlo", .monospace, .bold, false),
      (sysMonoRegular, "SFMono", .monospace, .regular, false),
      (sysMonoBold, "SFMono", .monospace, .bold, false),
    ]

    for (psName, group, category, tier, isBundled) in anchorDefs {
      guard !psName.isEmpty,
            !isExcludedFontName(postScriptName: psName, familyName: group),
            seenPostScriptNames.insert(psName.lowercased()).inserted,
            let resolved = AnnotateTextFont.resolveFont(named: psName, size: 24) else {
        continue
      }
      let ct = resolved as CTFont
      let traitsDict = CTFontCopyTraits(ct) as? [CFString: Any]
      let symRaw = (traitsDict?[kCTFontSymbolicTrait] as? UInt32) ?? 0
      let sym = CTFontSymbolicTraits(rawValue: symRaw)
      let wTrait = CGFloat((traitsDict?[kCTFontWeightTrait] as? Double) ?? fallbackWeightTrait(for: tier))
      let sTrait = CGFloat((traitsDict?[kCTFontSlantTrait] as? Double) ?? (category == .condensedOblique ? 0.14 : 0.0))
      let wdTrait = CGFloat((traitsDict?[kCTFontWidthTrait] as? Double) ?? (category == .condensedOblique ? -0.18 : 0.0))

      entries.append(
        AnnotateLocalFontEntry(
          postScriptName: psName,
          familyGroup: group,
          category: category,
          weightTier: tier,
          weightTrait: wTrait,
          slantTrait: sTrait,
          widthTrait: wdTrait,
          isItalic: sym.contains(.traitItalic) || category == .condensedOblique,
          isMonospace: category == .monospace || sym.contains(.traitMonoSpace),
          isBundledOFL: isBundled,
          isCuratedAnchor: true,
          refFont: resolved
        )
      )
    }

    // 2. Full CoreText local font discovery (/System/Library/Fonts, /Library/Fonts, ~/Library/Fonts, Font Book)
    let collection = CTFontCollectionCreateFromAvailableFonts(nil)
    let descriptors = (CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor]) ?? []

    let probeChars: [UniChar] = Array("Aa0永".utf16)
    var probeGlyphs = [CGGlyph](repeating: 0, count: probeChars.count)

    for descriptor in descriptors {
      guard let psName = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
            let familyName = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String else {
        continue
      }
      let trimmedPS = psName.trimmingCharacters(in: .whitespacesAndNewlines)
      let trimmedFamily = familyName.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedPS.isEmpty,
            !trimmedFamily.isEmpty,
            !seenPostScriptNames.contains(trimmedPS.lowercased()) else {
        continue
      }

      // Skip hidden '.' UI internals (system UI weights are already included via curated NSFont.systemFont entries).
      if trimmedPS.hasPrefix(".") || trimmedFamily.hasPrefix(".") {
        continue
      }

      let traitsDict = CTFontDescriptorCopyAttribute(descriptor, kCTFontTraitsAttribute) as? [CFString: Any]
      let symRaw = (traitsDict?[kCTFontSymbolicTrait] as? UInt32) ?? 0
      let symbolicTraits = CTFontSymbolicTraits(rawValue: symRaw)

      // Exclude symbolic / ornament / emoji / braille / legacy Songti fonts.
      let stylisticClass = CTFontStylisticClass(rawValue: symRaw & CTFontSymbolicTraits.classMaskTrait.rawValue)
      if stylisticClass == .classSymbolic {
        continue
      }
      if isExcludedFontName(postScriptName: trimmedPS, familyName: trimmedFamily) {
        continue
      }

      let ctFont = CTFontCreateWithFontDescriptor(descriptor, 24.0, nil)
      let nsFont = ctFont as NSFont

      // Warm CoreText's internal cmap table for sub-3ms Stage 1 scanning.
      _ = CTFontGetGlyphsForCharacters(ctFont, probeChars, &probeGlyphs, probeChars.count)

      let wTrait = CGFloat((traitsDict?[kCTFontWeightTrait] as? Double) ?? 0.0)
      let sTrait = CGFloat((traitsDict?[kCTFontSlantTrait] as? Double) ?? 0.0)
      let wdTrait = CGFloat((traitsDict?[kCTFontWidthTrait] as? Double) ?? 0.0)
      let isItalic = symbolicTraits.contains(.traitItalic) || sTrait > 0.06
      let isMono = symbolicTraits.contains(.traitMonoSpace)
        || trimmedFamily.localizedCaseInsensitiveContains("Mono")
        || trimmedFamily.localizedCaseInsensitiveContains("Code")
        || trimmedFamily.localizedCaseInsensitiveContains("Console")

      let category = classifyCategory(
        postScriptName: trimmedPS,
        familyName: trimmedFamily,
        symbolicTraits: symbolicTraits,
        stylisticClass: stylisticClass,
        slantTrait: sTrait,
        isMonospace: isMono
      )
      let tier = classifyWeightTier(weightTrait: wTrait, postScriptName: trimmedPS)

      seenPostScriptNames.insert(trimmedPS.lowercased())
      entries.append(
        AnnotateLocalFontEntry(
          postScriptName: trimmedPS,
          familyGroup: trimmedFamily,
          category: category,
          weightTier: tier,
          weightTrait: wTrait,
          slantTrait: sTrait,
          widthTrait: wdTrait,
          isItalic: isItalic,
          isMonospace: isMono,
          isBundledOFL: false,
          isCuratedAnchor: false,
          refFont: nsFont
        )
      )
    }

    return entries
  }

  // MARK: - Exclusion & Classification Rules

  static func isExcludedFontName(postScriptName: String, familyName: String) -> Bool {
    let lowerPS = postScriptName.lowercased()
    let lowerFam = familyName.lowercased()

    // Strictly forbid legacy Songti per user typography rules.
    let legacySongti = "st" + "songti"
    if lowerPS.contains(legacySongti)
      || lowerFam.contains(legacySongti)
      || lowerFam == "songti sc"
      || lowerFam == "songti tc"
      || lowerPS.hasPrefix("songti") {
      return true
    }

    let junkKeywords = [
      "applecoloremoji", "apple color emoji",
      "lastresort", "last resort",
      "zapfdingbats", "zapf dingbats",
      "webdings", "wingdings",
      "braille", "ornaments",
      "bodoni 72 smallcaps",
      "bookshelf symbol", "mtextra", "marlett",
      "applesymbols", "apple symbols",
      "stixintegrals", "stixnonunicode", "stixsize", "stixvariants",
      "kufi", "farisi", "mishafi", "kokonor", "decotype naskh", "diwan",
    ]
    for kw in junkKeywords {
      if lowerPS.contains(kw) || lowerFam.contains(kw) {
        return true
      }
    }
    if lowerFam == "symbol" || lowerPS == "symbol" {
      return true
    }
    return false
  }

  private static func classifyCategory(
    postScriptName: String,
    familyName: String,
    symbolicTraits: CTFontSymbolicTraits,
    stylisticClass: CTFontStylisticClass,
    slantTrait: CGFloat,
    isMonospace: Bool
  ) -> AnnotateVisualFontCategory {
    if isMonospace {
      return .monospace
    }
    if symbolicTraits.contains(.traitCondensed) && (symbolicTraits.contains(.traitItalic) || slantTrait > 0.06) {
      return .condensedOblique
    }
    if stylisticClass == .classScripts {
      return .calligraphic
    }
    let lowerFam = familyName.lowercased()
    let lowerPS = postScriptName.lowercased()
    let calligraphicHints = ["kai", "wenkai", "brush", "script", "hand", "caveat", "chalk", "xingkai", "fangsong", "baoli", "libian", "weibei", "yuppy", "翩翩", "手札", "楷"]
    if calligraphicHints.contains(where: { lowerFam.contains($0) || lowerPS.contains($0) }) {
      return .calligraphic
    }

    switch stylisticClass {
    case .classOldStyleSerifs, .classTransitionalSerifs, .classModernSerifs, .classClarendonSerifs, .classSlabSerifs, .classFreeformSerifs:
      return .serif
    default:
      break
    }
    let serifHints = ["serif", "song", "mincho", "didot", "bodoni", "baskerville", "cochin", "georgia", "palatino", "times", "charter", "hoefler", "typewriter", "rockwell", "big caslon", "athelas", "superclarendon", "iona", "宋", "明朝"]
    if serifHints.contains(where: { lowerFam.contains($0) || lowerPS.contains($0) }) {
      return .serif
    }

    return .sans
  }

  private static func classifyWeightTier(weightTrait: CGFloat, postScriptName: String) -> AnnotateVisualFontWeightTier {
    let lower = postScriptName.lowercased()
    if lower.contains("ultralight") || lower.contains("thin") || lower.contains("light") || lower.contains("-w1") || lower.contains("-w2") {
      return .light
    }
    if lower.contains("heavy") || lower.contains("black") || lower.contains("bold") || lower.contains("-w6") || lower.contains("-w7") || lower.contains("-w8") || lower.contains("-w9") {
      return .bold
    }
    if lower.contains("semibold") || lower.contains("demi") || lower.contains("-w5") {
      return .semibold
    }
    if lower.contains("medium") || lower.contains("-w4") {
      return .medium
    }
    if weightTrait < -0.22 { return .light }
    if weightTrait < 0.12 { return .regular }
    if weightTrait < 0.27 { return .medium }
    if weightTrait < 0.36 { return .semibold }
    return .bold
  }

  private static func fallbackWeightTrait(for tier: AnnotateVisualFontWeightTier) -> Double {
    switch tier {
    case .light: return -0.40
    case .regular: return 0.0
    case .medium: return 0.23
    case .semibold: return 0.32
    case .bold: return 0.44
    }
  }
}
