//
//  L10n+SuperAnnotate.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Shared/Localization/L10n.swift 的 L10n.string；键前缀 "annotate." 映射至 Annotate.xcstrings。
 * [OUTPUT]: 提供 L10n.SuperAnnotate 命名空间（焦点放大卡片、磨砂骨架屏脱敏、一键聊天头像昵称打码、马赛克更多样式、原位改字、窗口顶栏边框本地化文案）。
 * [POS]: Annotate 模块专属增强文案入口，避免修改共享 L10n.swift。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

nonisolated extension L10n {
  enum SuperAnnotate {
    static let calloutCard = L10n.string(
      "annotate.super.magnifier.callout-card",
      defaultValue: "Callout Card",
      comment: "Editorial rounded-rect callout card style for magnifier"
    )
    static let circleLoupe = L10n.string(
      "annotate.super.magnifier.circle-loupe",
      defaultValue: "Circle Loupe",
      comment: "Classic circular loupe style for magnifier"
    )
    static let ambientDim = L10n.string(
      "annotate.super.magnifier.ambient-dim",
      defaultValue: "Dim Outside Card",
      comment: "Subtle ambient canvas dim outside callout card"
    )

    static let skeletonRedact = L10n.string(
      "annotate.super.blur.skeleton",
      defaultValue: "Skeleton Bar",
      comment: "Frosted UI skeleton pill redaction style"
    )
    static let secureRedact = L10n.string(
      "annotate.super.blur.secure-redact",
      defaultValue: "Solid Redact",
      comment: "Irreversible solid rounded pill redaction style"
    )
    static let privacyShield = L10n.string(
      "annotate.super.privacy-shield",
      defaultValue: "1-Click Privacy Shield",
      comment: "One-click sensitive data auto-redaction action"
    )
    static let privacyShieldSkeleton = L10n.string(
      "annotate.super.privacy-shield-skeleton",
      defaultValue: "Privacy Shield (Skeleton)",
      comment: "One-click sensitive data redaction using frosted skeleton bars"
    )
    static let chatRedact = L10n.string(
      "annotate.super.chat-redact",
      defaultValue: "Redact Chat Avatars & Names",
      comment: "One-click IM chat avatar and sender nickname redaction action"
    )
    static let chatRedactScanning = L10n.string(
      "annotate.super.chat-redact-scanning",
      defaultValue: "Scanning chat avatars & nicknames…",
      comment: "Progress toast while detecting chat avatars and sender nicknames"
    )
    static let chatRedactNoMatches = L10n.string(
      "annotate.super.chat-redact-no-matches",
      defaultValue: "No chat avatars or nicknames detected",
      comment: "Warning toast when no chat avatars or nicknames are found"
    )
    static let moreBlurStyles = L10n.string(
      "annotate.super.blur.more-styles",
      defaultValue: "More Styles",
      comment: "Overflow menu button for secondary artistic and tape blur styles"
    )

    static let editImageText = L10n.string(
      "annotate.super.in-place-text",
      defaultValue: "Edit Image Text",
      comment: "In-place magic text surgery action"
    )
    static let editImageTextHint = L10n.string(
      "annotate.super.in-place-text-hint",
      defaultValue: "Click or drag over image text to edit in place",
      comment: "Banner/toast hint when selecting text region for in-place surgery"
    )
    static let editImageTextScanning = L10n.string(
      "annotate.super.in-place-text-scanning",
      defaultValue: "Reading text for in-place edit…",
      comment: "Progress toast during Vision OCR for in-place text surgery"
    )
    static let editImageTextNoText = L10n.string(
      "annotate.super.in-place-text-no-text",
      defaultValue: "No editable text found in this area",
      comment: "Warning toast when OCR finds no text in selected region"
    )
    static let editImageTextReady = L10n.string(
      "annotate.super.in-place-text-ready",
      defaultValue: "Ready to edit image text in place",
      comment: "Success toast when in-place editable text is placed"
    )

    static let frameMacOSLight = L10n.string(
      "annotate.super.frame.macos-light",
      defaultValue: "macOS Light",
      comment: "Clean macOS light window chrome frame style"
    )
    static let frameMacOSDark = L10n.string(
      "annotate.super.frame.macos-dark",
      defaultValue: "macOS Dark",
      comment: "Clean macOS dark window chrome frame style"
    )
    static let frameArcMinimal = L10n.string(
      "annotate.super.frame.arc-minimal",
      defaultValue: "Arc Minimal",
      comment: "Clean Arc minimal window chrome frame style"
    )
  }
}
