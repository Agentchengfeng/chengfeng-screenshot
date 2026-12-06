//
//  PreferencesPermissionsSettingsView.swift
//  Rockshot
//
/**
 * [INPUT]: depends on RockshotPermissionCenter, AppIdentityManager, KeyboardShortcutManager, PrefForm/PrefSection, and L10n.RockshotSetup / L10n.Onboarding
 * [OUTPUT]: provides PermissionsSettingsView (Settings › General › Permissions)
 * [POS]: live-updating permissions dashboard inside Features/Preferences/Components; shares RockshotPermissionCenter with Onboarding Step 4 so essential vs recommended permissions, drag-to-grant helpers, and live status polling behave identically
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AppKit
import SwiftUI

struct PermissionsSettingsView: View {
  @StateObject private var center = RockshotPermissionCenter()
  @ObservedObject private var identityManager = AppIdentityManager.shared

  var body: some View {
    PrefForm {
      statusSummaryBanner

      PrefSection(L10n.RockshotSetup.prefsEssentialSection) {
        ForEach(center.kinds.filter { $0.importance == .required }) { kind in
          PermissionSettingsRow(kind: kind, center: center)
        }
      }

      PrefSection(L10n.RockshotSetup.prefsRecommendedSection) {
        ForEach(center.kinds.filter { $0.importance != .required }) { kind in
          PermissionSettingsRow(kind: kind, center: center)
        }
      }

      if !identityManager.health.isHealthy {
        PrefSection(L10n.Onboarding.buildIdentityNeedsAttention) {
          VStack(alignment: .leading, spacing: 6) {
            ForEach(identityManager.health.issues, id: \.self) { issue in
              HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                  .foregroundStyle(.orange)
                  .font(.system(size: 11))
                  .padding(.top, 2)
                Text(issue.description)
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
            }
          }
          .padding(.vertical, 2)
        }
      }
    }
    .onAppear {
      identityManager.refresh(force: true)
      center.start()
    }
    .onDisappear {
      center.stop()
    }
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
      identityManager.refresh(force: true)
      Task { await center.refresh() }
    }
  }

  private var statusSummaryBanner: some View {
    let allReady = center.requiredGranted
    return PrefSection {
      HStack(spacing: 12) {
        ZStack {
          Circle()
            .fill((allReady ? Color.green : Color.orange).opacity(0.14))
            .frame(width: 38, height: 38)
          Image(systemName: allReady ? "checkmark.shield.fill" : "lock.shield.fill")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(allReady ? .green : .orange)
        }

        VStack(alignment: .leading, spacing: 2) {
          Text(allReady ? L10n.RockshotSetup.prefsBannerReadyTitle : L10n.RockshotSetup.prefsBannerActionTitle)
            .font(.system(size: 13.5, weight: .semibold))
          Text(allReady ? L10n.RockshotSetup.prefsBannerReadySubtitle : L10n.RockshotSetup.prefsBannerActionSubtitle)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }

        Spacer(minLength: 8)

        Text("\(center.grantedCount) / \(center.kinds.count)")
          .font(.system(size: 12, weight: .semibold, design: .rounded).monospacedDigit())
          .foregroundStyle(allReady ? .green : .secondary)
          .padding(.horizontal, 9)
          .padding(.vertical, 4)
          .background(
            Capsule(style: .continuous)
              .fill((allReady ? Color.green : Color.primary).opacity(0.10))
          )
      }
      .padding(.vertical, 4)
    }
  }
}

private struct PermissionSettingsRow: View {
  let kind: RockshotPermissionKind
  @ObservedObject var center: RockshotPermissionCenter

  private var status: RockshotPermissionStatus { center.status(kind) }
  private var isGranted: Bool { status == .granted }

  var body: some View {
    HStack(spacing: 12) {
      ZStack {
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill((isGranted ? Color.green : Color.accentColor).opacity(0.12))
          .frame(width: 32, height: 32)
        Image(systemName: kind.symbol)
          .font(.system(size: 14, weight: .semibold))
          .foregroundStyle(isGranted ? Color.green : Color.accentColor)
      }

      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 6) {
          Text(kind.name)
            .fontWeight(.medium)
          importanceBadge
        }
        Text(detailDescription)
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }

      Spacer(minLength: 8)

      statusPill

      if !isGranted {
        Button(actionButtonTitle) {
          center.act(kind)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.small)
      } else if let url = kind.settingsURL {
        Button(L10n.Common.openSettings) {
          NSWorkspace.shared.open(url)
        }
        .controlSize(.small)
      }
    }
    .padding(.vertical, 3)
  }

  @ViewBuilder
  private var importanceBadge: some View {
    switch kind.importance {
    case .required:
      Text(L10n.RockshotSetup.statusRequired)
        .font(.system(size: 10, weight: .semibold))
        .foregroundStyle(.orange)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(Capsule(style: .continuous).fill(Color.orange.opacity(0.12)))
    case .recommended:
      Text(L10n.RockshotSetup.statusRecommended)
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(Color.accentColor)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.12)))
    case .optional:
      Text(L10n.RockshotSetup.statusOptional)
        .font(.system(size: 10, weight: .medium))
        .foregroundStyle(.secondary)
    }
  }

  private var statusPill: some View {
    let color: Color = isGranted ? .green : (status == .waiting ? .accentColor : .orange)
    let icon = isGranted ? "checkmark.circle.fill" : (status == .waiting ? "clock.fill" : "circle.dotted")
    let label: String = {
      if kind == .screenRecording && isGranted && center.screenNeedsRelaunch {
        return L10n.RockshotSetup.statusAllowed
      }
      switch status {
      case .granted:
        return kind == .clipboard ? L10n.RockshotSetup.prefsAccessAllowed : L10n.PermissionRow.granted
      case .waiting:
        return L10n.RockshotSetup.statusWaiting
      case .off:
        return L10n.Common.notGranted
      case .pending, .skipped:
        return L10n.Common.notGranted
      }
    }()

    return HStack(spacing: 4) {
      Image(systemName: icon)
        .font(.system(size: 10, weight: .semibold))
      Text(label)
        .font(.system(size: 11, weight: .medium))
    }
    .foregroundStyle(color)
    .lineLimit(1)
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(Capsule(style: .continuous).fill(color.opacity(0.13)))
  }

  private var actionButtonTitle: String {
    switch status {
    case .waiting, .off:
      return L10n.Common.openSettings
    default:
      return L10n.RockshotSetup.grantNowButton
    }
  }

  private var detailDescription: String {
    if kind == .screenRecording && center.screenNeedsRelaunch {
      return L10n.RockshotSetup.screenRelaunchBody
    }
    switch kind {
    case .screenRecording:
      return L10n.RockshotSetup.prefsScreenDetail
    case .clipboard:
      return L10n.RockshotSetup.clipboardBody
    case .accessibility:
      return L10n.RockshotSetup.accessibilitySmartBody
    case .microphone:
      return L10n.RockshotSetup.microphoneBody
    case .notifications:
      return L10n.RockshotSetup.notificationsBody
    }
  }
}

#Preview {
  PermissionsSettingsView()
    .frame(width: 640, height: 520)
}
