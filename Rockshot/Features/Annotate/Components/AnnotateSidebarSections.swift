//
//  AnnotateSidebarSections.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、SwiftUI、AnnotateState、BlurStyleGlyphView 与 SidebarColors。
 * [OUTPUT]: 提供 SidebarGradientSection、BlurTypeSection、BlurTypeButton 等侧栏分组组件。
 * [POS]: 标注左侧栏的设置分组模块；马赛克区块展示 4 个核心样式与「更多样式」渐进式菜单。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Gradient Section

struct SidebarGradientSection: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.sm) {
      SidebarSectionHeader(title: L10n.Common.gradients)

      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: GridConfig.gap), count: GridConfig.backgroundColumns), spacing: GridConfig.gap) {
        ForEach(GradientPreset.allCases) { preset in
          GradientPresetButton(
            preset: preset,
            isSelected: state.backgroundStyle == .gradient(preset)
          ) {
            state.backgroundStyle = .gradient(preset)
          }
        }
      }
    }
  }
}

// MARK: - Wallpaper Section

struct SidebarWallpaperSection: View {
  let state: AnnotateState
  /// 背景面板的分段控件已写明「壁纸」时不再重复标题。
  var showsHeader = true
  @StateObject private var wallpaperManager = SystemWallpaperManager.shared

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.sm) {
      if showsHeader {
        SidebarSectionHeader(title: L10n.Common.wallpapers)
      }

      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: GridConfig.gap), count: GridConfig.backgroundColumns), spacing: GridConfig.gap) {
        // Bundled default wallpapers
        ForEach(wallpaperManager.defaultWallpapers) { item in
          DefaultWallpaperButton(
            item: item,
            isSelected: isDefaultWallpaperSelected(item)
          ) {
            selectDefaultWallpaper(item)
          }
        }

        // Custom wallpapers from disk
        ForEach(wallpaperManager.customWallpapers) { item in
          CustomWallpaperButton(
            url: item.fullImageURL,
            isSelected: isUrlSelected(item.fullImageURL),
            action: {
              selectCustomWallpaper(item)
            },
            onRemove: {
              removeCustomWallpaper(item)
            })
        }

        // Add button
        AddWallpaperButton {
          addWallpaper()
        }
      }

      // Loading indicator
      if wallpaperManager.isLoading {
        HStack {
          ProgressView()
            .scaleEffect(0.6)
          Text(L10n.AnnotateUI.loadingWallpapers)
            .font(Typography.labelSmall)
            .foregroundColor(SidebarColors.labelSecondary)
        }
      }
    }
    .task {
      await wallpaperManager.loadDefaultWallpapers()
    }
  }

  private func isUrlSelected(_ url: URL) -> Bool {
    if case .wallpaper(let selectedUrl) = state.backgroundStyle {
      return selectedUrl == url
    }
    return false
  }

  private func isDefaultWallpaperSelected(_ item: SystemWallpaperManager.WallpaperItem) -> Bool {
    if case .wallpaper(let url) = state.backgroundStyle {
      return url == item.fullImageURL
    }
    return false
  }

  private func selectDefaultWallpaper(_ item: SystemWallpaperManager.WallpaperItem) {
    state.selectBackground(.wallpaper(item.fullImageURL))
  }

  private func addWallpaper() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false

    if panel.runModal() == .OK, let url = panel.url {
      if let item = wallpaperManager.addCustomWallpaper(url) {
        selectCustomWallpaper(item)
      }
    }
  }

  private func selectCustomWallpaper(_ item: SystemWallpaperManager.WallpaperItem) {
    state.selectBackground(.wallpaper(item.fullImageURL))
  }

  private func removeCustomWallpaper(_ item: SystemWallpaperManager.WallpaperItem) {
    let url = item.fullImageURL
    wallpaperManager.removeCustomWallpaper(item)

    if case .wallpaper(let selectedUrl) = state.backgroundStyle, selectedUrl == url {
      state.resetCanvasEffectsToNone()
    }
  }
}

// MARK: - Blurred Section

struct SidebarBlurredSection: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.sm) {
      SidebarSectionHeader(title: L10n.AnnotateUI.blurredBackground)

      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: GridConfig.gap), count: GridConfig.backgroundColumns), spacing: GridConfig.gap) {
        ForEach(BlurredBackgroundEffect.allCases) { effect in
          BlurredBackgroundEffectButton(
            effect: effect,
            backgroundStyle: state.backgroundStyle,
            previewImage: previewImage,
            isSelected: isSelected(effect)
          ) {
            select(effect)
          }
          .disabled(!state.backgroundStyle.supportsBlurredBackgroundEffect)
        }
      }
    }
  }

  private func isSelected(_ effect: BlurredBackgroundEffect) -> Bool {
    state.isBlurredBackgroundEffectActive && state.blurredBackgroundEffect == effect
  }

  private func select(_ effect: BlurredBackgroundEffect) {
    guard state.backgroundStyle.supportsBlurredBackgroundEffect else { return }
    if isSelected(effect) {
      if case .blurred(let url) = state.backgroundStyle {
        state.backgroundStyle = .wallpaper(url)
      }
      state.isBlurredBackgroundEnabled = false
      return
    }
    if state.padding <= 0 {
      state.padding = 24
    }
    if case .blurred(let url) = state.backgroundStyle {
      state.backgroundStyle = .wallpaper(url)
    }
    state.blurredBackgroundEffect = effect
    state.isBlurredBackgroundEnabled = true
  }

  private var previewImage: NSImage? {
    guard let url = state.backgroundStyle.blurredEffectImageURL else { return nil }
    return state.cachedBackgroundImage(for: url)
  }
}

// MARK: - Color Section

struct SidebarColorSection: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.sm) {
      SidebarSectionHeader(title: L10n.Common.colors)
      ColorSwatchGrid(selectedColor: colorBinding)
    }
  }

  private var colorBinding: Binding<Color?> {
    Binding(
      get: {
        if case .solidColor(let color) = state.backgroundStyle {
          return color
        }
        return nil
      },
      set: { newColor in
        if let color = newColor {
          state.backgroundStyle = .solidColor(color)
        }
      }
    )
  }
}

// MARK: - Sliders Section

struct SidebarSlidersSection: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.md) {
      SliderRow(
        label: L10n.Common.padding,
        value: $state.padding,
        range: 0...100,
        onDragging: { isDragging, value in
          state.previewPadding = isDragging ? value : nil
        }
      )
      SliderRow(
        label: L10n.Common.inset,
        value: $state.inset,
        range: 0...50,
        onDragging: { isDragging, value in
          state.previewInset = isDragging ? value : nil
        }
      )

      Toggle(L10n.AnnotateUI.autoBalance, isOn: $state.autoBalance)
        .font(Typography.body)
        .foregroundColor(SidebarColors.labelPrimary.opacity(0.8))
        .padding(.leading, Spacing.xs)

      SliderRow(
        label: L10n.Common.shadow,
        value: $state.shadowIntensity,
        range: 0...1,
        onDragging: { isDragging, value in
          state.previewShadowIntensity = isDragging ? value : nil
        }
      )
      SliderRow(
        label: L10n.Common.corners,
        value: $state.cornerRadius,
        range: 0...32,
        onDragging: { isDragging, value in
          state.previewCornerRadius = isDragging ? value : nil
        }
      )
    }
  }
}

// MARK: - Blur Type Section

struct BlurTypeSection: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    VStack(alignment: .leading, spacing: Spacing.sm) {
      SidebarSectionHeader(title: L10n.AnnotateUI.blurType)

      HStack(spacing: 6) {
        ForEach(BlurType.primaryCases) { blurType in
          BlurTypeButton(
            blurType: blurType,
            isSelected: state.blurType == blurType
          ) {
            state.blurType = blurType
          }
        }

        SidebarBlurOverflowButton(selectedType: $state.blurType)
      }

      let description: String = {
        switch state.blurType {
        case .pixelated: return L10n.AnnotateUI.pixelatedBlurDescription
        case .gaussian: return L10n.AnnotateUI.gaussianBlurDescription
        case .skeleton: return L10n.SuperAnnotate.skeletonRedact
        case .secureRedact: return L10n.SuperAnnotate.secureRedact
        case .hexagonal: return L10n.AnnotateUI.hexagonalBlurDescription
        case .crystallized: return L10n.AnnotateUI.crystallizedBlurDescription
        case .pointillism: return L10n.AnnotateUI.pointillismBlurDescription
        case .halftone: return L10n.AnnotateUI.halftoneBlurDescription
        case .tape: return L10n.AnnotateUI.tapeBlurDescription
        case .washi: return L10n.AnnotateUI.washiBlurDescription
        }
      }()
      Text(description)
        .font(Typography.labelSmall)
        .foregroundColor(SidebarColors.labelSecondary)
        .padding(.top, 2)
    }
  }
}

struct BlurTypeButton: View {
  let blurType: BlurType
  let isSelected: Bool
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      VStack(spacing: Spacing.xs) {
        BlurStyleGlyphView(blurType: blurType, size: 15)
          .foregroundColor(isSelected ? .accentColor : SidebarColors.labelPrimary)

        Text(blurType.displayName)
          .font(Typography.labelSmall)
          .fontWeight(.medium)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .foregroundColor(isSelected ? .accentColor : SidebarColors.labelSecondary)
      }
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 3)
      .padding(.vertical, Spacing.sm)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(backgroundColor)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: Size.strokeDefault + 0.5)
      )
    }
    .buttonStyle(.plain)
    .onHover { isHovering = $0 }
    .tip(blurType.displayName)
  }

  private var backgroundColor: Color {
    if isSelected {
      return SidebarColors.itemSelected
    } else if isHovering {
      return SidebarColors.itemHover
    }
    return SidebarColors.itemDefault
  }
}

private struct SidebarBlurOverflowButton: View {
  @Binding var selectedType: BlurType
  @State private var anchor = MenuAnchor()
  @State private var isHovering = false
  @State private var isMenuOpen = false

  private var isOverflowSelected: Bool {
    selectedType.isOverflowStyle
  }

  var body: some View {
    Button {
      presentMenu()
    } label: {
      VStack(spacing: Spacing.xs) {
        HStack(spacing: 2) {
          if isOverflowSelected {
            BlurStyleGlyphView(blurType: selectedType, size: 15)
            Image(systemName: "chevron.down")
              .font(.system(size: 7, weight: .bold))
          } else {
            Image(systemName: "ellipsis")
              .font(.system(size: 13, weight: .bold))
              .frame(height: 15)
          }
        }
        .foregroundColor(isOverflowSelected || isMenuOpen ? .accentColor : SidebarColors.labelPrimary)

        Text(isOverflowSelected ? selectedType.displayName : L10n.Common.more)
          .font(Typography.labelSmall)
          .fontWeight(.medium)
          .lineLimit(1)
          .minimumScaleFactor(0.75)
          .foregroundColor(isOverflowSelected || isMenuOpen ? .accentColor : SidebarColors.labelSecondary)
      }
      .frame(maxWidth: .infinity)
      .padding(.horizontal, 3)
      .padding(.vertical, Spacing.sm)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(backgroundColor)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .stroke(isOverflowSelected ? Color.accentColor : Color.clear, lineWidth: Size.strokeDefault + 0.5)
      )
    }
    .buttonStyle(.plain)
    .background(MenuAnchorView(anchor: anchor))
    .onHover { isHovering = $0 }
    .tip(isOverflowSelected ? "\(selectedType.displayName) · \(L10n.SuperAnnotate.moreBlurStyles)" : L10n.SuperAnnotate.moreBlurStyles)
  }

  private var backgroundColor: Color {
    if isOverflowSelected || isMenuOpen {
      return SidebarColors.itemSelected
    } else if isHovering {
      return SidebarColors.itemHover
    }
    return SidebarColors.itemDefault
  }

  private func presentMenu() {
    guard let view = anchor.view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false
    for style in BlurType.overflowCases {
      let item = ClosureMenuItem(title: style.displayName, keyEquivalent: "") {
        selectedType = style
      }
      item.image = BlurStyleGlyphView.menuTemplateImage(for: style, pointSize: 14)
      item.state = (selectedType == style) ? .on : .off
      menu.addItem(item)
    }
    isMenuOpen = true
    let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4)
    menu.popUp(positioning: nil, at: origin, in: view)
    isMenuOpen = false
  }
}
