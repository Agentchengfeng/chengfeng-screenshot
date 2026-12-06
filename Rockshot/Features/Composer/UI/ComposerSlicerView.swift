//
//  ComposerSlicerView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState 的切片状态与动作；依赖 ComposerControls 的玻璃部件；依赖 LiquidGlassActionButton 作底栏按钮。
 * [OUTPUT]: 提供 ComposerSlicerPreview（原图切线总览 + 页面卡片横排 + 底栏）与 ComposerSlicerSidebar（比例、搜索带、背景框设置）。
 * [POS]: 切片模式的两块界面。预览左侧是原图缩略图加切线标记，点页面卡片选中；右侧设置改动经 ComposerState 防抖重算。
 *        页面卡片是 Button，没有挂在祖先上的双击手势。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// ============================================================
// MARK: - 预览
// ============================================================

struct ComposerSlicerPreview: View {
  @ObservedObject var state: ComposerState

  var body: some View {
    VStack(spacing: 14) {
      if state.sourceImage == nil {
        ComposerEmptyState(
          icon: "scissors",
          message: state.loadFailed ? L10n.Composer.loadFailed : L10n.Composer.emptySlicer,
          buttonTitle: L10n.Composer.chooseImage
        ) {
          if let url = ComposerFilePicker.chooseImages(allowsMultiple: false).first {
            state.loadSlicerImage(at: url)
          }
        }
      } else {
        header
        HStack(alignment: .top, spacing: 14) {
          if let image = state.sourceImage, let plan = state.slicePlan {
            ComposerCutOverview(image: image, plan: plan, selectedIndex: state.selectedPageIndex)
              .frame(width: 92)
          }
          pageStrip
        }
        actionBar
      }
    }
    .padding(18)
  }

  private var header: some View {
    HStack(spacing: 8) {
      Text(L10n.Composer.pagesCount(state.pages.count))
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(LiquidGlassTokens.inkPrimary)
      if state.isAnalyzing {
        ProgressView().controlSize(.small)
        Text(L10n.Composer.analyzing)
          .font(Typography.body)
          .foregroundStyle(LiquidGlassTokens.inkMuted)
      }
      Spacer()
      LiquidGlassActionButton(title: L10n.Composer.chooseImage, icon: "photo", emphasis: .secondary) {
        if let url = ComposerFilePicker.chooseImages(allowsMultiple: false).first {
          state.loadSlicerImage(at: url)
        }
      }
    }
  }

  private var pageStrip: some View {
    ScrollView(.horizontal, showsIndicators: true) {
      HStack(alignment: .center, spacing: 14) {
        ForEach(Array(state.pages.enumerated()), id: \.offset) { index, page in
          ComposerPageCard(
            image: page,
            number: index + 1,
            isSelected: index == state.selectedPageIndex
          ) {
            state.selectedPageIndex = index
          }
        }
      }
      .padding(.vertical, 6)
      .padding(.horizontal, 2)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .opacity(state.isAnalyzing ? 0.6 : 1)
    .animation(LiquidGlassTokens.hoverFade, value: state.isAnalyzing)
  }

  private var actionBar: some View {
    HStack(spacing: 10) {
      Spacer()
      LiquidGlassActionButton(title: L10n.Composer.copyPage, icon: "doc.on.doc", emphasis: .secondary) {
        state.copyCurrentPage()
      }
      LiquidGlassActionButton(title: L10n.Composer.copyAll, icon: "square.on.square", emphasis: .secondary) {
        state.copyAllPages()
      }
      LiquidGlassActionButton(title: L10n.Composer.exportAll, icon: "folder", emphasis: .primary) {
        state.exportAllPages()
      }
    }
    .disabled(state.pages.isEmpty)
  }
}

/// 页面卡片：缩略图 + 页码。选中时描一圈强调色边。
private struct ComposerPageCard: View {
  let image: CGImage
  let number: Int
  let isSelected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 8) {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .scaledToFit()
          .clipShape(Radius.rect(Radius.tile))
          .overlay(
            Radius.rect(Radius.tile)
              .strokeBorder(Color.accentColor.opacity(isSelected ? 0.95 : 0), lineWidth: 2)
          )
          .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        Text("\(number)")
          .font(.system(size: 11, weight: .semibold).monospacedDigit())
          .foregroundStyle(isSelected ? LiquidGlassTokens.inkPrimary : LiquidGlassTokens.inkMuted)
      }
      .frame(maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(number)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

/// 原图缩略图，叠加切线与选中页高亮，让用户看到刀落在哪里。
private struct ComposerCutOverview: View {
  let image: CGImage
  let plan: SlicePlan
  let selectedIndex: Int

  var body: some View {
    GeometryReader { proxy in
      let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
      let height = min(proxy.size.height, proxy.size.width / aspect)
      let width = height * aspect
      ZStack(alignment: .topLeading) {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.medium)
          .frame(width: width, height: height)
          .clipShape(Radius.rect(Radius.ornament))
        if plan.ranges.indices.contains(selectedIndex) {
          let range = plan.ranges[selectedIndex]
          Rectangle()
            .fill(Color.accentColor.opacity(0.22))
            .frame(width: width, height: height * CGFloat(range.count) / CGFloat(max(plan.imageHeight, 1)))
            .offset(y: height * CGFloat(range.lowerBound) / CGFloat(max(plan.imageHeight, 1)))
        }
        ForEach(Array(plan.cuts.enumerated()), id: \.offset) { _, cut in
          Rectangle()
            .fill(Color.accentColor)
            .frame(width: width, height: 1.5)
            .offset(y: height * CGFloat(cut) / CGFloat(max(plan.imageHeight, 1)))
        }
      }
      .frame(width: width, height: height)
      .frame(maxWidth: .infinity, alignment: .center)
    }
  }
}

// ============================================================
// MARK: - 侧栏
// ============================================================

struct ComposerSlicerSidebar: View {
  @ObservedObject var state: ComposerState

  private var hint: (SliceAspect) -> String {
    { aspect in
      switch aspect {
      case .portrait3x4: L10n.Composer.hint3x4
      case .portrait4x5: L10n.Composer.hint4x5
      case .square: L10n.Composer.hint1x1
      case .landscape16x9: L10n.Composer.hint16x9
      }
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      ComposerSection(title: L10n.Composer.pageRatio) {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
          ForEach(SliceAspect.allCases) { aspect in
            ComposerChip(
              title: aspect.ratioLabel,
              subtitle: hint(aspect),
              isSelected: state.aspect == aspect
            ) {
              state.aspect = aspect
            }
          }
        }
        Text(L10n.Composer.cutHint)
          .font(.system(size: 10.5))
          .foregroundStyle(LiquidGlassTokens.inkMuted)
          .fixedSize(horizontal: false, vertical: true)
        ComposerSliderRow(title: L10n.Composer.searchBand, value: $state.searchBand, range: 0.05 ... 0.4) {
          "±\(Int(($0 * 100).rounded()))%"
        }
      }

      ComposerSection(title: L10n.Composer.backdropFrame) {
        ComposerToggleRow(title: L10n.Composer.backdropFrame, isOn: $state.framingEnabled)
        if state.framingEnabled {
          ComposerBackdropGrid(selection: $state.framing.backdrop)
          ComposerSliderRow(title: L10n.Composer.padding, value: $state.framing.paddingFraction, range: 0.02 ... 0.14) {
            "\(Int(($0 * 100).rounded()))%"
          }
          ComposerSliderRow(title: L10n.Composer.shadow, value: $state.framing.shadowOpacity, range: 0 ... 0.6) {
            "\(Int(($0 * 100).rounded()))%"
          }
          ComposerToggleRow(title: L10n.Composer.pageBadge, isOn: $state.framing.showsPageBadge)
          ComposerToggleRow(title: L10n.Composer.roundedCanvas, isOn: $state.framing.roundsCanvas)
        }
      }
    }
  }
}
