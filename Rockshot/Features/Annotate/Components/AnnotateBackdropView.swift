//
//  AnnotateBackdropView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Services/AnnotateBackdropRenderer.swift 的位图缓存；依赖 Models/AnnotateBackdrop.swift 的 BackdropSpec。
 * [OUTPUT]: 提供 AnnotateBackdropView（铺满所给尺寸的背景）与 BackdropSwatchButton（侧栏色块）。
 * [POS]: SwiftUI 侧的背景显示入口。画布预览、Mockup、视频背景面板都用它，
 *        所以界面上看到的背景与导出器画出的背景来自同一个渲染器。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

/// 用渲染器的缓存位图铺满自身。尺寸按 24pt 取整，拖动滑杆时不会逐帧重画。
struct AnnotateBackdropView: View {
  let spec: BackdropSpec
  @Environment(\.displayScale) private var displayScale

  var body: some View {
    GeometryReader { proxy in
      let pixelSize = AnnotateBackdropRenderer.previewPixelSize(
        for: proxy.size,
        scale: max(displayScale, 1)
      )
      if let image = AnnotateBackdropRenderer.image(spec, pixelSize: pixelSize) {
        Image(decorative: image, scale: 1)
          .resizable()
          .interpolation(.high)
          .frame(width: proxy.size.width, height: proxy.size.height)
      } else {
        LinearGradient(
          colors: spec.representativeColors.map(\.color),
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
      }
    }
  }
}

/// 侧栏里的背景色块。悬停显示名称；「自动」带一枚闪光角标。
struct BackdropSwatchButton: View {
  let preset: GradientPreset
  let spec: BackdropSpec
  let isSelected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      AnnotateBackdropView(spec: spec)
        .overlay(alignment: .bottomTrailing) {
          if preset == .auto {
            Image(systemName: "sparkles")
              .font(.system(size: 9, weight: .semibold))
              .foregroundStyle(.white)
              .padding(3)
              .background(Circle().fill(.black.opacity(0.35)))
              .padding(3)
          }
        }
        .sidebarItemStyle(isSelected: isSelected)
    }
    .buttonStyle(.plain)
    .help(preset == .auto ? "\(preset.displayName) · \(L10n.AnnotateBackdrop.autoHelp)" : preset.displayName)
    .accessibilityLabel(preset.displayName)
  }
}
