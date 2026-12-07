//
//  ComposerControls.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Styles/RadiusTokens 的 Radius；依赖 Annotate/Services/AnnotateBackdropRenderer.image（只读）画背景色块；
 *          依赖 ComposerImageIO 与 AppKit 的 NSOpenPanel / NSImage。
 * [OUTPUT]: 提供自适应浅色/深色的工作室检查器卡片（ComposerSection）、选项芯片（ComposerChip / ComposerVisualChip）、
 *           滑杆（ComposerSliderRow）、开关（ComposerToggleRow）、背景色块网格（ComposerBackdropGrid）、
 *           图标按钮（ComposerIconButton）、动作按钮（ComposerStudioButton）、选图器（ComposerFilePicker）
 *           与全格式拖入加载器（ComposerDropLoader：同时支持 fileURL 与剪贴板/浏览器原生图片数据）。
 * [POS]: 切片与拼图工作室共用的原生自适应 UI 控件与拖放基础设施。所有控件遵守零悬停抖动原则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// ============================================================
// MARK: - 检查器卡片分组
// ============================================================

struct ComposerSection<Content: View>: View {
  let title: String
  var trailingText: String? = nil
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Text(title)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.secondary)
          .tracking(0.3)
        Spacer(minLength: 4)
        if let trailingText, !trailingText.isEmpty {
          Text(trailingText)
            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
            .foregroundStyle(.tertiary)
        }
      }
      content()
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.68))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.075), lineWidth: 0.75)
    )
  }
}

// ============================================================
// MARK: - 文本选项芯片（零悬停抖动）
// ============================================================

struct ComposerChip: View {
  let title: String
  var subtitle: String? = nil
  let isSelected: Bool
  let action: () -> Void

  @State private var isHovering = false
  private var height: CGFloat { subtitle == nil ? 30 : 38 }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
    Button(action: action) {
      VStack(spacing: 1) {
        Text(title)
          .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
          .lineLimit(1)
        if let subtitle {
          Text(subtitle)
            .font(.system(size: 9.5, weight: .medium))
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.accentColor.opacity(0.85) : Color.secondary)
        }
      }
      .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(isHovering ? 0.96 : 0.84))
      .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
      .padding(.horizontal, 6)
      .background(
        shape.fill(
          isSelected
            ? Color.accentColor.opacity(0.14)
            : Color.primary.opacity(isHovering ? 0.08 : 0.04)
        )
      )
      .overlay(
        shape.strokeBorder(
          isSelected
            ? Color.accentColor.opacity(0.75)
            : Color.primary.opacity(isHovering ? 0.14 : 0.06),
          lineWidth: isSelected ? 1.25 : 0.75
        )
      )
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { isHovering = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// ============================================================
// MARK: - 带示意图形的选项卡片（版式 / 比例专用）
// ============================================================

struct ComposerVisualChip<Glyph: View>: View {
  let title: String
  var subtitle: String? = nil
  let isSelected: Bool
  let action: () -> Void
  @ViewBuilder let glyph: () -> Glyph

  @State private var isHovering = false

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
    Button(action: action) {
      VStack(spacing: 5) {
        glyph()
          .frame(height: 22)
        VStack(spacing: 1) {
          Text(title)
            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            .lineLimit(1)
          if let subtitle {
            Text(subtitle)
              .font(.system(size: 9.5, weight: .regular))
              .foregroundStyle(isSelected ? Color.accentColor.opacity(0.82) : Color.secondary)
              .lineLimit(1)
          }
        }
      }
      .foregroundStyle(isSelected ? Color.accentColor : Color.primary.opacity(isHovering ? 0.96 : 0.84))
      .frame(maxWidth: .infinity)
      .padding(.vertical, 8)
      .padding(.horizontal, 6)
      .background(
        shape.fill(
          isSelected
            ? Color.accentColor.opacity(0.13)
            : Color.primary.opacity(isHovering ? 0.07 : 0.035)
        )
      )
      .overlay(
        shape.strokeBorder(
          isSelected
            ? Color.accentColor.opacity(0.82)
            : Color.primary.opacity(isHovering ? 0.15 : 0.07),
          lineWidth: isSelected ? 1.25 : 0.75
        )
      )
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .onHover { isHovering = $0 }
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// ============================================================
// MARK: - 工作室胶囊按钮（顶栏 / 空状态 / 操作行）
// ============================================================

struct ComposerStudioButton: View {
  enum Emphasis {
    case primary
    case secondary
    case subtle
  }

  let title: String
  var icon: String? = nil
  var emphasis: Emphasis = .secondary
  var controlHeight: CGFloat = 28
  var isEnabled: Bool = true
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 5) {
        if let icon {
          Image(systemName: icon)
            .font(.system(size: 11.5, weight: .semibold))
        }
        Text(title)
          .font(.system(size: 12, weight: .semibold))
          .lineLimit(1)
      }
      .foregroundStyle(foregroundColor)
      .padding(.horizontal, 11)
      .frame(height: controlHeight)
      .background(Capsule(style: .continuous).fill(backgroundColor))
      .overlay(
        Capsule(style: .continuous)
          .strokeBorder(borderColor, lineWidth: emphasis == .primary ? 0 : 0.75)
      )
      .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .opacity(isEnabled ? 1 : 0.45)
    .onHover { isHovering = $0 }
  }

  private var foregroundColor: Color {
    switch emphasis {
    case .primary: return .white
    case .secondary: return .primary.opacity(isHovering ? 1 : 0.88)
    case .subtle: return .secondary
    }
  }

  private var backgroundColor: Color {
    switch emphasis {
    case .primary:
      return isHovering ? Color.accentColor.opacity(0.9) : Color.accentColor
    case .secondary:
      return Color(nsColor: .controlBackgroundColor).opacity(isHovering ? 0.96 : 0.75)
    case .subtle:
      return Color.primary.opacity(isHovering ? 0.08 : 0.04)
    }
  }

  private var borderColor: Color {
    switch emphasis {
    case .primary: return .clear
    case .secondary: return Color.primary.opacity(isHovering ? 0.18 : 0.11)
    case .subtle: return Color.primary.opacity(0.06)
    }
  }
}

// ============================================================
// MARK: - 滑杆与开关
// ============================================================

struct ComposerSliderRow: View {
  let title: String
  @Binding var value: CGFloat
  let range: ClosedRange<CGFloat>
  var valueText: (CGFloat) -> String

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      HStack {
        Text(title)
          .font(.system(size: 12, weight: .medium))
          .foregroundStyle(.primary.opacity(0.84))
        Spacer(minLength: 8)
        Text(valueText(value))
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .foregroundStyle(.secondary)
          .padding(.horizontal, 6)
          .frame(height: 18)
          .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.05)))
      }
      Slider(value: $value, in: range)
        .controlSize(.small)
    }
  }
}

struct ComposerToggleRow: View {
  let title: String
  @Binding var isOn: Bool

  var body: some View {
    HStack {
      Text(title)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.primary.opacity(0.86))
      Spacer(minLength: 8)
      Toggle("", isOn: $isOn)
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.small)
    }
    .frame(minHeight: 22)
  }
}

// ============================================================
// MARK: - 图标按钮（零悬停抖动）
// ============================================================

struct ComposerIconButton: View {
  let systemName: String
  let label: String
  var isEnabled = true
  var isDestructive = false
  let action: () -> Void

  @State private var isHovering = false
  private let side: CGFloat = 22

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(iconColor)
        .frame(width: side, height: side)
        .background(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(hoverFill)
        )
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .opacity(isEnabled ? 1 : 0.35)
    .onHover { isHovering = $0 }
    .tip(label)
    .accessibilityLabel(label)
  }

  private var iconColor: Color {
    if isDestructive, isHovering { return .red }
    return isHovering ? .primary : .secondary
  }

  private var hoverFill: Color {
    guard isHovering, isEnabled else { return Color.primary.opacity(0.04) }
    return isDestructive ? Color.red.opacity(0.14) : Color.primary.opacity(0.10)
  }
}

// ============================================================
// MARK: - 背景色块网格
// ============================================================

struct ComposerBackdropGrid: View {
  @Binding var selection: BackdropSpec

  private static let presets: [GradientPreset] = GradientPreset.displayOrder.filter { $0 != .auto }
  private let columns = [GridItem(.adaptive(minimum: 32, maximum: 38), spacing: 8)]
  private let side: CGFloat = 32

  var body: some View {
    LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
      ForEach(Self.presets) { preset in
        let isSelected = selection == preset.spec
        Button {
          selection = preset.spec
        } label: {
          swatch(for: preset)
            .frame(width: side, height: side)
            .clipShape(Circle())
            .overlay(
              Circle()
                .strokeBorder(
                  isSelected ? Color.accentColor : Color.primary.opacity(0.14),
                  lineWidth: isSelected ? 2.2 : 0.75
                )
            )
            .overlay(
              Circle()
                .inset(by: 2.5)
                .strokeBorder(Color.white.opacity(isSelected ? 0.85 : 0), lineWidth: 1.2)
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .tip(preset.displayName)
        .accessibilityLabel(preset.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }

  @ViewBuilder
  private func swatch(for preset: GradientPreset) -> some View {
    if let image = AnnotateBackdropRenderer.image(preset.spec, pixelSize: CGSize(width: 64, height: 64)) {
      Image(decorative: image, scale: 2)
        .resizable()
    } else {
      Color.gray
    }
  }
}

// ============================================================
// MARK: - 画布舞台微点阵背景
// ============================================================

struct ComposerStageBackdrop: View {
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    ZStack {
      (colorScheme == .dark
        ? Color(nsColor: .underPageBackgroundColor)
        : Color(red: 0.945, green: 0.953, blue: 0.965))
      Canvas { context, size in
        let step: CGFloat = 20
        let dotSize: CGFloat = 1.35
        let dotColor = colorScheme == .dark
          ? Color.white.opacity(0.065)
          : Color.black.opacity(0.065)
        var y: CGFloat = 10
        while y < size.height {
          var x: CGFloat = 10
          while x < size.width {
            let rect = CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize)
            context.fill(Path(ellipseIn: rect), with: .color(dotColor))
            x += step
          }
          y += step
        }
      }
      .allowsHitTesting(false)
    }
  }
}

// ============================================================
// MARK: - 选图与通用拖入加载器
// ============================================================

@MainActor
enum ComposerFilePicker {
  static let imageTypes: [UTType] = [.png, .jpeg, .webP, .gif, .tiff, .heic, .rockshotAVIF]

  static func chooseImages(allowsMultiple: Bool) -> [URL] {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = imageTypes
    panel.allowsMultipleSelection = allowsMultiple
    panel.canChooseDirectories = false
    panel.title = L10n.Combine.pickerTitle
    return panel.runModal() == .OK ? panel.urls : []
  }
}

enum ComposerDropLoader {
  /// 支持拖放的所有类型：本地文件 URL + 剪贴板/浏览器直接拖出的图片数据。
  static let supportedDropTypes: [UTType] = [.fileURL, .image, .png, .jpeg, .tiff, .heic]

  /// 兼容旧入口，直接走全格式图片解析（同时接收 fileURL 与原生图像数据）。
  static func fileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    imageURLs(from: providers, completion: completion)
  }

  /// 从拖放的 providers 里解析全部图片 URL（本地文件直取，内存图片落盘为临时 PNG），按拖入顺序回到主线程。
  static func imageURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var collected: [(Int, URL)] = []

    func append(_ index: Int, _ url: URL) {
      lock.lock()
      collected.append((index, url))
      lock.unlock()
    }

    for (index, provider) in providers.enumerated() {
      if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
        group.enter()
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
          if let url = extractFileURL(from: item),
             UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
            append(index, url)
            group.leave()
            return
          }
          // 若 fileURL 不是图片，兜底尝试读取图像表示。
          loadInlineImage(from: provider) { fallbackURL in
            if let fallbackURL { append(index, fallbackURL) }
            group.leave()
          }
        }
      } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
        group.enter()
        loadInlineImage(from: provider) { imageURL in
          if let imageURL { append(index, imageURL) }
          group.leave()
        }
      }
    }

    group.notify(queue: .main) {
      let urls = collected.sorted { $0.0 < $1.0 }.map(\.1)
      MainActor.assumeIsolated { completion(urls) }
    }
  }

  private static func extractFileURL(from item: NSSecureCoding?) -> URL? {
    let resolved: URL?
    if let url = item as? URL {
      resolved = url
    } else if let nsURL = item as? NSURL {
      resolved = nsURL as URL
    } else if let data = item as? Data {
      resolved = URL(dataRepresentation: data, relativeTo: nil)
    } else if let string = item as? String {
      resolved = URL(string: string)
    } else {
      resolved = nil
    }
    guard let resolved else { return nil }
    return resolved.isFileURL ? resolved.standardizedFileURL : resolved
  }

  private static func loadInlineImage(
    from provider: NSItemProvider,
    completion: @escaping @Sendable (URL?) -> Void
  ) {
    let preferredTypes: [UTType] = [.png, .jpeg, .tiff, .heic, .image]
    guard let match = preferredTypes.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) else {
      completion(nil)
      return
    }
    provider.loadDataRepresentation(forTypeIdentifier: match.identifier) { data, _ in
      guard let data, !data.isEmpty else {
        provider.loadItem(forTypeIdentifier: match.identifier, options: nil) { item, _ in
          if let url = extractFileURL(from: item), FileManager.default.fileExists(atPath: url.path) {
            completion(url)
            return
          }
          if let image = item as? NSImage, let png = pngData(from: image) {
            completion(writeTempDropPNG(png))
            return
          }
          completion(nil)
        }
        return
      }
      if match == .png {
        completion(writeTempDropPNG(data))
      } else if let image = NSImage(data: data), let png = pngData(from: image) {
        completion(writeTempDropPNG(png))
      } else {
        completion(nil)
      }
    }
  }

  private static func pngData(from image: NSImage) -> Data? {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    return ComposerImageIO.pngData(from: cgImage)
  }

  private static func writeTempDropPNG(_ data: Data) -> URL? {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("rockshot-composer-drops", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fileURL = dir.appendingPathComponent("drop-\(UUID().uuidString).png")
    do {
      try data.write(to: fileURL, options: .atomic)
      return fileURL
    } catch {
      return nil
    }
  }
}
