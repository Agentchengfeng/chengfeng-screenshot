//
//  RockshotOnboardingShortcutsCard.swift
//  Rockshot
//
//  [INPUT]: KeyboardShortcutManager（读写全局快捷键）；ShortcutValidationService（冲突校验）；
//           ShortcutRecorderView（与偏好设置同一个录制控件）
//  [OUTPUT]: RockshotOnboardingShortcutsCard（引导第 3 步左栏的“你的快捷键”卡片）
//  [POS]: 让用户在引导里直接看到并改掉最常用的 4 个全局快捷键，含剪贴板面板。
//         校验与保存走偏好设置同一条路径，两处结果一致。
//         每次保存回调 onSaved，第 3 步据此重新核对系统截图快捷键冲突。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

struct RockshotOnboardingShortcutsCard: View {
  private static let kinds: [GlobalShortcutKind] = [.area, .fullscreen, .recording, .clipboard]

  @State private var shortcuts: [GlobalShortcutKind: ShortcutConfig] = [:]
  @State private var issues: [GlobalShortcutKind: ShortcutValidationIssue] = [:]
  /// 保存后回调：让第 3 步重新核对与系统截图快捷键的冲突（改成别的键后冲突会消失）。
  var onSaved: () -> Void = {}

  private let manager = KeyboardShortcutManager.shared

  var body: some View {
    VStack(alignment: .leading, spacing: RockshotSpace.lg) {
      HStack(alignment: .firstTextBaseline) {
        RockshotOnboardingOverline(L10n.RockshotSetup.shortcutsTitle)
        Spacer(minLength: RockshotSpace.md)
        Text(L10n.RockshotSetup.shortcutsHint)
          .font(.system(size: RockshotOnboardingType.caption))
          .foregroundStyle(RockshotGlassInk.faint)
      }

      VStack(spacing: RockshotSpace.md) {
        ForEach(Self.kinds, id: \.self) { kind in
          row(kind)
        }
      }
    }
    .padding(RockshotSpace.xxl)
    .background(
      Radius.rect(RockshotRadius.card)
        .fill(Color.white.opacity(0.05))
        .overlay(Radius.rect(RockshotRadius.card).strokeBorder(RockshotGlassInk.hairline, lineWidth: 0.5))
    )
    .onAppear(perform: load)
  }

  private func row(_ kind: GlobalShortcutKind) -> some View {
    HStack(alignment: .center, spacing: RockshotSpace.xl) {
      VStack(alignment: .leading, spacing: 2) {
        Text(kind.displayName)
          .font(.system(size: RockshotOnboardingType.body, weight: .medium))
          .foregroundStyle(RockshotGlassInk.primary)
        if kind == .clipboard {
          Text(L10n.RockshotSetup.clipboardShortcutNote)
            .font(.system(size: RockshotOnboardingType.caption - 1))
            .foregroundStyle(RockshotGlassInk.faint)
        }
      }
      Spacer(minLength: RockshotSpace.md)
      ShortcutRecorderView(
        label: kind.displayName,
        shortcut: binding(for: kind),
        defaultShortcut: nil,
        validationIssue: issues[kind],
        showsLabel: false,
        showsOptionsMenu: false,
        onShortcutChanged: { change($0, for: kind) }
      )
      .fixedSize()
    }
  }

  // ------------------------------------------------------------
  // MARK: State
  // ------------------------------------------------------------

  private func load() {
    for kind in Self.kinds {
      shortcuts[kind] = manager.shortcut(for: kind)
    }
  }

  private func binding(for kind: GlobalShortcutKind) -> Binding<ShortcutConfig?> {
    Binding(
      get: { shortcuts[kind] },
      set: { shortcuts[kind] = $0 }
    )
  }

  /// 与偏好设置同一规则：冲突直接拒绝，系统截图快捷键冲突只警告。
  private func change(_ config: ShortcutConfig?, for kind: GlobalShortcutKind) -> Bool {
    switch ShortcutValidationService.shared.validateGlobalShortcut(config, for: kind) {
    case .reject(let issue):
      issues[kind] = issue
      return false
    case .accept(let issue):
      issues[kind] = issue
      shortcuts[kind] = config
      switch kind {
      case .area: manager.setAreaShortcut(config)
      case .fullscreen: manager.setFullscreenShortcut(config)
      case .recording: manager.setRecordingShortcut(config)
      case .clipboard: manager.setClipboardShortcut(config)
      default: break
      }
      onSaved()
      return true
    }
  }
}
