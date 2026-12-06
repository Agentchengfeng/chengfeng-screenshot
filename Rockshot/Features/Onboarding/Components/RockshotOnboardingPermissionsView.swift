//
//  RockshotOnboardingPermissionsView.swift
//  Rockshot
//
/**
 * [INPUT]: depends on RockshotPermissionCenter, RockshotOnboardingState, KeyboardShortcutManager, and L10n.RockshotSetup
 * [OUTPUT]: provides RockshotOnboardingPermissionsView (Onboarding Step 4) with interactive checklist and pure-SwiftUI kinetic stage vignettes
 * [POS]: wide two-column permission setup inside Features/Onboarding/Components; stays 100% pure SwiftUI vector (no AppKit NSViewRepresentable or Liquid Glass inside drawingGroup) so GPU page transitions run at 120fps
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import SwiftUI

struct RockshotOnboardingPermissionsView: View {
  @ObservedObject var state: RockshotOnboardingState
  @StateObject private var center = RockshotPermissionCenter()

  var body: some View {
    HStack(alignment: .center, spacing: RockshotSpace.hero) {
      checklist
        .frame(width: 308)
      stage
        .frame(maxWidth: 568)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .onAppear {
      SandboxFileAccessManager.shared.ensureExportLocationInitialized()
      center.start()
    }
    .onDisappear { center.stop() }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      Task { await center.refresh() }
    }
    .onChange(of: center.granted) { granted in
      state.setChallenge(.grantScreenRecording, completed: granted.contains(.screenRecording))
      state.setChallenge(.grantAccessibility, completed: granted.contains(.accessibility))
    }
  }

  // ============================================================
  // MARK: - Left Checklist
  // ============================================================

  private var checklist: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Text("\(center.grantedCount) / \(center.kinds.count)")
          .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
          .foregroundStyle(center.requiredGranted ? Color.green : RockshotGlassInk.primary)
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(
            Capsule(style: .continuous)
              .fill((center.requiredGranted ? Color.green : Color.white).opacity(0.14))
          )

        if center.requiredGranted {
          Text(L10n.RockshotSetup.essentialReadyBadge)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.green)
        }
      }
      .padding(.bottom, RockshotSpace.md)

      Text(L10n.RockshotSetup.checklistTitle)
        .font(.system(size: RockshotOnboardingType.title, weight: .bold))
        .tracking(-0.5)
        .foregroundStyle(RockshotGlassInk.primary)

      Text(L10n.RockshotSetup.checklistLede)
        .font(.system(size: RockshotOnboardingType.body))
        .foregroundStyle(RockshotGlassInk.muted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, RockshotSpace.sm)

      VStack(spacing: 6) {
        ForEach(center.kinds) { kind in
          ChecklistRow(
            kind: kind,
            status: center.status(kind),
            isActive: center.focus == kind,
            onSelect: { center.select(kind) }
          )
        }
      }
      .padding(.top, RockshotSpace.xxl)
    }
  }

  // ============================================================
  // MARK: - Right Stage
  // ============================================================

  @ViewBuilder
  private var stage: some View {
    VStack(spacing: 0) {
      if let kind = center.focus {
        permissionStage(kind)
          .id(kind)
      } else {
        allSetStage
      }
    }
    .frame(maxWidth: .infinity, minHeight: 396)
    .padding(.horizontal, RockshotSpace.giant)
    .padding(.vertical, RockshotSpace.xxl + 6)
    .background(
      Radius.rect(RockshotRadius.card)
        .fill(Color.white.opacity(0.05))
        .overlay(Radius.rect(RockshotRadius.card).strokeBorder(RockshotGlassInk.hairline, lineWidth: 0.5))
    )
    .animation(RockshotMotionPreferences.shared.spec(.settle).animation, value: center.focus)
  }

  @ViewBuilder
  private func permissionStage(_ kind: RockshotPermissionKind) -> some View {
    let copy = StageCopy(kind: kind, clipboardShortcut: clipboardShortcutText)
    let status = center.status(kind)

    VStack(spacing: RockshotSpace.xl) {
      PermissionStageVignette(kind: kind, status: status, shortcut: clipboardShortcutText)
        .frame(height: 126)

      if status == .granted {
        let body = (kind == .screenRecording && center.screenNeedsRelaunch)
          ? L10n.RockshotSetup.screenRelaunchBody
          : copy.doneBody
        stageCopyBlock(title: copy.doneTitle, body: body, accent: .green)
      } else {
        let isWaiting = status == .waiting
        stageCopyBlock(
          title: isWaiting ? L10n.RockshotSetup.switchOnTitle : copy.title,
          body: hint(for: kind, status: status, copy: copy),
          accent: nil
        )

        HStack(spacing: RockshotSpace.lg) {
          StageButton(title: primaryTitle(for: kind, status: status, copy: copy), isPrimary: true) {
            center.act(kind)
          }
          if kind.importance != .required {
            StageButton(title: L10n.RockshotSetup.skip, isPrimary: false) { center.skip(kind) }
          }
        }
        .padding(.top, RockshotSpace.sm)

        if isWaiting {
          HStack(spacing: 6) {
            Circle()
              .fill(Color.green)
              .frame(width: 6, height: 6)
            Text(L10n.RockshotSetup.autoAdvanceLiveHint)
              .font(.system(size: 11.5, weight: .medium))
              .foregroundStyle(RockshotGlassInk.muted)
          }
          .padding(.top, 2)
        }
      }
    }
  }

  private var allSetStage: some View {
    VStack(spacing: RockshotSpace.xl) {
      ZStack {
        Circle()
          .fill(Color.green.opacity(0.14))
          .frame(width: 84, height: 84)
        Circle()
          .strokeBorder(Color.green.opacity(0.38), lineWidth: 1)
          .frame(width: 84, height: 84)
        Image(systemName: "checkmark.seal.fill")
          .font(.system(size: 36, weight: .semibold))
          .foregroundStyle(.green)
      }

      stageCopyBlock(
        title: L10n.RockshotSetup.allSetTitle,
        body: L10n.RockshotSetup.allSetBody,
        accent: .green
      )
    }
  }

  private func stageCopyBlock(title: String, body: String, accent: Color?) -> some View {
    VStack(spacing: RockshotSpace.md) {
      Text(title)
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(accent ?? RockshotGlassInk.primary)
        .multilineTextAlignment(.center)

      Text(body)
        .font(.system(size: RockshotOnboardingType.lede))
        .foregroundStyle(RockshotGlassInk.body)
        .multilineTextAlignment(.center)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 420)
    }
  }

  private func hint(for kind: RockshotPermissionKind, status: RockshotPermissionStatus, copy: StageCopy) -> String {
    switch status {
    case .waiting where kind == .clipboard: return L10n.RockshotSetup.clipboardHint
    case .waiting where kind.supportsDragGuide: return L10n.RockshotSetup.hintDrag
    case .waiting: return L10n.RockshotSetup.hintFind
    case .off: return L10n.RockshotSetup.hintOff
    default: return copy.body
    }
  }

  private func primaryTitle(for kind: RockshotPermissionKind, status: RockshotPermissionStatus, copy: StageCopy) -> String {
    switch status {
    case .waiting: return L10n.RockshotSetup.openAgain
    case .off: return L10n.RockshotSetup.openSettings
    default: return copy.allow
    }
  }

  private var clipboardShortcutText: String {
    KeyboardShortcutManager.shared.shortcut(for: .clipboard)?.displayString ?? "⌘⇧V"
  }
}

// ============================================================
// MARK: - Pure-SwiftUI Kinetic Stage Vignette
// ============================================================

private struct PermissionStageVignette: View {
  let kind: RockshotPermissionKind
  let status: RockshotPermissionStatus
  let shortcut: String

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .fill(
          LinearGradient(
            colors: [Color.white.opacity(0.07), Color.white.opacity(0.025)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
        )
        .overlay(
          RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(Color.white.opacity(0.11), lineWidth: 0.75)
        )

      if status == .granted {
        HStack(spacing: 12) {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 32))
            .foregroundStyle(.green)
          VStack(alignment: .leading, spacing: 3) {
            Text(kind.name)
              .font(.system(size: 14, weight: .semibold))
              .foregroundStyle(RockshotGlassInk.primary)
            Text(L10n.RockshotSetup.statusAllowed)
              .font(.system(size: 12, weight: .medium))
              .foregroundStyle(.green)
          }
        }
      } else if status == .waiting {
        systemSettingsSwitchIllustration
      } else {
        capabilityIllustration
      }
    }
    .frame(maxWidth: 380)
  }

  private var systemSettingsSwitchIllustration: some View {
    HStack(spacing: 14) {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color(red: 0.18, green: 0.38, blue: 1.0))
        .frame(width: 34, height: 34)
        .overlay(
          Image(systemName: "camera.aperture")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.white)
        )

      VStack(alignment: .leading, spacing: 2) {
        Text(verbatim: "Rockshot")
          .font(.system(size: 13.5, weight: .semibold))
          .foregroundStyle(RockshotGlassInk.primary)
        Text(kind.name)
          .font(.system(size: 11))
          .foregroundStyle(RockshotGlassInk.muted)
      }

      Spacer(minLength: 16)

      // Stylized macOS blue switch pill showing the target "ON" state
      ZStack(alignment: .trailing) {
        Capsule(style: .continuous)
          .fill(Color(red: 0.20, green: 0.48, blue: 1.0))
          .frame(width: 42, height: 24)
        Circle()
          .fill(Color.white)
          .frame(width: 20, height: 20)
          .padding(.trailing, 2)
      }
    }
    .padding(.horizontal, 22)
    .padding(.vertical, 14)
    .frame(width: 310)
    .background(
      RoundedRectangle(cornerRadius: 11, style: .continuous)
        .fill(Color.black.opacity(0.28))
        .overlay(
          RoundedRectangle(cornerRadius: 11, style: .continuous)
            .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    )
  }

  @ViewBuilder
  private var capabilityIllustration: some View {
    switch kind {
    case .screenRecording:
      HStack(spacing: 16) {
        ZStack {
          RoundedRectangle(cornerRadius: 8, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: [5, 3]))
            .foregroundStyle(Color(red: 0.38, green: 0.62, blue: 1.0))
            .frame(width: 118, height: 74)
          VStack(spacing: 4) {
            Image(systemName: "viewfinder")
              .font(.system(size: 20, weight: .medium))
              .foregroundStyle(RockshotGlassInk.primary)
            Text(verbatim: "60 FPS · Retina")
              .font(.system(size: 10, weight: .semibold, design: .monospaced))
              .foregroundStyle(RockshotGlassInk.muted)
          }
        }
        VStack(alignment: .leading, spacing: 6) {
          featurePill(icon: "camera.viewfinder", text: "2× Crisp Area & Window")
          featurePill(icon: "plus.magnifyingglass", text: "Smart Auto-Zoom Video")
          featurePill(icon: "text.viewfinder", text: "Instant OCR & Translate")
        }
      }

    case .clipboard:
      HStack(spacing: 10) {
        miniClipTile(icon: "photo", label: "PNG · 2K", tint: .green)
        miniClipTile(icon: "play.fill", label: "MOV · 0:14", tint: Color(red: 0.36, green: 0.58, blue: 1.0))
        miniClipTile(icon: "paintpalette", label: "#2A58FF", tint: .cyan)
      }
      .padding(.horizontal, 14)

    case .accessibility:
      HStack(spacing: 16) {
        ZStack {
          Circle()
            .strokeBorder(Color(red: 0.35, green: 0.60, blue: 1.0).opacity(0.45), lineWidth: 1.5)
            .frame(width: 64, height: 64)
          Circle()
            .fill(Color(red: 0.35, green: 0.60, blue: 1.0).opacity(0.18))
            .frame(width: 42, height: 42)
          Image(systemName: "cursorarrow.click.2")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(RockshotGlassInk.primary)
        }
        VStack(alignment: .leading, spacing: 6) {
          featurePill(icon: "plus.magnifyingglass", text: "Auto-Zoom Click Tracking")
          featurePill(icon: "return", text: "\(shortcut) One-Key Direct Paste")
          featurePill(icon: "command", text: "Global Capture Hotkeys")
        }
      }

    case .microphone:
      HStack(spacing: 16) {
        HStack(spacing: 4) {
          ForEach([16.0, 32.0, 48.0, 26.0, 42.0, 20.0], id: \.self) { h in
            Capsule(style: .continuous)
              .fill(Color(red: 0.36, green: 0.62, blue: 1.0))
              .frame(width: 4.5, height: h)
          }
        }
        .frame(width: 56)
        VStack(alignment: .leading, spacing: 6) {
          featurePill(icon: "mic.fill", text: "Studio Voiceover Track")
          featurePill(icon: "captions.bubble", text: "Qwen3 Auto-Captions")
        }
      }

    case .notifications:
      HStack(spacing: 12) {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: 22))
          .foregroundStyle(.green)
        VStack(alignment: .leading, spacing: 2) {
          Text(verbatim: "OCR & Video Export Complete")
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(RockshotGlassInk.primary)
          Text(verbatim: "Copied to clipboard · Ready to share")
            .font(.system(size: 11))
            .foregroundStyle(RockshotGlassInk.muted)
        }
      }
      .padding(.horizontal, 18)
      .padding(.vertical, 12)
      .background(
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(Color.black.opacity(0.26))
      )
    }
  }

  private func featurePill(icon: String, text: String) -> some View {
    HStack(spacing: 6) {
      Image(systemName: icon)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(Color(red: 0.45, green: 0.68, blue: 1.0))
        .frame(width: 14)
      Text(verbatim: text)
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(RockshotGlassInk.body)
    }
  }

  private func miniClipTile(icon: String, label: String, tint: Color) -> some View {
    VStack(spacing: 6) {
      Image(systemName: icon)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(tint)
        .frame(width: 34, height: 34)
        .background(Circle().fill(tint.opacity(0.16)))
      Text(verbatim: label)
        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
        .foregroundStyle(RockshotGlassInk.body)
    }
    .frame(width: 98, height: 78)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(Color.black.opacity(0.24))
        .overlay(
          RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
        )
    )
  }
}

// ============================================================
// MARK: - Copy
// ============================================================

private struct StageCopy {
  let title: String
  let body: String
  let allow: String
  let doneTitle: String
  let doneBody: String

  init(kind: RockshotPermissionKind, clipboardShortcut: String) {
    typealias T = L10n.RockshotSetup
    switch kind {
    case .screenRecording:
      (title, body, allow, doneTitle, doneBody) = (T.screenTitle, T.screenBody, T.screenAllow, T.screenDoneTitle, T.screenDoneBody)
    case .clipboard:
      (title, body, allow, doneTitle, doneBody) = (T.clipboardTitle, T.clipboardBody, T.clipboardAllow, T.clipboardDoneTitle, T.clipboardDoneBody(clipboardShortcut))
    case .accessibility:
      (title, body, allow, doneTitle, doneBody) = (T.accessibilityTitle, T.accessibilitySmartBody, T.accessibilityAllow, T.accessibilityDoneTitle, T.accessibilityDoneBody)
    case .microphone:
      (title, body, allow, doneTitle, doneBody) = (T.microphoneTitle, T.microphoneBody, T.microphoneAllow, T.microphoneDoneTitle, T.microphoneDoneBody)
    case .notifications:
      (title, body, allow, doneTitle, doneBody) = (T.notificationsTitle, T.notificationsBody, T.notificationsAllow, T.notificationsDoneTitle, T.notificationsDoneBody)
    }
  }
}

// ============================================================
// MARK: - Checklist row & Stage button
// ============================================================

private struct ChecklistRow: View {
  let kind: RockshotPermissionKind
  let status: RockshotPermissionStatus
  let isActive: Bool
  let onSelect: () -> Void

  @State private var isHovered = false

  var body: some View {
    Button(action: onSelect) {
      HStack(spacing: RockshotSpace.xl) {
        mark
          .frame(width: 28, height: 28)

        VStack(alignment: .leading, spacing: 2) {
          Text(kind.name)
            .font(.system(size: RockshotOnboardingType.body + 1, weight: .medium))
            .foregroundStyle(RockshotGlassInk.primary)
          Text(caption)
            .font(.system(size: RockshotOnboardingType.caption))
            .foregroundStyle(captionColor)
            .lineLimit(1)
        }
        Spacer(minLength: 0)
      }
      .padding(.horizontal, RockshotSpace.xl)
      .frame(height: 50)
      .background(
        Radius.rect(Radius.controlM)
          .fill(Color.white.opacity(isActive ? 0.09 : (isHovered ? 0.05 : 0)))
          .overlay(
            Radius.rect(Radius.controlM)
              .strokeBorder(Color.white.opacity(isActive ? 0.22 : 0), lineWidth: 1)
          )
      )
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
  }

  @ViewBuilder
  private var mark: some View {
    switch status {
    case .granted:
      Image(systemName: "checkmark.circle.fill").font(.system(size: 20)).foregroundStyle(.green)
    case .skipped:
      Image(systemName: "minus.circle").font(.system(size: 20)).foregroundStyle(RockshotGlassInk.faint)
    case .off:
      Image(systemName: "exclamationmark.circle.fill").font(.system(size: 20)).foregroundStyle(.orange)
    case .pending, .waiting:
      Image(systemName: kind.symbol)
        .font(.system(size: 13))
        .foregroundStyle(isActive ? RockshotGlassInk.primary : RockshotGlassInk.muted)
        .frame(width: 28, height: 28)
        .background(Circle().fill(Color.white.opacity(isActive ? 0.14 : 0.07)))
    }
  }

  private var caption: String {
    switch status {
    case .granted: return L10n.RockshotSetup.statusAllowed
    case .skipped: return L10n.RockshotSetup.statusSkipped
    case .off: return L10n.RockshotSetup.statusOff
    case .waiting: return L10n.RockshotSetup.statusWaiting
    case .pending:
      switch kind.importance {
      case .required: return L10n.RockshotSetup.statusRequired
      case .recommended: return L10n.RockshotSetup.statusRecommended
      case .optional: return L10n.RockshotSetup.statusOptional
      }
    }
  }

  private var captionColor: Color {
    switch status {
    case .granted: return .green
    case .off: return .orange
    default: return RockshotGlassInk.muted
    }
  }
}

private struct StageButton: View {
  let title: String
  let isPrimary: Bool
  let action: () -> Void

  var body: some View {
    let shape = Capsule(style: .continuous)
    Button(action: action) {
      Text(title)
        .font(.system(size: RockshotOnboardingType.body, weight: .semibold))
        .foregroundStyle(isPrimary ? Color.black : RockshotGlassInk.body)
        .padding(.horizontal, RockshotSpace.xxxl)
        .frame(height: 34)
        .background(
          shape
            .fill(isPrimary ? Color.white : Color.white.opacity(0.10))
            .overlay(shape.strokeBorder(Color.white.opacity(isPrimary ? 0 : 0.14), lineWidth: 0.5))
        )
        .contentShape(shape)
    }
    .buttonStyle(.plain)
  }
}
