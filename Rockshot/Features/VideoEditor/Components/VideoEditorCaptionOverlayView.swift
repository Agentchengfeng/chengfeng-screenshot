//
//  VideoEditorCaptionOverlayView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AVFoundation、AppKit、SwiftUI、VideoEditorState、VideoEditorCaptionImageCache 与 VideoEditorCaptionLayout
 * [OUTPUT]: 提供 VideoEditorCaptionOverlayView（实时预览字幕位图渲染与上下直接拖拽交互视图）
 * [POS]: 画布空间预览层中的字幕视图；复用与导出完全相同的 CoreText 光栅化位图，并支持直接在视频画面中上下拖动调整位置且松手记录单步撤销
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AVFoundation
import AppKit
import SwiftUI

struct VideoEditorCaptionOverlayView: View {
  @ObservedObject var state: VideoEditorState
  @ObservedObject private var playbackState: VideoEditorPlaybackState
  /// Where the video sits inside the canvas host, top-left coordinates.
  let videoRect: CGRect
  @Environment(\.displayScale) private var displayScale
  @State private var cache = VideoEditorCaptionImageCache(capacity: 6)
  @State private var dragStart: VideoEditorCaptions?
  @State private var dragStartFrame: CGRect?
  @State private var isHovering = false
  @State private var isHandCursorPushed = false

  init(state: VideoEditorState, videoRect: CGRect) {
    _state = ObservedObject(wrappedValue: state)
    _playbackState = ObservedObject(wrappedValue: state.playbackState)
    self.videoRect = videoRect
  }

  var body: some View {
    let time = CMTimeGetSeconds(playbackState.currentTime)
    if let segment = state.captionSegment(atSequence: time),
       let entry = cache.entry(
         segment: segment,
         settings: state.captions.settings,
         videoSize: videoRect.size,
         scale: max(displayScale, 1)
       ) {
      let frame = entry.layout.frame(in: videoRect, settings: state.captions.settings)
      let isDragging = dragStart != nil

      Image(decorative: entry.image, scale: max(displayScale, 1))
        .resizable()
        .frame(width: frame.width, height: frame.height)
        .overlay {
          if isHovering || isDragging {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .strokeBorder(
                Color.accentColor.opacity(isDragging ? 0.85 : 0.55),
                lineWidth: isDragging ? 1.5 : 1
              )
              .padding(-2)
          }
        }
        .contentShape(Rectangle())
        .gesture(verticalDragGesture(currentFrame: frame))
        .onHover { inside in
          isHovering = inside
          setHandCursor(inside)
        }
        .offset(x: frame.minX, y: frame.minY)
        .onDisappear {
          isHovering = false
          setHandCursor(false)
        }
    }
  }

  private func verticalDragGesture(currentFrame: CGRect) -> some Gesture {
    // Global space prevents feedback jitter while the caption pill moves vertically under the pointer.
    DragGesture(minimumDistance: 2, coordinateSpace: .global)
      .onChanged { value in
        if dragStart == nil {
          dragStart = state.captions
          dragStartFrame = currentFrame
        }
        guard let startFrame = dragStartFrame else { return }
        let placement = VideoEditorCaptionLayout.draggedPlacement(
          startFrame: startFrame,
          translationY: value.translation.height,
          in: videoRect
        )
        var settings = state.captions.settings
        settings.position = placement.position
        settings.margin = placement.margin
        state.setCaptionSettings(settings, recordUndo: false)
      }
      .onEnded { _ in
        if let start = dragStart {
          state.commitCaptions(from: start)
        }
        dragStart = nil
        dragStartFrame = nil
      }
  }

  private func setHandCursor(_ inside: Bool) {
    guard inside != isHandCursorPushed else { return }
    isHandCursorPushed = inside
    if inside {
      NSCursor.openHand.push()
    } else {
      NSCursor.pop()
    }
  }
}
