//
//  ComposerControls.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/DesignSystem/LiquidGlass 的 liquidGlassSurface、LiquidGlassTokens；依赖 Shared/Styles/RadiusTokens 的 Radius；
 *          依赖 Annotate/Services/AnnotateBackdropRenderer.image（只读）画背景色块；依赖 AppKit 的 NSOpenPanel。
 * [OUTPUT]: 提供 ComposerSection、ComposerChip（玻璃选项）、ComposerSliderRow、ComposerToggleRow、ComposerBackdropGrid、
 *           ComposerIconButton、ComposerFilePicker、ComposerDropLoader。
 * [POS]: 工作室侧栏与底栏共用的小部件。只负责外观与单次交互，不持有业务状态；业务状态都经 Binding 或闭包回到 ComposerState。
 *        全部用自绘玻璃与 SwiftUI 控件，不用系统 tooltip（.help）与 NSAlert。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// ============================================================
// MARK: - 分组
// ============================================================

struct ComposerSection<Content: View>: View {
  let title: String
  @ViewBuilder var content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title)
        .font(Typography.sectionHeader)
        .foregroundStyle(LiquidGlassTokens.inkMuted)
        .textCase(.uppercase)
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// ============================================================
// MARK: - 玻璃选项
// ============================================================

struct ComposerChip: View {
  let title: String
  var subtitle: String? = nil
  let isSelected: Bool
  let action: () -> Void

  private let height: CGFloat = 40

  var body: some View {
    Button(action: action) {
      VStack(spacing: 1) {
        Text(title)
          .font(.system(size: 12.5, weight: .semibold))
          .lineLimit(1)
        if let subtitle {
          Text(subtitle)
            .font(.system(size: 9.5, weight: .medium))
            .lineLimit(1)
            .opacity(0.72)
        }
      }
      .foregroundStyle(isSelected ? LiquidGlassTokens.ink(onTint: .accentColor) : LiquidGlassTokens.inkBody)
      .frame(maxWidth: .infinity, minHeight: height)
      .padding(.horizontal, 6)
      .liquidGlassSurface(
        shape: Radius.controlRect(forHeight: height),
        substrate: isSelected ? LiquidGlassTokens.controlSubstrateHover : LiquidGlassTokens.controlSubstrateResting,
        tint: isSelected ? 0.14 : 0.04,
        highlight: .none,
        isInteractive: true,
        glassTint: isSelected ? .accentColor : nil
      )
      .contentShape(Radius.controlRect(forHeight: height))
    }
    .buttonStyle(.plain)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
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
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(title)
          .font(Typography.body)
          .foregroundStyle(LiquidGlassTokens.inkBody)
        Spacer(minLength: 8)
        Text(valueText(value))
          .font(.system(size: 11, weight: .medium).monospacedDigit())
          .foregroundStyle(LiquidGlassTokens.inkMuted)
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
    Toggle(isOn: $isOn) {
      Text(title)
        .font(Typography.body)
        .foregroundStyle(LiquidGlassTokens.inkBody)
    }
    .toggleStyle(.switch)
    .controlSize(.small)
  }
}

// ============================================================
// MARK: - 图标按钮
// ============================================================

struct ComposerIconButton: View {
  let systemName: String
  let label: String
  var isEnabled = true
  let action: () -> Void

  private let side: CGFloat = 24

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(isEnabled ? LiquidGlassTokens.inkBody : LiquidGlassTokens.inkFaint)
        .frame(width: side, height: side)
        .liquidGlassSurface(
          shape: Radius.controlRect(forHeight: side),
          substrate: LiquidGlassTokens.controlSubstrateResting,
          tint: 0.04,
          highlight: .none,
          isInteractive: true
        )
        .contentShape(Radius.controlRect(forHeight: side))
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .accessibilityLabel(label)
  }
}

// ============================================================
// MARK: - 背景色块
// ============================================================

struct ComposerBackdropGrid: View {
  @Binding var selection: BackdropSpec

  private static let presets: [GradientPreset] = GradientPreset.displayOrder.filter { $0 != .auto }
  private let columns = [GridItem(.adaptive(minimum: 34, maximum: 40), spacing: 8)]
  private let side: CGFloat = 34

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
            .overlay(Circle().strokeBorder(Color.white.opacity(isSelected ? 0.95 : 0.16), lineWidth: isSelected ? 2 : 1))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(preset.displayName)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
      }
    }
  }

  @ViewBuilder
  private func swatch(for preset: GradientPreset) -> some View {
    if let image = AnnotateBackdropRenderer.image(preset.spec, pixelSize: CGSize(width: 72, height: 72)) {
      Image(decorative: image, scale: 2)
        .resizable()
    } else {
      Color.gray
    }
  }
}

// ============================================================
// MARK: - 选图与拖入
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
  /// 从拖放的 provider 里取出文件 URL，按拖入顺序回调到主线程。
  static func fileURLs(from providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    let group = DispatchGroup()
    let lock = NSLock()
    var collected: [(Int, URL)] = []
    for (index, provider) in providers.enumerated() where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
      group.enter()
      provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
        defer { group.leave() }
        guard
          let data = item as? Data,
          let url = URL(dataRepresentation: data, relativeTo: nil),
          UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
        else { return }
        lock.lock()
        collected.append((index, url))
        lock.unlock()
      }
    }
    group.notify(queue: .main) {
      let urls = collected.sorted { $0.0 < $1.0 }.map(\.1)
      MainActor.assumeIsolated { completion(urls) }
    }
  }
}
