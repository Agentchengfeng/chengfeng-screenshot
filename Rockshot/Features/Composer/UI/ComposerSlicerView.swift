//
//  ComposerSlicerView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState 的切片状态与动作；依赖 ComposerControls（检查器卡片、比例微缩图、滑杆、背景网格）
 *          与 ComposerEmptyState（含最近剪贴板长图快选胶片条）。
 * [OUTPUT]: 提供 ComposerSlicerPreview（可交互原图切线导航图 + 分页画廊横排 + 快捷操作条）
 *           与 ComposerSlicerSidebar（带比例示意卡的页面比例、切线搜索带、背景画框）。
 * [POS]: 长图智能切片工作室的视图层。左侧原图切线图支持点击任意区间跳转对应分页；
 *        所有分页卡片与控件严格遵循零悬停抖动原则。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// ============================================================
// MARK: - 舞台预览
// ============================================================

struct ComposerSlicerPreview: View {
  @ObservedObject var state: ComposerState
  let onOpenClipboardPicker: () -> Void

  var body: some View {
    if state.sourceImage == nil {
      ComposerEmptyState(
        icon: "scissors",
        title: "智能长图切片",
        subtitle: state.loadFailed
          ? L10n.Composer.loadFailed
          : "拖入滚动长截图或直接点选下方最近截图，自动寻找行间空白切线，无断行拆成小红书 / 社媒多图。",
        primaryButtonTitle: L10n.Composer.chooseImage,
        allowsMultiple: false,
        maxSelection: 1,
        prioritizeTall: true,
        onChooseFiles: {
          if let url = ComposerFilePicker.chooseImages(allowsMultiple: false).first {
            state.loadSlicerImage(at: url)
          }
        },
        onOpenClipboardPicker: onOpenClipboardPicker,
        onPickedFromFilmstrip: { urls in
          if let first = urls.first { state.loadSlicerImage(at: first) }
        }
      )
    } else {
      VStack(spacing: 14) {
        HStack(alignment: .center, spacing: 16) {
          if let image = state.sourceImage, let plan = state.slicePlan {
            ComposerCutOverview(
              image: image,
              plan: plan,
              selectedIndex: state.selectedPageIndex
            ) { clickedPage in
              state.selectedPageIndex = clickedPage
            }
            .frame(width: 112)
          }
          pageStrip
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)

        stageFooterBar
      }
      .padding(20)
    }
  }

  private var pageStrip: some View {
    ScrollViewReader { proxy in
      ScrollView(.horizontal, showsIndicators: true) {
        HStack(alignment: .center, spacing: 18) {
          ForEach(Array(state.pages.enumerated()), id: \.offset) { index, page in
            ComposerPageCard(
              image: page,
              number: index + 1,
              totalCount: state.pages.count,
              isSelected: index == state.selectedPageIndex,
              onSelect: { state.selectedPageIndex = index },
              onCopyPage: {
                state.selectedPageIndex = index
                state.copyCurrentPage()
              }
            )
            .id(index)
          }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .opacity(state.isAnalyzing ? 0.65 : 1)
      .animation(.easeOut(duration: 0.14), value: state.isAnalyzing)
      .onChange(of: state.selectedPageIndex) { nextIndex in
        withAnimation(.easeOut(duration: 0.18)) {
          proxy.scrollTo(nextIndex, anchor: .center)
        }
      }
    }
  }

  private var stageFooterBar: some View {
    HStack(spacing: 10) {
      if let image = state.sourceImage {
        HStack(spacing: 6) {
          Text("原图 \(image.width) × \(image.height)")
            .font(.system(size: 11, weight: .medium).monospacedDigit())
          Text("·")
            .foregroundStyle(.tertiary)
          Text("已切为 \(state.pages.count) 页")
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(height: 24)
        .background(.regularMaterial, in: Capsule(style: .continuous))
        .overlay(Capsule(style: .continuous).strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
      }

      Spacer()

      ComposerStudioButton(
        title: "更换长图",
        icon: "folder",
        emphasis: .secondary,
        controlHeight: 26
      ) {
        if let url = ComposerFilePicker.chooseImages(allowsMultiple: false).first {
          state.loadSlicerImage(at: url)
        }
      }

      ComposerStudioButton(
        title: L10n.Composer.copyAll,
        icon: "square.on.square",
        emphasis: .secondary,
        controlHeight: 26,
        isEnabled: !state.pages.isEmpty
      ) {
        state.copyAllPages()
      }
    }
    .frame(height: 28)
  }
}

// ============================================================
// MARK: - 分页画廊卡片（零悬停抖动）
// ============================================================

private struct ComposerPageCard: View {
  let image: CGImage
  let number: Int
  let totalCount: Int
  let isSelected: Bool
  let onSelect: () -> Void
  let onCopyPage: () -> Void

  @State private var isHovering = false

  var body: some View {
    VStack(spacing: 10) {
      ZStack(alignment: .topTrailing) {
        Button(action: onSelect) {
          Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                  isSelected
                    ? Color.accentColor
                    : Color.primary.opacity(isHovering ? 0.22 : 0.1),
                  lineWidth: isSelected ? 2 : 0.75
                )
            )
            .shadow(
              color: .black.opacity(isSelected ? 0.22 : 0.12),
              radius: isSelected ? 16 : 10,
              y: 5
            )
        }
        .buttonStyle(.plain)

        Button(action: onCopyPage) {
          Image(systemName: "doc.on.doc")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Circle().fill(Color.black.opacity(0.62)))
        }
        .buttonStyle(.plain)
        .padding(8)
        .opacity(isHovering ? 1 : 0)
        .allowsHitTesting(isHovering)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .tip("复制第 \(number) 页")
      }

      Text(String(format: "%02d / %02d", number, max(totalCount, 1)))
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
        .padding(.horizontal, 9)
        .frame(height: 20)
        .background(
          Capsule(style: .continuous)
            .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
        )
    }
    .frame(maxHeight: .infinity)
    .onHover { isHovering = $0 }
    .accessibilityLabel("\(number)")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
  }
}

// ============================================================
// MARK: - 可交互原图切线导航图
// ============================================================

private struct ComposerCutOverview: View {
  let image: CGImage
  let plan: SlicePlan
  let selectedIndex: Int
  let onSelectPage: (Int) -> Void

  var body: some View {
    VStack(spacing: 6) {
      Text("切线导航")
        .font(.system(size: 10.5, weight: .semibold))
        .foregroundStyle(.secondary)

      GeometryReader { proxy in
        let aspect = CGFloat(image.width) / CGFloat(max(image.height, 1))
        let height = min(proxy.size.height, proxy.size.width / aspect)
        let width = height * aspect
        ZStack(alignment: .topLeading) {
          Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.medium)
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

          // 每个切片区间均可点击跳转
          ForEach(Array(plan.ranges.enumerated()), id: \.offset) { index, range in
            let bandHeight = height * CGFloat(range.count) / CGFloat(max(plan.imageHeight, 1))
            let bandOffsetY = height * CGFloat(range.lowerBound) / CGFloat(max(plan.imageHeight, 1))
            let isCurrent = index == selectedIndex
            Button {
              onSelectPage(index)
            } label: {
              ZStack(alignment: .topLeading) {
                Rectangle()
                  .fill(isCurrent ? Color.accentColor.opacity(0.24) : Color.clear)
                  .overlay(
                    Rectangle()
                      .strokeBorder(Color.accentColor.opacity(isCurrent ? 0.9 : 0), lineWidth: 1.5)
                  )
                if bandHeight >= 18 {
                  Text("\(index + 1)")
                    .font(.system(size: 9, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .frame(height: 14)
                    .background(
                      Capsule(style: .continuous)
                        .fill(isCurrent ? Color.accentColor : Color.black.opacity(0.55))
                    )
                    .padding(3)
                }
              }
              .frame(width: width, height: max(bandHeight, 4))
              .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(y: bandOffsetY)
          }

          ForEach(Array(plan.cuts.enumerated()), id: \.offset) { _, cut in
            Rectangle()
              .fill(Color.accentColor)
              .frame(width: width, height: 1.5)
              .offset(y: height * CGFloat(cut) / CGFloat(max(plan.imageHeight, 1)))
              .allowsHitTesting(false)
          }
        }
        .frame(width: width, height: height)
        .overlay(
          RoundedRectangle(cornerRadius: 6, style: .continuous)
            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
      }
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(Color(nsColor: .controlBackgroundColor).opacity(0.72))
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
    )
  }
}

// ============================================================
// MARK: - 右侧检查器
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
    VStack(alignment: .leading, spacing: 12) {
      ComposerSection(title: L10n.Composer.pageRatio) {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
          ForEach(SliceAspect.allCases) { aspect in
            ComposerVisualChip(
              title: aspect.ratioLabel,
              subtitle: hint(aspect),
              isSelected: state.aspect == aspect
            ) {
              state.aspect = aspect
            } glyph: {
              SliceAspectGlyph(aspect: aspect)
            }
          }
        }

        Text(L10n.Composer.cutHint)
          .font(.system(size: 11))
          .foregroundStyle(.secondary)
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

private struct SliceAspectGlyph: View {
  let aspect: SliceAspect

  private var boxSize: CGSize {
    switch aspect {
    case .portrait3x4: return CGSize(width: 15, height: 20)
    case .portrait4x5: return CGSize(width: 16, height: 20)
    case .square: return CGSize(width: 18, height: 18)
    case .landscape16x9: return CGSize(width: 26, height: 15)
    }
  }

  var body: some View {
    RoundedRectangle(cornerRadius: 3, style: .continuous)
      .strokeBorder(style: StrokeStyle(lineWidth: 1.5))
      .background(
        RoundedRectangle(cornerRadius: 3, style: .continuous)
          .fill(Color.primary.opacity(0.08))
      )
      .frame(width: boxSize.width, height: boxSize.height)
  }
}
