//
//  PreferencesAboutSettingsView.swift
//  Rockshot
//
/**
 * [INPUT]: PrefForm、ReleaseNotesWindowController、ReleaseNotesCatalog
 * [OUTPUT]: 对外提供 AboutSettingsView
 * [POS]: 「关于」分区的唯一内容：身份、自动更新已关闭的说明、仓库链接、隐私说明与原作者版权声明（成峰截图改过）。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

struct AboutSettingsView: View {
  /// 成峰截图：这个仓库。关于页只放它，不放原作者的官网、二维码和赞赏。
  static let repositoryURL = "https://github.com/Agentchengfeng/chengfeng-screenshot"

  var body: some View {
    PrefForm {
      identity
      updateNote
      links
      footer
    }
  }

  // ============================================================
  // MARK: - 身份
  // ============================================================

  private var identity: some View {
    HStack(alignment: .center, spacing: 16) {
      Image(nsImage: NSApp.applicationIconImage)
        .resizable()
        .scaledToFit()
        .frame(width: 64, height: 64)

      VStack(alignment: .leading, spacing: 3) {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
          Text(verbatim: "成峰截图")
            .font(.system(size: 20, weight: .bold))
          Text(verbatim: Self.versionText)
            .font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
        }
        Text(verbatim: "截图、录屏、标注、给 Agent 用的路径截图。由 Rockshot 改出来的自用版本。")
          .font(.system(size: 12))
          .foregroundStyle(.secondary)
      }

      Spacer(minLength: 12)

      Button("更新说明") {
        ReleaseNotesWindowController.shared.show(section: .changelog)
      }
      .buttonStyle(.bordered)
    }
    .padding(.top, 4)
  }

  private static var versionText: String {
    let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    return "\(version) (\(build))"
  }

  // ============================================================
  // MARK: - 更新
  // ============================================================

  private var updateNote: some View {
    Label(
      "自动更新已关闭。新版从 GitHub 仓库编译后重新安装，不会被自动升级成原版 Rockshot。",
      systemImage: "arrow.triangle.2.circlepath"
    )
    .font(.system(size: 12))
    .foregroundStyle(.secondary)
    .fixedSize(horizontal: false, vertical: true)
  }

  // ============================================================
  // MARK: - 链接与页脚
  // ============================================================

  private var links: some View {
    HStack(spacing: 16) {
      AboutLink(title: "GitHub", url: Self.repositoryURL)
      AboutLink(title: L10n.PreferencesShell.linkFeedback, url: Self.repositoryURL + "/issues/new")
      Button {
        ReleaseNotesWindowController.shared.show(section: .snapzyEvolution)
      } label: {
        Text("开源致谢与演进")
          .foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
      Spacer(minLength: 0)
    }
    .font(.system(size: 12))
  }

  /// BSD-3-Clause 要求保留原版权声明；这里照留 Rockshot 与 Snapzy 两位作者的版权，
  /// 只说明来源，不用他们的名字为本版本背书。
  private var footer: some View {
    VStack(alignment: .leading, spacing: 4) {
      Divider().padding(.bottom, 6)
      Text(L10n.PreferencesShell.privacyNote)
      Text(verbatim: "© 2026 成峰 · BSD-3-Clause")
      HStack(spacing: 6) {
        Text(verbatim: "基于开源项目")
        AboutLink(title: "Rockshot（© 2026 乔木）", url: "https://github.com/joeseesun/rockshot")
        Text(verbatim: "与")
        AboutLink(title: "Snapzy（© 2026 Trong Duong Duc）", url: ReleaseNotesCatalog.snapzyRepositoryURL)
        Text(verbatim: "修改而来，原作者不为本版本背书。")
      }
    }
    .font(.system(size: 11))
    .foregroundStyle(.secondary)
  }
}

private struct AboutLink: View {
  let title: String
  let url: String

  @State private var isHovering = false

  var body: some View {
    if let destination = URL(string: url) {
      Link(destination: destination) {
        Text(title)
          .foregroundStyle(isHovering ? Color.accentColor : Color.secondary)
          .underline(isHovering)
      }
      .buttonStyle(.plain)
      .onHover { isHovering = $0 }
      .tip(url)
    }
  }
}
