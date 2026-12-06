//
//  VideoEditorStudioOverlayHost.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 SwiftUI、VideoEditorState、VideoEditorCursorOverlayView、VideoEditorCameraOverlayView 与 VideoEditorCaptionOverlayView
 * [OUTPUT]: 提供 VideoEditorStudioOverlayHost（源空间光标层与画布空间摄像头/可拖拽字幕层预览宿主）
 * [POS]: 实时播放器之上的分层预览叠加容器，保持与导出合成器一致的 z 轴顺序，仅由摄像头卡片与可见字幕胶囊命中指针拖拽，其余区域透传点击
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

struct VideoEditorStudioOverlayHost: View {
  let space: VideoEditorStudioLayerSpace
  /// Size of the coordinate space the layers draw into: the displayed video rect for
  /// `.source`, the composite (video + padding) for `.canvas`.
  let size: CGSize
  /// Editor state for layers that need it (`nil` in previews/tests).
  var state: VideoEditorState?
  /// `.canvas` only: where the video sits inside `size`, top-left coordinates.
  var videoRect: CGRect?

  var body: some View {
    ZStack(alignment: .topLeading) {
      switch space {
      case .source:
        sourceSpaceLayers
      case .canvas:
        canvasSpaceLayers
      }
    }
    .frame(width: size.width, height: size.height, alignment: .topLeading)
    // Camera card and visible caption pill capture drag gestures on their own frames; everything else passes through.
    .allowsHitTesting(space == .canvas)
    .accessibilityHidden(true)
  }

  /// Cursor + click effects (phase 2).
  @ViewBuilder
  private var sourceSpaceLayers: some View {
    if let state {
      VideoEditorCursorOverlayView(state: state, size: size)
    }
  }

  /// Camera, then captions on top (same order as the export recipe).
  @ViewBuilder
  private var canvasSpaceLayers: some View {
    if let state {
      let rect = videoRect ?? CGRect(origin: .zero, size: size)
      VideoEditorCameraOverlayView(state: state, videoRect: rect)
      VideoEditorCaptionOverlayView(state: state, videoRect: rect)
    }
  }
}
