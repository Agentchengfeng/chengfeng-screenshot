//
//  RockshotOnboardingInstructionPanel.swift
//  Rockshot
//
//  [INPUT]: RockshotOnboardingState（当前步骤、挑战与点击触发）；RockshotOnboardingShortcutsCard（第 3 步）
//  [OUTPUT]: RockshotOnboardingInstructionPanel
//  [POS]: 引导左栏：标题、可点击演练挑战清单、示例提示、小贴士。第 3 步额外嵌入快捷键卡片。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

struct RockshotOnboardingInstructionPanel: View {
  @ObservedObject var state: RockshotOnboardingState
  /// Allows pre-warming the panel behind the Welcome screen and firing its staggered entrance
  /// at the exact moment the Welcome aurora glides aside to reveal the left column.
  var isRevealed: Bool = true

  /// Drives the entrance. The root view re-identifies the panel per step, so this returns to
  /// false and the page arrives in a short stagger every time the step changes.
  @State private var hasAppeared = false

  /// Checklist rows follow the headline, so their beats start after it. The prompt and the tip
  /// continue the same count, which is why they are indexed off the row count rather than hard-coded.
  private var checklistOffset: Int {
    1
  }

  private var trailingIndex: Int {
    checklistOffset + state.currentStep.challenges.count
  }

  private var activeChallenge: RockshotOnboardingChallenge? {
    state.currentStep.challenges.first { !state.completedChallenges.contains($0) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      headline
        .entrance(0, appeared: hasAppeared)

      challengeChecklist
        .padding(.top, RockshotSpace.hero)

      if state.currentStep == .shortcuts {
        RockshotOnboardingShortcutsCard(onSaved: { state.syncShortcutConflictsFromSystem() })
          .padding(.top, RockshotSpace.huge)
          .entrance(trailingIndex, appeared: hasAppeared)
      }

      if !state.currentStep.examplePrompt.isEmpty {
        promptCard
          .padding(.top, RockshotSpace.huge)
          .entrance(trailingIndex, appeared: hasAppeared)
      }

      if !state.currentStep.tip.isEmpty {
        tip
          .padding(.top, RockshotSpace.xxl)
          .entrance(trailingIndex + 1, appeared: hasAppeared)
      }

      Spacer(minLength: 0)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    .onAppear {
      if isRevealed {
        hasAppeared = true
      }
    }
    .onChange(of: isRevealed) { revealed in
      if revealed {
        hasAppeared = true
      }
    }
  }

  // MARK: - Headline

  private var headline: some View {
    VStack(alignment: .leading, spacing: RockshotSpace.xl) {
      RockshotOnboardingOverline(
        L10n.Onboarding.stepIndicator(state.currentStep.stepNumber, RockshotOnboardingStep.allCases.count)
      )

      Text(state.currentStep.title)
        .font(.system(size: RockshotOnboardingType.display, weight: .bold))
        .tracking(RockshotOnboardingType.displayTracking)
        .foregroundStyle(RockshotGlassInk.primary)
        .fixedSize(horizontal: false, vertical: true)

      Text(state.currentStep.subtitle)
        .font(.system(size: RockshotOnboardingType.lede))
        .foregroundStyle(RockshotGlassInk.body)
        .lineSpacing(7)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  // MARK: - Checklist

  private var challengeChecklist: some View {
    let isInteractiveStep = state.currentStep != .permissions
    return VStack(alignment: .leading, spacing: RockshotSpace.md) {
      ForEach(Array(state.currentStep.challenges.enumerated()), id: \.element) { index, challenge in
        ChallengeRow(
          challenge: challenge,
          isDone: state.completedChallenges.contains(challenge),
          isActive: activeChallenge == challenge,
          onActivate: isInteractiveStep ? { state.triggerChallenge(challenge) } : nil
        )
        .entrance(checklistOffset + index, appeared: hasAppeared)
      }
    }
    .animation(RockshotMotionPreferences.shared.spec(.settle).animation, value: state.completedChallenges)
  }

  // MARK: - Prompt Card

  private var promptText: String {
    if state.currentStep == .meetRockshot {
      switch state.step1Stage {
      case .readyToCapture:
        return L10n.Onboarding.stepCapturePromptReady
      case .selectingArea:
        return L10n.Onboarding.stepCapturePromptSelecting
      case .quickAccessFloating:
        return L10n.Onboarding.stepCapturePromptFloating
      case .annotateWindowOpen:
        return L10n.Onboarding.stepCapturePromptOpen
      }
    } else if state.currentStep == .quickAccess {
      switch state.step2Stage {
      case .readyToRecord:
        return L10n.Onboarding.stepRecordingPromptReady
      case .prerecordArea:
        return L10n.Onboarding.stepRecordingPromptFramed
      case .recordingActive:
        return L10n.Onboarding.stepRecordingPromptActive(state.recordingSeconds)
      case .videoQuickAccess:
        return L10n.Onboarding.stepRecordingPromptFloating
      case .videoEditorOpen:
        return L10n.Onboarding.stepRecordingPromptOpen
      }
    } else if state.currentStep == .shortcuts {
      if state.hasConflict {
        return L10n.Onboarding.stepShortcutsPromptConflicts
      } else {
        return L10n.Onboarding.stepShortcutsPromptResolved
      }
    }
    return state.currentStep.examplePrompt
  }

  /// The card that tells the user what the demo on the right is waiting for. It is a button
  /// because it *does* the thing: on every step except permissions, tapping it advances the
  /// simulation to the next stage, which is a faster way to discover the demo than reading about it.
  private var promptCard: some View {
    Button {
      triggerNextStage()
    } label: {
      VStack(alignment: .leading, spacing: RockshotSpace.lg) {
        RockshotOnboardingOverline(
          state.currentStep == .shortcuts ? L10n.RockshotSetup.takeoverOverline : L10n.Onboarding.demoOverline,
          tint: RockshotGlassInk.muted
        )

        Text(promptText)
          .font(.system(size: RockshotOnboardingType.lede - 0.5).italic())
          .foregroundStyle(RockshotGlassInk.primary.opacity(0.94))
          .multilineTextAlignment(.leading)
          .lineSpacing(4)
          .fixedSize(horizontal: false, vertical: true)
      }
      .padding(.horizontal, RockshotSpace.xxl + RockshotSpace.xs)
      .padding(.vertical, RockshotSpace.xxl)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(cardShape.fill(RockshotGlassInk.fillQuiet))
      .overlay(cardShape.strokeBorder(RockshotGlassInk.hairline, lineWidth: RockshotSurfaceGlass.specularLineWidth))
      .contentShape(cardShape)
    }
    .buttonStyle(RockshotPromptCardButtonStyle())
    .tip(L10n.Onboarding.demoTooltip)
  }

  private var cardShape: RoundedRectangle {
    Radius.rect(RockshotRadius.card)
  }

  private func triggerNextStage() {
    state.advanceInteractiveDemoStage()
  }

  // MARK: - Tip

  private var tip: some View {
    HStack(alignment: .top, spacing: RockshotSpace.lg) {
      Image(systemName: "info.circle")
        .font(.system(size: 12))
        .foregroundStyle(RockshotGlassInk.faint)
        .accessibilityHidden(true)

      Text(state.currentStep.tip)
        .font(.system(size: RockshotOnboardingType.caption))
        .foregroundStyle(RockshotGlassInk.muted)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

// MARK: - Challenge Row

private struct ChallengeRow: View {
  var challenge: RockshotOnboardingChallenge
  var isDone: Bool
  var isActive: Bool
  var onActivate: (() -> Void)? = nil

  var body: some View {
    if let onActivate {
      Button(action: onActivate) {
        rowContent
          .padding(.horizontal, RockshotSpace.lg)
          .padding(.vertical, RockshotSpace.md)
          .contentShape(Radius.rect(Radius.controlM))
      }
      .buttonStyle(ChallengeRowButtonStyle(isActive: isActive))
    } else {
      rowContent
        .padding(.vertical, RockshotSpace.xs)
    }
  }

  private var rowContent: some View {
    HStack(alignment: .firstTextBaseline, spacing: RockshotSpace.xl) {
      marker
        .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 5 }

      Text(challenge.label)
        .font(.system(size: RockshotOnboardingType.challenge, weight: isActive ? .semibold : .regular))
        .foregroundStyle(labelInk)
        .multilineTextAlignment(.leading)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)

      Spacer(minLength: RockshotSpace.md)

      if !challenge.keys.isEmpty {
        RockshotKeycapRow(keys: challenge.keys, emphasis: isActive)
          .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 5 }
      }
    }
    .animation(RockshotMotionPreferences.shared.spec(.pop).animation, value: isDone)
  }

  private var labelInk: Color {
    if isActive {
      return RockshotGlassInk.primary
    }
    if isDone {
      return RockshotGlassInk.body
    }
    return RockshotGlassInk.muted
  }

  /// A ring that becomes a filled disc. The check enters at 0.7 rather than 0 — nothing in the
  /// real world appears out of nothing, and a mark growing from a point reads as a pop-up.
  private var marker: some View {
    ZStack {
      Circle()
        .fill(isDone ? Color(red: 0.14, green: 0.34, blue: 1.0) : Color.clear)

      Circle()
        .strokeBorder(
          isDone ? Color.clear : RockshotGlassInk.primary.opacity(isActive ? 0.78 : 0.24),
          lineWidth: isActive ? 1.4 : 1
        )

      if isDone {
        Image(systemName: "checkmark")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundStyle(.white)
          .transition(.scale(scale: 0.7).combined(with: .opacity))
      }
    }
    .frame(width: 18, height: 18)
    .accessibilityHidden(true)
  }
}

private struct ChallengeRowButtonStyle: ButtonStyle {
  var isActive: Bool
  @State private var isHovered = false

  private var shape: RoundedRectangle {
    Radius.rect(Radius.controlM)
  }

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(
        shape
          .fill(backgroundFill(isPressed: configuration.isPressed))
          .overlay(
            shape.strokeBorder(
              borderStroke(isPressed: configuration.isPressed),
              lineWidth: RockshotSurfaceGlass.specularLineWidth
            )
          )
      )
      .scaleEffect(configuration.isPressed ? 0.992 : 1.0)
      .onHover { hovering in
        withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) {
          isHovered = hovering
        }
      }
      .animation(RockshotMotionPreferences.shared.spec(.anticipation).animation, value: configuration.isPressed)
  }

  private func backgroundFill(isPressed: Bool) -> Color {
    if isPressed {
      return RockshotGlassInk.fillHover
    }
    if isHovered {
      return RockshotGlassInk.fillRaised
    }
    if isActive {
      return RockshotGlassInk.fillQuiet.opacity(0.65)
    }
    return .clear
  }

  private func borderStroke(isPressed: Bool) -> Color {
    if isPressed || isHovered {
      return RockshotGlassInk.hairlineStrong
    }
    if isActive {
      return RockshotGlassInk.hairline
    }
    return .clear
  }
}

// MARK: - Prompt Card Style

private struct RockshotPromptCardButtonStyle: ButtonStyle {
  @State private var isHovered = false

  private var cardShape: RoundedRectangle {
    Radius.rect(RockshotRadius.card)
  }

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .overlay(
        cardShape
          .fill(RockshotGlassInk.fillHover.opacity(pressOpacity(configuration.isPressed)))
          .overlay(
            cardShape.strokeBorder(
              RockshotGlassInk.hairlineStrong,
              lineWidth: RockshotSurfaceGlass.specularLineWidth
            )
            .opacity(pressOpacity(configuration.isPressed))
          )
      )
      .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
      .onHover { hovering in
        withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) { isHovered = hovering }
      }
      .animation(RockshotMotionPreferences.shared.spec(.anticipation).animation, value: configuration.isPressed)
  }

  private func pressOpacity(_ isPressed: Bool) -> Double {
    if isPressed {
      return 0.6
    }
    return isHovered ? 1 : 0
  }
}
