//
//  ToolbarOutputModeToggle.swift
//  Rockshot
//
//  Small chevron-down dropdown button for switching recording output
//  Designed as part of a button group with the Record button
//

import SwiftUI

/// Small dropdown arrow button that opens output mode selection (Video / GIF)
struct ToolbarOutputModeDropdown: View {
  @ObservedObject var state: RecordingToolbarState

  @State private var isHovered = false
  @State private var showPopover = false

  var body: some View {
    Button {
      showPopover.toggle()
    } label: {
      Image(systemName: "chevron.down")
        .font(.system(size: 9, weight: .bold))
        .foregroundColor(.primary.opacity(0.7))
        .frame(width: 20, height: 30)
        .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .background {
      if showPopover {
        ToolbarConstants.buttonShape
          .fill(Color.primary.opacity(0.10))
      }
    }
    .controlHoverFill(ToolbarConstants.buttonShape, isVisible: isHovered && !showPopover)
    .contentShape(ToolbarConstants.buttonShape)
    .animation(ToolbarConstants.hoverAnimation, value: isHovered)
    .animation(ToolbarConstants.hoverAnimation, value: showPopover)
    .popover(isPresented: $showPopover, arrowEdge: .bottom) {
      OutputModePopoverContent(state: state)
    }
    .tip("\(L10n.RecordingToolbar.outputModeAccessibilityPrefix): \(state.outputMode.displayName)")
    .accessibilityLabel(
      "\(L10n.RecordingToolbar.outputModeAccessibilityPrefix): \(state.outputMode.displayName)"
    )
    .accessibilityHint(L10n.RecordingToolbar.outputModeHint)
  }
}

/// Record button with inline badge showing current output mode (Video/GIF)
struct RecordButtonWithBadge: View {
  @ObservedObject var state: RecordingToolbarState
  let onRecord: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button {
      guard !state.isPreparingToRecord else { return }
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
      onRecord()
    } label: {
      HStack(spacing: 6) {
        Circle()
          .fill(state.outputMode == .gif ? Color.orange : Color(nsColor: .systemRed))
          .frame(width: 8, height: 8)

        Text(L10n.RecordingToolbar.record)
          .font(.system(size: 13, weight: .semibold))

        // Output mode badge
        Text(state.outputMode.displayName)
          .font(.system(size: 9, weight: .bold))
          .foregroundColor(badgeTextColor)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(
            Capsule()
              .fill(badgeBackgroundColor)
          )
      }
      .foregroundColor(.primary.opacity(state.isPreparingToRecord ? 0.65 : 1))
      .padding(.horizontal, 11)
      .padding(.vertical, 6)
      .background(
        ToolbarConstants.textButtonShape
          .fill(Color.primary.opacity(isHovered ? 0.14 : 0.08))
      )
      .contentShape(ToolbarConstants.textButtonShape)
      .animation(ToolbarConstants.hoverAnimation, value: isHovered)
    }
    .buttonStyle(.plain)
    .disabled(state.isPreparingToRecord)
    .onHover { isHovered = $0 }
    .tip(recordButtonTooltip)
    .accessibilityLabel(L10n.RecordingToolbar.startRecordingAs(state.outputMode.displayName))
    .accessibilityHint(L10n.RecordingToolbar.startRecordingHint)
  }

  private var recordButtonTooltip: String {
    if state.outputMode == .gif {
      return "\(L10n.RecordingToolbar.startRecordingAs(state.outputMode.displayName)) · \(state.selectedGIFQuality.displayName)"
    }
    return L10n.RecordingToolbar.startRecordingAs(state.outputMode.displayName)
  }

  private var badgeTextColor: Color {
    state.outputMode == .gif ? .white : .white
  }

  private var badgeBackgroundColor: Color {
    state.outputMode == .gif ? .orange : .accentColor
  }
}

// MARK: - Popover Content

private struct OutputModePopoverContent: View {
  @ObservedObject var state: RecordingToolbarState

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      ForEach(RecordingOutputMode.allCases, id: \.self) { mode in
        OutputModeRow(
          mode: mode,
          isSelected: state.outputMode == mode
        ) {
          state.outputMode = mode
          // Persist selection
          UserDefaults.standard.set(mode.rawValue, forKey: PreferencesKeys.recordingOutputMode)
        }
      }
    }
    .padding(8)
    .frame(width: 160)
  }
}

// MARK: - Output Mode Row

private struct OutputModeRow: View {
  let mode: RecordingOutputMode
  let isSelected: Bool
  let action: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: mode.iconName)
          .font(.system(size: 12))
          .foregroundColor(isSelected ? selectedInk : .secondary)
          .frame(width: 16)

        Text(mode.displayName)
          .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
          .foregroundColor(isSelected ? selectedInk : .primary)

        Spacer()

        if isSelected {
          Image(systemName: "checkmark")
            .font(.system(size: 10, weight: .bold))
            .foregroundColor(selectedInk)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 6)
      .liquidGlassChrome(
        shape: Capsule(style: .continuous),
        isVisible: isHovered || isSelected,
        isActive: isSelected,
        glassTint: isSelected ? .accentColor : nil
      )
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      withAnimation(LiquidGlassTokens.hoverSpring) { isHovered = hovering }
    }
  }

  /// The selected row's surface carries the accent tint, so accent-coloured glyphs would sit on
  /// accent glass and the neutral label would go dark on it in Light theme.
  private var selectedInk: Color { LiquidGlassTokens.inkOnAccent }
}

#Preview {
  HStack(spacing: 1) {
    RecordButtonWithBadge(state: RecordingToolbarState(), onRecord: {})
    ToolbarOutputModeDropdown(state: RecordingToolbarState())
  }
  .padding(10)
  .background(.ultraThinMaterial)
  .clipShape(Radius.rect(Radius.card))
}
