//
//  AnnotationToolType.swift
//  Rockshot
//
//  Enum defining all available annotation tools
//

import Foundation

/// Tool types available in annotation editor
nonisolated enum AnnotationToolType: String, CaseIterable, Identifiable {
  case selection
  case crop
  case cutOut
  case rectangle
  case filledRectangle
  case oval
  case arrow
  case line
  case text
  case highlighter
  case blur
  case spotlight
  case counter
  case watermark
  case pencil
  case measure
  case magnifier
  case stamp
  case mockup

  var id: String { rawValue }

  /// 常用工具，常驻工具栏。顺序与 CleanShot X 一致，老用户不用重新找。
  static let primaryTools: [AnnotationToolType] = [
    .rectangle, .filledRectangle, .oval, .line, .arrow, .text, .blur, .spotlight,
    .counter, .pencil, .highlighter
  ]

  /// 低频工具，固定收在「更多」菜单里。渐进呈现：需要时一次点击就到，平时不占视线。
  static let advancedTools: [AnnotationToolType] = [.stamp, .measure, .magnifier, .watermark]

  /// Annotation tools that create or edit drawable items on the image canvas.
  /// Shared by the full Annotate window and inline area-annotate overlay so the
  /// two surfaces stay in sync when tools are added.
  static let drawableTools: [AnnotationToolType] = primaryTools + advancedTools

  static let inlineAnnotateTools: [AnnotationToolType] = [.selection] + drawableTools

  private static let inlineShapeToolSet: Set<AnnotationToolType> = [
    .rectangle, .filledRectangle, .oval, .arrow, .line
  ]

  static let inlineToolGroups: [[AnnotationToolType]] = [
    [.selection],
    drawableTools.filter { inlineShapeToolSet.contains($0) },
    drawableTools.filter { !inlineShapeToolSet.contains($0) }
  ]

  /// 图标名。"lucide." 前缀取资源目录（Shared/Styles/Glyph.swift 解析），一眼能认出工具在做什么。
  var icon: String {
    switch self {
    case .selection: return "lucide.mouse-pointer-2"
    case .crop: return "lucide.crop"
    case .cutOut: return "lucide.scissors-line-dashed"
    case .rectangle: return "lucide.square"
    case .filledRectangle: return "lucide.square-filled"
    case .oval: return "lucide.circle"
    case .arrow: return "lucide.move-up-right"
    case .line: return "lucide.slash"
    case .text: return "lucide.type"
    case .highlighter: return "lucide.highlighter"
    case .blur: return "lucide.eye-off"
    case .spotlight: return "lucide.focus"
    case .counter: return "lucide.circle-one"
    case .watermark: return "lucide.stamp"
    case .pencil: return "lucide.pencil-line"
    case .measure: return "lucide.ruler"
    case .magnifier: return "lucide.zoom-in"
    case .stamp: return "lucide.smile-plus"
    case .mockup: return "lucide.box"
    }
  }

  /// Default keyboard shortcut for this tool
  var defaultShortcut: Character {
    switch self {
    case .selection: return "v"
    case .crop: return "c"
    case .cutOut: return "x"
    case .rectangle: return "r"
    case .filledRectangle: return "f"
    case .oval: return "o"
    case .arrow: return "a"
    case .line: return "l"
    case .text: return "t"
    case .highlighter: return "h"
    case .blur: return "b"
    case .spotlight: return "s"
    case .counter: return "n"
    case .watermark: return "w"
    case .pencil: return "p"
    case .measure: return "u"
    case .magnifier: return "z"
    case .stamp: return "g"
    case .mockup: return "m"
    }
  }

  /// Display name for the tool
  var displayName: String {
    switch self {
    case .selection: return L10n.Annotate.selectionTool
    case .crop: return L10n.Annotate.cropTool
    case .cutOut: return L10n.Annotate.cutOutTool
    case .rectangle: return L10n.Annotate.rectangleTool
    case .filledRectangle: return L10n.Annotate.filledRectangleTool
    case .oval: return L10n.Annotate.ovalTool
    case .arrow: return L10n.Annotate.arrowTool
    case .line: return L10n.Annotate.lineTool
    case .text: return L10n.Annotate.textTool
    case .highlighter: return L10n.Annotate.highlighterTool
    case .blur: return L10n.Annotate.blurTool
    case .spotlight: return L10n.Annotate.spotlightTool
    case .counter: return L10n.Annotate.counterTool
    case .watermark: return L10n.Annotate.watermarkTool
    case .pencil: return L10n.Annotate.pencilTool
    case .measure: return L10n.Annotate.measureTool
    case .magnifier: return L10n.Annotate.magnifierTool
    case .stamp: return L10n.Annotate.stampTool
    case .mockup: return L10n.Annotate.mockupTool
    }
  }

  var supportsQuickPropertiesBar: Bool {
    switch self {
    case .rectangle, .filledRectangle, .oval, .arrow, .line, .text, .highlighter, .blur, .spotlight, .counter, .measure, .magnifier, .watermark, .pencil, .stamp:
      return true
    case .selection, .crop, .cutOut, .mockup:
      return false
    }
  }

  /// Drawable tools that should only commit a new blank-canvas item after a
  /// drag intent. Counter, Measure and Magnifier stay click-to-place, text keeps its click-to-edit
  /// flow, and freehand tools keep their existing path-count behavior.
  var requiresDragToCreateAnnotation: Bool {
    switch self {
    case .rectangle, .filledRectangle, .oval, .arrow, .line, .blur, .spotlight, .watermark:
      return true
    case .selection, .crop, .cutOut, .text, .highlighter, .counter, .measure, .magnifier, .pencil, .mockup, .stamp:
      return false
    }
  }

  var supportsQuickStrokeColor: Bool {
    switch self {
    case .rectangle, .filledRectangle, .oval, .arrow, .line, .text, .highlighter, .spotlight, .counter, .measure, .magnifier, .watermark, .pencil:
      return true
    case .selection, .crop, .cutOut, .blur, .stamp, .mockup:
      return false
    }
  }

  var supportsQuickFillColor: Bool {
    false
  }

  var supportsQuickStrokeWidth: Bool {
    switch self {
    case .rectangle, .filledRectangle, .oval, .arrow, .line, .highlighter, .blur, .spotlight, .counter, .magnifier, .pencil:
      return true
    case .selection, .crop, .cutOut, .text, .measure, .stamp, .watermark, .mockup:
      return false
    }
  }

  var supportsQuickCornerRadius: Bool {
    switch self {
    case .rectangle, .filledRectangle, .text, .spotlight:
      return true
    case .selection, .crop, .cutOut, .oval, .arrow, .line, .highlighter, .blur, .counter, .measure, .magnifier, .watermark, .pencil, .mockup, .stamp:
      return false
    }
  }

  var supportsQuickLineStyle: Bool {
    switch self {
    case .rectangle, .filledRectangle, .oval, .arrow, .line, .spotlight:
      return true
    case .selection, .crop, .cutOut, .text, .highlighter, .blur, .counter, .measure, .magnifier, .watermark, .pencil, .mockup, .stamp:
      return false
    }
  }
}
