//
//  VideoEditorSessionData.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 CoreGraphics、Foundation，以及 TimelineClip、ZoomSegment、SpeedSegment、BackgroundStyle、CanvasFrameStyle、ImageAlignment、AspectRatioOption、ExportSettings 与 Studio 图层设置。
 * [OUTPUT]: 提供 VideoEditorSessionData、PersistedVideoEditorEditState 与 PersistedVideoEditorSession（支持 schema v1 向后兼容持久化）。
 * [POS]: VideoEditor/Models 的非破坏性会话数据与 JSON 持久化映射层，供 VideoEditorSessionStore 与 VideoEditorState 读写。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

/// The editable recipe that must survive a rendered Video Editor save.
///
/// `sourceSnapshotURL` points to the unrendered master kept by
/// `VideoEditorSessionStore`. The current capture/destination URL is deliberately
/// not used as the authoring source after the first commit because it already
/// contains the previous render.
nonisolated struct VideoEditorSessionData: Equatable {
  var sourceSnapshotURL: URL
  var recordingMetadata: RecordingMetadata?
  var clips: [TimelineClip]
  var zoomSegments: [ZoomSegment]
  var speedSegments: [SpeedSegment]
  var backgroundStyle: BackgroundStyle
  var backgroundPadding: CGFloat
  var backgroundInset: CGFloat
  var backgroundShadowIntensity: CGFloat
  var backgroundCornerRadius: CGFloat
  var backgroundOuterCornerRadius: CGFloat?
  var backgroundFrameStyle: CanvasFrameStyle
  var backgroundAlignment: ImageAlignment
  var backgroundAspectRatio: AspectRatioOption
  var exportSettings: ExportSettings
  var isMuted: Bool
  /// Studio layers; `nil` = not saved (older sessions), keep the editor defaults.
  var cursorSettings: VideoEditorCursorSettings?
  var cameraSettings: VideoEditorCameraSettings?
  var captions: VideoEditorCaptions?
  var motionBlurSettings: VideoEditorMotionBlurSettings?

  init(
    sourceSnapshotURL: URL,
    recordingMetadata: RecordingMetadata? = nil,
    clips: [TimelineClip] = [],
    zoomSegments: [ZoomSegment] = [],
    speedSegments: [SpeedSegment] = [],
    backgroundStyle: BackgroundStyle = .none,
    backgroundPadding: CGFloat = 0,
    backgroundInset: CGFloat = 0,
    backgroundShadowIntensity: CGFloat = 0,
    backgroundCornerRadius: CGFloat = 0,
    backgroundOuterCornerRadius: CGFloat? = nil,
    backgroundFrameStyle: CanvasFrameStyle = .none,
    backgroundAlignment: ImageAlignment = .center,
    backgroundAspectRatio: AspectRatioOption = .auto,
    exportSettings: ExportSettings = .init(),
    isMuted: Bool = false,
    cursorSettings: VideoEditorCursorSettings? = nil,
    cameraSettings: VideoEditorCameraSettings? = nil,
    captions: VideoEditorCaptions? = nil,
    motionBlurSettings: VideoEditorMotionBlurSettings? = nil
  ) {
    self.sourceSnapshotURL = sourceSnapshotURL
    self.recordingMetadata = recordingMetadata
    self.clips = clips
    self.zoomSegments = zoomSegments
    self.speedSegments = speedSegments
    self.backgroundStyle = backgroundStyle
    self.backgroundPadding = backgroundPadding
    self.backgroundInset = VideoEditorFrameInsetHelper.clampInset(backgroundInset)
    self.backgroundShadowIntensity = backgroundShadowIntensity
    self.backgroundCornerRadius = backgroundCornerRadius
    self.backgroundOuterCornerRadius = backgroundOuterCornerRadius
    self.backgroundFrameStyle = VideoEditorFrameInsetHelper.sanitizedFrameStyle(backgroundFrameStyle)
    self.backgroundAlignment = backgroundAlignment
    self.backgroundAspectRatio = backgroundAspectRatio
    self.exportSettings = exportSettings
    self.isMuted = isMuted
    self.cursorSettings = cursorSettings
    self.cameraSettings = cameraSettings
    self.captions = captions
    self.motionBlurSettings = motionBlurSettings
  }
}

/// JSON-safe edit fields. SwiftUI `Color` and the background enum are converted
/// using the same durable representation as Annotate sessions.
nonisolated struct PersistedVideoEditorEditState: Codable, Equatable {
  var clips: [TimelineClip]
  var zoomSegments: [ZoomSegment]
  var speedSegments: [SpeedSegment]
  var backgroundStyle: CodableBackgroundStyle
  var backgroundPadding: CGFloat
  var backgroundShadowIntensity: CGFloat
  var backgroundCornerRadius: CGFloat
  var backgroundAlignment: String
  var backgroundAspectRatio: String
  var exportSettings: ExportSettings
  var isMuted: Bool
  // Added after schema 1 shipped: optional, so older manifests still decode
  // (synthesized Codable uses decodeIfPresent) and the schema is not bumped.
  var cursorSettings: VideoEditorCursorSettings?
  var cameraSettings: VideoEditorCameraSettings?
  var captions: VideoEditorCaptions?
  var motionBlurSettings: VideoEditorMotionBlurSettings?
  var backgroundInset: CGFloat?
  var backgroundOuterCornerRadius: CGFloat?
  var backgroundFrameStyle: String?

  init(sessionData: VideoEditorSessionData) {
    clips = sessionData.clips
    zoomSegments = sessionData.zoomSegments
    speedSegments = sessionData.speedSegments
    backgroundStyle = CodableBackgroundStyle(from: sessionData.backgroundStyle)
      ?? CodableBackgroundStyle(from: .none)!
    backgroundPadding = sessionData.backgroundPadding
    backgroundInset = sessionData.backgroundInset > 0 ? sessionData.backgroundInset : nil
    backgroundShadowIntensity = sessionData.backgroundShadowIntensity
    backgroundCornerRadius = sessionData.backgroundCornerRadius
    backgroundOuterCornerRadius = sessionData.backgroundOuterCornerRadius
    backgroundFrameStyle = sessionData.backgroundFrameStyle == .none ? nil : sessionData.backgroundFrameStyle.rawValue
    backgroundAlignment = sessionData.backgroundAlignment.rawValue
    backgroundAspectRatio = sessionData.backgroundAspectRatio.rawValue
    exportSettings = sessionData.exportSettings
    isMuted = sessionData.isMuted
    cursorSettings = sessionData.cursorSettings
    cameraSettings = sessionData.cameraSettings
    captions = sessionData.captions
    motionBlurSettings = sessionData.motionBlurSettings
  }

  func sessionData(
    sourceSnapshotURL: URL,
    recordingMetadata: RecordingMetadata?
  ) -> VideoEditorSessionData {
    VideoEditorSessionData(
      sourceSnapshotURL: sourceSnapshotURL,
      recordingMetadata: recordingMetadata,
      clips: clips,
      zoomSegments: zoomSegments,
      speedSegments: speedSegments,
      backgroundStyle: backgroundStyle.toBackgroundStyle(),
      backgroundPadding: backgroundPadding,
      backgroundInset: VideoEditorFrameInsetHelper.clampInset(backgroundInset ?? 0),
      backgroundShadowIntensity: backgroundShadowIntensity,
      backgroundCornerRadius: backgroundCornerRadius,
      backgroundOuterCornerRadius: backgroundOuterCornerRadius,
      backgroundFrameStyle: backgroundFrameStyle
        .flatMap(CanvasFrameStyle.init(rawValue:))
        .map(VideoEditorFrameInsetHelper.sanitizedFrameStyle) ?? .none,
      backgroundAlignment: ImageAlignment(rawValue: backgroundAlignment) ?? .center,
      backgroundAspectRatio: AspectRatioOption(rawValue: backgroundAspectRatio) ?? .auto,
      exportSettings: exportSettings,
      isMuted: isMuted,
      cursorSettings: cursorSettings,
      cameraSettings: cameraSettings,
      captions: captions,
      motionBlurSettings: motionBlurSettings
    )
  }
}

/// Versioned manifest for a committed editor session.
nonisolated struct PersistedVideoEditorSession: Codable {
  static let currentSchemaVersion = 1

  var schemaVersion: Int
  var sourceFilePath: String
  var sourceFilePathHash: String
  var sourceSignature: PersistedFileSignature
  var sourceSnapshotFileName: String
  var recordingMetadata: RecordingMetadata?
  var editState: PersistedVideoEditorEditState
  var createdAt: Date
  var updatedAt: Date

  init(
    sessionData: VideoEditorSessionData,
    sourceFilePath: String,
    sourceFilePathHash: String,
    sourceSignature: PersistedFileSignature,
    sourceSnapshotFileName: String,
    createdAt: Date,
    updatedAt: Date = Date()
  ) {
    schemaVersion = Self.currentSchemaVersion
    self.sourceFilePath = sourceFilePath
    self.sourceFilePathHash = sourceFilePathHash
    self.sourceSignature = sourceSignature
    self.sourceSnapshotFileName = sourceSnapshotFileName
    recordingMetadata = sessionData.recordingMetadata
    editState = PersistedVideoEditorEditState(sessionData: sessionData)
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }

  func sessionData(sourceSnapshotURL: URL) -> VideoEditorSessionData {
    var metadata = recordingMetadata
    // The recording's editor source is packaged beside the manifest. Rebinding
    // this URL keeps Smart Camera and multitrack-audio restores self-contained
    // even after the original recording metadata association is removed.
    if metadata?.audioSourceURL != nil {
      metadata?.audioSourceURL = sourceSnapshotURL
    }
    return editState.sessionData(
      sourceSnapshotURL: sourceSnapshotURL,
      recordingMetadata: metadata
    )
  }
}

extension VideoEditorSessionData {
  @MainActor
  static func snapshot(
    from state: VideoEditorState,
    sourceSnapshotURL: URL
  ) -> VideoEditorSessionData {
    VideoEditorSessionData(
      sourceSnapshotURL: sourceSnapshotURL,
      recordingMetadata: state.recordingMetadata,
      clips: state.clips,
      zoomSegments: state.zoomSegments,
      speedSegments: state.speedSegments,
      backgroundStyle: state.backgroundStyle,
      backgroundPadding: state.backgroundPadding,
      backgroundInset: state.backgroundInset,
      backgroundShadowIntensity: state.backgroundShadowIntensity,
      backgroundCornerRadius: state.backgroundCornerRadius,
      backgroundOuterCornerRadius: state.backgroundOuterCornerRadius,
      backgroundFrameStyle: state.backgroundFrameStyle,
      backgroundAlignment: state.backgroundAlignment,
      backgroundAspectRatio: state.backgroundAspectRatio,
      exportSettings: state.exportSettings,
      isMuted: state.isMuted,
      cursorSettings: state.hasEditableCursor ? state.cursorSettings : nil,
      cameraSettings: state.hasEditableCamera ? state.cameraSettings : nil,
      captions: state.captions.isEmpty ? nil : state.captions,
      motionBlurSettings: state.motionBlurSettings
    )
  }
}
