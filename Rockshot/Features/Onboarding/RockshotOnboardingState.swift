//
//  RockshotOnboardingState.swift
//  Rockshot
//
//  [INPUT]: SystemScreenshotShortcutManager（第 3 步读写真实系统截图快捷键）；RockshotMotionPreferences
//  [OUTPUT]: RockshotOnboardingState（引导当前步骤、各步演示阶段、已完成挑战）
//  [POS]: 引导窗口唯一的状态源。第 1、2 步是纯模拟；第 3 步的冲突状态直接取自系统，演示窗勾选会真改系统设置。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine
import SwiftUI

enum MockAnnotateTool: String, CaseIterable, Identifiable {
  case arrow
  case rect
  case counter
  case blur

  var id: String { rawValue }

  var icon: String {
    switch self {
    case .arrow: return "arrow.up.right"
    case .rect: return "rectangle"
    case .counter: return "1.circle.fill"
    case .blur: return "checkerboard.rectangle"
    }
  }

  var label: String {
    switch self {
    case .arrow: return "Arrow"
    case .rect: return "Rectangle"
    case .counter: return "Counter"
    case .blur: return "Blur"
    }
  }
}

struct MockAnnotateItem: Identifiable, Equatable {
  let id = UUID()
  let tool: MockAnnotateTool
  var position: CGPoint
}

enum Step1WorkflowStage: Equatable {
  case readyToCapture
  case selectingArea
  case quickAccessFloating
  case annotateWindowOpen
}

enum Step2WorkflowStage: Equatable {
  case readyToRecord
  case prerecordArea
  case recordingActive
  case videoQuickAccess
  case videoEditorOpen
}

@MainActor
final class RockshotOnboardingState: ObservableObject {
  /// Which way the last step change travelled. Clicking back to an earlier step should slide the
  /// page the other way than advancing, so the motion keeps telling the truth about direction.
  enum NavigationDirection { case forward, backward }

  @Published var currentStep: RockshotOnboardingStep = .meetRockshot
  @Published var completedSteps: Set<RockshotOnboardingStep> = []
  @Published var completedChallenges: Set<RockshotOnboardingChallenge> = []
  private(set) var navigationDirection: NavigationDirection = .forward
  /// How many steps the last change jumped, so a long click-back travels further than an advance.
  private(set) var navigationDistance: Int = 1
  /// True from the moment a step change starts until the mock stage reports its glide landed.
  /// Set outside the animated transaction so AppKit-backed controls on the stage swap for their
  /// stand-ins immediately instead of lingering until the page animation ends.
  @Published var isStageInFlight: Bool = false

  /// 第 3 步读写系统截图快捷键的入口。测试注入假实现，避免改动测试机的系统设置。
  private let systemShortcuts: SystemScreenshotShortcutControlling

  init(
    restoreSavedStep: Bool = true,
    systemShortcuts: SystemScreenshotShortcutControlling = SystemScreenshotShortcutManager.shared
  ) {
    self.systemShortcuts = systemShortcuts
    if restoreSavedStep,
       let savedStepRaw = UserDefaults.standard.string(forKey: PreferencesKeys.onboardingActiveStep),
       let savedStep = RockshotOnboardingStep(rawValue: savedStepRaw) {
      self.currentStep = savedStep
      self.resetStateForStep(savedStep)
    }
  }

  // Step 1: Capture > Quick Access > Annotate Lifecycle State
  @Published var step1Stage: Step1WorkflowStage = .readyToCapture
  @Published var screenFlashOpacity: Double = 0
  @Published var hasAreaSelection: Bool = false
  @Published var selectedTool: MockAnnotateTool? = nil
  @Published var annotationItems: [MockAnnotateItem] = []
  @Published var isSimulatingSelection: Bool = false

  // Step 2: Screen Recording & Video Editor Lifecycle State
  @Published var step2Stage: Step2WorkflowStage = .readyToRecord
  @Published var recordingSeconds: Int = 0
  @Published var isRecordingTimerRunning: Bool = false
  @Published var isPlayingPreview: Bool = false
  @Published var isQuickAccessHovered: Bool = false
  @Published var quickAccessFeedbackText: String? = nil
  @Published var isCardPinned: Bool = false
  private var recordingTimer: Timer? = nil

  // Step 3: Shortcuts & Config Mock State
  @Published var hasConflict: Bool = true
  @Published var hasFullscreenConflict: Bool = true
  @Published var hasAreaConflict: Bool = true
  @Published var hasRecordingConflict: Bool = true
  @Published var isCheckingConflict: Bool = false
  @Published var isConfigGranted: Bool = false
  @Published var diagnosticsOptIn: Bool = true

  var isCurrentStepComplete: Bool {
    let required = currentStep.challenges
    return required.allSatisfy { completedChallenges.contains($0) }
  }

  var canGoBack: Bool {
    currentStep.stepNumber > 1
  }

  var canGoForward: Bool {
    currentStep.stepNumber < RockshotOnboardingStep.allCases.count
  }

  func markCurrentStepVisited() {
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      _ = completedSteps.insert(currentStep)
    }
  }

  func completeChallenge(_ challenge: RockshotOnboardingChallenge, playSound: Bool = true) {
    let wasCompleted = completedChallenges.contains(challenge)
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      completedChallenges.insert(challenge)
      if isCurrentStepComplete {
        completedSteps.insert(currentStep)
      }
    }
    if playSound && !wasCompleted {
      RockshotOnboardingWelcomeAudio.shared.playChallengeComplete()
    }
  }

  func setChallenge(_ challenge: RockshotOnboardingChallenge, completed: Bool) {
    guard completedChallenges.contains(challenge) != completed else { return }
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      if completed {
        completedChallenges.insert(challenge)
        if isCurrentStepComplete { completedSteps.insert(currentStep) }
      } else {
        completedChallenges.remove(challenge)
        completedSteps.remove(currentStep)
      }
    }
  }

  func nextStep() {
    guard let currentIndex = RockshotOnboardingStep.allCases.firstIndex(of: currentStep),
          currentIndex + 1 < RockshotOnboardingStep.allCases.count else { return }
    let next = RockshotOnboardingStep.allCases[currentIndex + 1]
    transition(to: next)
  }

  func previousStep() {
    guard let currentIndex = RockshotOnboardingStep.allCases.firstIndex(of: currentStep),
          currentIndex > 0 else { return }
    let prev = RockshotOnboardingStep.allCases[currentIndex - 1]
    transition(to: prev)
  }

  func transition(to step: RockshotOnboardingStep) {
    guard step != currentStep else { return }
    navigationDirection = step.stepNumber < currentStep.stepNumber ? .backward : .forward
    navigationDistance = abs(step.stepNumber - currentStep.stepNumber)
    if navigationDirection == .forward {
      RockshotOnboardingWelcomeAudio.shared.playStepForward()
    } else {
      RockshotOnboardingWelcomeAudio.shared.playStepBackward()
    }
    // The arriving scene is reset before the page moves and without animation, so it glides in
    // already at rest instead of replaying its own window transitions mid-flight.
    var reset = Transaction()
    reset.disablesAnimations = true
    withTransaction(reset) {
      isStageInFlight = true
      resetStateForStep(step)
    }
    withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
      currentStep = step
    }
    UserDefaults.standard.set(step.rawValue, forKey: PreferencesKeys.onboardingActiveStep)
  }

  private func resetStateForStep(_ step: RockshotOnboardingStep) {
    switch step {
    case .meetRockshot:
      step1Stage = .readyToCapture
      screenFlashOpacity = 0
      hasAreaSelection = false
      selectedTool = nil
      annotationItems = []
    case .quickAccess:
      resetStep2Flow(animated: false)
    case .shortcuts:
      syncShortcutConflictsFromSystem()
    case .permissions:
      break
    }
  }

  // MARK: - Interactive Simulation Actions

  func simulateAreaCapture() {
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      step1Stage = .selectingArea
      hasAreaSelection = true
      completeChallenge(.selectArea)
    }
  }

  func completeCaptureToQuickAccess() {
    RockshotOnboardingWelcomeAudio.shared.playShutterSnap()
    withAnimation(.easeOut(duration: 0.12)) {
      screenFlashOpacity = 0.65
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
      withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
        self?.screenFlashOpacity = 0
        self?.step1Stage = .quickAccessFloating
        self?.completeChallenge(.captureToQuickAccess, playSound: false)
      }
    }
  }

  func openAnnotateFromQuickAccess() {
    withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
      step1Stage = .annotateWindowOpen
      completeChallenge(.openAnnotateWindow)
    }
  }

  func resetStep1Flow() {
    withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
      step1Stage = .readyToCapture
      hasAreaSelection = false
      selectedTool = nil
      annotationItems = []
    }
  }

  func selectAnnotationTool(_ tool: MockAnnotateTool) {
    let hadChallenge = completedChallenges.contains(.addAnnotation)
    withAnimation(RockshotMotionPreferences.shared.spec(.hover).animation) {
      selectedTool = tool
      if !annotationItems.contains(where: { $0.tool == tool }) {
        let defaultPosition: CGPoint
        switch tool {
        case .arrow: defaultPosition = CGPoint(x: 220, y: 150)
        case .rect: defaultPosition = CGPoint(x: 140, y: 110)
        case .counter: defaultPosition = CGPoint(x: 80, y: 80)
        case .blur: defaultPosition = CGPoint(x: 180, y: 200)
        }
        annotationItems.append(MockAnnotateItem(tool: tool, position: defaultPosition))
      }
      completeChallenge(.addAnnotation)
    }
    if hadChallenge {
      RockshotOnboardingWelcomeAudio.shared.playButtonTap()
    }
  }

  func simulateQuickAccessAction(_ actionName: String) {
    let hadChallenge = completedChallenges.contains(.triggerQuickAction)
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      quickAccessFeedbackText = actionName
      completeChallenge(.triggerQuickAction)
    }
    if hadChallenge {
      RockshotOnboardingWelcomeAudio.shared.playButtonTap()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
      withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
        self?.quickAccessFeedbackText = nil
      }
    }
  }

  // MARK: - Step 2: Screen Recording Simulation Actions

  func simulateStartPrerecord() {
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      step2Stage = .prerecordArea
      completeChallenge(.selectRecordArea)
    }
  }

  func simulateStartRecording() {
    RockshotOnboardingWelcomeAudio.shared.playButtonTap()
    recordingTimer?.invalidate()
    recordingTimer = nil
    recordingSeconds = 0
    isRecordingTimerRunning = true

    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      step2Stage = .recordingActive
    }

    recordingTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self else { return }
        if self.recordingSeconds < 3 {
          self.recordingSeconds += 1
        }
        if self.recordingSeconds >= 3 {
          self.recordingTimer?.invalidate()
          self.recordingTimer = nil
          self.simulateFinishRecording()
        }
      }
    }
  }

  func simulateFinishRecording() {
    RockshotOnboardingWelcomeAudio.shared.playShutterSnap()
    recordingTimer?.invalidate()
    recordingTimer = nil
    isRecordingTimerRunning = false

    withAnimation(.easeOut(duration: 0.12)) {
      screenFlashOpacity = 0.65
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
      withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
        self?.screenFlashOpacity = 0
        self?.step2Stage = .videoQuickAccess
        self?.completeChallenge(.recordVideo3s, playSound: false)
      }
    }
  }

  func openVideoEditorFromQuickAccess() {
    withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
      step2Stage = .videoEditorOpen
      completeChallenge(.openVideoEditor)
    }
  }

  func resetStep2Flow(animated: Bool = true) {
    recordingTimer?.invalidate()
    recordingTimer = nil
    isRecordingTimerRunning = false
    recordingSeconds = 0
    isPlayingPreview = false
    isQuickAccessHovered = false
    quickAccessFeedbackText = nil
    isCardPinned = false

    if animated {
      withAnimation(RockshotMotionPreferences.shared.spec(.morph).animation) {
        step2Stage = .readyToRecord
      }
    } else {
      step2Stage = .readyToRecord
    }
  }

  // MARK: - Step 3: Shortcuts & Conflict Resolution
  // 演示窗是真实系统设置的遥控器：勾选变化先写进系统，再按系统真实状态回显。

  /// 演示窗勾选变化：把每一类的期望状态写进系统，然后回读。
  func updateShortcutConflicts(fullscreenConflict: Bool, areaConflict: Bool, recordingConflict: Bool) {
    let real = systemShortcuts.currentConflicts()
    if fullscreenConflict != real.fullscreen { systemShortcuts.setSystemShortcutsEnabled(fullscreenConflict, for: .fullscreen) }
    if areaConflict != real.area { systemShortcuts.setSystemShortcutsEnabled(areaConflict, for: .area) }
    if recordingConflict != real.recording { systemShortcuts.setSystemShortcutsEnabled(recordingConflict, for: .recording) }
    syncShortcutConflictsFromSystem()
  }

  /// 一键解决：真正关掉撞键的系统快捷键。私有接口不可用或仍有冲突时，打开系统设置让用户手动取消勾选。
  func resolveShortcutConflicts() {
    let resolved = systemShortcuts.takeOverConflictingSystemShortcuts()
    syncShortcutConflictsFromSystem()
    if !resolved {
      systemShortcuts.openSystemScreenshotSettings()
    }
  }

  /// 进入第 3 步、app 回到前台、改完快捷键时调用：让演示窗与挑战状态等于系统真实状态。
  func syncShortcutConflictsFromSystem() {
    let real = systemShortcuts.currentConflicts()
    withAnimation(RockshotMotionPreferences.shared.spec(.settle).animation) {
      hasFullscreenConflict = real.fullscreen
      hasAreaConflict = real.area
      hasRecordingConflict = real.recording
      hasConflict = real.any
      if !hasConflict {
        completeChallenge(.checkShortcuts)
      } else {
        completedChallenges.remove(.checkShortcuts)
        completedSteps.remove(.shortcuts)
      }
    }
  }
}
