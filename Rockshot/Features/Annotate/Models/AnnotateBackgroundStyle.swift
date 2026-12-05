//
//  AnnotateBackgroundStyle.swift
//  Rockshot
//
//  Background style types and presets for annotation canvas
//

import Foundation
import SwiftUI

/// Background style types
nonisolated enum BackgroundStyle: Equatable, Sendable {
  case none
  case gradient(GradientPreset)
  case wallpaper(URL)
  case blurred(URL)
  case solidColor(Color)

  var supportsBlurredBackgroundEffect: Bool {
    switch self {
    case .wallpaper, .blurred, .solidColor:
      true
    case .none, .gradient:
      false
    }
  }

  var blurredEffectImageURL: URL? {
    switch self {
    case .wallpaper(let url), .blurred(let url):
      url
    case .none, .gradient, .solidColor:
      nil
    }
  }
}

/// Blur presets for applying a soft effect to the selected background layer.
nonisolated enum BlurredBackgroundEffect: String, CaseIterable, Identifiable, Codable, Equatable, Sendable {
  case soft
  case frosted
  case vivid
  case dim

  var id: String {
    rawValue
  }

  var displayName: String {
    switch self {
    case .soft:
      L10n.AnnotateUI.blurredBackgroundSoft
    case .frosted:
      L10n.AnnotateUI.blurredBackgroundFrosted
    case .vivid:
      L10n.AnnotateUI.blurredBackgroundVivid
    case .dim:
      L10n.AnnotateUI.blurredBackgroundDim
    }
  }

  var blurRadius: CGFloat {
    switch self {
    case .soft:
      18
    case .frosted:
      30
    case .vivid:
      22
    case .dim:
      24
    }
  }

  var saturation: Double {
    switch self {
    case .soft:
      1.0
    case .frosted:
      0.85
    case .vivid:
      1.35
    case .dim:
      0.9
    }
  }

  var brightness: Double {
    switch self {
    case .soft:
      0
    case .frosted:
      0.06
    case .vivid:
      0.02
    case .dim:
      -0.06
    }
  }

  var tintColor: Color {
    switch self {
    case .soft, .frosted:
      .white
    case .vivid:
      .orange
    case .dim:
      .black
    }
  }

  var tintOpacity: Double {
    switch self {
    case .soft:
      0.08
    case .frosted:
      0.28
    case .vivid:
      0.10
    case .dim:
      0.24
    }
  }
}

/// Curated backdrop presets. Raw values persist in canvas presets and sessions,
/// so the eight original cases keep their names. The look lives in `BackdropSpec`
/// (AnnotateBackdrop.swift); `.auto` resolves against the current screenshot.
nonisolated enum GradientPreset: String, CaseIterable, Identifiable, Sendable {
  case auto
  case aurora, nebula, dusk, ember, ocean
  case lagoon, bloom, glacier, citrus, meadow
  case pinkOrange, bluePurple, greenBlue, orangeRed, purplePink
  case blueGreen, yellowOrange, cyanBlue, rosewater, graphite
  case midnight, paper, mist, sand

  var id: String {
    rawValue
  }

  /// Presets whose look does not depend on an image. Video backgrounds use these.
  static var imageIndependentCases: [GradientPreset] {
    allCases.filter { $0 != .auto }
  }

  /// Two representative colors for consumers that can only draw a linear gradient.
  var colors: [Color] {
    spec.representativeColors.map(\.color)
  }
}

/// Edge treatment drawn around the screenshot on top of the backdrop.
nonisolated enum CanvasFrameStyle: String, CaseIterable, Identifiable, Codable, Sendable {
  case none
  /// 1pt dark hairline, like a window edge.
  case hairline
  /// Translucent light rim outside the screenshot, like a glass bezel.
  case glass

  var id: String {
    rawValue
  }

  var displayName: String {
    switch self {
    case .none: L10n.Common.none
    case .hairline: L10n.AnnotateBackdrop.frameHairline
    case .glass: L10n.AnnotateBackdrop.frameGlass
    }
  }

  /// Width of the glass rim, in image points. Scales with the screenshot so presets keep
  /// the same visual weight on small and large captures.
  static func glassRimWidth(for imageSize: CGSize) -> CGFloat {
    min(max(min(imageSize.width, imageSize.height) * 0.014, 4), 16)
  }

  /// Extra space the frame takes outside the screenshot.
  func outset(for imageSize: CGSize) -> CGFloat {
    self == .glass ? Self.glassRimWidth(for: imageSize) : 0
  }
}

/// Image alignment within background
nonisolated enum ImageAlignment: String, CaseIterable, Sendable {
  case topLeft, top, topRight
  case left, center, right
  case bottomLeft, bottom, bottomRight
}

/// Predefined wallpaper presets (abstract gradient patterns)
nonisolated enum WallpaperPreset: String, CaseIterable, Identifiable {
  case oceanBreeze
  case sunsetGlow
  case forestMist

  var id: String {
    rawValue
  }

  var displayName: String {
    switch self {
    case .oceanBreeze: L10n.AnnotateContext.wallpaperOcean
    case .sunsetGlow: L10n.AnnotateContext.wallpaperSunset
    case .forestMist: L10n.AnnotateContext.wallpaperForest
    }
  }

  var colors: [Color] {
    switch self {
    case .oceanBreeze: [
        Color(red: 0.1, green: 0.4, blue: 0.6),
        Color(red: 0.2, green: 0.6, blue: 0.8),
        Color(red: 0.4, green: 0.8, blue: 0.9),
      ]
    case .sunsetGlow: [
        Color(red: 0.9, green: 0.3, blue: 0.2),
        Color(red: 0.95, green: 0.5, blue: 0.3),
        Color(red: 1.0, green: 0.7, blue: 0.4),
      ]
    case .forestMist: [
        Color(red: 0.1, green: 0.3, blue: 0.2),
        Color(red: 0.2, green: 0.5, blue: 0.3),
        Color(red: 0.4, green: 0.7, blue: 0.5),
      ]
    }
  }

  var gradient: LinearGradient {
    LinearGradient(colors: colors, startPoint: .top, endPoint: .bottom)
  }
}

/// Orientation for fixed aspect ratio presets.
nonisolated enum AspectRatioOrientation: String, CaseIterable, Identifiable, Sendable {
  case horizontal
  case vertical

  var id: String {
    rawValue
  }

  var systemImageName: String {
    switch self {
    case .horizontal:
      "rectangle"
    case .vertical:
      "rectangle.portrait"
    }
  }
}

/// Aspect ratio options for export.
nonisolated enum AspectRatioOption: String, CaseIterable, Identifiable, Sendable {
  case auto = "Auto"
  case free = "Free"
  case square = "1:1"
  case ratio4x3 = "4:3"
  case ratio3x2 = "3:2"
  case ratio16x9 = "16:9"
  case ratio5x4 = "5:4"
  case ratio2x1 = "2:1"

  var id: String {
    rawValue
  }

  var displayName: String {
    switch self {
    case .auto:
      L10n.Common.original
    case .free:
      L10n.Common.free
    case .square, .ratio4x3, .ratio16x9, .ratio3x2, .ratio5x4, .ratio2x1:
      rawValue
    }
  }

  /// Ratios the video export offers. 5:4 and 2:1 have no video dimension preset.
  static var videoCases: [AspectRatioOption] {
    [.auto, .free, .square, .ratio4x3, .ratio3x2, .ratio16x9]
  }

  var supportsOrientation: Bool {
    switch self {
    case .ratio4x3, .ratio16x9, .ratio3x2, .ratio5x4, .ratio2x1:
      true
    case .auto, .free, .square:
      false
    }
  }

  func effectiveDisplayName(orientation: AspectRatioOrientation) -> String {
    guard orientation == .vertical else {
      return displayName
    }

    switch self {
    case .ratio4x3:
      return "3:4"
    case .ratio3x2:
      return "2:3"
    case .ratio16x9:
      return "9:16"
    case .ratio5x4:
      return "4:5"
    case .ratio2x1:
      return "1:2"
    case .auto, .free, .square:
      return displayName
    }
  }

  func targetRatio(
    for foregroundSize: CGSize,
    orientation: AspectRatioOrientation = .horizontal
  ) -> CGFloat? {
    let baseRatio: CGFloat?
    switch self {
    case .auto:
      guard foregroundSize.width > 0, foregroundSize.height > 0 else { return nil }
      baseRatio = foregroundSize.width / foregroundSize.height
    case .free:
      baseRatio = nil
    case .square:
      baseRatio = 1
    case .ratio4x3:
      baseRatio = 4.0 / 3.0
    case .ratio16x9:
      baseRatio = 16.0 / 9.0
    case .ratio3x2:
      baseRatio = 3.0 / 2.0
    case .ratio5x4:
      baseRatio = 5.0 / 4.0
    case .ratio2x1:
      baseRatio = 2
    }

    guard let baseRatio else { return nil }
    if supportsOrientation, orientation == .vertical {
      return 1 / baseRatio
    }
    return baseRatio
  }

  func canvasSize(
    for foregroundSize: CGSize,
    padding: CGFloat,
    alignmentSpace: CGFloat,
    orientation: AspectRatioOrientation = .horizontal
  ) -> CGSize {
    let normalizedWidth = max(foregroundSize.width, 1)
    let normalizedHeight = max(foregroundSize.height, 1)
    let minimumWidth = normalizedWidth + max(padding, 0) * 2 + max(alignmentSpace, 0)
    let minimumHeight = normalizedHeight + max(padding, 0) * 2 + max(alignmentSpace, 0)

    guard let targetRatio = targetRatio(
      for: CGSize(width: normalizedWidth, height: normalizedHeight),
      orientation: orientation
    ),
      targetRatio > 0 else {
      return CGSize(width: minimumWidth, height: minimumHeight)
    }

    let minimumRatio = minimumWidth / minimumHeight
    if minimumRatio < targetRatio {
      return CGSize(width: minimumHeight * targetRatio, height: minimumHeight)
    }

    return CGSize(width: minimumWidth, height: minimumWidth / targetRatio)
  }
}
