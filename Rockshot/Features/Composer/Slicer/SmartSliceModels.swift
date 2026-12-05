//
//  SmartSliceModels.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Annotate/Models/AnnotateBackdrop.swift 的 BackdropSpec 与 GradientPreset（只读）；依赖 CoreGraphics。
 * [OUTPUT]: 提供 SliceAspect（四种出图比例）、SliceFraming（单页背景框样式）、SliceConfiguration、SlicePlan（切线结果）。
 * [POS]: 长图切片的纯数据层。SmartImageSlicerService 读它规划切线，SlicePageRenderer 读它画页面，
 *        ComposerState 持有并让界面编辑。全部 nonisolated 值类型，可在任意线程使用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

// ============================================================
// MARK: - 出图比例
// ============================================================

/// 长图切片的目标比例。ratio = 宽 / 高。
nonisolated enum SliceAspect: String, CaseIterable, Identifiable, Sendable {
  case portrait3x4
  case portrait4x5
  case square
  case landscape16x9

  var id: String { rawValue }

  var ratio: CGFloat {
    switch self {
    case .portrait3x4: 3.0 / 4.0
    case .portrait4x5: 4.0 / 5.0
    case .square: 1
    case .landscape16x9: 16.0 / 9.0
    }
  }

  /// 比例文字，各语言通用。
  var ratioLabel: String {
    switch self {
    case .portrait3x4: "3:4"
    case .portrait4x5: "4:5"
    case .square: "1:1"
    case .landscape16x9: "16:9"
    }
  }
}

// ============================================================
// MARK: - 背景框
// ============================================================

/// 每页外面包一层丝绸/渐变背景的样式。所有尺寸按「内容宽度」的比例给出，
/// 这样 1200 px 与 3000 px 的长图画出来的观感一致。
nonisolated struct SliceFraming: Equatable, Sendable {
  var backdrop: BackdropSpec
  /// 内容四周留白，占内容宽度的比例。
  var paddingFraction: CGFloat
  /// 内容圆角，占内容宽度的比例。外框圆角 = 内圆角 + 留白（同心）。
  var cornerFraction: CGFloat
  /// 阴影不透明度，0...1。
  var shadowOpacity: CGFloat
  /// 右下角的 `1 / N` 磨砂角标。
  var showsPageBadge: Bool
  /// 外框是否裁成同心圆角（透明角）。社交平台通常要方角，默认关。
  var roundsCanvas: Bool

  static let `default` = SliceFraming(
    backdrop: GradientPreset.aurora.spec,
    paddingFraction: 0.07,
    cornerFraction: 0.028,
    shadowOpacity: 0.34,
    showsPageBadge: true,
    roundsCanvas: false
  )
}

// ============================================================
// MARK: - 配置与结果
// ============================================================

nonisolated struct SliceConfiguration: Equatable, Sendable {
  var aspect: SliceAspect
  /// 切线搜索带，占目标页高的比例。默认 ±18%。
  var searchBand: CGFloat
  /// nil 表示不加背景框，页面就是原图切片。
  var framing: SliceFraming?

  init(aspect: SliceAspect = .portrait3x4, searchBand: CGFloat = 0.18, framing: SliceFraming? = nil) {
    self.aspect = aspect
    self.searchBand = min(max(searchBand, 0), 0.45)
    self.framing = framing
  }
}

/// 一次切片的结果。`cuts` 是自顶向下的像素行号，不含 0 与图高。
nonisolated struct SlicePlan: Equatable, Sendable {
  let imageHeight: Int
  /// 单页内容的目标高度（像素），由比例与留白算出。
  let targetPageHeight: CGFloat
  let cuts: [Int]

  var pageCount: Int { cuts.count + 1 }

  /// 每页覆盖的像素行区间，自顶向下，首尾相接。
  var ranges: [Range<Int>] {
    let edges = [0] + cuts + [imageHeight]
    return (0 ..< edges.count - 1).map { edges[$0] ..< edges[$0 + 1] }
  }
}
