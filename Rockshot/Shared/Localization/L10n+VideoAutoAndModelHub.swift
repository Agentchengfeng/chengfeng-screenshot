//
//  L10n+VideoAutoAndModelHub.swift
//  Rockshot
//
/**
 * [INPUT]: depends on L10n.string / L10n.format and SmartAutoZoomStyle
 * [OUTPUT]: provides localized copy for Recording Auto-Zoom/Auto-Captions settings, Local Qwen3-ASR & Cloud ASR hub, AI Provider Preset Catalog, Task Routing Matrix, and Bilingual Captions
 * [POS]: feature localization extension inside Shared/Localization; maps keys to Capture, Recording, VideoEditor, and Annotate string catalogs
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import Foundation

extension SmartAutoZoomStyle {
  var displayName: String {
    switch self {
    case .subtle: L10n.VideoEditor.smartAutoZoomSubtle
    case .balanced: L10n.VideoEditor.smartAutoZoomBalanced
    case .dynamic: L10n.VideoEditor.smartAutoZoomDynamic
    }
  }
}

extension L10n.PreferencesCapture {
  static var smartEditingSection: String {
    L10n.string(
      "preferences-capture.smart-editing-section",
      defaultValue: "Smart Video Preparation",
      comment: "Settings › Capture › Recording section title for automatic zoom and captions after recording"
    )
  }

  static var autoZoomTitle: String {
    L10n.string(
      "preferences-capture.auto-zoom-title",
      defaultValue: "Auto-Generate Smart Zoom",
      comment: "Toggle title: automatically generate smart zoom keyframes when opening a new recording"
    )
  }

  static var autoZoomDescription: String {
    L10n.string(
      "preferences-capture.auto-zoom-description",
      defaultValue: "Automatically plans zoom segments from clicks, typing, and screen changes when a recording opens in Video Editor.",
      comment: "Toggle description for automatic smart zoom after recording"
    )
  }

  static var autoZoomStyleTitle: String {
    L10n.string(
      "preferences-capture.auto-zoom-style-title",
      defaultValue: "Default Zoom Style",
      comment: "Picker title: default Smart Auto-Zoom intensity style"
    )
  }

  static var autoZoomStyleDescription: String {
    L10n.string(
      "preferences-capture.auto-zoom-style-description",
      defaultValue: "Controls camera zoom depth and reading hold duration for automatic zoom.",
      comment: "Picker description for default Smart Auto-Zoom style"
    )
  }

  static var autoCaptionsTitle: String {
    L10n.string(
      "preferences-capture.auto-captions-title",
      defaultValue: "Auto-Transcribe Captions",
      comment: "Toggle title: automatically transcribe video captions in the background after recording"
    )
  }

  static var autoCaptionsDescription: String {
    L10n.string(
      "preferences-capture.auto-captions-description",
      defaultValue: "Recognizes spoken audio in the background without blocking playback or editing.",
      comment: "Toggle description for automatic background caption generation"
    )
  }

  static var configureSpeechModelsButton: String {
    L10n.string(
      "preferences-capture.configure-speech-models-button",
      defaultValue: "Speech & AI Models…",
      comment: "Button in Recording settings jumping to Settings › AI speech and model routing"
    )
  }

  static var configureSpeechModelsDescription: String {
    L10n.string(
      "preferences-capture.configure-speech-models-description",
      defaultValue: "Choose Qwen3-ASR 0.6B, Apple Speech, or cloud speech engines in AI Settings.",
      comment: "Helper description for Speech & AI Models button in Recording settings"
    )
  }
}

extension L10n.RecordingToolbar {
  static var smartPrepSection: String {
    L10n.string(
      "recording-toolbar.smart-prep-section",
      defaultValue: "Smart Editing",
      comment: "Recording toolbar Options popover section header for auto-zoom and auto-captions"
    )
  }

  static var autoZoom: String {
    L10n.string(
      "recording-toolbar.auto-zoom",
      defaultValue: "Auto Smart Zoom",
      comment: "Recording toolbar Options toggle for automatic smart zoom"
    )
  }

  static var autoCaptions: String {
    L10n.string(
      "recording-toolbar.auto-captions",
      defaultValue: "Auto Captions",
      comment: "Recording toolbar Options toggle for automatic speech captions"
    )
  }
}

extension L10n.VideoEditor {
  static var autoZoomPreparingBadge: String {
    L10n.string(
      "video-editor.auto-zoom-preparing-badge",
      defaultValue: "Auto Zoom…",
      comment: "Compact status badge in Video Editor controls bar while Smart Auto-Zoom runs"
    )
  }

  static func autoCaptionsProgressBadge(_ percent: Int) -> String {
    L10n.format(
      "video-editor.auto-captions-progress-badge",
      defaultValue: "Captions %d%%",
      comment: "Compact status badge in Video Editor controls bar while background captions transcribe. %d is percentage",
      percent
    )
  }

  static var captionRecognizerTitle: String {
    L10n.string(
      "video-editor.caption-recognizer-title",
      defaultValue: "Engine",
      comment: "Label for speech recognition engine picker in Video Editor Captions panel"
    )
  }

  static var captionRecognizerAuto: String {
    L10n.string(
      "video-editor.caption-recognizer-auto",
      defaultValue: "Automatic (Qwen3-ASR / Apple)",
      comment: "Automatic speech recognizer option in Captions panel"
    )
  }

  static var captionOpenModelSettings: String {
    L10n.string(
      "video-editor.caption-open-model-settings",
      defaultValue: "Model Settings…",
      comment: "Button opening Settings › AI from Video Editor Captions panel"
    )
  }

  static var captionTranslationSection: String {
    L10n.string(
      "video-editor.caption-translation-section",
      defaultValue: "Bilingual & Translation",
      comment: "Section header in Video Editor Captions panel for 1-click subtitle translation"
    )
  }

  static var captionDisplayOriginal: String {
    L10n.string(
      "video-editor.caption-display-original",
      defaultValue: "Original",
      comment: "Segmented control option: show original language captions only"
    )
  }

  static var captionDisplayBilingual: String {
    L10n.string(
      "video-editor.caption-display-bilingual",
      defaultValue: "Bilingual",
      comment: "Segmented control option: show original + translated captions stacked"
    )
  }

  static var captionDisplayTranslation: String {
    L10n.string(
      "video-editor.caption-display-translation",
      defaultValue: "Translation",
      comment: "Segmented control option: show translated captions only"
    )
  }

  static var captionTranslateButton: String {
    L10n.string(
      "video-editor.caption-translate-button",
      defaultValue: "Translate Captions",
      comment: "Button in Captions panel to translate all caption segments"
    )
  }

  static var captionRetranslateButton: String {
    L10n.string(
      "video-editor.caption-retranslate-button",
      defaultValue: "Re-translate",
      comment: "Button in Captions panel to refresh translated captions"
    )
  }

  static var captionTranslating: String {
    L10n.string(
      "video-editor.caption-translating",
      defaultValue: "Translating…",
      comment: "Progress label while caption segments are being translated"
    )
  }

  static var captionTargetLanguage: String {
    L10n.string(
      "video-editor.caption-target-language",
      defaultValue: "Target",
      comment: "Label for target language picker in Captions panel"
    )
  }
}

extension L10n.AnnotateAI {
  static var hubRoutingSection: String {
    L10n.string(
      "annotate.ai.hub-routing-section",
      defaultValue: "Model Routing by Feature",
      comment: "Settings › AI section title for Subcast-style per-feature model routing"
    )
  }

  static var hubRoutingFooter: String {
    L10n.string(
      "annotate.ai.hub-routing-footer",
      defaultValue: "Assign one global default model or pick specialized local and cloud engines for AI Assistant, Captions, Translation, and OCR.",
      comment: "Footer under Model Routing by Feature section"
    )
  }

  static var hubGlobalDefaultTitle: String {
    L10n.string(
      "annotate.ai.hub-global-default-title",
      defaultValue: "Global Default Provider",
      comment: "Picker title for global default AI provider"
    )
  }

  static var hubGlobalDefaultDescription: String {
    L10n.string(
      "annotate.ai.hub-global-default-description",
      defaultValue: "Used automatically by features set to Follow Global Default.",
      comment: "Picker description for global default AI provider"
    )
  }

  static var hubFollowGlobalDefault: String {
    L10n.string(
      "annotate.ai.hub-follow-global-default",
      defaultValue: "Follow Global Default",
      comment: "Option in per-feature model picker to inherit the global default provider"
    )
  }

  static var hubTaskAssistantTitle: String {
    L10n.string(
      "annotate.ai.hub-task-assistant-title",
      defaultValue: "AI Assistant (Annotate & Video)",
      comment: "Row title in feature routing matrix for AI Assistant"
    )
  }

  static var hubTaskCaptionsTitle: String {
    L10n.string(
      "annotate.ai.hub-task-captions-title",
      defaultValue: "Video Captions (ASR)",
      comment: "Row title in feature routing matrix for Video Captions speech recognition"
    )
  }

  static var hubTaskTranslateTitle: String {
    L10n.string(
      "annotate.ai.hub-task-translate-title",
      defaultValue: "Text & Subtitle Translation",
      comment: "Row title in feature routing matrix for Translation"
    )
  }

  static var hubTaskOCRTitle: String {
    L10n.string(
      "annotate.ai.hub-task-ocr-title",
      defaultValue: "Screenshot Text Recognition (OCR)",
      comment: "Row title in feature routing matrix for OCR"
    )
  }

  static var hubSpeechSection: String {
    L10n.string(
      "annotate.ai.hub-speech-section",
      defaultValue: "Speech & Caption Models (Local Qwen3-ASR & Cloud)",
      comment: "Settings › AI section title for local Qwen3-ASR, word aligner, and cloud ASR providers"
    )
  }

  static var hubSpeechFooter: String {
    L10n.string(
      "annotate.ai.hub-speech-footer",
      defaultValue: "Local models run 100% offline on Apple Silicon and automatically zero-copy link existing Qwen3-ASR / Whisper files from SubCast, Capwise, Screen Studio, or Hugging Face cache.",
      comment: "Footer explaining zero-copy local ASR model discovery and privacy"
    )
  }

  static var hubRescanModels: String {
    L10n.string(
      "annotate.ai.hub-rescan-models",
      defaultValue: "Rescan Mac",
      comment: "Button to rescan local disk for existing Qwen3-ASR and Whisper models"
    )
  }

  static func hubReusedFrom(_ source: String) -> String {
    L10n.format(
      "annotate.ai.hub-reused-from",
      defaultValue: "Linked from %@",
      comment: "Badge indicating a local model was zero-copy symlinked from another app. %@ is app name",
      source
    )
  }

  static var hubWordAlignerTitle: String {
    L10n.string(
      "annotate.ai.hub-word-aligner-title",
      defaultValue: "Qwen3 Word-Level Forced Aligner (0.6B)",
      comment: "Toggle title for Qwen3-Forced-Aligner 0.6B word timestamp alignment"
    )
  }

  static var hubWordAlignerDescription: String {
    L10n.string(
      "annotate.ai.hub-word-aligner-description",
      defaultValue: "Refines Qwen3-ASR caption start/end times to 80 ms word boundaries.",
      comment: "Description for Qwen3-Forced-Aligner 0.6B toggle"
    )
  }

  static var hubMirrorFirstTitle: String {
    L10n.string(
      "annotate.ai.hub-mirror-first-title",
      defaultValue: "Prefer Mirror When Downloading Models",
      comment: "Toggle title for preferring hf-mirror.com over huggingface.co"
    )
  }

  static var hubMirrorFirstDescription: String {
    L10n.string(
      "annotate.ai.hub-mirror-first-description",
      defaultValue: "Tries hf-mirror.com first with automatic fallback to huggingface.co and HTTP Range resume.",
      comment: "Toggle description for hf-mirror download preference"
    )
  }

  static var hubDownloadButton: String {
    L10n.string(
      "annotate.ai.hub-download-button",
      defaultValue: "Download",
      comment: "Button to download a local ASR model"
    )
  }

  static var hubCancelButton: String {
    L10n.string(
      "annotate.ai.hub-cancel-button",
      defaultValue: "Cancel",
      comment: "Button to cancel an active model download"
    )
  }

  static var hubRemoveButton: String {
    L10n.string(
      "annotate.ai.hub-remove-button",
      defaultValue: "Remove",
      comment: "Button to remove a downloaded model or symlink"
    )
  }

  static var hubUseForCaptions: String {
    L10n.string(
      "annotate.ai.hub-use-for-captions",
      defaultValue: "Use",
      comment: "Button to select an ASR model as the active caption recognizer"
    )
  }

  static var hubActiveBadge: String {
    L10n.string(
      "annotate.ai.hub-active-badge",
      defaultValue: "Active",
      comment: "Badge indicating the currently active recognizer or provider"
    )
  }

  static var hubCloudASRSubheader: String {
    L10n.string(
      "annotate.ai.hub-cloud-asr-subheader",
      defaultValue: "Cloud Speech Providers",
      comment: "Subheader for Cloud ASR providers in Speech & Caption Models section"
    )
  }

  static var hubPresetsButton: String {
    L10n.string(
      "annotate.ai.hub-presets-button",
      defaultValue: "Add from Provider Presets…",
      comment: "Button opening mainstream LLM/VLM provider preset sheet"
    )
  }

  static var hubFetchModelsButton: String {
    L10n.string(
      "annotate.ai.hub-fetch-models-button",
      defaultValue: "Fetch Models",
      comment: "Button querying /v1/models from an OpenAI-compatible provider"
    )
  }

  static var hubApplyEverywhereButton: String {
    L10n.string(
      "annotate.ai.hub-apply-everywhere-button",
      defaultValue: "Use Across All AI Tasks",
      comment: "Button wiring a configured provider across Assistant, Translation, and Cloud ASR"
    )
  }

  static var hubAPIKeyPlaceholder: String {
    L10n.string(
      "annotate.ai.hub-api-key-placeholder",
      defaultValue: "API Key (stored in macOS Keychain)",
      comment: "Placeholder for API key input field"
    )
  }

  static var hubSaveKeyButton: String {
    L10n.string(
      "annotate.ai.hub-save-key-button",
      defaultValue: "Save",
      comment: "Button saving an API key to Keychain"
    )
  }
}

extension L10n.Translate {
  static var settingsFreeGoogleTitle: String {
    L10n.string(
      "translate.settings-free-google-title",
      defaultValue: "Free Web Translate",
      comment: "Tile title for zero-config free Google + relay web translation"
    )
  }

  static var settingsFreeGoogleSubtitle: String {
    L10n.string(
      "translate.settings-free-google-subtitle",
      defaultValue: "Zero setup, auto relay fallback",
      comment: "Tile subtitle for free Google + relay web translation"
    )
  }

  static var settingsFreeBilibiliTitle: String {
    L10n.string(
      "translate.settings-free-bilibili-title",
      defaultValue: "Index-Translate 35B",
      comment: "Tile title for free Bilibili Index-Translate-35B-A3B model"
    )
  }

  static var settingsFreeBilibiliSubtitle: String {
    L10n.string(
      "translate.settings-free-bilibili-subtitle",
      defaultValue: "Free AI subtitle model, no key",
      comment: "Tile subtitle for free Bilibili Index-Translate-35B-A3B model"
    )
  }

  static var settingsFollowGlobalTitle: String {
    L10n.string(
      "translate.settings-follow-global-title",
      defaultValue: "Global Default AI",
      comment: "Tile title for following global default AI provider in Translation settings"
    )
  }

  static var settingsFollowGlobalSubtitle: String {
    L10n.string(
      "translate.settings-follow-global-subtitle",
      defaultValue: "Follows Settings › AI",
      comment: "Tile subtitle for following global default AI provider"
    )
  }
}

extension L10n.ClipboardLibrary {
  static var preview: String {
    L10n.string(
      "clipboard-library.action.play-video",
      defaultValue: "Preview & Play",
      comment: "Button and context menu item to preview and play a video in Clipboard Library"
    )
  }
}

extension L10n.RockshotSetup {
  static var essentialReadyBadge: String {
    L10n.string(
      "rockshot-setup.checklist.essential-ready",
      defaultValue: "Essentials Ready",
      comment: "Badge shown in Onboarding permissions step when required permissions are granted"
    )
  }

  static var autoAdvanceLiveHint: String {
    L10n.string(
      "rockshot-setup.waiting.auto-advance-hint",
      defaultValue: "Listening live — advances automatically once switched on",
      comment: "Live indicator below Open System Settings button in Onboarding permissions step"
    )
  }

  static var accessibilitySmartBody: String {
    L10n.string(
      "rockshot-setup.accessibility.smart-body",
      defaultValue: "Powers Smart Auto-Zoom click tracking, global shortcuts, and Return-to-paste in Clipboard.",
      comment: "Clear explanation of what Accessibility unlocks in Rockshot"
    )
  }

  static var microphoneTitle: String {
    L10n.string(
      "rockshot-setup.microphone.title",
      defaultValue: "Record voiceover & auto-captions",
      comment: "Stage title for Microphone permission"
    )
  }

  static var microphoneBody: String {
    L10n.string(
      "rockshot-setup.microphone.body",
      defaultValue: "Captures your voice in screen recordings and generates Qwen3 subtitles automatically.",
      comment: "Stage body for Microphone permission"
    )
  }

  static var microphoneAllow: String {
    L10n.string(
      "rockshot-setup.microphone.allow",
      defaultValue: "Allow Microphone",
      comment: "Button to request Microphone access"
    )
  }

  static var microphoneDoneTitle: String {
    L10n.string(
      "rockshot-setup.microphone.done-title",
      defaultValue: "Microphone is ready",
      comment: "Done title for Microphone permission"
    )
  }

  static var microphoneDoneBody: String {
    L10n.string(
      "rockshot-setup.microphone.done-body",
      defaultValue: "Voiceover and automatic captions are ready whenever you record.",
      comment: "Done body for Microphone permission"
    )
  }

  static var completionSmartVideoDetail: String {
    L10n.string(
      "rockshot-setup.completion.smart-video-detail",
      defaultValue: "60 FPS recording with automatic Smart Zoom and Qwen3 captions.",
      comment: "Completion screen card detail for screen recording"
    )
  }

  static var completionClipboardHubTitle: String {
    L10n.string(
      "rockshot-setup.completion.clipboard-title",
      defaultValue: "Instant Clipboard & Video Shelf",
      comment: "Completion screen card title for Clipboard Library"
    )
  }

  static var completionClipboardHubDetail: String {
    L10n.string(
      "rockshot-setup.completion.clipboard-detail",
      defaultValue: "Search text, images, colors, and play copied videos inline.",
      comment: "Completion screen card detail for Clipboard Library"
    )
  }

  static var prefsEssentialSection: String {
    L10n.string(
      "rockshot-setup.prefs.essential-section",
      defaultValue: "Essential Permissions",
      comment: "Section header in Settings › Permissions for required permissions"
    )
  }

  static var prefsRecommendedSection: String {
    L10n.string(
      "rockshot-setup.prefs.recommended-section",
      defaultValue: "Smart Features & Optional",
      comment: "Section header in Settings › Permissions for recommended and optional permissions"
    )
  }

  static var prefsBannerReadyTitle: String {
    L10n.string(
      "rockshot-setup.prefs.banner-ready-title",
      defaultValue: "Core permissions are active",
      comment: "Top banner title in Settings › Permissions when required permissions are granted"
    )
  }

  static var prefsBannerReadySubtitle: String {
    L10n.string(
      "rockshot-setup.prefs.banner-ready-subtitle",
      defaultValue: "Status updates live in real time whenever you change switches in macOS System Settings.",
      comment: "Top banner subtitle in Settings › Permissions when ready"
    )
  }

  static var prefsBannerActionTitle: String {
    L10n.string(
      "rockshot-setup.prefs.banner-action-title",
      defaultValue: "Finish granting essential permissions",
      comment: "Top banner title in Settings › Permissions when an essential permission is missing"
    )
  }

  static var prefsBannerActionSubtitle: String {
    L10n.string(
      "rockshot-setup.prefs.banner-action-subtitle",
      defaultValue: "Allow Screen Recording and Clipboard Access so captures and clipboard history work seamlessly.",
      comment: "Top banner subtitle in Settings › Permissions when action is needed"
    )
  }

  static var prefsScreenDetail: String {
    L10n.string(
      "rockshot-setup.prefs.screen-detail",
      defaultValue: "Required for area screenshots, scrolling capture, OCR, and 60 FPS screen recording.",
      comment: "Row description for Screen Recording in Settings › Permissions"
    )
  }

  static var grantNowButton: String {
    L10n.string(
      "rockshot-setup.prefs.grant-now",
      defaultValue: "Allow…",
      comment: "Primary button in Settings › Permissions row to request a permission"
    )
  }
}
