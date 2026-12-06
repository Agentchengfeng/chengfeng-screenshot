//
//  L10n+RecordingUX.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on Foundation and L10n.string/format table routing (`recording-toolbar.` / `recording.` -> Features/Recording.xcstrings).
 * [OUTPUT]: Provides L10n.RecordingUX localized copy for mic fallback banners, muted-mic warning, countdown, clean-stage desktop shield, and redo-take confirmation.
 * [POS]: Recording-local localization extension keeping Recording UX strings isolated without touching shared L10n.swift.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation

nonisolated extension L10n {
  enum RecordingUX {
    static var micPermissionFallbackBanner: String {
      L10n.string(
        "recording-toolbar.ux.mic-permission-fallback",
        defaultValue: "Microphone access is off — no voice or captions · Click to grant",
        comment: "Clickable amber status pill shown on pre-record toolbar when microphone permission is denied or restricted"
      )
    }

    static var micNoDeviceFallbackBanner: String {
      L10n.string(
        "recording-toolbar.ux.mic-no-device-fallback",
        defaultValue: "No microphone input detected — recording system audio only",
        comment: "Amber status pill shown on pre-record toolbar when zero audio input devices exist"
      )
    }

    static var cameraPermissionFallbackBanner: String {
      L10n.string(
        "recording-toolbar.ux.camera-permission-fallback",
        defaultValue: "Camera access is off · Click to open System Settings",
        comment: "Clickable amber status pill shown on pre-record toolbar when camera permission is denied"
      )
    }

    static var mutedMicWarningBanner: String {
      L10n.string(
        "recording-toolbar.ux.muted-mic-warning",
        defaultValue: "No microphone audio detected · Check mute switch or input device",
        comment: "Gentle warning pill on recording status bar when mic RMS stays below -58 dBFS for the first 5 seconds"
      )
    }

    static var preparationSectionTitle: String {
      L10n.string(
        "recording-toolbar.ux.preparation-section",
        defaultValue: "Preparation & Stage",
        comment: "Section header in recording toolbar options menu for countdown and clean-stage desktop icon hiding"
      )
    }

    static var countdownTitle: String {
      L10n.string(
        "recording-toolbar.ux.countdown-title",
        defaultValue: "Countdown",
        comment: "Label for pre-record countdown duration setting"
      )
    }

    static var countdownDescription: String {
      L10n.string(
        "recording-toolbar.ux.countdown-description",
        defaultValue: "Show a skippable 3 · 2 · 1 countdown before recording begins",
        comment: "Description for pre-record countdown duration setting in Preferences"
      )
    }

    static var countdownOff: String {
      L10n.string(
        "recording-toolbar.ux.countdown-0s",
        defaultValue: "0s",
        comment: "Immediate start option (0 seconds countdown)"
      )
    }

    static var countdownThreeSeconds: String {
      L10n.string(
        "recording-toolbar.ux.countdown-3s",
        defaultValue: "3s",
        comment: "3-second preparation countdown option"
      )
    }

    static var countdownSkipCancelHint: String {
      L10n.string(
        "recording-toolbar.ux.countdown-hint",
        defaultValue: "Click or press Space to start now · Esc to cancel",
        comment: "Hint text under the 3-2-1 recording countdown pill"
      )
    }

    static var countdownReadyBadge: String {
      L10n.string(
        "recording-toolbar.ux.countdown-ready",
        defaultValue: "Get Ready",
        comment: "Top caption inside the 3-2-1 recording countdown pill"
      )
    }

    static var hideDesktopIconsTitle: String {
      L10n.string(
        "recording-toolbar.ux.hide-desktop-icons",
        defaultValue: "Hide Desktop Icons",
        comment: "Toggle title to hide desktop icons during screen recording"
      )
    }

    static var hideDesktopIconsDescription: String {
      L10n.string(
        "recording-toolbar.ux.hide-desktop-icons-description",
        defaultValue: "Instantly cover desktop clutter with your current wallpaper while recording",
        comment: "Description for instant wallpaper-shield desktop icon hiding during recording"
      )
    }

    static var restartWithShortcutTooltip: String {
      L10n.string(
        "recording-toolbar.ux.restart-shortcut-tooltip",
        defaultValue: "Redo take (⌘⇧R)",
        comment: "Tooltip for 1-click Restart / Redo Take button on recording status bar"
      )
    }

    static var restartConfirmInline: String {
      L10n.string(
        "recording-toolbar.ux.restart-confirm-inline",
        defaultValue: "Click again to redo (⌘⇧R)",
        comment: "Inline two-click confirmation label on recording status bar when elapsed > 10s"
      )
    }

    static var deleteConfirmInline: String {
      L10n.string(
        "recording-toolbar.ux.delete-confirm-inline",
        defaultValue: "Click again to discard",
        comment: "Inline two-click confirmation label for discarding an active recording"
      )
    }

    static var micLiveMeterHint: String {
      L10n.string(
        "recording-toolbar.ux.mic-live-meter-hint",
        defaultValue: "Live mic check active",
        comment: "Tooltip suffix indicating pre-record live voice level meter is active"
      )
    }

    static var webcamTitle: String {
      L10n.string(
        "recording-toolbar.ux.webcam-title",
        defaultValue: "Camera Overlay",
        comment: "Accessibility label for webcam overlay button"
      )
    }
  }
}
