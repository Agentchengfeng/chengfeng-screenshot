//
//  RecordingToolbarCameraToggleButton.swift
//  Rockshot
//
//  Camera input popover control for the recording toolbar (avoids AppKit Menu rendering dropouts).
//

import AVFoundation
import SwiftUI

struct RecordingToolbarCameraToggleButton: View {
  @ObservedObject var state: RecordingToolbarState
  @State private var isHovered = false
  @State private var showPopover = false
  @State private var showPermissionDeniedAlert = false
  @State private var cachedDevices: [RecordingCameraDevice] = []

  private var systemName: String {
    state.captureCamera ? "video.fill" : "video.slash"
  }

  private var tooltipText: String {
    guard state.captureCamera else { return L10n.Camera.off }
    return state.isStudioRecordingActive ? "\(L10n.Camera.on)\n\(L10n.Camera.studioNote)" : L10n.Camera.on
  }

  var body: some View {
    Button {
      refreshDevices()
      showPopover.toggle()
    } label: {
      ToolbarIconButtonLabel(
        systemName: systemName,
        isHovered: isHovered || showPopover,
        isActive: state.captureCamera,
        isMutedOrDimmed: !state.captureCamera
      )
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .popover(isPresented: $showPopover, arrowEdge: .bottom) {
      cameraPopoverContent
    }
    .tip(tooltipText)
    .accessibilityLabel(L10n.Camera.options)
    .accessibilityHint(L10n.Camera.chooseInput)
    .alert(L10n.Camera.accessRequiredTitle, isPresented: $showPermissionDeniedAlert) {
      Button(L10n.Common.openSystemSettings) {
        openCameraSettings()
      }
      Button(L10n.Common.cancel, role: .cancel) {}
    } message: {
      Text(L10n.Camera.preferencesMessage)
    }
  }

  private var cameraPopoverContent: some View {
    VStack(alignment: .leading, spacing: 6) {
      popoverRow(
        title: L10n.Camera.doNotUse,
        isSelected: !state.captureCamera
      ) {
        selectNoCamera()
        showPopover = false
      }

      if !cachedDevices.isEmpty {
        Divider()
        ForEach(cachedDevices) { device in
          popoverRow(
            title: device.displayName,
            isSelected: state.captureCamera && state.cameraDeviceID == device.id
          ) {
            selectCameraDevice(device)
            showPopover = false
          }
        }
      }

      if state.captureCamera {
        Divider()

        HStack(spacing: 8) {
          Text(L10n.Camera.shape)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
          Spacer()
          Picker("", selection: Binding(
            get: { state.cameraShape },
            set: { selectShape($0) }
          )) {
            ForEach(RecordingCameraShape.allCases) { shape in
              Text(shape.displayName).tag(shape)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .frame(width: 118)
        }
        .padding(.horizontal, 6)

        HStack(spacing: 8) {
          Text(L10n.Camera.size)
            .font(.system(size: 11))
            .foregroundColor(.secondary)
          Spacer()
          Picker("", selection: Binding(
            get: { state.cameraSize },
            set: { selectSize($0) }
          )) {
            ForEach(RecordingCameraSize.allCases) { size in
              Text(size.displayName).tag(size)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .frame(width: 118)
        }
        .padding(.horizontal, 6)

        popoverRow(
          title: L10n.Camera.mirrorCamera,
          isSelected: state.cameraMirrored
        ) {
          toggleMirrored()
        }

        if state.isStudioRecordingActive {
          Divider()
          Text(L10n.Camera.studioNote)
            .font(.system(size: 10.5))
            .foregroundColor(.secondary)
            .padding(.horizontal, 6)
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
    cachedDevices = RecordingCameraDeviceProvider.availableDevices(
      selectedDeviceID: state.cameraDeviceID
    )
    .filter { !$0.isUnavailable }
  }

  private func selectNoCamera() {
    state.captureCamera = false
    UserDefaults.standard.set(false, forKey: PreferencesKeys.recordingCaptureCamera)
  }

  private func selectShape(_ shape: RecordingCameraShape) {
    state.cameraShape = shape
    UserDefaults.standard.set(shape.rawValue, forKey: PreferencesKeys.recordingCameraShape)
  }

  private func selectSize(_ size: RecordingCameraSize) {
    state.cameraSize = size
    UserDefaults.standard.set(size.rawValue, forKey: PreferencesKeys.recordingCameraSize)
  }

  private func toggleMirrored() {
    let newMirrored = !state.cameraMirrored
    state.cameraMirrored = newMirrored
    UserDefaults.standard.set(newMirrored, forKey: PreferencesKeys.recordingCameraMirrored)
  }

  private func selectCameraDevice(_ device: RecordingCameraDevice) {
    let status = AVCaptureDevice.authorizationStatus(for: .video)

    switch status {
    case .notDetermined:
      Task {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        await MainActor.run {
          if granted {
            enableCamera(device)
          } else {
            showPermissionDeniedAlert = true
          }
        }
      }
    case .authorized:
      enableCamera(device)
    case .denied, .restricted:
      showPermissionDeniedAlert = true
    @unknown default:
      showPermissionDeniedAlert = true
    }
  }

  private func enableCamera(_ device: RecordingCameraDevice) {
    state.cameraDeviceID = device.id
    state.captureCamera = true
    UserDefaults.standard.set(device.id, forKey: PreferencesKeys.recordingCameraDeviceID)
    UserDefaults.standard.set(true, forKey: PreferencesKeys.recordingCaptureCamera)
  }

  private func openCameraSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
      NSWorkspace.shared.open(url)
    }
  }
}
