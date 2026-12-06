//
//  RecordingStatusBarView.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on AppKit, SwiftUI, ScreenRecordingManager, RecordingAudioLevelMeter, RecordingMutedMicGuard, RecordingAnnotationState, and RecordingToolbarState.
 * [OUTPUT]: Exports RecordingStatusBarView with 2x3 drag grip, live timer, pause, live annotate, 1-click Redo Take (`⌘⇧R`), inline >10s confirmation chip, and 5s muted-mic warning pill.
 * [POS]: Live during-recording HUD hosted inside RecordingToolbarWindow (`.recordingControls`, non-captured).
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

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

// MARK: - Unambiguous 2x3 Dot Drag Grip (replaces hamburger menu icon)

private struct RecordingDragGripView: View {
  var body: some View {
    VStack(spacing: 3) {
      ForEach(0 ..< 3, id: \.self) { _ in
        HStack(spacing: 3) {
          Circle().frame(width: 2.6, height: 2.6)
          Circle().frame(width: 2.6, height: 2.6)
        }
      }
    }
    .foregroundColor(.primary.opacity(0.36))
    .frame(width: 18, height: 24)
    .contentShape(Rectangle())
    .onHover { hovering in
      if hovering { NSCursor.openHand.set() } else { NSCursor.arrow.set() }
    }
  }
}

struct RecordingStatusBarView: View {
  @ObservedObject var recorder: ScreenRecordingManager
  @ObservedObject var audioLevelMeter: RecordingAudioLevelMeter
  @ObservedObject var mutedMicGuard: RecordingMutedMicGuard
  @ObservedObject var annotationState: RecordingAnnotationState
  @ObservedObject var state: RecordingToolbarState
  let onDelete: () -> Void
  let onRestart: () -> Void
  let onStop: () -> Void

  /// Reports the center-X of the annotate button relative to the hosting window's content view.
  var onAnnotateButtonLayout: ((CGFloat) -> Void)?

  @State private var indicatorOpacity: Double = 1.0

  init(
    recorder: ScreenRecordingManager,
    audioLevelMeter: RecordingAudioLevelMeter,
    mutedMicGuard: RecordingMutedMicGuard? = nil,
    annotationState: RecordingAnnotationState,
    state: RecordingToolbarState,
    onDelete: @escaping () -> Void,
    onRestart: @escaping () -> Void,
    onStop: @escaping () -> Void,
    onAnnotateButtonLayout: ((CGFloat) -> Void)? = nil
  ) {
    self.recorder = recorder
    self.audioLevelMeter = audioLevelMeter
    self.mutedMicGuard = mutedMicGuard ?? recorder.mutedMicGuard
    self.annotationState = annotationState
    self.state = state
    self.onDelete = onDelete
    self.onRestart = onRestart
    self.onStop = onStop
    self.onAnnotateButtonLayout = onAnnotateButtonLayout
  }

  private let amberColor = Color(red: 0.96, green: 0.62, blue: 0.09)

  private var shouldShowWaveform: Bool {
    recorder.isCapturingMicrophone && state.outputMode != .gif
  }

  private var shouldShowMutedMicBanner: Bool {
    recorder.isCapturingMicrophone && state.outputMode != .gif && mutedMicGuard.isWarningVisible
  }

  var body: some View {
    VStack(spacing: 0) {
      if shouldShowMutedMicBanner {
        HStack(spacing: 6) {
          Image(systemName: "mic.slash.fill")
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(amberColor)

          Text(L10n.RecordingUX.mutedMicWarningBanner)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)

          Button {
            mutedMicGuard.dismiss()
          } label: {
            Image(systemName: "xmark")
              .font(.system(size: 8.5, weight: .bold))
              .foregroundStyle(.secondary)
              .frame(width: 16, height: 16)
              .contentShape(Circle())
          }
          .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
          Capsule(style: .continuous)
            .fill(amberColor.opacity(0.16))
        )
        .overlay(
          Capsule(style: .continuous)
            .strokeBorder(amberColor.opacity(0.42), lineWidth: 0.75)
        )
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 4)

        Divider()
          .opacity(0.45)
          .padding(.horizontal, 10)
      }

      HStack(spacing: ToolbarConstants.itemSpacing) {
        // 2x3 Dot Drag Grip
        RecordingDragGripView()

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

        // Restart / Redo Take button (⌘⇧R — 1-click <= 10s, inline 2-click chip > 10s)
        if state.armedDiscardAction == .restart {
          InlineDiscardConfirmChip(
            iconName: "arrow.counterclockwise",
            title: L10n.RecordingUX.restartConfirmInline,
            tint: amberColor,
            onConfirm: onRestart,
            onCancel: { state.onCancelArmedDiscard?() }
          )
        } else {
          ToolbarIconButton(
            systemName: "arrow.counterclockwise",
            action: {
              NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
              onRestart()
            },
            accessibilityLabel: L10n.RecordingUX.restartWithShortcutTooltip
          )
        }

        // Discard / Delete button
        if state.armedDiscardAction == .delete {
          InlineDiscardConfirmChip(
            iconName: "trash.fill",
            title: L10n.RecordingUX.deleteConfirmInline,
            tint: Color(nsColor: .systemRed),
            onConfirm: onDelete,
            onCancel: { state.onCancelArmedDiscard?() }
          )
        } else {
          ToolbarIconButton(
            systemName: "trash",
            action: onDelete,
            accessibilityLabel: L10n.RecordingToolbar.deleteRecording,
            hoverTint: .red
          )
        }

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
    }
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

private struct InlineDiscardConfirmChip: View {
  let iconName: String
  let title: String
  let tint: Color
  let onConfirm: () -> Void
  let onCancel: () -> Void

  @State private var isHovered = false

  var body: some View {
    HStack(spacing: 4) {
      Button(action: onConfirm) {
        HStack(spacing: 5) {
          Image(systemName: iconName)
            .font(.system(size: 11, weight: .bold))
          Text(title)
            .font(.system(size: 11, weight: .semibold))
            .lineLimit(1)
        }
        .foregroundColor(.white)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
          Capsule(style: .continuous)
            .fill(tint.opacity(isHovered ? 0.90 : 1.0))
        )
        .contentShape(Capsule(style: .continuous))
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }

      Button(action: onCancel) {
        Image(systemName: "xmark")
          .font(.system(size: 9, weight: .bold))
          .foregroundStyle(.secondary)
          .frame(width: 20, height: 24)
          .contentShape(Circle())
      }
      .buttonStyle(.plain)
    }
  }
}
