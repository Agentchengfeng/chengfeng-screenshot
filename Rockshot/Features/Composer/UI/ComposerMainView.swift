//
//  ComposerMainView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ComposerState；依赖 ComposerSlicerView / ComposerBentoView 的两种模式界面；
 *          依赖 LiquidGlassSegmentedControl、LiquidGlassVibrancyBackdrop、LiquidGlassTokens；依赖 ComposerDropLoader 接收拖入。
 * [OUTPUT]: 提供 ComposerMainView（工作室根视图）与 ComposerEmptyState（空状态）。
 * [POS]: 工作室窗口的根布局：顶部模式切换，左侧预览，右侧 320pt 玻璃设置栏。整个窗口接收图片拖入：
 *        切片模式取第一张，拼图模式追加。模式切换不销毁另一模式的数据。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI
import UniformTypeIdentifiers

struct ComposerMainView: View {
  @ObservedObject var state: ComposerState
  @State private var isDropTargeted = false

  private let sidebarWidth: CGFloat = 320

  var body: some View {
    ZStack {
      LiquidGlassVibrancyBackdrop(material: .hudWindow, blending: .behindWindow)
      LinearGradient(
        colors: [Color.black.opacity(0.42), Color.black.opacity(0.34)],
        startPoint: .top, endPoint: .bottom
      )
      VStack(spacing: 0) {
        header
        HStack(spacing: 0) {
          preview
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          sidebar
            .frame(width: sidebarWidth)
        }
      }
      if isDropTargeted {
        Radius.rect(Radius.card)
          .strokeBorder(Color.accentColor.opacity(0.9), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
          .padding(10)
          .allowsHitTesting(false)
      }
    }
    .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted) { providers in
      ComposerDropLoader.fileURLs(from: providers) { urls in handleDrop(urls) }
      return true
    }
  }

  // ------------------------------------------------------------
  // 顶栏
  // ------------------------------------------------------------

  private var header: some View {
    HStack {
      Spacer()
      LiquidGlassSegmentedControl(
        items: ComposerState.Mode.allCases,
        selection: $state.mode,
        activeGlassTint: nil
      ) { mode in
        Text(mode == .slicer ? L10n.Composer.modeSlicer : L10n.Composer.modeBento)
      }
      .fixedSize()
      Spacer()
    }
    .padding(.top, 10)
    .padding(.bottom, 4)
    .padding(.leading, 78)
    .padding(.trailing, 78)
  }

  // ------------------------------------------------------------
  // 两种模式
  // ------------------------------------------------------------

  @ViewBuilder
  private var preview: some View {
    switch state.mode {
    case .slicer: ComposerSlicerPreview(state: state)
    case .bento: ComposerBentoPreview(state: state)
    }
  }

  private var sidebar: some View {
    ScrollView {
      Group {
        switch state.mode {
        case .slicer: ComposerSlicerSidebar(state: state)
        case .bento: ComposerBentoSidebar(state: state)
        }
      }
      .padding(16)
    }
    .background(Color.black.opacity(0.16))
    .overlay(alignment: .leading) {
      Rectangle().fill(Color.white.opacity(0.08)).frame(width: 0.5)
    }
  }

  private func handleDrop(_ urls: [URL]) {
    guard !urls.isEmpty else { return }
    switch state.mode {
    case .slicer: state.loadSlicerImage(at: urls[0])
    case .bento: state.appendBentoImages(urls: urls)
    }
  }
}

// ============================================================
// MARK: - 空状态
// ============================================================

struct ComposerEmptyState: View {
  let icon: String
  let message: String
  let buttonTitle: String
  let action: () -> Void

  var body: some View {
    VStack(spacing: 14) {
      Image(systemName: icon)
        .font(.system(size: 30, weight: .light))
        .foregroundStyle(LiquidGlassTokens.inkMuted)
      Text(message)
        .font(.system(size: 13))
        .foregroundStyle(LiquidGlassTokens.inkBody)
        .multilineTextAlignment(.center)
      LiquidGlassActionButton(title: buttonTitle, icon: "photo", emphasis: .primary, action: action)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
