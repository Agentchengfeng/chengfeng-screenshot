/**
 * [INPUT]: 依赖 PreferencesKeys、AnnotateBeautifyStyle、AnnotateExporter、AnnotateManager 与 AnnotationSessionStore。
 * [OUTPUT]: 提供 QuickAccessPinBeautifyStore（持久化开关，默认关闭）与 QuickAccessPinBeautifyResolver（原图提取与边框美化渲染）。
 * [POS]: 钉住卡片边框美化的单一事实源。钉图控制器在初始化、刷新与切换开关时读它，保证与快捷访问/编辑器美化效果完全一致且不叠双层边框。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Combine
import Foundation

@MainActor
enum QuickAccessPinBeautifyPadding: String, CaseIterable, Identifiable {
  case compact
  case standard
  case spacious

  var id: String { rawValue }

  var ratio: CGFloat {
    switch self {
    case .compact: return 0.035
    case .standard: return 0.06
    case .spacious: return 0.095
    }
  }

  var title: String {
    switch self {
    case .compact: return L10n.SuperPin.beautifyPaddingCompact
    case .standard: return L10n.SuperPin.beautifyPaddingStandard
    case .spacious: return L10n.SuperPin.beautifyPaddingSpacious
    }
  }

  static func closest(to ratio: CGFloat) -> Self {
    if ratio < 0.048 { return .compact }
    if ratio > 0.078 { return .spacious }
    return .standard
  }
}

@MainActor
final class QuickAccessPinBeautifyStore: ObservableObject {
  static let shared = QuickAccessPinBeautifyStore()

  static let curatedPresets: [GradientPreset] = [
    .auto, .glacier, .aurora, .nebula, .dusk, .bloom, .paper, .mist, .midnight,
  ]

  private static let referenceSize = CGSize(width: 1000, height: 1000)

  @Published private(set) var isEnabled: Bool
  @Published private(set) var styleRevision: Int = 0
  private let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
    if defaults.object(forKey: PreferencesKeys.quickAccessPinBeautifyEnabled) != nil {
      isEnabled = defaults.bool(forKey: PreferencesKeys.quickAccessPinBeautifyEnabled)
    } else {
      isEnabled = false
    }
  }

  func setEnabled(_ value: Bool) {
    guard isEnabled != value else { return }
    isEnabled = value
    defaults.set(value, forKey: PreferencesKeys.quickAccessPinBeautifyEnabled)
  }

  var currentGradientPreset: GradientPreset? {
    guard let remembered = AnnotateBeautifyStyle.remembered(defaults: defaults) else {
      return .auto
    }
    if case let .gradient(preset) = remembered.payload.backgroundStyle.toBackgroundStyle() {
      return preset
    }
    return nil
  }

  var currentPaddingLevel: QuickAccessPinBeautifyPadding {
    guard let remembered = AnnotateBeautifyStyle.remembered(defaults: defaults) else {
      return .standard
    }
    let longSide = max(remembered.referenceSize.width, remembered.referenceSize.height)
    guard longSide > 0 else { return .standard }
    return .closest(to: remembered.payload.padding / longSide)
  }

  /// 更新全局美化样式（与快捷访问「美化」、标注编辑器首次背景共用 AnnotateBeautifyStyle）。
  func applyGradientPreset(_ preset: GradientPreset) {
    guard let codable = CodableBackgroundStyle(from: .gradient(preset)) else { return }
    var payload = AnnotateBeautifyStyle.payload(for: Self.referenceSize, defaults: defaults)
    payload.backgroundStyle = codable
    AnnotateBeautifyStyle.remember(payload, imageSize: Self.referenceSize, defaults: defaults)
    styleRevision &+= 1
  }

  func applyPadding(_ level: QuickAccessPinBeautifyPadding) {
    var payload = AnnotateBeautifyStyle.payload(for: Self.referenceSize, defaults: defaults)
    payload.padding = (Self.referenceSize.width * level.ratio).rounded()
    AnnotateBeautifyStyle.remember(payload, imageSize: Self.referenceSize, defaults: defaults)
    styleRevision &+= 1
  }

  func applySavedPreset(_ preset: AnnotateCanvasPreset) {
    guard preset.payload.backgroundStyle.kind != .none else { return }
    AnnotateBeautifyStyle.remember(preset.payload, imageSize: Self.referenceSize, defaults: defaults)
    styleRevision &+= 1
  }
}

@MainActor
enum QuickAccessPinBeautifyResolver {
  struct ResolvedImages {
    /// 去掉自动默认预设边框后的干净原图（用于关闭美化、以及合并到多图画布防双边框）。
    let cleanImage: NSImage
    /// 磁盘原图（含用户手动标注或外部已烘焙样式）。
    let loadedImage: NSImage
    /// 当前是否能安全重新套用美化（已手动标注且带背景的图不二次叠框）。
    let canApplyBeautify: Bool
  }

  static func resolveImages(
    item: QuickAccessItem,
    imageOverride: NSImage? = nil,
    sessionOverride: AnnotationSessionData? = nil
  ) -> ResolvedImages {
    let loaded = imageOverride ?? loadImage(for: item)
    let session = sessionOverride
      ?? AnnotateManager.shared.getSessionData(for: item.id)
      ?? AnnotationSessionStore.shared.load(for: item.url)

    guard let session, session.canvasEffects.backgroundStyle != .none else {
      return ResolvedImages(cleanImage: loaded, loadedImage: loaded, canApplyBeautify: true)
    }

    // 开启「截图默认预设」但未做标注/裁剪时，保留的 originalImageData 是干净原图，
    // 关闭边框美化时直接还原它，避免钉图被迫带着厚重渐变框。
    if session.annotations.isEmpty,
       session.cropRect == nil,
       let original = NSImage(data: session.originalImageData) {
      let normalized = normalizeLogicalSize(original, matchingScaleOf: loaded)
      return ResolvedImages(cleanImage: normalized, loadedImage: loaded, canApplyBeautify: true)
    }

    // 已经过编辑器二次标注且带背景的成品图，不再叠加第二层边框。
    return ResolvedImages(cleanImage: loaded, loadedImage: loaded, canApplyBeautify: false)
  }

  static func render(from resolved: ResolvedImages, beautifyEnabled: Bool) -> NSImage {
    guard beautifyEnabled else { return resolved.cleanImage }
    guard resolved.canApplyBeautify else { return resolved.loadedImage }
    let payload = AnnotateBeautifyStyle.payload(for: resolved.cleanImage.size)
    return AnnotateExporter.renderCanvasEffects(
      sourceImage: resolved.cleanImage,
      effects: payload.canvasEffects
    ) ?? resolved.loadedImage
  }

  static func makeThumbnail(from image: NSImage, maxDimension: CGFloat = 320) -> NSImage {
    let size = image.size
    guard size.width > 0, size.height > 0 else { return image }
    let maxSide = max(size.width, size.height)
    guard maxSide > maxDimension else { return image }
    let scale = maxDimension / maxSide
    let targetSize = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    let thumb = NSImage(size: targetSize)
    thumb.lockFocus()
    NSGraphicsContext.current?.imageInterpolation = .high
    image.draw(
      in: NSRect(origin: .zero, size: targetSize),
      from: NSRect(origin: .zero, size: size),
      operation: .copy,
      fraction: 1
    )
    thumb.unlockFocus()
    return thumb
  }

  private static func loadImage(for item: QuickAccessItem) -> NSImage {
    let access = SandboxFileAccessManager.shared.beginAccessingURL(item.url)
    defer { access.stop() }
    return AnnotateState.loadImageWithCorrectScale(from: item.url)
      ?? NSImage(contentsOf: item.url)
      ?? item.thumbnail
  }

  /// 确保从 PNG Data 解码的原始截图与磁盘图保持相同的逻辑点密度（例如 2x Retina）。
  private static func normalizeLogicalSize(_ image: NSImage, matchingScaleOf reference: NSImage) -> NSImage {
    guard let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 else {
      return image
    }
    let scale: CGFloat
    if let refRep = reference.representations.first, refRep.pixelsWide > 0, reference.size.width > 0 {
      scale = max(CGFloat(refRep.pixelsWide) / reference.size.width, 1)
    } else {
      scale = NSScreen.main?.backingScaleFactor ?? 2
    }
    let logicalSize = NSSize(
      width: CGFloat(rep.pixelsWide) / scale,
      height: CGFloat(rep.pixelsHigh) / scale
    )
    if abs(image.size.width - logicalSize.width) > 0.5 || abs(image.size.height - logicalSize.height) > 0.5 {
      image.size = logicalSize
    }
    return image
  }
}
