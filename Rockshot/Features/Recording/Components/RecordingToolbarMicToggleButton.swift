//
//  RecordingToolbarMicToggleButton.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on AVFoundation, SwiftUI, RecordingToolbarState, PreRecordMicMonitor, and RecordingMicrophoneDeviceProvider.
 * [OUTPUT]: Exports ToolbarMicToggleButton with ~15Hz live emerald voice level meter and zero-alert permission fallback handling.
 * [POS]: Pre-record microphone quick control inside Features/Recording/Components; visualizes live input RMS before recording begins.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AVFoundation
import SwiftUI

struct ToolbarMicToggleButton: View {
  @ObservedObject var state: RecordingToolbarState
  @ObservedObject var monitor: PreRecordMicMonitor
  @State private var isHovered = false
  @State private var showPopover = false
  @State private var cachedDevices: [RecordingMicrophoneDevice] = []

  private let emeraldColor = Color(red: 0.14, green: 0.80, blue: 0.44)
  private let amberColor = Color(red: 0.96, green: 0.62, blue: 0.09)

  private var isGIFMode: Bool { state.outputMode == .gif }

  private var isEffectivelyActive: Bool {
    !isGIFMode && state.captureMicrophone
  }

  private var hasFallbackWarning: Bool {
    isEffectivelyActive && state.micFallbackReason != nil
  }

  private var systemName: String {
    if isGIFMode || !state.captureMicrophone {
      return "mic.slash"
    }
    if hasFallbackWarning {
      return "mic.badge.xmark"
    }
    return "mic.fill"
  }

  private var activeTint: Color {
    if hasFallbackWarning {
      return amberColor
    }
    return monitor.normalizedLevel > 0.05 ? emeraldColor : .accentColor
  }

  private var tooltipText: String {
    if isGIFMode { return L10n.RecordingToolbar.gifNoAudioHint }
    if let fallback = state.micFallbackReason, state.captureMicrophone {
      return fallback.bannerText
    }
    if state.captureMicrophone, monitor.isMonitoring {
      return "\(L10n.Microphone.on) · \(L10n.RecordingUX.micLiveMeterHint)"
    }
    return state.captureMicrophone ? L10n.Microphone.on : L10n.Microphone.off
  }

  var body: some View {
    Button {
      guard !isGIFMode else { return }
      refreshDevices()
      showPopover.toggle()
    } label: {
      ZStack {
        ToolbarIconButtonLabel(
          systemName: systemName,
          isHovered: !isGIFMode && (isHovered || showPopover),
          isActive: isEffectivelyActive,
          isMutedOrDimmed: isGIFMode || !state.captureMicrophone,
          activeTint: activeTint
        )

        if isEffectivelyActive, !hasFallbackWarning {
          PreRecordMicLevelOverlay(level: CGFloat(monitor.normalizedLevel), color: emeraldColor)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
      }
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .popover(isPresented: $showPopover, arrowEdge: .bottom) {
      micPopoverContent
    }
    .tip(tooltipText)
    .accessibilityLabel(L10n.Microphone.options)
    .accessibilityHint(L10n.Microphone.chooseInput)
  }

  private var micPopoverContent: some View {
    VStack(alignment: .leading, spacing: 6) {
      if let fallback = state.micFallbackReason, state.captureMicrophone {
        Button {
          showPopover = false
          openMicrophoneSettings()
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
              .font(.system(size: 11, weight: .semibold))
              .foregroundColor(amberColor)
            Text(fallback.bannerText)
              .font(.system(size: 11, weight: .medium))
              .foregroundColor(amberColor)
              .fixedSize(horizontal: false, vertical: true)
          }
          .padding(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .background(
            RoundedRectangle(cornerRadius: Radius.controlS, style: .continuous)
              .fill(amberColor.opacity(0.14))
          )
        }
        .buttonStyle(.plain)

        Divider()
      }

      popoverRow(
        title: L10n.Microphone.doNotUse,
        isSelected: !state.captureMicrophone
      ) {
        selectNoMicrophone()
        showPopover = false
      }

      Divider()
      ForEach(cachedDevices) { device in
        popoverRow(
          title: device.displayName,
          isSelected: state.captureMicrophone && state.microphoneDeviceID == device.id
        ) {
          selectMicrophoneDevice(device)
          showPopover = false
        }
      }
    }
    .padding(10)
    .frame(width: 256)
  }

  private func popoverRow(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Text(title)
          .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
          .foregroundColor(isSelected ? .accentColor : .primary)
          .lineLimit(1)
        Spacer()
        if isSelected {
          Image(systemName: "checkmark")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(.accentColor)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .background(
        RoundedRectangle(cornerRadius: Radius.controlS, style: .continuous)
          .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func refreshDevices() {
    cachedDevices = RecordingMicrophoneDeviceProvider.availableDevices(
      selectedDeviceID: state.microphoneDeviceID
    )
    .filter { !$0.isUnavailable }
  }

  private func selectNoMicrophone() {
    state.captureMicrophone = false
    state.micFallbackReason = nil
    state.preRecordMicMonitor.stop()
    UserDefaults.standard.set(false, forKey: PreferencesKeys.recordingCaptureMicrophone)
  }

  private func selectMicrophoneDevice(_ device: RecordingMicrophoneDevice) {
    state.microphoneDeviceID = device.id
    state.captureMicrophone = true
    UserDefaults.standard.set(device.id, forKey: PreferencesKeys.recordingMicrophoneDeviceID)
    UserDefaults.standard.set(true, forKey: PreferencesKeys.recordingCaptureMicrophone)
    Task { @MainActor in
      await state.evaluatePreRecordMicrophone(isPreRecordMode: true)
    }
  }

  private func openMicrophoneSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
      NSWorkspace.shared.open(url)
    }
  }
}

/// Renders a sleek live emerald voice bounce bar + reactive perimeter ring inside the 32x32 mic button.
private struct PreRecordMicLevelOverlay: View {
  let level: CGFloat
  let color: Color

  private var clampedLevel: CGFloat {
    min(1.0, max(0.0, level))
  }

  var body: some View {
    ZStack(alignment: .bottom) {
      // Rising translucent voice fill inside button bounds
      ToolbarConstants.buttonShape
        .fill(color.opacity(clampedLevel > 0.02 ? 0.20 : 0.0))
        .mask(alignment: .bottom) {
          Rectangle()
            .frame(
              width: ToolbarConstants.iconButtonSize,
              height: ToolbarConstants.iconButtonSize * (0.12 + clampedLevel * 0.88)
            )
        }

      // Live emerald perimeter ring proportional to input RMS
      ToolbarConstants.buttonShape
        .strokeBorder(
          color.opacity(clampedLevel > 0.02 ? (0.35 + clampedLevel * 0.65) : 0.0),
          lineWidth: 1.5
        )

      // Crisp bottom voice level meter bar (always visible at a tiny resting baseline so users know live check is armed)
      Capsule(style: .continuous)
        .fill(color.opacity(clampedLevel > 0.02 ? 0.95 : 0.40))
        .frame(
          width: max(5, 6 + clampedLevel * 16),
          height: 2.5
        )
        .padding(.bottom, 2.5)
    }
    .frame(
      width: ToolbarConstants.iconButtonSize,
      height: ToolbarConstants.iconButtonSize
    )
    .animation(.linear(duration: 0.065), value: clampedLevel)
  }
}
