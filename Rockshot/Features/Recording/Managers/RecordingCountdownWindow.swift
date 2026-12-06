//
//  RecordingCountdownWindow.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on AppKit, SwiftUI, CaptureChromeWindowRegistry, LiquidGlass modifiers, and L10n.RecordingUX.
 * [OUTPUT]: Exports RecordingCountdownController and RecordingCountdownModel for skippable 3 · 2 · 1 pre-recording countdown.
 * [POS]: Non-captured (`sharingType = .none` + `.recordingControls`) Liquid Glass HUD presented by RecordingCoordinator before recording starts.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AppKit
import Combine
import SwiftUI

@MainActor
final class RecordingCountdownModel: ObservableObject {
  @Published var totalSeconds: Int = 3
  @Published var remainingSeconds: Int = 3
  @Published var outputMode: RecordingOutputMode = .video
}

@MainActor
final class RecordingCountdownController {
  private let model = RecordingCountdownModel()
  private var panel: NSPanel?
  private var timer: Timer?
  private var localKeyMonitor: Any?
  private var globalKeyMonitor: Any?
  private var onComplete: (@MainActor () -> Void)?
  private var onCancel: (@MainActor () -> Void)?

  var isActive: Bool {
    onComplete != nil
  }

  var windowForTesting: NSPanel? {
    panel
  }

  var remainingSeconds: Int {
    model.remainingSeconds
  }

  /// Starts a skippable countdown centered inside `anchorRect`.
  /// If `seconds <= 0`, `onComplete` fires immediately without showing any HUD.
  func start(
    seconds: Int,
    anchorRect: CGRect,
    outputMode: RecordingOutputMode,
    tickInterval: TimeInterval = 1.0,
    showWindow: Bool = true,
    onComplete: @escaping @MainActor () -> Void,
    onCancel: @escaping @MainActor () -> Void
  ) {
    tearDownCallbacksAndMonitors()

    guard seconds > 0 else {
      onComplete()
      return
    }

    self.onComplete = onComplete
    self.onCancel = onCancel
    model.totalSeconds = seconds
    model.remainingSeconds = seconds
    model.outputMode = outputMode

    if showWindow {
      presentPanel(for: anchorRect)
    }
    installKeyMonitors()

    let countdownTimer = Timer(timeInterval: max(0.01, tickInterval), repeats: true) { [weak self] _ in
      Task { @MainActor [weak self] in
        self?.tick()
      }
    }
    RunLoop.main.add(countdownTimer, forMode: .common)
    timer = countdownTimer
  }

  /// Skips remaining countdown seconds and transitions immediately to recording.
  func skip() {
    guard let completion = onComplete else { return }
    tearDownCallbacksAndMonitors()
    completion()
  }

  /// Cancels the countdown cleanly (e.g. Esc or global stop shortcut).
  func cancel() {
    let cancelHandler = onCancel
    tearDownCallbacksAndMonitors()
    cancelHandler?()
  }

  /// Handles key codes for Space (49), Return (36), Keypad Enter (76), and Escape (53).
  /// Returns `true` if the event was consumed.
  @discardableResult
  func handleKeyCode(_ keyCode: UInt16) -> Bool {
    guard isActive else { return false }
    switch keyCode {
    case 49, 36, 76: // Space, Return, Keypad Enter -> skip immediately to recording
      skip()
      return true
    case 53: // Escape -> cancel cleanly
      cancel()
      return true
    default:
      return false
    }
  }

  // MARK: - Internal Tick & Cleanup

  func tick() {
    guard isActive else { return }
    if model.remainingSeconds > 1 {
      withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
        model.remainingSeconds -= 1
      }
      return
    }

    guard let completion = onComplete else { return }
    tearDownCallbacksAndMonitors()
    completion()
  }

  private func tearDownCallbacksAndMonitors() {
    onComplete = nil
    onCancel = nil
    timer?.invalidate()
    timer = nil
    removeKeyMonitors()
    panel?.orderOut(nil)
  }

  func close() {
    tearDownCallbacksAndMonitors()
    if let panel {
      CaptureChromeWindowRegistry.shared.unregister(panel)
      panel.close()
    }
    panel = nil
  }

  // MARK: - Non-Captured Liquid Glass Panel

  static let panelSize = CGSize(width: 248, height: 152)

  nonisolated static func panelOrigin(
    panelSize: CGSize = RecordingCountdownController.panelSize,
    anchorRect: CGRect,
    visibleScreenFrame: CGRect
  ) -> CGPoint {
    let rawX = anchorRect.midX - panelSize.width / 2
    let rawY = anchorRect.midY - panelSize.height / 2
    let edgeInset: CGFloat = 12
    let minX = visibleScreenFrame.minX + edgeInset
    let maxX = max(minX, visibleScreenFrame.maxX - panelSize.width - edgeInset)
    let minY = visibleScreenFrame.minY + edgeInset
    let maxY = max(minY, visibleScreenFrame.maxY - panelSize.height - edgeInset)
    return CGPoint(
      x: min(max(rawX, minX), maxX),
      y: min(max(rawY, minY), maxY)
    )
  }

  private func presentPanel(for anchorRect: CGRect) {
    let countdownPanel = panel ?? makePanel()
    panel = countdownPanel

    // Re-assert non-captured state every time it appears.
    CaptureChromeWindowRegistry.configure(countdownPanel, role: .recordingControls)
    countdownPanel.sharingType = .none

    let screen = NSScreen.screens.first(where: { $0.frame.intersects(anchorRect) })
      ?? ScreenUtility.activeScreen()
    let origin = Self.panelOrigin(
      panelSize: Self.panelSize,
      anchorRect: anchorRect,
      visibleScreenFrame: screen.visibleFrame
    )
    countdownPanel.setFrame(CGRect(origin: origin, size: Self.panelSize), display: true)
    countdownPanel.appearance = ThemeManager.shared.nsAppearance
    countdownPanel.orderFrontRegardless()
  }

  private func makePanel() -> NSPanel {
    let newPanel = NSPanel(
      contentRect: CGRect(origin: .zero, size: Self.panelSize),
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    newPanel.isFloatingPanel = true
    newPanel.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 2)
    newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    newPanel.isOpaque = false
    newPanel.backgroundColor = .clear
    newPanel.hasShadow = true
    newPanel.hidesOnDeactivate = false
    newPanel.isReleasedWhenClosed = false
    CaptureChromeWindowRegistry.configure(newPanel, role: .recordingControls)
    // Explicitly prevent WindowServer and SCStream from ever capturing frame 0 of the countdown HUD.
    newPanel.sharingType = .none

    let root = RecordingCountdownPillView(model: model) { [weak self] in
      self?.skip()
    }
    let hosting = CountdownFirstMouseHostingView(rootView: root)
    hosting.frame = CGRect(origin: .zero, size: Self.panelSize)
    newPanel.contentView = hosting
    return newPanel
  }

  private func installKeyMonitors() {
    removeKeyMonitors()

    localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.handleKeyCode(event.keyCode) else {
        return event
      }
      return nil
    }

    globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      let code = event.keyCode
      guard code == 49 || code == 36 || code == 76 || code == 53 else { return }
      Task { @MainActor [weak self] in
        _ = self?.handleKeyCode(code)
      }
    }
  }

  private func removeKeyMonitors() {
    if let localKeyMonitor {
      NSEvent.removeMonitor(localKeyMonitor)
      self.localKeyMonitor = nil
    }
    if let globalKeyMonitor {
      NSEvent.removeMonitor(globalKeyMonitor)
      self.globalKeyMonitor = nil
    }
  }
}

private final class CountdownFirstMouseHostingView<Content: View>: NSHostingView<Content> {
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private struct RecordingCountdownPillView: View {
  @ObservedObject var model: RecordingCountdownModel
  let onSkip: () -> Void

  private var accentDotColor: Color {
    model.outputMode == .gif ? .orange : Color(nsColor: .systemRed)
  }

  var body: some View {
    VStack(spacing: 8) {
      // Stepper header: ● 3 · 2 · 1
      HStack(spacing: 6) {
        Circle()
          .fill(accentDotColor)
          .frame(width: 7, height: 7)

        Text(L10n.RecordingUX.countdownReadyBadge)
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.secondary)

        HStack(spacing: 4) {
          ForEach([3, 2, 1], id: \.self) { step in
            if step <= max(model.totalSeconds, 3) {
              Capsule(style: .continuous)
                .fill(step == model.remainingSeconds ? accentDotColor : Color.primary.opacity(0.18))
                .frame(width: step == model.remainingSeconds ? 16 : 6, height: 5)
            }
          }
        }
      }

      Text(verbatim: "\(model.remainingSeconds)")
        .font(.system(size: 52, weight: .bold, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(.primary)
        .contentTransition(.numericText(countsDown: true))

      Text(L10n.RecordingUX.countdownSkipCancelHint)
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 12)
    }
    .frame(
      width: RecordingCountdownController.panelSize.width,
      height: RecordingCountdownController.panelSize.height
    )
    .background(
      .ultraThinMaterial,
      in: RoundedRectangle(cornerRadius: 24, style: .continuous)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 24, style: .continuous)
        .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
    )
    .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    .onTapGesture(perform: onSkip)
    .accessibilityElement(children: .combine)
    .accessibilityAddTraits(.isButton)
  }
}
