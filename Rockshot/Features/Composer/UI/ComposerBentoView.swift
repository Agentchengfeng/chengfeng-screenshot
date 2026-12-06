//
//  ComposerBentoView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState 的拼图状态与动作；依赖 ComposerControls（检查器卡片、视觉选项、滑杆、背景网格）；
 *          依赖 BentoLayoutKind 的版式目录与 ComposerEmptyState（含最近剪贴板胶片条）。
 * [OUTPUT]: 提供 ComposerBentoPreview（画布舞台实时预览 + 尺寸元信息胶囊）与
 *           ComposerBentoSidebar（带矢量示意图的版式选择、图片卡槽排序、前后角标、画布与背景）。
 * [POS]: 拼图与前后对比工作室的视图层。视觉统一到 Rockshot 原生自适应浅/深色语言，
 *        支持直接从剪贴板历史选图与拖入任意图片，全程零悬停抖动。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================
// MARK: - 舞台预览
// ============================================================

struct ComposerBentoPreview: View {
  @ObservedObject var state: ComposerState
  let onOpenClipboardPicker: () -> Void

  var body: some View {
    if state.bentoImages.isEmpty {
      ComposerEmptyState(
        icon: "rectangle.grid.2x2",
        title: "拼图与前后对比工作室",
        subtitle: "拖入 2–5 张图片，或直接点选下方最近剪贴板截图，一键生成精致的 Bento 拼图与改版前后对比图。",
        primaryButtonTitle: L10n.Composer.addImages,
        allowsMultiple: true,
        maxSelection: ComposerState.maxBentoImages,
        prioritizeTall: false,
        onChooseFiles: {
          let urls = ComposerFilePicker.chooseImages(allowsMultiple: true)
          if !urls.isEmpty { state.setBentoImages(urls: urls) }
        },
        onOpenClipboardPicker: onOpenClipboardPicker,
        onPickedFromFilmstrip: { urls in
          state.setBentoImages(urls: urls)
        }
      )
    } else {
      VStack(spacing: 14) {
        stageCanvas
        stageMetaBar
      }
      .padding(22)
    }
  }

  private var stageCanvas: some View {
    ZStack {
      if let image = state.bentoPreview {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .clipShape(RoundedRectangle(cornerRadius: state.bentoStyle.roundsCanvas ? 12 : 4, style: .continuous))
          .shadow(color: .black.opacity(0.18), radius: 22, y: 10)
          .opacity(state.isComposing ? 0.72 : 1)
      } else if state.bentoImages.count == 1 {
        singleImagePrompt
      }

      if state.isComposing {
        ProgressView()
          .controlSize(.small)
          .padding(10)
          .background(.regularMaterial, in: Circle())
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(.easeOut(duration: 0.14), value: state.isComposing)
  }

  /// 仅放了 1 张图时的友好引导态：展示当前图并引导再添 1 张。
  private var singleImagePrompt: some View {
    VStack(spacing: 14) {
      if let first = state.bentoImages.first {
        Image(decorative: first, scale: 1)
          .resizable()
          .scaledToFit()
          .frame(maxWidth: 340, maxHeight: 240)
          .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
          .shadow(color: .black.opacity(0.14), radius: 12, y: 5)
      }
      Text("已载入 1 张图片，再拖入或从剪贴板添加至少 1 张即可拼图对比")
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(.secondary)
      HStack(spacing: 10) {
        ComposerStudioButton(
          title: "从剪贴板再选一张",
          icon: "photo.on.rectangle.angled",
          emphasis: .primary,
          action: onOpenClipboardPicker
        )
        ComposerStudioButton(
          title: L10n.Composer.addImages,
          icon: "plus",
          emphasis: .secondary
        ) {
          let urls = ComposerFilePicker.chooseImages(allowsMultiple: true)
          if !urls.isEmpty { state.appendBentoImages(urls: urls) }
        }
      }
    }
    .padding(24)
    .background(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.75))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
    )
  }

  private var stageMetaBar: some View {
    HStack(spacing: 10) {
      if let image = state.bentoPreview {
        HStack(spacing: 6) {
          Text("\(image.width) × \(image.height)")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
          Text("·")
            .foregroundStyle(.tertiary)
          Text(ComposerBentoSidebar.title(for: state.layoutKind))
            .font(.system(size: 11, weight: .medium))
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
      }

      Spacer()

      if state.layoutKind.isBeforeAfter, state.bentoImages.count >= 2 {
        ComposerStudioButton(
          title: L10n.Composer.swapOrder,
          icon: "arrow.left.arrow.right",
          emphasis: .secondary,
          controlHeight: 26
        ) {
          state.swapFirstTwoBentoImages()
        }
      }
    }
    .frame(height: 28)
  }
}

// ============================================================
// MARK: - 右侧检查器
// ============================================================

struct ComposerBentoSidebar: View {
  @ObservedObject var state: ComposerState
  let onOpenClipboardPicker: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      layoutSection
      imagesSection
      if state.layoutKind.isBeforeAfter { badgeSection }
      if state.layoutKind == .stepFlow { stepBadgeSection }
      canvasSection
      backdropSection
    }
  }

  // ------------------------------------------------------------
  // 版式（带矢量布局微缩图）
  // ------------------------------------------------------------

  private var layoutSection: some View {
    ComposerSection(title: L10n.Composer.layout) {
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
        ForEach(state.availableLayouts) { kind in
          ComposerVisualChip(
            title: Self.title(for: kind),
            isSelected: state.layoutKind == kind
          ) {
            state.layoutKind = kind
          } glyph: {
            BentoLayoutGlyph(kind: kind)
          }
        }
      }
    }
  }

  static func title(for kind: BentoLayoutKind) -> String {
    switch kind {
    case .beforeAfterSideBySide: L10n.Composer.layoutBeforeAfter
    case .beforeAfterSplit: L10n.Composer.layoutSplit
    case .bentoDuo: L10n.Composer.layoutDuo
    case .bentoHeroStack: L10n.Composer.layoutHero
    case .bentoGrid: L10n.Composer.layoutGrid
    case .stepFlow: L10n.Composer.layoutSteps
    }
  }

  // ------------------------------------------------------------
  // 图片顺序卡槽
  // ------------------------------------------------------------

  private var imagesSection: some View {
    ComposerSection(
      title: L10n.Composer.imageOrder,
      trailingText: "\(state.bentoImages.count) / \(ComposerState.maxBentoImages)"
    ) {
      VStack(spacing: 6) {
        ForEach(Array(state.bentoImages.enumerated()), id: \.offset) { index, image in
          BentoImageSlotRow(
            index: index,
            totalCount: state.bentoImages.count,
            image: image,
            title: state.bentoURLs.indices.contains(index) ? state.bentoURLs[index].lastPathComponent : "Image \(index + 1)",
            onMoveUp: { state.moveBentoImage(at: index, by: -1) },
            onMoveDown: { state.moveBentoImage(at: index, by: 1) },
            onRemove: { state.removeBentoImage(at: index) }
          )
        }

        if state.bentoImages.count < ComposerState.maxBentoImages {
          HStack(spacing: 6) {
            ComposerStudioButton(
              title: "剪贴板",
              icon: "photo.on.rectangle.angled",
              emphasis: .secondary,
              controlHeight: 28,
              action: onOpenClipboardPicker
            )
            .frame(maxWidth: .infinity)

            ComposerStudioButton(
              title: "本地文件",
              icon: "plus",
              emphasis: .secondary,
              controlHeight: 28
            ) {
              let urls = ComposerFilePicker.chooseImages(allowsMultiple: true)
              if !urls.isEmpty { state.appendBentoImages(urls: urls) }
            }
            .frame(maxWidth: .infinity)
          }
          .padding(.top, 2)
        }
      }
    }
  }

  // ------------------------------------------------------------
  // 前后对比角标
  // ------------------------------------------------------------

  private var badgeSection: some View {
    ComposerSection(title: L10n.Composer.showBadges) {
      ComposerToggleRow(title: L10n.Composer.showBadges, isOn: $state.bentoStyle.showsBadges)
      if state.bentoStyle.showsBadges {
        HStack(spacing: 6) {
          ComposerChip(
            title: L10n.Composer.presetChinese,
            isSelected: state.bentoStyle.labels == .chinese
          ) { state.bentoStyle.labels = .chinese }
          ComposerChip(
            title: L10n.Composer.presetEnglish,
            isSelected: state.bentoStyle.labels == .english
          ) { state.bentoStyle.labels = .english }
        }
        HStack(spacing: 8) {
          labelField(title: L10n.Composer.beforeBadge, text: $state.bentoStyle.labels.before)
          labelField(title: L10n.Composer.afterBadge, text: $state.bentoStyle.labels.after)
        }
      }
    }
  }

  private var stepBadgeSection: some View {
    ComposerSection(title: L10n.Composer.showBadges) {
      ComposerToggleRow(title: L10n.Composer.showBadges, isOn: $state.bentoStyle.showsBadges)
    }
  }

  private func labelField(title: String, text: Binding<String>) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(title)
        .font(.system(size: 10.5, weight: .medium))
        .foregroundStyle(.secondary)
      TextField("", text: text)
        .textFieldStyle(.plain)
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .frame(height: 27)
        .background(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor).opacity(0.72))
        )
        .overlay(
          RoundedRectangle(cornerRadius: 7, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.11), lineWidth: 0.75)
        )
    }
  }

  // ------------------------------------------------------------
  // 画布规格
  // ------------------------------------------------------------

  private var canvasSection: some View {
    ComposerSection(title: L10n.Composer.canvas) {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 6)], spacing: 6) {
        ForEach(BentoCanvasAspect.allCases) { aspect in
          ComposerChip(
            title: aspect == .auto ? L10n.Composer.canvasAuto : aspect.label,
            isSelected: state.bentoStyle.aspect == aspect
          ) { state.bentoStyle.aspect = aspect }
        }
      }
      HStack(spacing: 6) {
        ForEach([1600, 2400, 3200], id: \.self) { width in
          ComposerChip(
            title: "\(width)",
            subtitle: L10n.Composer.canvasWidth,
            isSelected: Int(state.bentoStyle.canvasWidth) == width
          ) { state.bentoStyle.canvasWidth = CGFloat(width) }
        }
      }
    }
  }

  // ------------------------------------------------------------
  // 背景与细节
  // ------------------------------------------------------------

  private var backdropSection: some View {
    ComposerSection(title: L10n.Composer.backdrop) {
      ComposerBackdropGrid(selection: $state.bentoStyle.backdrop)
      ComposerSliderRow(title: L10n.Composer.padding, value: $state.bentoStyle.paddingFraction, range: 0.02 ... 0.1) {
        "\(Int(($0 * 100).rounded()))%"
      }
      ComposerSliderRow(title: L10n.Composer.gap, value: $state.bentoStyle.gutterFraction, range: 0.008 ... 0.05) {
        "\(Int(($0 * 100).rounded()))%"
      }
      ComposerSliderRow(title: L10n.Composer.shadow, value: $state.bentoStyle.shadowOpacity, range: 0 ... 0.6) {
        "\(Int(($0 * 100).rounded()))%"
      }
      ComposerToggleRow(title: L10n.Composer.roundedCanvas, isOn: $state.bentoStyle.roundsCanvas)
    }
  }
}

// ============================================================
// MARK: - 单张图片槽位行（固定几何，零悬停抖动）
// ============================================================

private struct BentoImageSlotRow: View {
  let index: Int
  let totalCount: Int
  let image: CGImage
  let title: String
  let onMoveUp: () -> Void
  let onMoveDown: () -> Void
  let onRemove: () -> Void

  @State private var isHovering = false

  var body: some View {
    HStack(spacing: 8) {
      Text("\(index + 1)")
        .font(.system(size: 10.5, weight: .bold).monospacedDigit())
        .foregroundStyle(Color.accentColor)
        .frame(width: 18, height: 18)
        .background(Circle().fill(Color.accentColor.opacity(0.14)))

      Image(decorative: image, scale: 1)
        .resizable()
        .scaledToFill()
        .frame(width: 44, height: 30)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )

      VStack(alignment: .leading, spacing: 1) {
        Text(title)
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(.primary.opacity(0.88))
          .lineLimit(1)
          .truncationMode(.middle)
        Text("\(image.width) × \(image.height)")
          .font(.system(size: 9.5).monospacedDigit())
          .foregroundStyle(.tertiary)
      }

      Spacer(minLength: 4)

      HStack(spacing: 3) {
        ComposerIconButton(systemName: "chevron.up", label: L10n.Composer.moveEarlier, isEnabled: index > 0, action: onMoveUp)
        ComposerIconButton(systemName: "chevron.down", label: L10n.Composer.moveLater, isEnabled: index < totalCount - 1, action: onMoveDown)
        ComposerIconButton(systemName: "xmark", label: L10n.Composer.removeImage, isDestructive: true, action: onRemove)
      }
      .opacity(isHovering ? 1 : 0.55)
    }
    .padding(.horizontal, 7)
    .frame(height: 42)
    .background(
      RoundedRectangle(cornerRadius: 9, style: .continuous)
        .fill(Color.primary.opacity(isHovering ? 0.065 : 0.03))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 9, style: .continuous)
        .strokeBorder(Color.primary.opacity(isHovering ? 0.12 : 0.05), lineWidth: 0.75)
    )
    .onHover { isHovering = $0 }
  }
}

// ============================================================
// MARK: - 拼图版式微缩示意图
// ============================================================

private struct BentoLayoutGlyph: View {
  let kind: BentoLayoutKind

  var body: some View {
    Group {
      switch kind {
      case .beforeAfterSideBySide:
        HStack(spacing: 3) {
          tile(opacity: 0.45)
          tile(opacity: 0.85)
        }
        .frame(width: 34, height: 20)

      case .beforeAfterSplit:
        ZStack {
          HStack(spacing: 0) {
            Rectangle().fill(.foreground).opacity(0.32)
            Rectangle().fill(.foreground).opacity(0.78)
          }
          .clipShape(RoundedRectangle(cornerRadius: 3.5, style: .continuous))
          Rectangle()
            .fill(Color(nsColor: .windowBackgroundColor))
            .frame(width: 1.5)
          Circle()
            .fill(.foreground)
            .frame(width: 5, height: 5)
        }
        .frame(width: 34, height: 20)

      case .bentoDuo:
        HStack(spacing: 3) {
          tile(opacity: 0.7).frame(width: 19)
          tile(opacity: 0.5).frame(width: 12)
        }
        .frame(width: 34, height: 20)

      case .bentoHeroStack:
        HStack(spacing: 3) {
          tile(opacity: 0.8).frame(width: 19)
          VStack(spacing: 3) {
            tile(opacity: 0.5)
            tile(opacity: 0.5)
          }
          .frame(width: 12)
        }
        .frame(width: 34, height: 20)

      case .bentoGrid:
        VStack(spacing: 3) {
          HStack(spacing: 3) {
            tile(opacity: 0.75)
            tile(opacity: 0.5)
          }
          HStack(spacing: 3) {
            tile(opacity: 0.5)
            tile(opacity: 0.75)
          }
        }
        .frame(width: 32, height: 20)

      case .stepFlow:
        HStack(spacing: 2) {
          tile(opacity: 0.45)
          Image(systemName: "arrow.right").font(.system(size: 6, weight: .bold))
          tile(opacity: 0.65)
          Image(systemName: "arrow.right").font(.system(size: 6, weight: .bold))
          tile(opacity: 0.85)
        }
        .frame(width: 38, height: 18)
      }
    }
  }

  private func tile(opacity: Double) -> some View {
    RoundedRectangle(cornerRadius: 2.5, style: .continuous)
      .fill(.foreground)
      .opacity(opacity)
  }
}
