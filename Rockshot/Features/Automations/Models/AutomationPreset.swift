//
//  AutomationPreset.swift
//  Rockshot
//
//  Built-in automations seeded on first launch (and offered again through
//  "Restore built-in"). Shortcuts ship unbound so a preset never takes a
//  combination the user already uses elsewhere. Presets that need a setting
//  (Docs Shot needs a folder) ship disabled and show "Needs setup".
//

import Foundation

enum AutomationPreset: String, CaseIterable {
  /// 成峰截图：框选 → 存 ~/Pictures/截图 → 剪贴板只放路径（并入原「路径截图」应用）。排第一个。
  case pathShot = "path-shot"
  case quickCopy = "quick-copy"
  case cloudShare = "cloud-share"
  case docsShot = "docs-shot"
  case gifShare = "gif-share"
  case translateSnip = "translate-snip"
  // Milestone 5
  case shareMenu = "share-menu"
  case designRouter = "design-router"
  // Milestone 6
  case safeShare = "safe-share"
  case sendToAI = "send-to-ai"

  /// Bundle ids Design Router sends to the design folder (Figma, Sketch).
  static let designAppBundleIDs = ["com.figma.Desktop", "com.bohemiancoding.sketch3"]

  /// Template Docs Shot copies: Markdown image with the path relative to the folder.
  static let docsShotMarkdown = "![{file.basename}]({saved.relativeURL})"

  /// Name written to storage. Kept in English so `displayName` can tell an
  /// untouched preset (shown localized) from one the user renamed.
  var storedName: String {
    switch self {
    case .pathShot: "Path Shot"
    case .quickCopy: "Quick Copy"
    case .cloudShare: "Cloud Share"
    case .docsShot: "Docs Shot"
    case .gifShare: "GIF Share"
    case .translateSnip: "Translate Snip"
    case .shareMenu: "Share Menu"
    case .designRouter: "Design Router"
    case .safeShare: "Safe Share"
    case .sendToAI: "Send to AI"
    }
  }

  var localizedName: String {
    switch self {
    case .pathShot: "路径截图"
    case .quickCopy: L10n.Automations.presetQuickCopy
    case .cloudShare: L10n.Automations.presetCloudShare
    case .docsShot: L10n.Automations.presetDocsShot
    case .gifShare: L10n.Automations.presetGIFShare
    case .translateSnip: L10n.Automations.presetTranslateSnip
    case .shareMenu: L10n.Automations.presetShareMenu
    case .designRouter: L10n.Automations.presetDesignRouter
    case .safeShare: L10n.Automations.presetSafeShare
    case .sendToAI: "发给 AI 应用"
    }
  }

  var symbol: String {
    switch self {
    case .pathShot: "arrow.down.doc"
    case .quickCopy: "doc.on.clipboard"
    case .cloudShare: "link"
    case .docsShot: "doc.richtext"
    case .gifShare: "photo.stack"
    case .translateSnip: "character.bubble"
    case .shareMenu: "list.bullet.rectangle"
    case .designRouter: "arrow.triangle.branch"
    case .safeShare: "eye.slash.circle"
    case .sendToAI: "cpu"
    }
  }

  /// Presets other presets point at (Share Menu's choices) are created first.
  static var creationOrder: [AutomationPreset] {
    allCases.filter { $0 != .shareMenu } + [.shareMenu]
  }

  /// `presetID` resolves another preset's automation id (Share Menu's Ask
  /// choices); presets it can't resolve are left out of the choices.
  func makeAutomation(resolve presetID: (AutomationPreset) -> UUID? = { _ in nil }) -> Automation {
    let source: AutomationSource
    let steps: [AutomationStep]
    var isEnabled = true
    // Offered on Quick Access cards and History items; existing users keep their own setup.
    var triggers: [AutomationTrigger] = [.quickAccessAction, .historyAction]
    switch self {
    case .pathShot:
      // 成峰截图：给 Agent 的截图。文件名同原「路径截图」：年-月-日_时-分-秒.png。
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      let folder = PathShotService.registeredFolder()
      steps = [
        AutomationStep(.saveToFolder(AutomationSaveToFolderConfig(
          folder: folder.ref,
          folderPath: folder.path,
          nameTemplate: PathShotService.nameTemplate
        ))),
        AutomationStep(.copyText(AutomationTextTemplate(template: PathShotService.pathTemplate))),
        AutomationStep(.notify),
      ]
      triggers = [.hotkey(PathShotService.defaultHotkey), .menuBar]
    case .quickCopy:
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      steps = [AutomationStep(.copyImage), AutomationStep(.notify)]
    case .cloudShare:
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      steps = [
        AutomationStep(.copyImage),
        AutomationStep(.upload(AutomationUploadConfig())),
        AutomationStep(.copyLink(AutomationLinkTemplate(style: .url))),
        AutomationStep(.notify),
      ]
    case .docsShot:
      source = .capture(AutomationCaptureSpec(mode: .activeWindow, saveToExportDirectory: false))
      steps = [
        AutomationStep(.applyCanvasPreset(AutomationCanvasPresetConfig())),
        AutomationStep(.resize(AutomationResizeConfig(mode: .maxDimension, maxDimension: 1600))),
        AutomationStep(.convert(AutomationConvertConfig(format: .webp, quality: 85))),
        AutomationStep(.saveToFolder(AutomationSaveToFolderConfig(nameTemplate: "{date}-{appName}"))),
        AutomationStep(.copyText(AutomationTextTemplate(template: Self.docsShotMarkdown))),
        AutomationStep(.notify),
      ]
      // Needs a folder before it can run.
      isEnabled = false
    case .gifShare:
      source = .capture(AutomationCaptureSpec(mode: .recordingArea, saveToExportDirectory: false, recordingOutput: .gif))
      steps = [
        AutomationStep(.upload(AutomationUploadConfig())),
        AutomationStep(.copyLink(AutomationLinkTemplate(style: .url))),
        AutomationStep(.notify),
      ]
    case .translateSnip:
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      steps = [
        AutomationStep(.ocr(AutomationOCRConfig())),
        AutomationStep(.translate(AutomationTranslateConfig())),
        AutomationStep(.copyText(AutomationTextTemplate())),
        AutomationStep(.notify),
      ]
    case .shareMenu:
      // One hotkey, many outcomes: pick Quick Copy, Cloud Share or Docs Shot after capturing.
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      let choices = [AutomationPreset.quickCopy, .cloudShare, .docsShot]
        .compactMap(presetID)
        .map(AutomationAskChoice.automation)
      steps = [AutomationStep(.ask(AutomationAskConfig(choices: choices)))]
    case .designRouter:
      // Window captures of Figma / Sketch go to a design folder; others to the export folder.
      source = .capture(AutomationCaptureSpec(mode: .activeWindow, saveToExportDirectory: false))
      steps = [
        AutomationStep(.condition(AutomationConditionConfig(
          predicates: [.frontmostApp(bundleIDs: Self.designAppBundleIDs, negate: false)],
          otherwise: .skip(3)
        ))),
        AutomationStep(.saveToFolder(AutomationSaveToFolderConfig(nameTemplate: "{appName}/{datetime}"))),
        AutomationStep(.notify),
        AutomationStep(.stop),
        AutomationStep(.saveToFolder(AutomationSaveToFolderConfig(folder: .exportDirectory))),
        AutomationStep(.notify),
      ]
      // Needs the design folder before it can run.
      isEnabled = false
    case .safeShare:
      // Cover emails, numbers and tokens on this Mac before the image is uploaded.
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      steps = [
        AutomationStep(.redact(AutomationRedactConfig())),
        AutomationStep(.upload(AutomationUploadConfig())),
        AutomationStep(.copyLink(AutomationLinkTemplate(style: .url))),
        AutomationStep(.notify),
      ]
    case .sendToAI:
      let preferred = AISendService.preferredPresetApp()
      source = .capture(AutomationCaptureSpec(mode: .area, saveToExportDirectory: false))
      steps = [
        AutomationStep(.resize(AutomationResizeConfig(mode: .maxDimension, maxDimension: 1568))),
        AutomationStep(.copyImage),
        AutomationStep(.openInApp(AutomationOpenInAppConfig(appBundleID: preferred.bundleID, appName: preferred.name))),
        AutomationStep(.notify),
      ]
    }
    return Automation(
      name: storedName,
      symbol: symbol,
      isEnabled: isEnabled,
      triggers: triggers,
      source: source,
      steps: steps,
      presetID: rawValue
    )
  }
}

// MARK: - Gallery (milestone 6)

/// Who a built-in recipe is for (roadmap §2); groups the gallery.
enum AutomationRecipePersona: CaseIterable, Identifiable {
  case sharing
  case docsAndDesign
  case support
  case reading
  case privacy

  var id: Self { self }

  var title: String {
    switch self {
    case .sharing: L10n.Automations.personaSharing
    case .docsAndDesign: L10n.Automations.personaDocsDesign
    case .support: L10n.Automations.personaSupport
    case .reading: L10n.Automations.personaReading
    case .privacy: L10n.Automations.personaPrivacy
    }
  }

  var presets: [AutomationPreset] {
    AutomationPreset.allCases.filter { $0.persona == self }
  }
}

extension AutomationPreset {
  var persona: AutomationRecipePersona {
    switch self {
    case .pathShot, .quickCopy, .cloudShare, .shareMenu: .sharing
    case .docsShot, .designRouter: .docsAndDesign
    case .gifShare: .support
    case .translateSnip, .sendToAI: .reading
    case .safeShare: .privacy
    }
  }

  var galleryDescription: String {
    switch self {
    case .pathShot: "框选截图存进 ~/Pictures/截图（年-月-日_时-分-秒.png），剪贴板只放文件路径，直接贴给终端里的 Agent。"
    case .quickCopy: L10n.Automations.galleryQuickCopy
    case .cloudShare: L10n.Automations.galleryCloudShare
    case .docsShot: L10n.Automations.galleryDocsShot
    case .gifShare: L10n.Automations.galleryGIFShare
    case .translateSnip: L10n.Automations.galleryTranslateSnip
    case .shareMenu: L10n.Automations.galleryShareMenu
    case .designRouter: L10n.Automations.galleryDesignRouter
    case .safeShare: L10n.Automations.gallerySafeShare
    case .sendToAI: "框选截图自动压缩至 ≤1568px 复制并唤起 Claude / ChatGPT 等 AI 应用直接对话。"
    }
  }
}
