//
//  BentoModels.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Annotate/Models/AnnotateBackdrop.swift 的 BackdropSpec 与 GradientPreset（只读）；依赖 CoreGraphics。
 * [OUTPUT]: 提供 BentoLayoutKind（六种版式）、BentoCanvasAspect、BentoBadgeLabels、BentoStyle、BentoBadge、BentoCell、BentoLayoutPlan。
 * [POS]: 拼图的纯数据层。BentoComposerEngine 读它算矩形与出图，ComposerState 持有并让界面编辑。
 *        布局坐标一律「自顶向下」，与界面直觉一致；渲染时才翻转。全部 nonisolated 值类型。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

// ============================================================
// MARK: - 版式
// ============================================================

nonisolated enum BentoLayoutKind: String, CaseIterable, Identifiable, Sendable {
  /// 改版前 / 改版后：两张独立卡片并排。
  case beforeAfterSideBySide
  /// 改版前 / 改版后：同一张卡片，竖线分割对半显示。
  case beforeAfterSplit
  /// 非对称双图：6:4 宽窄搭配。
  case bentoDuo
  /// 三图：左侧主图 + 右侧上下两张。
  case bentoHeroStack
  /// 四图：2×2 错位便当格。
  case bentoGrid
  /// 步骤流：2 到 5 张横排，带序号与箭头。
  case stepFlow

  var id: String { rawValue }

  /// 该版式接受的图片张数。
  var supportedCounts: ClosedRange<Int> {
    switch self {
    case .beforeAfterSideBySide, .beforeAfterSplit, .bentoDuo: 2 ... 2
    case .bentoHeroStack: 3 ... 3
    case .bentoGrid: 4 ... 4
    case .stepFlow: 2 ... 5
    }
  }

  var isBeforeAfter: Bool { self == .beforeAfterSideBySide || self == .beforeAfterSplit }

  /// 适合当前张数的版式，顺序即界面顺序。
  static func kinds(forImageCount count: Int) -> [BentoLayoutKind] {
    allCases.filter { $0.supportedCounts.contains(count) }
  }

  /// 张数对应的默认版式。2 张默认前后对比；超过 5 张按 5 张步骤流，由调用方截断。
  static func recommended(forImageCount count: Int) -> BentoLayoutKind {
    switch count {
    case ...2: .beforeAfterSideBySide
    case 3: .bentoHeroStack
    case 4: .bentoGrid
    default: .stepFlow
    }
  }
}

/// 画布比例。`auto` 由版式与首图决定。
nonisolated enum BentoCanvasAspect: String, CaseIterable, Identifiable, Sendable {
  case auto
  case landscape16x10
  case wide16x9
  case square
  case portrait3x4

  var id: String { rawValue }

  /// 宽 / 高；`auto` 为 nil。
  var ratio: CGFloat? {
    switch self {
    case .auto: nil
    case .landscape16x10: 16.0 / 10.0
    case .wide16x9: 16.0 / 9.0
    case .square: 1
    case .portrait3x4: 3.0 / 4.0
    }
  }

  var label: String {
    switch self {
    case .auto: ""
    case .landscape16x10: "16:10"
    case .wide16x9: "16:9"
    case .square: "1:1"
    case .portrait3x4: "3:4"
    }
  }
}

// ============================================================
// MARK: - 样式
// ============================================================

/// 前后对比的两枚可编辑角标文字。
nonisolated struct BentoBadgeLabels: Equatable, Sendable {
  var before: String
  var after: String

  static let english = BentoBadgeLabels(before: "BEFORE", after: "AFTER")
  static let chinese = BentoBadgeLabels(before: "改版前", after: "改版后")
}

nonisolated struct BentoStyle: Equatable, Sendable {
  var backdrop: BackdropSpec
  /// 出图宽度（像素）。高度由比例与版式算出。
  var canvasWidth: CGFloat
  var aspect: BentoCanvasAspect
  /// 以下三项占画布宽度的比例。
  var paddingFraction: CGFloat
  var gutterFraction: CGFloat
  var cornerFraction: CGFloat
  var shadowOpacity: CGFloat
  var showsBadges: Bool
  var labels: BentoBadgeLabels
  var roundsCanvas: Bool

  static let `default` = BentoStyle(
    backdrop: GradientPreset.lagoon.spec,
    canvasWidth: 2400,
    aspect: .auto,
    paddingFraction: 0.045,
    gutterFraction: 0.022,
    cornerFraction: 0.016,
    shadowOpacity: 0.30,
    showsBadges: true,
    labels: .chinese,
    roundsCanvas: false
  )
}

// ============================================================
// MARK: - 布局结果
// ============================================================

nonisolated enum BentoBadge: Equatable, Sendable {
  /// 磨砂胶囊文字（前后对比）。
  case text(String)
  /// 磨砂圆形序号（步骤流）。
  case number(Int)
}

nonisolated struct BentoCell: Equatable, Sendable {
  /// 使用 `images[imageIndex]`。
  let imageIndex: Int
  /// 卡片可见区域，自顶向下。
  let clipRect: CGRect
  let badge: BentoBadge?
}

nonisolated struct BentoLayoutPlan: Equatable, Sendable {
  let kind: BentoLayoutKind
  let canvasSize: CGSize
  let cornerRadius: CGFloat
  let cells: [BentoCell]
  /// 分割对比的整幅卡片；非 nil 时 cells 为左右两半，只描一个圆角外框。
  let splitFrame: CGRect?
  /// 步骤流里放箭头的间隙，自顶向下。
  let connectors: [CGRect]
}
