//
//  L10n+AnnotateAdjust.swift
//  Rockshot
//
//  Strings for the Annotate image adjustments section (sliders, filter presets).
//

import Foundation

extension L10n {
  nonisolated enum AnnotateAdjust {
    static var section: String {
      string(
        "annotate.adjust.section",
        defaultValue: "Adjust",
        comment: "Annotate sidebar section title for image adjustments (brightness, contrast, filters)"
      )
    }
    static var reset: String {
      string(
        "annotate.adjust.reset",
        defaultValue: "Reset",
        comment: "Button that resets all image adjustments and filters to the original image"
      )
    }
    static var resetHelp: String {
      string(
        "annotate.adjust.reset-help",
        defaultValue: "Restore the original image",
        comment: "Tooltip for the reset button in the image adjustments section"
      )
    }
    static var brightness: String {
      string(
        "annotate.adjust.brightness",
        defaultValue: "Brightness",
        comment: "Image adjustment slider label"
      )
    }
    static var contrast: String {
      string(
        "annotate.adjust.contrast",
        defaultValue: "Contrast",
        comment: "Image adjustment slider label"
      )
    }
    static var saturation: String {
      string(
        "annotate.adjust.saturation",
        defaultValue: "Saturation",
        comment: "Image adjustment slider label"
      )
    }
    static var sharpness: String {
      string(
        "annotate.adjust.sharpness",
        defaultValue: "Sharpness",
        comment: "Image adjustment slider label"
      )
    }
    static var filters: String {
      string(
        "annotate.adjust.filters",
        defaultValue: "Filters",
        comment: "Label above the filter preset thumbnails in the image adjustments section"
      )
    }
    static var presetOriginal: String {
      string(
        "annotate.adjust.preset.original",
        defaultValue: "Original",
        comment: "Filter preset: no filter"
      )
    }
    static var presetVivid: String {
      string(
        "annotate.adjust.preset.vivid",
        defaultValue: "Vivid",
        comment: "Filter preset name: more vibrant colors"
      )
    }
    static var presetMono: String {
      string(
        "annotate.adjust.preset.mono",
        defaultValue: "Mono",
        comment: "Filter preset name: black and white"
      )
    }
    static var presetNoir: String {
      string(
        "annotate.adjust.preset.noir",
        defaultValue: "Noir",
        comment: "Filter preset name: high-contrast black and white"
      )
    }
    static var presetTonal: String {
      string(
        "annotate.adjust.preset.tonal",
        defaultValue: "Tonal",
        comment: "Filter preset name: soft black and white"
      )
    }
    static var presetSepia: String {
      string(
        "annotate.adjust.preset.sepia",
        defaultValue: "Sepia",
        comment: "Filter preset name: brownish vintage tone"
      )
    }
    static var presetChrome: String {
      string(
        "annotate.adjust.preset.chrome",
        defaultValue: "Chrome",
        comment: "Filter preset name: punchy, high-saturation look"
      )
    }
    static var presetFade: String {
      string(
        "annotate.adjust.preset.fade",
        defaultValue: "Fade",
        comment: "Filter preset name: washed-out colors"
      )
    }
    static var presetInstant: String {
      string(
        "annotate.adjust.preset.instant",
        defaultValue: "Instant",
        comment: "Filter preset name: instant-camera look"
      )
    }
    static var presetProcess: String {
      string(
        "annotate.adjust.preset.process",
        defaultValue: "Process",
        comment: "Filter preset name: cool cross-processed look"
      )
    }
    static var presetTransfer: String {
      string(
        "annotate.adjust.preset.transfer",
        defaultValue: "Transfer",
        comment: "Filter preset name: warm vintage look"
      )
    }
    static var exposure: String {
      string(
        "annotate.adjust.exposure",
        defaultValue: "Exposure",
        comment: "Image adjustment slider label: overall exposure in EV"
      )
    }
    static var highlights: String {
      string(
        "annotate.adjust.highlights",
        defaultValue: "Highlights",
        comment: "Image adjustment slider label: brightness of the bright tones"
      )
    }
    static var shadows: String {
      string(
        "annotate.adjust.shadows",
        defaultValue: "Shadows",
        comment: "Image adjustment slider label: brightness of the dark tones"
      )
    }
    static var whites: String {
      string(
        "annotate.adjust.whites",
        defaultValue: "Whites",
        comment: "Image adjustment slider label: white point"
      )
    }
    static var blacks: String {
      string(
        "annotate.adjust.blacks",
        defaultValue: "Blacks",
        comment: "Image adjustment slider label: black point"
      )
    }
    static var temperature: String {
      string(
        "annotate.adjust.temperature",
        defaultValue: "Temperature",
        comment: "Image adjustment slider label: color temperature (cooler/warmer)"
      )
    }
    static var tint: String {
      string(
        "annotate.adjust.tint",
        defaultValue: "Tint",
        comment: "Image adjustment slider label: green/magenta tint"
      )
    }
    static var vibrance: String {
      string(
        "annotate.adjust.vibrance",
        defaultValue: "Vibrance",
        comment: "Image adjustment slider label: boosts muted colors"
      )
    }
    static var clarity: String {
      string(
        "annotate.adjust.clarity",
        defaultValue: "Clarity",
        comment: "Image adjustment slider label: local mid-tone contrast"
      )
    }
    static var vignette: String {
      string(
        "annotate.adjust.vignette",
        defaultValue: "Vignette",
        comment: "Image adjustment slider label: darkens or lightens the image corners"
      )
    }
    static var intensity: String {
      string(
        "annotate.adjust.intensity",
        defaultValue: "Intensity",
        comment: "Slider label: strength of the selected filter preset"
      )
    }
    static var groupLight: String {
      string(
        "annotate.adjust.group.light",
        defaultValue: "Light",
        comment: "Image adjustments group title: exposure, contrast, highlights, shadows"
      )
    }
    static var groupColor: String {
      string(
        "annotate.adjust.group.color",
        defaultValue: "Color",
        comment: "Image adjustments group title: temperature, tint, vibrance, saturation"
      )
    }
    static var groupEffects: String {
      string(
        "annotate.adjust.group.effects",
        defaultValue: "Effects",
        comment: "Image adjustments group title: clarity, sharpness, vignette"
      )
    }
    static var groupResetHelp: String {
      string(
        "annotate.adjust.group.reset-help",
        defaultValue: "Reset this group",
        comment: "Tooltip for the button that resets one group of image adjustment sliders"
      )
    }
    static var sliderResetHelp: String {
      string(
        "annotate.adjust.slider.reset-help",
        defaultValue: "Double-click to reset",
        comment: "Tooltip on an image adjustment slider: double-click resets it"
      )
    }
    static var presetWarm: String {
      string(
        "annotate.adjust.preset.warm",
        defaultValue: "Warm",
        comment: "Filter preset name: warmer, golden tones"
      )
    }
    static var presetCool: String {
      string(
        "annotate.adjust.preset.cool",
        defaultValue: "Cool",
        comment: "Filter preset name: cooler, bluish tones"
      )
    }
    static var presetDramatic: String {
      string(
        "annotate.adjust.preset.dramatic",
        defaultValue: "Dramatic",
        comment: "Filter preset name: punchy contrast with dark corners"
      )
    }
    static var presetMatte: String {
      string(
        "annotate.adjust.preset.matte",
        defaultValue: "Matte",
        comment: "Filter preset name: lifted blacks, soft muted look"
      )
    }
  }
}
