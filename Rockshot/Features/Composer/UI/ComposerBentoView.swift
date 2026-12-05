//
//  ComposerBentoView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState 的拼图状态与动作；依赖 ComposerControls 的玻璃部件；依赖 BentoLayoutKind 的版式目录。
 * [OUTPUT]: 提供 ComposerBentoPreview（成品预览 + 底栏）与 ComposerBentoSidebar（版式、图片顺序、角标文字、画布与背景）。
 * [POS]: 拼图模式的两块界面。版式只列出适合当前张数的几种；前后对比时露出可编辑的 BEFORE / AFTER 或 改版前 / 改版后 角标文字。
 *        所有改动经 ComposerState 防抖重算，预览就是最终导出的位图。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// ============================================================
// MARK: - 预览
// ============================================================

struct ComposerBentoPreview: View {
  @ObservedObject var state: ComposerState

  var body: some View {
    VStack(spacing: 14) {
      if state.bentoImages.isEmpty {
        ComposerEmptyState(
          icon: "square.grid.2x2",
          message: L10n.Composer.emptyBento,
          buttonTitle: L10n.Composer.addImages
        ) {
          let urls = ComposerFilePicker.chooseImages(allowsMultiple: true)
          if !urls.isEmpty { state.setBentoImages(urls: urls) }
        }
      } else {
        preview
        actionBar
      }
    }
    .padding(18)
  }

  @ViewBuilder
  private var preview: some View {
    ZStack {
      if let image = state.bentoPreview {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .clipShape(Radius.rect(Radius.card))
          .shadow(color: .black.opacity(0.32), radius: 16, y: 6)
          .opacity(state.isComposing ? 0.65 : 1)
      } else if !state.isComposing {
        Text(L10n.Composer.emptyBento)
          .font(Typography.body)
          .foregroundStyle(LiquidGlassTokens.inkMuted)
      }
      if state.isComposing {
        ProgressView().controlSize(.small)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .animation(LiquidGlassTokens.hoverFade, value: state.isComposing)
  }

  private var actionBar: some View {
    HStack(spacing: 10) {
      Spacer()
      LiquidGlassActionButton(title: L10n.Composer.copyImage, icon: "doc.on.doc", emphasis: .secondary) {
        state.copyBento()
      }
      LiquidGlassActionButton(title: L10n.Composer.savePNG, icon: "square.and.arrow.down", emphasis: .primary) {
        state.saveBentoPNG()
      }
    }
    .disabled(state.bentoPreview == nil)
  }
}

// ============================================================
// MARK: - 侧栏
// ============================================================

struct ComposerBentoSidebar: View {
  @ObservedObject var state: ComposerState

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      layoutSection
      imagesSection
      if state.layoutKind.isBeforeAfter { badgeSection }
      if state.layoutKind == .stepFlow { stepBadgeSection }
      canvasSection
      backdropSection
    }
  }

  // ------------------------------------------------------------
  // 版式
  // ------------------------------------------------------------

  private var layoutSection: some View {
    ComposerSection(title: L10n.Composer.layout) {
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
        ForEach(state.availableLayouts) { kind in
          ComposerChip(title: Self.title(for: kind), isSelected: state.layoutKind == kind) {
            state.layoutKind = kind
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
  // 图片顺序
  // ------------------------------------------------------------

  private var imagesSection: some View {
    ComposerSection(title: L10n.Composer.imageOrder) {
      VStack(spacing: 6) {
        ForEach(Array(state.bentoImages.enumerated()), id: \.offset) { index, image in
          HStack(spacing: 8) {
            Image(decorative: image, scale: 1)
              .resizable()
              .scaledToFill()
              .frame(width: 40, height: 28)
              .clipShape(Radius.rect(Radius.ornament))
            Text("\(index + 1)")
              .font(.system(size: 11, weight: .semibold).monospacedDigit())
              .foregroundStyle(LiquidGlassTokens.inkMuted)
              .frame(width: 14, alignment: .leading)
            Text(state.bentoURLs.indices.contains(index) ? state.bentoURLs[index].lastPathComponent : "")
              .font(.system(size: 11))
              .foregroundStyle(LiquidGlassTokens.inkBody)
              .lineLimit(1)
              .truncationMode(.middle)
            Spacer(minLength: 4)
            ComposerIconButton(systemName: "chevron.up", label: L10n.Composer.moveEarlier, isEnabled: index > 0) {
              state.moveBentoImage(at: index, by: -1)
            }
            ComposerIconButton(
              systemName: "chevron.down", label: L10n.Composer.moveLater,
              isEnabled: index < state.bentoImages.count - 1
            ) {
              state.moveBentoImage(at: index, by: 1)
            }
            ComposerIconButton(systemName: "xmark", label: L10n.Composer.removeImage) {
              state.removeBentoImage(at: index)
            }
          }
        }
        if state.bentoImages.count < ComposerState.maxBentoImages {
          LiquidGlassActionButton(title: L10n.Composer.addImages, icon: "plus", emphasis: .secondary) {
            let urls = ComposerFilePicker.chooseImages(allowsMultiple: true)
            if !urls.isEmpty { state.appendBentoImages(urls: urls) }
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
  }

  // ------------------------------------------------------------
  // 角标
  // ------------------------------------------------------------

  private var badgeSection: some View {
    ComposerSection(title: L10n.Composer.showBadges) {
      ComposerToggleRow(title: L10n.Composer.showBadges, isOn: $state.bentoStyle.showsBadges)
      if state.bentoStyle.showsBadges {
        HStack(spacing: 8) {
          ComposerChip(
            title: L10n.Composer.presetChinese,
            isSelected: state.bentoStyle.labels == .chinese
          ) { state.bentoStyle.labels = .chinese }
          ComposerChip(
            title: L10n.Composer.presetEnglish,
            isSelected: state.bentoStyle.labels == .english
          ) { state.bentoStyle.labels = .english }
        }
        labelField(title: L10n.Composer.beforeBadge, text: $state.bentoStyle.labels.before)
        labelField(title: L10n.Composer.afterBadge, text: $state.bentoStyle.labels.after)
      }
      LiquidGlassActionButton(title: L10n.Composer.swapOrder, icon: "arrow.left.arrow.right", emphasis: .secondary) {
        state.swapFirstTwoBentoImages()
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
        .font(.system(size: 10.5))
        .foregroundStyle(LiquidGlassTokens.inkMuted)
      TextField("", text: text)
        .textFieldStyle(.plain)
        .font(.system(size: 12))
        .padding(.horizontal, 10)
        .frame(height: 28)
        .liquidGlassSurface(
          shape: Radius.controlRect(forHeight: 28),
          substrate: LiquidGlassTokens.controlSubstrateResting,
          tint: 0.04,
          highlight: .none
        )
    }
  }

  // ------------------------------------------------------------
  // 画布与背景
  // ------------------------------------------------------------

  private var canvasSection: some View {
    ComposerSection(title: L10n.Composer.canvas) {
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 8)], spacing: 8) {
        ForEach(BentoCanvasAspect.allCases) { aspect in
          ComposerChip(
            title: aspect == .auto ? L10n.Composer.canvasAuto : aspect.label,
            isSelected: state.bentoStyle.aspect == aspect
          ) { state.bentoStyle.aspect = aspect }
        }
      }
      HStack(spacing: 8) {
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
