//
//  RockshotOnboardingActionBar.swift
//  Rockshot
//
//  Rounded-full capsule Liquid Glass Action Bar with tactile spring button feedback.
//

import SwiftUI

private enum RockshotOnboardingGlassAppearance {
  // Keep the group and its nested controls in one dark material family. The child surface is
  // only materialized on hover, so the resting two-button bar reads like the single Finish bar.
  static let barTint = Color.black.opacity(0.52)
  static let segmentActiveTint = Color.black.opacity(0.54)
}

struct RockshotOnboardingActionBar: View {
  var skipTitle: String?
  var continueTitle: String
  var continueKey: String?
  var isContinueEnabled: Bool = true
  var isBusy: Bool = false
  /// Set once the current step's challenges are all done. The bar does not dance for it — the
  /// Continue side simply gains a ring and a glow, and keeps them until the step changes.
  var isHinted: Bool = false
  var minWidth: CGFloat?
  var onSkip: (() -> Void)?
  var onContinue: () -> Void

  private let barHeight: CGFloat = 40

  var body: some View {
    HStack(spacing: 0) {
      if let skipTitle, let onSkip {
        RockshotOnboardingBarSegment(
          title: skipTitle,
          trailingKey: nil,
          isEnabled: true,
          isBusy: false,
          action: onSkip
        )

        // Etched vertical hairline divider
        Rectangle()
          .fill(
            LinearGradient(
              colors: [
                Color.white.opacity(0.0),
                Color.white.opacity(0.18),
                Color.white.opacity(0.0),
              ],
              startPoint: .top,
              endPoint: .bottom
            )
          )
          .frame(width: RockshotSurfaceGlass.specularLineWidth, height: 18)
          .padding(.horizontal, 2)
      }

      RockshotOnboardingBarSegment(
        title: continueTitle,
        trailingKey: continueKey,
        isEnabled: isContinueEnabled,
        isBusy: isBusy,
        isHinted: isHinted,
        action: onContinue
      )
    }
    .padding(3.5)
    .frame(height: barHeight)
    .frame(minWidth: minWidth)
    // Group only the sibling button surfaces. Keeping the outer shell outside the native glass
    // container makes a two-button bar resolve like the single-button Finish bar.
    .liquidGlassGroup(spacing: 0)
    .liquidGlassSurface(
      shape: Capsule(style: .continuous),
      substrate: RockshotSurfaceGlass.baseDarkness,
      tint: 0.04,
      // Keep onboarding chrome grounded over the colourful mock stage. The native path uses
      // this as the tint channel, while the macOS 13–15 path keeps the same four-layer optical
      // composite used by Ruru instead of collapsing into a solid fill.
      nativeGlassTint: RockshotOnboardingGlassAppearance.barTint
    )
    .clipShape(Capsule(style: .continuous))
    .shadow(color: Color.black.opacity(0.20), radius: 12, y: 5)
    .shadow(color: Color.black.opacity(0.10), radius: 2, y: 1)
    .animation(RockshotMotionPreferences.shared.spec(.settle).animation, value: isContinueEnabled)
  }
}

private struct RockshotOnboardingBarSegment: View {
  var title: String
  var trailingKey: String?
  var isEnabled: Bool = true
  var isBusy: Bool = false
  var isHinted: Bool = false
  var action: () -> Void

  @State private var isHovered = false

  private var showsHint: Bool {
    isHinted && isEnabled && !isBusy
  }

  private var labelInk: Color {
    if !isEnabled {
      return Color.white.opacity(0.30)
    }
    if isHovered || showsHint {
      return RockshotGlassInk.primary
    }
    return RockshotGlassInk.body
  }

  var body: some View {
    Button(action: {
      guard isEnabled, !isBusy else { return }
      action()
    }) {
      HStack(spacing: RockshotSpace.sm) {
        if isBusy {
          ProgressView()
            .controlSize(.small)
            .tint(RockshotGlassInk.primary)
        }

        Text(title)
          // Keep the label metrics stable while the pointer moves. Hover is expressed by the
          // glass plane, hairline and ink tint; changing weight here makes the label re-center.
          .font(.system(size: RockshotOnboardingType.body + 1, weight: .medium))
          .foregroundStyle(labelInk)

        if let trailingKey, !isBusy {
          RockshotKeycapChip(label: trailingKey, emphasis: (isHovered || showsHint) && isEnabled)
            .opacity(isEnabled ? 1.0 : 0.35)
        }
      }
      .padding(.horizontal, RockshotSpace.xl + 1)
      .frame(maxHeight: .infinity)
      .liquidGlassSurface(
        shape: Capsule(style: .continuous),
        // Keep authentic Dark Liquid Glass on all onboarding primary buttons (including
        // "Start Using Rockshot" and ready "Continue"). The group owns the resting surface,
        // while a button materializes its own glass plane on hover.
        isVisible: isHovered && isEnabled && !isBusy,
        substrate: RockshotSurfaceGlass.controlSubstrateHover,
        tint: 0.10,
        // The hotter diagonal hairline is the hover affordance on both paths. Native glass gets
        // it explicitly here because its default refractive edge is intentionally preserved for
        // the rest of the app.
        highlight: .custom(top: 0.24, bottom: 0.08),
        isInteractive: isEnabled && !isBusy,
        nativeGlassTint: RockshotOnboardingGlassAppearance.segmentActiveTint,
        nativeHighlight: .custom(top: 0.24, bottom: 0.08)
      )
      .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(RockshotInteractiveButtonStyle(isEnabled: isEnabled && !isBusy))
    .disabled(!isEnabled || isBusy)
    .onHover { hovering in
      guard isEnabled, !isBusy else {
        isHovered = false
        return
      }
      withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) {
        isHovered = hovering
      }
    }
    .animation(RockshotMotionPreferences.shared.spec(.settle).animation, value: isEnabled)
  }
}

private struct RockshotInteractiveButtonStyle: ButtonStyle {
  var isEnabled: Bool = true

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect((configuration.isPressed && isEnabled) ? 0.96 : 1.0)
      .animation(.spring(response: 0.18, dampingFraction: 0.8), value: configuration.isPressed)
  }
}
