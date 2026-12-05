//
//  AnnotateBeautifyStyle.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AnnotateCanvasPresetPayload（可编码的背景参数）与 UserDefaults。
 * [OUTPUT]: 提供 AnnotateBeautifyStyle：记住最近用过的背景，并按截图尺寸给出美化参数。
 * [POS]: 「美化」的唯一样式来源。编辑器首次打开背景、快捷访问「美化」按钮都读它，
 *        所以两处出图一致。AnnotateState 在用户改背景时写入。
 *        边距和圆角按截图尺寸等比缩放：在大图上调好的样式，套到小图上比例不变。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Foundation

enum AnnotateBeautifyStyle {
  static let storageKey = PreferencesKeys.annotateLastBackdrop

  /// 最近一次用过的背景，连同当时截图的尺寸。
  struct Remembered: Codable, Equatable {
    var payload: AnnotateCanvasPresetPayload
    var referenceSize: CGSize
  }

  // ------------------------------------------------------------
  // 默认值：没有记忆时的最美样式
  // ------------------------------------------------------------

  static let defaultShadow: CGFloat = 0.3

  /// 边距取长边的 6%（24～120pt），大图小图比例一致。
  static func suggestedPadding(for size: CGSize) -> CGFloat {
    min(max((max(size.width, size.height) * 0.06).rounded(), 24), 120)
  }

  /// 圆角取短边的 1.6%（8～20pt），学自 CleanShot 的相对圆角。
  static func suggestedCornerRadius(for size: CGSize) -> CGFloat {
    min(max((min(size.width, size.height) * 0.016).rounded(), 8), 20)
  }

  static func defaultPayload(for size: CGSize) -> AnnotateCanvasPresetPayload {
    AnnotateCanvasPresetPayload(
      backgroundStyle: CodableBackgroundStyle(from: .gradient(.auto))!,
      padding: suggestedPadding(for: size),
      shadowIntensity: defaultShadow,
      cornerRadius: suggestedCornerRadius(for: size),
      autoBalance: true
    )
  }

  // ------------------------------------------------------------
  // 记忆
  // ------------------------------------------------------------

  /// 只记住有背景的样式。「无」不是一种美化。
  static func remember(
    _ payload: AnnotateCanvasPresetPayload,
    imageSize: CGSize,
    defaults: UserDefaults = .standard
  ) {
    guard payload.backgroundStyle.kind != .none, imageSize.width > 0, imageSize.height > 0 else { return }
    let remembered = Remembered(payload: payload, referenceSize: imageSize)
    guard let data = try? JSONEncoder().encode(remembered) else { return }
    defaults.set(data, forKey: storageKey)
  }

  static func remembered(defaults: UserDefaults = .standard) -> Remembered? {
    guard let data = defaults.data(forKey: storageKey) else { return nil }
    return try? JSONDecoder().decode(Remembered.self, from: data)
  }

  // ------------------------------------------------------------
  // 出图参数
  // ------------------------------------------------------------

  /// 给 `size` 大小的截图用的美化参数：最近用过的背景按尺寸缩放，否则用默认值。
  static func payload(for size: CGSize, defaults: UserDefaults = .standard) -> AnnotateCanvasPresetPayload {
    guard let remembered = remembered(defaults: defaults) else { return defaultPayload(for: size) }
    return scaled(remembered, to: size)
  }

  static func scaled(_ remembered: Remembered, to size: CGSize) -> AnnotateCanvasPresetPayload {
    var payload = remembered.payload
    let reference = remembered.referenceSize
    guard reference.width > 0, reference.height > 0, size.width > 0, size.height > 0 else { return payload }
    let longRatio = max(size.width, size.height) / max(reference.width, reference.height)
    let shortRatio = min(size.width, size.height) / min(reference.width, reference.height)
    payload.padding = (payload.padding * longRatio).rounded()
    payload.inset = (payload.inset * longRatio).rounded()
    payload.cornerRadius = (payload.cornerRadius * shortRatio).rounded()
    payload.outerCornerRadius = payload.outerCornerRadius.map { ($0 * shortRatio).rounded() }
    return payload
  }
}
