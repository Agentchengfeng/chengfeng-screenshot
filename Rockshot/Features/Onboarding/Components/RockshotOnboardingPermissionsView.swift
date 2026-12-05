//
//  RockshotOnboardingPermissionsView.swift
//  Rockshot
//
//  [INPUT]: RockshotPermissionCenter（状态机）；RockshotOnboardingState（步骤挑战）；
//           KeyboardShortcutManager（剪贴板快捷键显示）；L10n.RockshotSetup
//  [OUTPUT]: RockshotOnboardingPermissionsView（引导第 4 步）
//  [POS]: 左侧清单 + 右侧单一舞台卡片（参照 Capwise）。一次只讲一项权限：标题、一句话、一个主按钮；
//         授权落地自动前进。状态判断全部在 RockshotPermissionCenter，这里只渲染。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

struct RockshotOnboardingPermissionsView: View {
  @ObservedObject var state: RockshotOnboardingState
  @StateObject private var center = RockshotPermissionCenter()

  var body: some View {
    HStack(alignment: .center, spacing: RockshotSpace.hero) {
      checklist
        .frame(width: 300)
      stage
        .frame(maxWidth: 560)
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
  // MARK: - Checklist
  // ============================================================

  private var checklist: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(L10n.RockshotSetup.checklistTitle)
        .font(.system(size: RockshotOnboardingType.title, weight: .bold))
        .tracking(-0.5)
        .foregroundStyle(RockshotGlassInk.primary)

      Text(L10n.RockshotSetup.checklistLede)
        .font(.system(size: RockshotOnboardingType.body))
        .foregroundStyle(RockshotGlassInk.muted)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, RockshotSpace.md)

      VStack(spacing: RockshotSpace.sm) {
        ForEach(center.kinds) { kind in
          ChecklistRow(
            kind: kind,
            status: center.status(kind),
            isActive: center.focus == kind,
            onSelect: { center.select(kind) }
          )
        }
      }
      .padding(.top, RockshotSpace.huge)
    }
  }

  // ============================================================
  // MARK: - Stage
  // ============================================================

  @ViewBuilder
  private var stage: some View {
    VStack(spacing: 0) {
      if let kind = center.focus {
        permissionStage(kind)
          .id(kind)
      } else {
        stageHeader(symbol: "checkmark.seal.fill", tint: .green,
                    title: L10n.RockshotSetup.allSetTitle, body: L10n.RockshotSetup.allSetBody)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 380)
    .padding(.horizontal, RockshotSpace.giant)
    .padding(.vertical, RockshotSpace.giant)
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

    if status == .granted {
      let body = (kind == .screenRecording && center.screenNeedsRelaunch)
        ? L10n.RockshotSetup.screenRelaunchBody
        : copy.doneBody
      stageHeader(symbol: "checkmark.circle.fill", tint: .green, title: copy.doneTitle, body: body)
    } else {
      let isWaiting = status == .waiting
      stageHeader(
        symbol: kind.symbol,
        tint: RockshotGlassInk.primary,
        title: isWaiting ? L10n.RockshotSetup.switchOnTitle : copy.title,
        body: hint(for: kind, status: status, copy: copy)
      )

      HStack(spacing: RockshotSpace.lg) {
        StageButton(title: primaryTitle(for: kind, status: status, copy: copy), isPrimary: true) {
          center.act(kind)
        }
        if kind.importance != .required {
          StageButton(title: L10n.RockshotSetup.skip, isPrimary: false) { center.skip(kind) }
        }
      }
      .padding(.top, RockshotSpace.huge)
    }
  }

  private func stageHeader(symbol: String, tint: Color, title: String, body: String) -> some View {
    VStack(spacing: RockshotSpace.xl) {
      Image(systemName: symbol)
        .font(.system(size: 30, weight: .regular))
        .foregroundStyle(tint)
        .frame(width: 72, height: 72)
        .background(Circle().fill(Color.white.opacity(0.08)))

      Text(title)
        .font(.system(size: 21, weight: .semibold))
        .foregroundStyle(RockshotGlassInk.primary)
        .multilineTextAlignment(.center)
        .padding(.top, RockshotSpace.md)

      Text(body)
        .font(.system(size: RockshotOnboardingType.lede))
        .foregroundStyle(RockshotGlassInk.body)
        .multilineTextAlignment(.center)
        .lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 400)
    }
  }

  // ------------------------------------------------------------
  // MARK: Copy rules
  // ------------------------------------------------------------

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
      (title, body, allow, doneTitle, doneBody) = (T.accessibilityTitle, T.accessibilityBody, T.accessibilityAllow, T.accessibilityDoneTitle, T.accessibilityDoneBody)
    case .notifications:
      (title, body, allow, doneTitle, doneBody) = (T.notificationsTitle, T.notificationsBody, T.notificationsAllow, T.notificationsDoneTitle, T.notificationsDoneBody)
    }
  }
}

// ============================================================
// MARK: - Checklist row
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
      .frame(height: 54)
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

// ============================================================
// MARK: - Stage button
// ============================================================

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
