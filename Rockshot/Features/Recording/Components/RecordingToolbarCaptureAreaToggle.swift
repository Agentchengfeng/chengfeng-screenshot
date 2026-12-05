//
//  ToolbarCaptureAreaToggle.swift
//  Rockshot
//
//  Segmented capture mode buttons (fullscreen / area / application window) with stable selection & hover chrome.
//

import SwiftUI

enum RecordingCaptureMode: String {
  case area
  case fullscreen
  case application
}

struct ToolbarCaptureAreaToggle: View {
  @ObservedObject var state: RecordingToolbarState
  @State private var isAreaHovered = false
  @State private var isFullscreenHovered = false
  @State private var isApplicationHovered = false

  private func isSelected(_ mode: RecordingCaptureMode) -> Bool {
    state.captureMode == mode
  }

  var body: some View {
    HStack(spacing: ToolbarConstants.groupSpacing) {
      modeButton(
        mode: .fullscreen,
        systemName: "rectangle.inset.filled",
        tooltip: L10n.RecordingToolbar.fullscreenCapture,
        accessibilityLabel: L10n.RecordingToolbar.fullscreenCapture,
        isHovered: $isFullscreenHovered
      )

      modeButton(
        mode: .area,
        systemName: "rectangle.dashed",
        tooltip: L10n.RecordingToolbar.areaSelection,
        accessibilityLabel: L10n.RecordingToolbar.areaSelectionCapture,
        isHovered: $isAreaHovered
      )

      modeButton(
        mode: .application,
        systemName: "square.on.square",
        tooltip: L10n.PreferencesShortcuts.applicationRecordingTitle,
        accessibilityLabel: L10n.PreferencesShortcuts.applicationRecordingTitle,
        isHovered: $isApplicationHovered
      )
    }
  }

  private func modeButton(
    mode: RecordingCaptureMode,
    systemName: String,
    tooltip: String,
    accessibilityLabel: String,
    isHovered: Binding<Bool>
  ) -> some View {
    let selected = isSelected(mode)
    return Button {
      state.captureMode = mode
      state.onCaptureModeChanged?(mode)
    } label: {
      ToolbarIconButtonLabel(
        systemName: systemName,
        isHovered: isHovered.wrappedValue,
        isActive: selected
      )
    }
    .buttonStyle(.plain)
    .onHover { isHovered.wrappedValue = $0 }
    .tip(tooltip)
    .accessibilityLabel(accessibilityLabel)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
