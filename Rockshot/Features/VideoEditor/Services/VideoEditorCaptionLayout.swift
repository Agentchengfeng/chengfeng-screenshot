//
//  VideoEditorCaptionLayout.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、CoreText、AppKit、AnnotateTextFont 与 VideoEditorCaptionSettings / CaptionSegment
 * [OUTPUT]: 提供 VideoEditorCaptionLayout（含双语主副层级排版、开源字体解析与垂直拖拽位置换算）与 VideoEditorCaptionRenderer（位图渲染器）
 * [POS]: 预览覆盖层与 CoreImage 导出合成器共享的唯一字幕排版与光栅化内核，在 1080p 参考高度下保证预览与任意导出分辨率 100% 一致
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import CoreText
import Foundation

nonisolated struct VideoEditorCaptionLayout: Equatable {
  enum Tier: Equatable, Sendable {
    case primary
    case secondary
  }

  struct RenderedLine: Equatable, Sendable {
    let text: String
    let tier: Tier
    let fontSize: CGFloat
    let isBold: Bool
    let lineHeight: CGFloat
    let ascent: CGFloat
  }

  /// Plain line strings in top-to-bottom visual order (kept for layout inspection & tests).
  let lines: [String]
  /// Per-line typography metrics in 1080p reference units.
  let renderedLines: [RenderedLine]
  /// Primary tier font size in 1080p reference units.
  let fontSize: CGFloat
  let isBold: Bool
  /// Primary tier line height in 1080p reference units.
  let lineHeight: CGFloat
  /// Primary tier ascent in 1080p reference units.
  let ascent: CGFloat
  /// Extra vertical gap between primary and secondary bilingual tiers in reference units.
  let tierGap: CGFloat
  /// Inner padding of the background capsule/box in reference units.
  let padding: CGSize
  /// Box size in reference units (video 1080 tall).
  let referenceSize: CGSize
  /// Video units per reference unit (`videoSize.height / 1080`).
  let unit: CGFloat

  /// Size of the whole caption box (pill), in the video rect's units.
  var size: CGSize { CGSize(width: referenceSize.width * unit, height: referenceSize.height * unit) }

  static let referenceHeight: CGFloat = 1080
  /// Secondary bilingual tier font ratio matching SubCast (`~66%` of primary size).
  static let secondaryFontScale: CGFloat = 0.66
  /// Widest share of the video width a caption may take.
  static let maxWidthFraction: CGFloat = 0.92

  /// Lays out a `CaptionSegment` with SubCast primary (`100%`) / secondary (`~66%`) bilingual hierarchy.
  static func make(
    segment: CaptionSegment,
    settings: VideoEditorCaptionSettings,
    videoSize: CGSize
  ) -> VideoEditorCaptionLayout? {
    guard let tiers = segment.resolvedTiers(for: settings.displayMode, bilingualOrder: settings.bilingualOrder) else {
      return nil
    }
    return make(
      primaryText: tiers.primary,
      secondaryText: tiers.secondary,
      settings: settings,
      videoSize: videoSize
    )
  }

  /// Lays out plain text (monolingual / primary tier).
  static func make(
    text: String,
    settings: VideoEditorCaptionSettings,
    videoSize: CGSize
  ) -> VideoEditorCaptionLayout? {
    make(primaryText: text, secondaryText: nil, settings: settings, videoSize: videoSize)
  }

  static func make(
    primaryText: String,
    secondaryText: String?,
    settings: VideoEditorCaptionSettings,
    videoSize: CGSize
  ) -> VideoEditorCaptionLayout? {
    let trimmedPrimary = primaryText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedPrimary.isEmpty, videoSize.width > 1, videoSize.height > 1 else { return nil }

    let primaryStrings = trimmedPrimary.split(whereSeparator: \.isNewline).flatMap {
      VideoEditorCaptionLineBreaker.lines(String($0), maxCharsPerLine: settings.maxCharsPerLine)
    }
    guard !primaryStrings.isEmpty else { return nil }

    let secondaryMaxChars = max(
      Int((Double(settings.maxCharsPerLine) / Double(secondaryFontScale)).rounded()),
      settings.maxCharsPerLine
    )
    let secondaryStrings: [String]
    if let rawSecondary = secondaryText?.trimmingCharacters(in: .whitespacesAndNewlines), !rawSecondary.isEmpty {
      secondaryStrings = rawSecondary.split(whereSeparator: \.isNewline).flatMap {
        VideoEditorCaptionLineBreaker.lines(String($0), maxCharsPerLine: secondaryMaxChars)
      }
    } else {
      secondaryStrings = []
    }

    let unit = videoSize.height / referenceHeight
    let referenceWidth = videoSize.width / unit
    var primarySize = max(settings.fontSize * referenceHeight, 4)
    let padX = horizontalPadding(fontSize: primarySize, settings: settings)
    let maxTextWidth = max(referenceWidth * maxWidthFraction - 2 * padX, 16)

    let fontName = settings.fontPostScriptName
    let widestPrimary = primaryStrings.map {
      width(of: $0, fontSize: primarySize, bold: settings.isBold, fontPostScriptName: fontName)
    }.max() ?? 0
    let initialSecondarySize = max(primarySize * secondaryFontScale, 4)
    let widestSecondary = secondaryStrings.map {
      width(of: $0, fontSize: initialSecondarySize, bold: false, fontPostScriptName: fontName)
    }.max() ?? 0
    let widest = max(widestPrimary, widestSecondary)
    if widest > maxTextWidth, widest > 0 {
      // Long words or narrow portrait videos: scale both tiers proportionally to fit.
      primarySize = max(primarySize * maxTextWidth / widest, 4)
    }
    let secondarySize = max((primarySize * secondaryFontScale * 10).rounded() / 10, 4)

    let primaryFont = makeFont(size: primarySize, bold: settings.isBold, fontPostScriptName: fontName)
    let primaryAscent = CTFontGetAscent(primaryFont)
    let primaryLineHeight = ceil(primaryAscent + CTFontGetDescent(primaryFont) + CTFontGetLeading(primaryFont))

    let secondaryFont = makeFont(size: secondarySize, bold: false, fontPostScriptName: fontName)
    let secondaryAscent = CTFontGetAscent(secondaryFont)
    let secondaryLineHeight = ceil(secondaryAscent + CTFontGetDescent(secondaryFont) + CTFontGetLeading(secondaryFont))

    var renderedLines: [RenderedLine] = primaryStrings.map {
      RenderedLine(
        text: $0,
        tier: .primary,
        fontSize: primarySize,
        isBold: settings.isBold,
        lineHeight: primaryLineHeight,
        ascent: primaryAscent
      )
    }
    for line in secondaryStrings {
      renderedLines.append(
        RenderedLine(
          text: line,
          tier: .secondary,
          fontSize: secondarySize,
          isBold: false,
          lineHeight: secondaryLineHeight,
          ascent: secondaryAscent
        )
      )
    }

    let tierGap: CGFloat = (!primaryStrings.isEmpty && !secondaryStrings.isEmpty)
      ? (primarySize * 0.14).rounded()
      : 0
    let padding = CGSize(
      width: horizontalPadding(fontSize: primarySize, settings: settings),
      height: verticalPadding(fontSize: primarySize, settings: settings)
    )

    let measuredPrimaryWidth = primaryStrings.map {
      width(of: $0, fontSize: primarySize, bold: settings.isBold, fontPostScriptName: fontName)
    }.max() ?? 0
    let measuredSecondaryWidth = secondaryStrings.map {
      width(of: $0, fontSize: secondarySize, bold: false, fontPostScriptName: fontName)
    }.max() ?? 0
    let textWidth = max(measuredPrimaryWidth, measuredSecondaryWidth)
    let textHeight = primaryLineHeight * CGFloat(primaryStrings.count)
      + tierGap
      + secondaryLineHeight * CGFloat(secondaryStrings.count)

    let boxSize = CGSize(
      width: ceil(textWidth + 2 * padding.width),
      height: ceil(textHeight + 2 * padding.height)
    )
    return VideoEditorCaptionLayout(
      lines: renderedLines.map(\.text),
      renderedLines: renderedLines,
      fontSize: primarySize,
      isBold: settings.isBold,
      lineHeight: primaryLineHeight,
      ascent: primaryAscent,
      tierGap: tierGap,
      padding: padding,
      referenceSize: boxSize,
      unit: unit
    )
  }

  /// Box origin inside `videoRect` (top-left coordinates), centered horizontally.
  func frame(in videoRect: CGRect, settings: VideoEditorCaptionSettings) -> CGRect {
    let margin = settings.margin * videoRect.height
    let y = settings.position == .top
      ? videoRect.minY + margin
      : videoRect.maxY - margin - size.height
    return CGRect(x: videoRect.midX - size.width / 2, y: y, width: size.width, height: size.height)
  }

  /// Maps a vertical drag delta (in canvas/global points) from `startFrame` into clamped `(position, margin)`.
  static func draggedPlacement(
    startFrame: CGRect,
    translationY: CGFloat,
    in videoRect: CGRect
  ) -> (position: VideoEditorCaptionSettings.Position, margin: CGFloat) {
    let height = max(videoRect.height, 1)
    let proposedMinY = startFrame.minY + translationY
    let proposedMidY = startFrame.midY + translationY
    let range = VideoEditorCaptionSettings.marginRange

    if proposedMidY < videoRect.midY {
      let rawMargin = (proposedMinY - videoRect.minY) / height
      let clamped = min(max(rawMargin, range.lowerBound), range.upperBound)
      return (.top, clamped)
    } else {
      let proposedMaxY = proposedMinY + startFrame.height
      let rawMargin = (videoRect.maxY - proposedMaxY) / height
      let clamped = min(max(rawMargin, range.lowerBound), range.upperBound)
      return (.bottom, clamped)
    }
  }

  /// Resolves the requested bundled or system font (never `STSongti-SC`) with bold/medium weight
  /// and safe CJK fallback cascade.
  static func makeFont(
    size: CGFloat,
    bold: Bool,
    fontPostScriptName: String = AnnotateTextFont.systemFontName
  ) -> CTFont {
    AnnotateTextFont.registerBundledFonts()
    let canonical = CaptionFontCatalog.sanitizedPostScriptName(fontPostScriptName)

    if canonical == AnnotateTextFont.systemFontName {
      let nsFont = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
      return withSafeCJKCascade(nsFont as CTFont, size: size, bold: bold, skipIfNativeCJK: true)
    }

    var resolved: CTFont?
    let direct = CTFontCreateWithName(canonical as CFString, size, nil)
    let directPS = CTFontCopyPostScriptName(direct) as String
    let directFamily = CTFontCopyFamilyName(direct) as String
    if directPS.caseInsensitiveCompare(canonical) == .orderedSame
      || directFamily.caseInsensitiveCompare(canonical) == .orderedSame,
       !CaptionFontCatalog.isForbiddenSongti(directPS) {
      resolved = direct
    } else if let nsByName = NSFont(name: canonical, size: size),
              !CaptionFontCatalog.isForbiddenSongti(nsByName.fontName) {
      resolved = nsByName as CTFont
    } else {
      let familyDesc = CTFontDescriptorCreateWithAttributes(
        [kCTFontFamilyNameAttribute: canonical] as CFDictionary
      )
      let byFamily = CTFontCreateWithFontDescriptor(familyDesc, size, nil)
      let familyPS = CTFontCopyPostScriptName(byFamily) as String
      let matchedFamily = CTFontCopyFamilyName(byFamily) as String
      if matchedFamily.caseInsensitiveCompare(canonical) == .orderedSame,
         !CaptionFontCatalog.isForbiddenSongti(familyPS) {
        resolved = byFamily
      }
    }

    guard var baseFont = resolved else {
      let fallback = NSFont.systemFont(ofSize: size, weight: bold ? .bold : .medium)
      return withSafeCJKCascade(fallback as CTFont, size: size, bold: bold, skipIfNativeCJK: true)
    }

    if let traited = CTFontCreateCopyWithSymbolicTraits(
      baseFont,
      size,
      nil,
      bold ? .boldTrait : [],
      .boldTrait
    ) {
      let traitedPS = CTFontCopyPostScriptName(traited) as String
      if !CaptionFontCatalog.isForbiddenSongti(traitedPS) {
        baseFont = traited
      }
    }

    let nativeCJKPrefixes = ["NotoSansSC", "LXGWWenKai", "NotoSerifSC", "SmileySans", "PingFang"]
    let resolvedPS = CTFontCopyPostScriptName(baseFont) as String
    let isNativeCJK = nativeCJKPrefixes.contains { resolvedPS.hasPrefix($0) }
    return withSafeCJKCascade(baseFont, size: size, bold: bold, skipIfNativeCJK: isNativeCJK)
  }

  private static func withSafeCJKCascade(
    _ font: CTFont,
    size: CGFloat,
    bold: Bool,
    skipIfNativeCJK: Bool
  ) -> CTFont {
    guard !skipIfNativeCJK else { return font }
    let pingFangName = bold ? "PingFangSC-Semibold" : "PingFangSC-Medium"
    let cascadeNames = [CaptionFontCatalog.notoSansSCPostScript, pingFangName]
    let cascadeDescriptors: [CTFontDescriptor] = cascadeNames.map {
      CTFontDescriptorCreateWithNameAndSize($0 as CFString, size)
    }
    let attributes: [CFString: Any] = [
      kCTFontCascadeListAttribute: cascadeDescriptors,
    ]
    let descriptor = CTFontDescriptorCreateCopyWithAttributes(
      CTFontCopyFontDescriptor(font),
      attributes as CFDictionary
    )
    return CTFontCreateWithFontDescriptor(descriptor, size, nil)
  }

  static func width(
    of line: String,
    fontSize: CGFloat,
    bold: Bool,
    fontPostScriptName: String = AnnotateTextFont.systemFontName
  ) -> CGFloat {
    let font = makeFont(size: fontSize, bold: bold, fontPostScriptName: fontPostScriptName)
    let ctLine = CTLineCreateWithAttributedString(attributed(line, font: font, color: nil, outline: false))
    return CGFloat(CTLineGetTypographicBounds(ctLine, nil, nil, nil))
  }

  static func attributed(_ text: String, font: CTFont, color: CGColor?, outline: Bool) -> NSAttributedString {
    var attributes: [NSAttributedString.Key: Any] = [.init(kCTFontAttributeName as String): font]
    if let color {
      attributes[.init(kCTForegroundColorAttributeName as String)] = color
    } else {
      attributes[.init(kCTForegroundColorFromContextAttributeName as String)] = true
    }
    if outline {
      attributes[.init(kCTStrokeColorAttributeName as String)] = CGColor(gray: 0, alpha: 0.9)
      attributes[.init(kCTStrokeWidthAttributeName as String)] = -4.0 as CGFloat
    }
    return NSAttributedString(string: text, attributes: attributes)
  }

  private static func horizontalPadding(fontSize: CGFloat, settings: VideoEditorCaptionSettings) -> CGFloat {
    if !settings.usesTextOutline && settings.backgroundOpacity > 0 {
      return max((fontSize * 0.60).rounded(), 18)
    }
    return max((fontSize * 0.48).rounded(), 14)
  }

  private static func verticalPadding(fontSize: CGFloat, settings: VideoEditorCaptionSettings) -> CGFloat {
    if !settings.usesTextOutline && settings.backgroundOpacity > 0 {
      return max((fontSize * 0.30).rounded(), 10)
    }
    return max((fontSize * 0.28).rounded(), 10)
  }
}

/// Draws a caption layout into a bitmap (export: Core Image; preview: SwiftUI Image).
nonisolated enum VideoEditorCaptionRenderer {
  /// The caption box as an image `scale` times the layout size (pixels per layout unit).
  static func image(
    _ layout: VideoEditorCaptionLayout,
    settings: VideoEditorCaptionSettings,
    scale: CGFloat = 1
  ) -> CGImage? {
    let width = Int(ceil(layout.size.width * scale))
    let height = Int(ceil(layout.size.height * scale))
    guard width > 0, height > 0,
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { return nil }

    // Draw in 1080p reference units; the context maps them cleanly to target pixels.
    context.scaleBy(x: scale * layout.unit, y: scale * layout.unit)
    context.setShouldSmoothFonts(false)
    context.setAllowsAntialiasing(true)
    context.setShouldAntialias(true)

    let box = CGRect(origin: .zero, size: layout.referenceSize)
    if settings.backgroundOpacity > 0 {
      let radius = min(max(18, layout.fontSize * 0.36), box.height / 2)
      let capsulePath = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
      context.saveGState()
      context.addPath(capsulePath)
      context.setFillColor(settings.backgroundFillCGColor)
      context.fillPath()

      // Subtle rim so `pill` has SubCast's frosted glass edge and `paper` stays crisp over white UI.
      let rimInset: CGFloat = 0.75
      if box.width > rimInset * 4, box.height > rimInset * 4 {
        let rimRect = box.insetBy(dx: rimInset, dy: rimInset)
        let rimRadius = max(radius - rimInset, 1)
        context.addPath(CGPath(roundedRect: rimRect, cornerWidth: rimRadius, cornerHeight: rimRadius, transform: nil))
        let rimColor: CGColor = settings.stylePreset == .paper
          ? CGColor(srgbRed: 0.08, green: 0.08, blue: 0.09, alpha: 0.12 * min(max(settings.backgroundOpacity, 0), 1))
          : CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.10 * min(max(settings.backgroundOpacity, 0), 1))
        context.setLineWidth(1.2)
        context.setStrokeColor(rimColor)
        context.strokePath()
      }
      context.restoreGState()
    }

    let outline = settings.usesTextOutline
    var cursorFromTop = layout.padding.height
    var previousTier: VideoEditorCaptionLayout.Tier?

    for rendered in layout.renderedLines {
      if let prev = previousTier, prev != rendered.tier {
        cursorFromTop += layout.tierGap
      }
      previousTier = rendered.tier

      let font = VideoEditorCaptionLayout.makeFont(
        size: rendered.fontSize,
        bold: rendered.isBold,
        fontPostScriptName: settings.fontPostScriptName
      )
      let fillColor = rendered.tier == .primary ? settings.textCGColor : settings.secondaryTextCGColor
      let fillLine = CTLineCreateWithAttributedString(
        VideoEditorCaptionLayout.attributed(rendered.text, font: font, color: fillColor, outline: false)
      )
      let lineWidth = CGFloat(CTLineGetTypographicBounds(fillLine, nil, nil, nil))
      // CoreGraphics is bottom-up: line 0 sits near the top of the box.
      let baseline = layout.referenceSize.height - cursorFromTop - rendered.ascent
      let originX = (layout.referenceSize.width - lineWidth) / 2

      if outline {
        // Two-pass SubCast stroke-then-fill (`lineJoin = .round`, `rgba(0,0,0,0.9)` + subtle drop shadow)
        // so outer dark outline never eats inward into CJK character stems.
        let strokeLine = CTLineCreateWithAttributedString(
          VideoEditorCaptionLayout.attributed(rendered.text, font: font, color: nil, outline: false)
        )
        let strokeWidth = max(rendered.fontSize * (rendered.tier == .primary ? 0.135 : 0.12), 2.5)
        context.saveGState()
        context.setShadow(
          offset: CGSize(width: 0, height: -rendered.fontSize * 0.045),
          blur: rendered.fontSize * 0.14,
          color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.45)
        )
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.setLineWidth(strokeWidth)
        context.setStrokeColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.90))
        context.setTextDrawingMode(.stroke)
        context.textPosition = CGPoint(x: originX, y: baseline)
        CTLineDraw(strokeLine, context)
        context.restoreGState()
      }

      context.saveGState()
      context.setTextDrawingMode(.fill)
      context.textPosition = CGPoint(x: originX, y: baseline)
      CTLineDraw(fillLine, context)
      context.restoreGState()

      cursorFromTop += rendered.lineHeight
    }

    return context.makeImage()
  }
}
