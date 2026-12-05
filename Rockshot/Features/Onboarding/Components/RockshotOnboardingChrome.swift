//
//  RockshotOnboardingChrome.swift
//  Rockshot
//
//  Header brand mark, language selector, close button, and footer escape affordance.
//

import AppKit
import SwiftUI

// MARK: - Section Label

/// A quiet label above a block of content.
///
/// This used to force `text.uppercased()` with 1.3pt tracking. Two problems: the string is
/// localized into ten other scripts where capitalization does not exist, and the tracked-caps
/// treatment is a magazine convention that onboarding applies to everything, which makes it
/// decoration rather than hierarchy. Sentence case at the token tracking keeps the label a label.
struct RockshotOnboardingOverline: View {
  var text: String
  var tint: Color = RockshotGlassInk.muted
  /// Draw a short hairline before the text, for labels that sit inside a card.
  var rule: Bool = false

  init(_ text: String, tint: Color = RockshotGlassInk.muted, rule: Bool = false) {
    self.text = text
    self.tint = tint
    self.rule = rule
  }

  var body: some View {
    HStack(spacing: RockshotSpace.md) {
      if rule {
        Rectangle()
          .fill(tint.opacity(0.55))
          .frame(width: 12, height: 0.5)
      }

      Text(text)
        .font(.system(size: RockshotOnboardingType.sectionLabel, weight: .semibold))
        .tracking(RockshotOnboardingType.sectionTracking)
        .foregroundStyle(tint)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(text)
  }
}

// MARK: - Close Button

struct RockshotOnboardingCloseButton: View {
  var action: () -> Void

  @State private var isHovered = false

  /// The header is a toolbar, so its icon button takes the squircle ramp like every other
  /// 28pt icon button in the app — the circle family is reserved for chrome over user content.
  private var shape: RoundedRectangle {
    Radius.controlRect(forHeight: 28)
  }

  var body: some View {
    Button {
      RockshotOnboardingWelcomeAudio.shared.playButtonTap()
      action()
    } label: {
      Image(systemName: "xmark")
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(isHovered ? RockshotGlassInk.primary : RockshotGlassInk.muted)
        .frame(width: 28, height: 28)
        .background(
          shape
            .fill(isHovered ? RockshotGlassInk.fillHover : RockshotGlassInk.fillRaised)
            .overlay(
              shape.strokeBorder(
                isHovered ? RockshotGlassInk.hairlineStrong : RockshotGlassInk.hairline,
                lineWidth: RockshotSurfaceGlass.specularLineWidth
              )
            )
        )
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) {
        isHovered = hovering
      }
    }
    .accessibilityLabel(L10n.Onboarding.chromeCloseAccessibility)
  }
}

// MARK: - Language Picker Pill

struct RockshotOnboardingLanguagePicker: View {
  @EnvironmentObject private var onboardingLocalization: OnboardingLocalizationController

  @State private var isHovered = false

  var body: some View {
    Menu {
      Button {
        RockshotOnboardingWelcomeAudio.shared.playButtonTap()
        onboardingLocalization.selectLanguage("")
      } label: {
        HStack {
          Text(L10n.Onboarding.chromeLanguageAutoSystem)
          if onboardingLocalization.selectedLanguageIdentifier.isEmpty {
            Image(systemName: "checkmark")
          }
        }
      }

      Divider()

      ForEach(onboardingLocalization.availableOptions) { option in
        Button {
          RockshotOnboardingWelcomeAudio.shared.playButtonTap()
          onboardingLocalization.selectLanguage(option.identifier)
        } label: {
          HStack {
            Text(option.displayName)
            if onboardingLocalization.selectedLanguageIdentifier == option.identifier {
              Image(systemName: "checkmark")
            }
          }
        }
      }
    } label: {
      HStack(spacing: RockshotSpace.sm) {
        Image(systemName: "globe")
          .font(.system(size: 11, weight: .medium))
          .foregroundStyle(RockshotGlassInk.muted)

        Text(currentLanguageLabel)
          .font(.system(size: RockshotOnboardingType.caption, weight: .medium))
          .foregroundStyle(RockshotGlassInk.body)

        Image(systemName: "chevron.down")
          .font(.system(size: 8, weight: .semibold))
          .foregroundStyle(RockshotGlassInk.muted)
      }
      .padding(.horizontal, RockshotSpace.lg)
      .frame(height: 28)
      .background(
        Capsule(style: .continuous)
          .fill(isHovered ? RockshotGlassInk.fillHover : RockshotGlassInk.fillRaised)
          .overlay(
            Capsule(style: .continuous)
              .strokeBorder(
                isHovered ? RockshotGlassInk.hairlineStrong : RockshotGlassInk.hairline,
                lineWidth: RockshotSurfaceGlass.specularLineWidth
              )
          )
      )
      .contentShape(Capsule(style: .continuous))
    }
    .menuStyle(.borderlessButton)
    .fixedSize()
    .onHover { hovering in
      withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) {
        isHovered = hovering
      }
    }
    .accessibilityLabel(L10n.Onboarding.chromeLanguageLabel)
  }

  private var currentLanguageLabel: String {
    if onboardingLocalization.selectedLanguageIdentifier.isEmpty {
      return onboardingLocalization.systemResolvedOption?.displayName ?? L10n.Onboarding.chromeLanguageAuto
    }
    return onboardingLocalization.availableOptions
      .first(where: { $0.identifier == onboardingLocalization.selectedLanguageIdentifier })?.displayName ?? L10n
      .Onboarding.chromeLanguageLabel
  }
}

// MARK: - Escape Hint

struct RockshotOnboardingEscapeHint: View {
  var text: String

  var body: some View {
    HStack(spacing: RockshotSpace.md) {
      RockshotKeycapChip(label: "esc")
      // "Close" ↔ "Go back" swaps inside a step transition. Each string is its own view so the
      // swap is a layer-opacity cross-fade; interpolating one Text in place re-rasterizes it on
      // the CPU every frame and stalls the main thread on each redraw.
      ZStack(alignment: .leading) {
        Text(text)
          .font(.system(size: RockshotOnboardingType.caption))
          .foregroundStyle(RockshotGlassInk.muted)
          .id(text)
          .transition(.opacity)
      }
    }
  }
}
