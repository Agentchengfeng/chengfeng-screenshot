//
//  AnnotateCanvasPreset.swift
//  Rockshot
//
//  User-defined presets for annotate canvas effects
//

import AppKit
import Foundation
import SwiftUI

struct AnnotateCanvasPreset: Identifiable, Codable, Equatable {
  var id: UUID
  var name: String
  var payload: AnnotateCanvasPresetPayload
  var createdAt: Date
  var updatedAt: Date

  init(
    id: UUID = UUID(),
    name: String,
    payload: AnnotateCanvasPresetPayload,
    createdAt: Date = Date(),
    updatedAt: Date = Date()
  ) {
    self.id = id
    self.name = name
    self.payload = payload
    self.createdAt = createdAt
    self.updatedAt = updatedAt
  }
}

struct AnnotateCanvasPresetPayload: Codable, Equatable {
  var backgroundStyle: CodableBackgroundStyle
  var isBlurredBackgroundEnabled: Bool
  var blurredBackgroundEffect: BlurredBackgroundEffect
  var padding: CGFloat
  var shadowIntensity: CGFloat
  var cornerRadius: CGFloat
  /// nil = automatic (concentric). Presets saved before this setting decode as automatic.
  var outerCornerRadius: CGFloat?
  var autoBalance: Bool
  var inset: CGFloat
  var frameStyle: CanvasFrameStyle
  var aspectRatio: AspectRatioOption
  var aspectRatioOrientation: AspectRatioOrientation

  init(
    backgroundStyle: CodableBackgroundStyle,
    isBlurredBackgroundEnabled: Bool = false,
    blurredBackgroundEffect: BlurredBackgroundEffect = .soft,
    padding: CGFloat,
    shadowIntensity: CGFloat,
    cornerRadius: CGFloat,
    outerCornerRadius: CGFloat? = nil,
    autoBalance: Bool = true,
    inset: CGFloat = 0,
    frameStyle: CanvasFrameStyle = .none,
    aspectRatio: AspectRatioOption = .auto,
    aspectRatioOrientation: AspectRatioOrientation = .horizontal
  ) {
    self.backgroundStyle = backgroundStyle
    self.isBlurredBackgroundEnabled = isBlurredBackgroundEnabled
    self.blurredBackgroundEffect = blurredBackgroundEffect
    self.padding = padding
    self.shadowIntensity = shadowIntensity
    self.cornerRadius = cornerRadius
    self.outerCornerRadius = outerCornerRadius
    self.autoBalance = autoBalance
    self.inset = inset
    self.frameStyle = frameStyle
    self.aspectRatio = aspectRatio
    self.aspectRatioOrientation = aspectRatioOrientation
  }

  enum CodingKeys: String, CodingKey {
    case backgroundStyle
    case isBlurredBackgroundEnabled
    case blurredBackgroundEffect
    case padding
    case shadowIntensity
    case cornerRadius
    case outerCornerRadius
    case autoBalance
    case inset
    case frameStyle
    case aspectRatio
    case aspectRatioOrientation
  }

  init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    backgroundStyle = try container.decode(CodableBackgroundStyle.self, forKey: .backgroundStyle)
    isBlurredBackgroundEnabled = try container.decodeIfPresent(Bool.self, forKey: .isBlurredBackgroundEnabled)
      ?? (backgroundStyle.kind == .blurred)
    let rawBlurredBackgroundEffect = try container.decodeIfPresent(String.self, forKey: .blurredBackgroundEffect)
    blurredBackgroundEffect = rawBlurredBackgroundEffect.flatMap(BlurredBackgroundEffect.init(rawValue:)) ?? .soft
    padding = try container.decode(CGFloat.self, forKey: .padding)
    shadowIntensity = try container.decode(CGFloat.self, forKey: .shadowIntensity)
    cornerRadius = try container.decode(CGFloat.self, forKey: .cornerRadius)
    outerCornerRadius = try container.decodeIfPresent(CGFloat.self, forKey: .outerCornerRadius)
    // Presets saved before these settings existed keep the old look: balance on, no frame.
    autoBalance = try container.decodeIfPresent(Bool.self, forKey: .autoBalance) ?? true
    inset = try container.decodeIfPresent(CGFloat.self, forKey: .inset) ?? 0
    let rawFrameStyle = try container.decodeIfPresent(String.self, forKey: .frameStyle)
    frameStyle = rawFrameStyle.flatMap(CanvasFrameStyle.init(rawValue:)) ?? .none
    let rawAspectRatio = try container.decodeIfPresent(String.self, forKey: .aspectRatio)
    aspectRatio = rawAspectRatio.flatMap(AspectRatioOption.init(rawValue:)) ?? .auto
    let rawAspectRatioOrientation = try container.decodeIfPresent(String.self, forKey: .aspectRatioOrientation)
    aspectRatioOrientation = rawAspectRatioOrientation.flatMap(AspectRatioOrientation.init(rawValue:)) ?? .horizontal
  }

  func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(backgroundStyle, forKey: .backgroundStyle)
    try container.encode(isBlurredBackgroundEnabled, forKey: .isBlurredBackgroundEnabled)
    try container.encode(blurredBackgroundEffect.rawValue, forKey: .blurredBackgroundEffect)
    try container.encode(padding, forKey: .padding)
    try container.encode(shadowIntensity, forKey: .shadowIntensity)
    try container.encode(cornerRadius, forKey: .cornerRadius)
    try container.encodeIfPresent(outerCornerRadius, forKey: .outerCornerRadius)
    try container.encode(autoBalance, forKey: .autoBalance)
    try container.encode(inset, forKey: .inset)
    try container.encode(frameStyle.rawValue, forKey: .frameStyle)
    try container.encode(aspectRatio.rawValue, forKey: .aspectRatio)
    try container.encode(aspectRatioOrientation.rawValue, forKey: .aspectRatioOrientation)
  }

  func approximatelyEquals(
    _ other: AnnotateCanvasPresetPayload,
    tolerance: CGFloat = 0.0001
  ) -> Bool {
    let blurEnabledMatches = isBlurredBackgroundEnabled == other.isBlurredBackgroundEnabled
    let blurredEffectMatches = isBlurredBackgroundEnabled
      ? blurredBackgroundEffect == other.blurredBackgroundEffect
      : true

    return backgroundStyle == other.backgroundStyle &&
      blurEnabledMatches &&
      blurredEffectMatches &&
      abs(padding - other.padding) <= tolerance &&
      abs(shadowIntensity - other.shadowIntensity) <= tolerance &&
      abs(cornerRadius - other.cornerRadius) <= tolerance &&
      outerCornerMatches(other, tolerance: tolerance) &&
      autoBalance == other.autoBalance &&
      abs(inset - other.inset) <= tolerance &&
      frameStyle == other.frameStyle &&
      aspectRatio == other.aspectRatio &&
      aspectRatioOrientation == other.aspectRatioOrientation
  }
}

extension AnnotateCanvasPresetPayload {
  /// The renderer's view of this payload. One mapping for presets, auto-apply and Beautify.
  var canvasEffects: AnnotationCanvasEffects {
    let style = backgroundStyle.toBackgroundStyle()
    return AnnotationCanvasEffects(
      backgroundStyle: style,
      isBlurredBackgroundEnabled: isBlurredBackgroundEnabled && style.supportsBlurredBackgroundEffect,
      blurredBackgroundEffect: blurredBackgroundEffect,
      padding: padding,
      inset: inset,
      autoBalance: autoBalance,
      frameStyle: frameStyle,
      shadowIntensity: shadowIntensity,
      cornerRadius: cornerRadius,
      outerCornerRadius: outerCornerRadius,
      imageAlignment: .center,
      aspectRatio: aspectRatio,
      aspectRatioOrientation: aspectRatioOrientation
    )
  }
}

extension AnnotateCanvasPresetPayload {
  fileprivate func outerCornerMatches(_ other: AnnotateCanvasPresetPayload, tolerance: CGFloat) -> Bool {
    switch (outerCornerRadius, other.outerCornerRadius) {
    case (nil, nil): return true
    case let (lhs?, rhs?): return abs(lhs - rhs) <= tolerance
    default: return false
    }
  }
}

nonisolated struct CodableBackgroundStyle: Codable, Equatable {
  enum Kind: String, Codable {
    case none
    case gradient
    case wallpaper
    case blurred
    case solidColor
  }

  var kind: Kind
  var gradientPresetRawValue: String?
  var urlString: String?
  var solidColorRGBA: RGBAColor?

  init?(from backgroundStyle: BackgroundStyle) {
    switch backgroundStyle {
    case .none:
      kind = .none
      gradientPresetRawValue = nil
      urlString = nil
      solidColorRGBA = nil
    case .gradient(let preset):
      kind = .gradient
      gradientPresetRawValue = preset.rawValue
      urlString = nil
      solidColorRGBA = nil
    case .wallpaper(let url):
      kind = .wallpaper
      gradientPresetRawValue = nil
      urlString = url.absoluteString
      solidColorRGBA = nil
    case .blurred(let url):
      kind = .blurred
      gradientPresetRawValue = nil
      urlString = url.absoluteString
      solidColorRGBA = nil
    case .solidColor(let color):
      guard let rgba = RGBAColor(color: color) else { return nil }
      kind = .solidColor
      gradientPresetRawValue = nil
      urlString = nil
      solidColorRGBA = rgba
    }
  }

  func toBackgroundStyle() -> BackgroundStyle {
    switch kind {
    case .none:
      return .none
    case .gradient:
      guard let raw = gradientPresetRawValue,
            let preset = GradientPreset(rawValue: raw) else {
        return .none
      }
      return .gradient(preset)
    case .wallpaper:
      guard let urlString,
            let url = URL(string: urlString) else {
        return .none
      }
      return .wallpaper(url)
    case .blurred:
      guard let urlString,
            let url = URL(string: urlString) else {
        return .none
      }
      return .blurred(url)
    case .solidColor:
      guard let solidColorRGBA else {
        return .none
      }
      return .solidColor(solidColorRGBA.color)
    }
  }
}

nonisolated struct RGBAColor: Codable, Equatable {
  var red: Double
  var green: Double
  var blue: Double
  var alpha: Double

  init(red: Double, green: Double, blue: Double, alpha: Double) {
    self.red = min(max(red, 0), 1)
    self.green = min(max(green, 0), 1)
    self.blue = min(max(blue, 0), 1)
    self.alpha = min(max(alpha, 0), 1)
  }

  init?(color: Color) {
    guard let srgb = NSColor(color).usingColorSpace(.sRGB) else {
      return nil
    }

    self.init(
      red: Double(srgb.redComponent),
      green: Double(srgb.greenComponent),
      blue: Double(srgb.blueComponent),
      alpha: Double(srgb.alphaComponent)
    )
  }

  var color: Color {
    Color(
      nsColor: NSColor(
        srgbRed: red,
        green: green,
        blue: blue,
        alpha: alpha
      )
    )
  }
}
