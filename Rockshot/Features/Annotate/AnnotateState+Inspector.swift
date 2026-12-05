//
//  AnnotateState+Inspector.swift
//  Rockshot
//
//  [INPUT]: 依赖 AnnotateState 的 quickProperties* 能力判断与 selectedTranslation
//  [OUTPUT]: 提供 quickPropertiesHasEditableControls、showsFloatingInspector
//  [POS]: 浮动检查器的唯一显隐判断。AnnotateMainView 决定显隐，AnnotateQuickPropertiesBar 决定内容
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

extension AnnotateState {
  // ============================================================
  // MARK: 渐进式呈现
  // 检查器只在「有东西可改」时出现：选中了可调样式的标注，
  // 或拿着一个有默认样式的工具。选择工具空选时不出现，画布不被打扰。
  // ============================================================

  /// 当前上下文是否有任何可编辑的样式控件。
  var quickPropertiesHasEditableControls: Bool {
    let hasTranslation = quickPropertiesSelectedAnnotationCount == 1 && selectedTranslation != nil
    return hasTranslation
      || quickPropertiesSupportsStrokeColor
      || quickPropertiesSupportsFill
      || quickPropertiesSupportsTextPresentation
      || quickPropertiesSupportsTextBackground
      || quickPropertiesSupportsTextFontSize
      || quickPropertiesSupportsWatermark
      || quickPropertiesSupportsBlurType
      || quickPropertiesSupportsSpotlightOpacity
      || quickPropertiesSupportsStrokeWidth
      || quickPropertiesSupportsCornerRadius
      || quickPropertiesSupportsLineStyle
      || quickPropertiesSupportsArrowStyle
      || quickPropertiesSupportsAnnotationRotation
      || quickPropertiesSupportsStamp
      || quickPropertiesSupportsHighlighterTextSnapping
      || quickPropertiesSupportsMeasureAxis
      || quickPropertiesSupportsMeasureUnit
      || quickPropertiesSupportsMagnifier
  }

  /// 浮动检查器是否显示。预览模式与无可编辑项时隐藏。
  var showsFloatingInspector: Bool {
    editorMode != .preview && showsQuickPropertiesBar && quickPropertiesHasEditableControls
  }
}
