//
//  ToolbarSystemAudioToggleButton.swift
//  Rockshot
//
//  System audio quick toggle for the recording toolbar.
//

import SwiftUI

struct ToolbarSystemAudioToggleButton: View {
  @ObservedObject var state: RecordingToolbarState
  @State private var isHovered = false

  private let speakerIconSize = ToolbarConstants.iconSize - 1
  private var isGIFMode: Bool { state.outputMode == .gif }
  private var isEffectivelyActive: Bool { !isGIFMode && state.captureAudio }

  private var systemName: String {
    isEffectivelyActive ? "speaker.wave.2.fill" : "speaker.slash"
  }

  private var statusText: String {
    state.captureAudio ? L10n.Common.on : L10n.Common.off
  }

  private var helpText: String {
    if isGIFMode { return L10n.RecordingToolbar.gifNoAudioHint }
    return "\(L10n.RecordingToolbar.systemAudio): \(statusText)"
  }

  var body: some View {
    Button {
      guard !isGIFMode else { return }
      state.captureAudio.toggle()
    } label: {
      ToolbarIconButtonLabel(
        systemName: systemName,
        iconSize: speakerIconSize,
        isHovered: !isGIFMode && isHovered,
        isActive: isEffectivelyActive,
        isMutedOrDimmed: isGIFMode || !state.captureAudio
      )
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .tip(helpText)
    .accessibilityLabel(L10n.RecordingToolbar.systemAudio)
    .accessibilityValue(statusText)
  }
}
