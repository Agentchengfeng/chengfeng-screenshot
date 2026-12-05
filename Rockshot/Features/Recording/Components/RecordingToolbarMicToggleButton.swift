//
//  ToolbarMicToggleButton.swift
//  Rockshot
//
//  Microphone input popover control for the recording toolbar (avoids AppKit Menu rendering dropouts).
//

import AVFoundation
import SwiftUI

struct ToolbarMicToggleButton: View {
  @ObservedObject var state: RecordingToolbarState
  @State private var isHovered = false
  @State private var showPopover = false
  @State private var showPermissionDeniedAlert = false
  @State private var cachedDevices: [RecordingMicrophoneDevice] = []

  private var isGIFMode: Bool { state.outputMode == .gif }

  private var isEffectivelyActive: Bool {
    !isGIFMode && state.captureMicrophone
  }

  private var systemName: String {
    isEffectivelyActive ? "mic.fill" : "mic.slash"
  }

  private var tooltipText: String {
    if isGIFMode { return L10n.RecordingToolbar.gifNoAudioHint }
    return state.captureMicrophone ? L10n.Microphone.on : L10n.Microphone.off
  }

  var body: some View {
    Button {
      guard !isGIFMode else { return }
      refreshDevices()
      showPopover.toggle()
    } label: {
      ToolbarIconButtonLabel(
        systemName: systemName,
        isHovered: !isGIFMode && (isHovered || showPopover),
        isActive: isEffectivelyActive,
        isMutedOrDimmed: isGIFMode || !state.captureMicrophone
      )
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .popover(isPresented: $showPopover, arrowEdge: .bottom) {
      micPopoverContent
    }
    .tip(tooltipText)
    .accessibilityLabel(L10n.Microphone.options)
    .accessibilityHint(L10n.Microphone.chooseInput)
    .alert(L10n.Microphone.accessRequiredTitle, isPresented: $showPermissionDeniedAlert) {
      Button(L10n.Common.openSystemSettings) {
        openMicrophoneSettings()
      }
      Button(L10n.Common.cancel, role: .cancel) {}
    } message: {
      Text(L10n.Microphone.preferencesMessage)
    }
  }

  private var micPopoverContent: some View {
    VStack(alignment: .leading, spacing: 6) {
      popoverRow(
        title: L10n.Microphone.doNotUse,
        isSelected: !state.captureMicrophone
      ) {
        selectNoMicrophone()
        showPopover = false
      }

      if !cachedDevices.isEmpty {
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
    }
    .padding(10)
    .frame(width: 240)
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
  }

  private func selectMicrophoneDevice(_ device: RecordingMicrophoneDevice) {
    let status = AVCaptureDevice.authorizationStatus(for: .audio)

    switch status {
    case .notDetermined:
      Task {
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        await MainActor.run {
          if granted {
            enableMicrophone(device)
          } else {
            showPermissionDeniedAlert = true
          }
        }
      }
    case .authorized:
      enableMicrophone(device)
    case .denied, .restricted:
      showPermissionDeniedAlert = true
    @unknown default:
      enableMicrophone(device)
    }
  }

  private func enableMicrophone(_ device: RecordingMicrophoneDevice) {
    state.microphoneDeviceID = device.id
    state.captureMicrophone = true
    UserDefaults.standard.set(device.id, forKey: PreferencesKeys.recordingMicrophoneDeviceID)
  }

  private func openMicrophoneSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
      NSWorkspace.shared.open(url)
    }
  }
}
