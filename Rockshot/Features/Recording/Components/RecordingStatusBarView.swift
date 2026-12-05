//
//  RecordingStatusBarView.swift
//  Rockshot
//
//  Live recording control bar with status dot, timer, pause/annotate/restart/discard, and iconic red stop CTA.
//

import AppKit
import SwiftUI

// MARK: - AppKit anchor reporter

private final class RecordingToolbarAnchorReportingView: NSView {
  var onLayout: ((CGFloat) -> Void)?
  private var lastReportedCenterX: CGFloat?

  override func hitTest(_: NSPoint) -> NSView? {
    nil
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    reportAnchorPosition()
  }

  override func layout() {
    super.layout()
    reportAnchorPosition()
  }

  func reportAnchorPosition() {
    guard let contentView = window?.contentView else { return }
    guard bounds.width > 0, bounds.height > 0 else { return }
    let frameInContentView = convert(bounds, to: contentView)
    let centerX = frameInContentView.midX
    guard centerX.isFinite else { return }
    guard lastReportedCenterX.map({ abs($0 - centerX) > 0.01 }) ?? true else { return }

    lastReportedCenterX = centerX
    onLayout?(centerX)
  }
}

private struct RecordingToolbarAnchorReporter: NSViewRepresentable {
  let onLayout: (CGFloat) -> Void

  func makeNSView(context _: Context) -> RecordingToolbarAnchorReportingView {
    let view = RecordingToolbarAnchorReportingView()
    view.onLayout = onLayout
    return view
  }

  func updateNSView(_ nsView: RecordingToolbarAnchorReportingView, context _: Context) {
    nsView.onLayout = onLayout
    nsView.reportAnchorPosition()
  }
}

struct RecordingStatusBarView: View {
  @ObservedObject var recorder: ScreenRecordingManager
  @ObservedObject var audioLevelMeter: RecordingAudioLevelMeter
  @ObservedObject var annotationState: RecordingAnnotationState
  @ObservedObject var state: RecordingToolbarState
  let onDelete: () -> Void
  let onRestart: () -> Void
  let onStop: () -> Void

  /// Reports the center-X of the annotate button relative to the hosting window's content view.
  var onAnnotateButtonLayout: ((CGFloat) -> Void)?

  @State private var indicatorOpacity: Double = 1.0

  private var shouldShowWaveform: Bool {
    state.captureMicrophone && state.outputMode != .gif
  }

  var body: some View {
    HStack(spacing: ToolbarConstants.itemSpacing) {
      // Drag grip with cursor affordance
      Image(systemName: "line.3.horizontal")
        .font(.system(size: 10, weight: .bold))
        .foregroundColor(.primary.opacity(0.35))
        .frame(width: 20, height: 24)
        .onHover { hovering in
          if hovering { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
        }

      RecordingToolbarDivider()

      // Live Recording Indicator + Monospaced Timer + optional GIF badge
      HStack(spacing: 7) {
        Circle()
          .fill(recorder.isPaused ? Color.orange : Color(nsColor: .systemRed))
          .frame(width: 8, height: 8)
          .opacity(recorder.isPaused ? 0.9 : indicatorOpacity)
          .animation(
            recorder.isPaused
              ? .default
              : .easeInOut(duration: 0.75).repeatForever(autoreverses: true),
            value: indicatorOpacity
          )
          .onAppear { indicatorOpacity = 0.3 }
          .accessibilityLabel(
            recorder.isPaused
              ? L10n.RecordingToolbar.recordingPaused
              : L10n.RecordingToolbar.recordingInProgress
          )

        Text(recorder.formattedDuration)
          .font(.system(size: 13, weight: .semibold, design: .monospaced))
          .monospacedDigit()
          .foregroundColor(recorder.isPaused ? .primary.opacity(0.55) : .primary)

        if state.outputMode == .gif {
          Text(L10n.RecordingToolbar.outputGIF)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(Color.orange))
        }
      }
      .padding(.horizontal, 6)

      RecordingToolbarDivider()

      // Pause / Resume button
      ToolbarIconButton(
        systemName: recorder.isPaused ? "play.fill" : "pause.fill",
        action: {
          NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
          recorder.togglePause()
        },
        accessibilityLabel: recorder.isPaused
          ? L10n.RecordingToolbar.resumeRecording
          : L10n.RecordingToolbar.pauseRecording,
        isActive: recorder.isPaused,
        activeTint: .orange
      )

      // Live Annotate toggle button
      ZStack {
        ToolbarIconButton(
          systemName: annotationState.isAnnotationEnabled
            ? "pencil.tip.crop.circle.fill"
            : "pencil.tip.crop.circle",
          action: {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
            annotationState.isAnnotationEnabled.toggle()
          },
          accessibilityLabel: annotationState.isAnnotationEnabled
            ? L10n.RecordingToolbar.disableAnnotations
            : L10n.RecordingToolbar.enableAnnotations,
          isActive: annotationState.isAnnotationEnabled
        )

        RecordingToolbarAnchorReporter { centerX in
          onAnnotateButtonLayout?(centerX)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
      .frame(
        width: ToolbarConstants.iconButtonSize,
        height: ToolbarConstants.iconButtonSize
      )

      RecordingToolbarDivider()

      // Restart button
      ToolbarIconButton(
        systemName: "arrow.counterclockwise",
        action: onRestart,
        accessibilityLabel: L10n.RecordingToolbar.restartRecording
      )

      // Discard / Delete button
      ToolbarIconButton(
        systemName: "trash",
        action: onDelete,
        accessibilityLabel: L10n.RecordingToolbar.deleteRecording,
        hoverTint: .red
      )

      RecordingToolbarDivider()

      // Iconic Stop button (red circular badge with stop square)
      RecordingStopIconButton(action: onStop)
        .tip(L10n.RecordingToolbar.stopRecordingHint)
        .accessibilityLabel(L10n.RecordingToolbar.stopRecordingAccessibility(recorder.formattedDuration))
        .accessibilityHint(L10n.RecordingToolbar.stopRecordingHint)
    }
    .padding(.horizontal, ToolbarConstants.horizontalPadding)
    .padding(.vertical, ToolbarConstants.verticalPadding)
    .liquidGlassGroup(spacing: ToolbarConstants.itemSpacing)
    .background {
      if shouldShowWaveform {
        RecordingWaveformView(
          level: audioLevelMeter.level,
          isActive: recorder.isRecording && !recorder.isPaused
        )
        .opacity(recorder.isPaused ? 0.35 : 1.0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
      }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.RecordingToolbar.statusBarAccessibility)
  }
}
