//
//  AnnotateToolFamily.swift
//  Rockshot
//
//  [INPUT]: 依赖 AnnotationToolType 的工具定义
//  [OUTPUT]: 提供 AnnotateToolFamily（工具栏的工具家族）与 toolbarFamilies 顺序
//  [POS]: 标注工具栏的分组模型。同类工具合用一个槽位，槽位显示上次用过的变体；
//         AnnotateToolbarView 渲染它，单键快捷键仍直达每个变体
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

/// 同一类意图的工具。工具栏为每个家族只放一个槽位。
/// 马赛克与聚光灯各占一个槽位：两者都是一级高频操作，图标固定，不随上次用过的变体变化。
nonisolated enum AnnotateToolFamily: String, CaseIterable, Hashable, Identifiable {
  case shape
  case line
  case text
  case redact
  case spotlight
  case counter
  case draw

  var id: String { rawValue }

  /// 工具栏从左到右的家族顺序。宽度不够时从末尾折进「更多」。
  static let toolbarFamilies: [AnnotateToolFamily] = allCases

  /// 家族成员，第一个是从未用过时的默认变体。
  var tools: [AnnotationToolType] {
    switch self {
    case .shape: return [.rectangle, .filledRectangle, .oval]
    case .line: return [.arrow, .line]
    case .text: return [.text]
    case .redact: return [.blur]
    case .spotlight: return [.spotlight]
    case .counter: return [.counter]
    case .draw: return [.pencil, .highlighter]
    }
  }

  var hasVariants: Bool { tools.count > 1 }

  func contains(_ tool: AnnotationToolType) -> Bool {
    tools.contains(tool)
  }

  static func family(of tool: AnnotationToolType) -> AnnotateToolFamily? {
    allCases.first { $0.contains(tool) }
  }

  // ============================================================
  // MARK: 记忆上次用过的变体
  // ============================================================

  var lastToolDefaultsKey: String { "annotate.toolFamily.last.\(rawValue)" }

  /// 槽位当前代表的工具：正在用的成员优先，否则是上次用过的，再否则是默认变体。
  func representative(selected: AnnotationToolType, remembered: String) -> AnnotationToolType {
    if contains(selected) { return selected }
    if let tool = AnnotationToolType(rawValue: remembered), contains(tool) { return tool }
    return tools[0]
  }
}
