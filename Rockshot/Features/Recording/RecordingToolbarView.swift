//
//  RecordingToolbarView.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on SwiftUI, AppKit, RecordingToolbarState, RecordingToolbar* subcontrols, and L10n.RecordingUX.
 * [OUTPUT]: Exports RecordingToolbarView with pre-record capture controls and clickable amber permission/fallback status pill.
 * [POS]: Pre-record UI root hosted by RecordingToolbarWindow; surfaces zero-failure mic/camera fallback pill without modal alerts.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AppKit
import SwiftUI

struct RecordingToolbarView: View {
  @ObservedObject var state: RecordingToolbarState
  let onRecord: () -> Void
  let onCapture: () -> Void
  let onCancel: () -> Void

  var body: some View {
    VStack(spacing: 0) {
      if let micFallback = state.micFallbackReason, state.shouldShowMicFallbackBanner {
        RecordingToolbarAmberStatusPill(
          iconName: "mic.badge.xmark",
          title: micFallback.bannerText,
          action: {
            openPrivacySettings(for: micFallback == .permissionDenied ? "Privacy_Microphone" : "Sound")
          }
        )
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 4)

        Divider()
          .opacity(0.45)
          .padding(.horizontal, 10)
      } else if state.cameraPermissionDenied {
        RecordingToolbarAmberStatusPill(
          iconName: "exclamationmark.triangle.fill",
          title: L10n.RecordingUX.cameraPermissionFallbackBanner,
          action: {
            openPrivacySettings(for: "Privacy_Camera")
          },
          onDismiss: {
            state.cameraPermissionDenied = false
          }
        )
        .padding(.horizontal, 10)
        .padding(.top, 7)
        .padding(.bottom, 4)

        Divider()
          .opacity(0.45)
          .padding(.horizontal, 10)
      }

      HStack(spacing: ToolbarConstants.itemSpacing) {
        // Close button
        ToolbarIconButton(
          systemName: "xmark",
          action: onCancel,
          accessibilityLabel: L10n.RecordingToolbar.cancelRecording
        )

        RecordingToolbarDivider()

        // Capture screenshot of selected region (viewfinder camera — distinct from webcam PiP)
        ToolbarIconButton(
          systemName: "camera.viewfinder",
          action: onCapture,
          accessibilityLabel: L10n.RecordingToolbar.captureScreenshot
        )

        RecordingToolbarDivider()

        // Capture mode toggle (fullscreen display / area / application window)
        ToolbarCaptureAreaToggle(state: state)

        RecordingToolbarDivider()

        // Camera & Audio quick controls
        HStack(spacing: ToolbarConstants.groupSpacing) {
          RecordingToolbarCameraToggleButton(state: state)
          ToolbarMicToggleButton(state: state, monitor: state.preRecordMicMonitor)
          ToolbarSystemAudioToggleButton(state: state)
        }

        RecordingToolbarDivider()

        // Options menu (text button with chevron)
        ToolbarOptionsMenu(state: state)

        // Record button group: [Record <badge>] [▼]
        HStack(spacing: 1) {
          RecordButtonWithBadge(state: state, onRecord: onRecord)

          ToolbarOutputModeDropdown(state: state)
        }
        .fixedSize()
      }
      .padding(.horizontal, ToolbarConstants.horizontalPadding)
      .padding(.vertical, ToolbarConstants.verticalPadding)
      // One effect container for the whole bar: glass is evaluated once, and adjacent lit controls
      // merge optically on macOS 26+.
      .liquidGlassGroup(spacing: ToolbarConstants.itemSpacing)
    }
    .onChange(of: state.outputMode) { _ in
      Task { await state.evaluatePreRecordMicrophone(isPreRecordMode: true) }
    }
    .onChange(of: state.captureMicrophone) { _ in
      Task { await state.evaluatePreRecordMicrophone(isPreRecordMode: true) }
    }
    .onChange(of: state.microphoneDeviceID) { _ in
      Task { await state.evaluatePreRecordMicrophone(isPreRecordMode: true) }
    }
    .accessibilityElement(children: .contain)
    .accessibilityLabel(L10n.RecordingToolbar.toolbarAccessibility)
  }

  private func openPrivacySettings(for anchor: String) {
    let urlString: String
    if anchor == "Sound" {
      urlString = "x-apple.systempreferences:com.apple.Sound-Settings.extension"
    } else {
      urlString = "x-apple.systempreferences:com.apple.preference.security?\(anchor)"
    }
    if let url = URL(string: urlString) {
      NSWorkspace.shared.open(url)
    }
  }
}

struct RecordingToolbarAmberStatusPill: View {
  let iconName: String
  let title: String
  let action: () -> Void
  var onDismiss: (() -> Void)? = nil

  @State private var isHovered = false

  private let amberTint = Color(red: 0.96, green: 0.62, blue: 0.09)

  var body: some View {
    HStack(spacing: 6) {
      Button(action: action) {
        HStack(spacing: 6) {
          Image(systemName: iconName)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(amberTint)

          Text(title)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.primary)
            .lineLimit(1)

          Image(systemName: "arrow.up.forward")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(amberTint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(
          Capsule(style: .continuous)
            .fill(amberTint.opacity(isHovered ? 0.24 : 0.15))
        )
        .overlay(
          Capsule(style: .continuous)
            .strokeBorder(amberTint.opacity(0.45), lineWidth: 0.75)
        )
        .contentShape(Capsule(style: .continuous))
      }
      .buttonStyle(.plain)
      .onHover { isHovered = $0 }

      if let onDismiss {
        Button(action: onDismiss) {
          Image(systemName: "xmark")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(.secondary)
            .frame(width: 18, height: 18)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
      }
    }
  }
}

#Preview {
  RecordingToolbarView(
    state: RecordingToolbarState(),
    onRecord: {},
    onCapture: {},
    onCancel: {}
  )
  .padding()
}
