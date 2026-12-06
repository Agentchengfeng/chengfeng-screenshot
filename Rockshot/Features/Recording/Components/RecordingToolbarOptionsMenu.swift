//
//  ToolbarOptionsMenu.swift
//  Rockshot
//
//  Options text button with popover for recording toolbar settings
//  Styled to match Apple's native macOS recording toolbar ("Options▾")
//

import SwiftUI

struct ToolbarOptionsMenu: View {
  @ObservedObject var state: RecordingToolbarState

  @State private var isHovered = false
  @State private var showPopover = false

  var body: some View {
    Button {
      showPopover.toggle()
    } label: {
      HStack(spacing: 2) {
        Text(L10n.RecordingToolbar.options)
          .font(.system(size: 13, weight: .regular))
        Image(systemName: "chevron.down")
          .font(.system(size: 8, weight: .semibold))
      }
      .foregroundColor(.primary)
      .padding(.horizontal, 10)
      .padding(.vertical, 6)
      .background {
        if showPopover {
          ToolbarConstants.textButtonShape
            .fill(Color.primary.opacity(0.10))
        }
      }
      .controlHoverFill(ToolbarConstants.textButtonShape, isVisible: isHovered && !showPopover)
      .contentShape(ToolbarConstants.textButtonShape)
      .animation(ToolbarConstants.hoverAnimation, value: isHovered)
      .animation(ToolbarConstants.hoverAnimation, value: showPopover)
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .popover(isPresented: $showPopover, arrowEdge: .bottom) {
      ToolbarOptionsPopoverContent(state: state)
    }
    .tip(L10n.RecordingToolbar.settingsTitle)
    .accessibilityLabel(L10n.RecordingToolbar.recordingOptionsAccessibility)
    .accessibilityHint(L10n.RecordingToolbar.recordingOptionsHint)
  }
}

// MARK: - Popover Content

private struct ToolbarOptionsPopoverContent: View {
  @ObservedObject var state: RecordingToolbarState

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      // Header
      HStack {
        Image(systemName: "gearshape")
          .foregroundColor(.secondary)
        Text(L10n.RecordingToolbar.settingsTitle)
          .font(.system(size: 12, weight: .semibold))
        Spacer()
      }

      Divider()

      if state.outputMode == .gif {
        // GIF Quality Section
        SettingsSection(title: L10n.RecordingToolbar.gifQualitySection, icon: "slider.horizontal.3") {
          LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)],
            alignment: .leading,
            spacing: 6
          ) {
            ForEach(GIFQualityPreset.allCases) { preset in
              OptionPill(
                title: preset.displayName,
                isSelected: state.selectedGIFQuality == preset,
                fillsWidth: true
              ) {
                state.selectedGIFQuality = preset
                UserDefaults.standard.set(preset.rawValue, forKey: PreferencesKeys.recordingGIFQuality)
              }
            }
          }

          Text(state.selectedGIFQuality.specSummary)
            .font(.system(size: 10.5))
            .foregroundColor(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 2)
        }
      } else {
        // Format Section
        SettingsSection(title: L10n.RecordingToolbar.formatSection, icon: "film") {
          HStack(spacing: 6) {
            ForEach(VideoFormat.allCases, id: \.self) { format in
              OptionPill(
                title: format.displayName,
                isSelected: state.selectedFormat == format
              ) {
                state.selectedFormat = format
              }
            }
          }
        }

        // Max Resolution Section
        SettingsSection(
          title: L10n.RecordingToolbar.maxResolutionSection,
          icon: "arrow.down.right.and.arrow.up.left"
        ) {
          Picker("", selection: $state.selectedMaxResolution) {
            ForEach(RecordingMaxResolution.allCases, id: \.self) { resolution in
              Text(resolution.displayName).tag(resolution)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
        }

        // Quality Section
        SettingsSection(title: L10n.RecordingToolbar.qualitySection, icon: "slider.horizontal.3") {
          HStack(spacing: 6) {
            ForEach(VideoQuality.allCases, id: \.self) { quality in
              OptionPill(
                title: quality.displayName,
                isSelected: state.selectedQuality == quality
              ) {
                state.selectedQuality = quality
              }
            }
          }
        }
      }

      Divider()

      // Overlays Section
      SettingsSection(title: L10n.RecordingToolbar.overlaysSection, icon: "square.stack.3d.up") {
        RightAlignedToggleRow(
          title: L10n.RecordingToolbar.showCursor,
          isOn: Binding(
            get: { state.showCursor },
            set: { newValue in
              state.showCursor = newValue
              UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingShowCursor)
            }
          )
        )

        if state.outputMode != .gif {
          RightAlignedToggleRow(
            title: L10n.RecordingToolbar.studioRecording,
            isOn: Binding(
              get: { state.studioRecording },
              set: { newValue in
                state.studioRecording = newValue
                UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingStudioMode)
              }
            )
          )
          .tip(L10n.RecordingToolbar.studioRecordingHelp)
        }

        RightAlignedToggleRow(
          title: L10n.RecordingToolbar.highlightClicks,
          isOn: Binding(
            get: { state.highlightClicks },
            set: { newValue in
              state.highlightClicks = newValue
              UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingHighlightClicks)
            }
          )
        )

        RightAlignedToggleRow(
          title: L10n.RecordingToolbar.showKeystrokes,
          isOn: Binding(
            get: { state.showKeystrokes },
            set: { newValue in
              state.showKeystrokes = newValue
              UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingShowKeystrokes)
            }
          )
        )

        RightAlignedToggleRow(
          title: L10n.RecordingToolbar.dimNonSelectedArea,
          isOn: Binding(
            get: { state.dimNonSelectedArea },
            set: { newValue in
              state.dimNonSelectedArea = newValue
              UserDefaults.standard.set(newValue, forKey: PreferencesKeys.recordingDimNonSelectedArea)
            }
          )
        )
      }

      if state.outputMode != .gif {
        Divider()

        SettingsSection(title: L10n.RecordingToolbar.smartPrepSection, icon: "viewfinder") {
          RightAlignedToggleRow(
            title: L10n.RecordingToolbar.autoZoom,
            isOn: Binding(
              get: { state.autoZoomEnabled },
              set: { newValue in
                state.autoZoomEnabled = newValue
                VideoEditorAutoPreparationPreferences.setAutoZoomEnabled(newValue)
              }
            )
          )

          RightAlignedToggleRow(
            title: L10n.RecordingToolbar.autoCaptions,
            isOn: Binding(
              get: { state.autoCaptionsEnabled },
              set: { newValue in
                state.autoCaptionsEnabled = newValue
                VideoEditorAutoPreparationPreferences.setAutoCaptionsEnabled(newValue)
              }
            )
          )
        }
      }
    }
    .padding(12)
    .frame(width: 280)
  }
}

// MARK: - Settings Section

private struct SettingsSection<Content: View>: View {
  let title: String
  let icon: String
  @ViewBuilder let content: () -> Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: icon)
          .font(.system(size: 10))
          .foregroundColor(.secondary)
        Text(title)
          .font(.system(size: 11, weight: .medium))
          .foregroundColor(.secondary)
      }
      content()
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct RightAlignedToggleRow: View {
  let title: String
  let isOn: Binding<Bool>

  var body: some View {
    HStack(spacing: 8) {
      Text(title)
        .font(.system(size: 11))
      Spacer()
      Toggle("", isOn: isOn)
        .labelsHidden()
        .toggleStyle(.switch)
        .controlSize(.small)
    }
    .frame(maxWidth: .infinity)
  }
}

// MARK: - Option Pill

private struct OptionPill: View {
  let title: String
  let isSelected: Bool
  var fillsWidth = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Text(title)
        .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
        // The surface carries the accent tint when selected, so the label is resolved against
        // that tint rather than against the app appearance — and never tinted itself, which
        // would put accent-coloured text on accent glass.
        .foregroundColor(isSelected ? LiquidGlassTokens.inkOnAccent : .primary)
        .lineLimit(1)
        .frame(maxWidth: fillsWidth ? .infinity : nil)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .liquidGlassControl(
          isActive: isSelected,
          in: Capsule(style: .continuous)
        )
    }
    .buttonStyle(.plain)
  }
}

#Preview {
  ToolbarOptionsMenu(state: RecordingToolbarState())
    .padding()
    .background(.ultraThinMaterial)
    .clipShape(Radius.rect(Radius.card))
}

#Preview("Popover Content") {
  ToolbarOptionsPopoverContent(state: RecordingToolbarState())
    .background(Color(NSColor.windowBackgroundColor))
}
