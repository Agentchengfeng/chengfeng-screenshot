//
//  AnnotateImageModels.swift
//  RockshotCLIProtocol
//
//  Wire models for `image.annotate`: headless screenshot beautification, step
//  counters, OCR/coordinate highlight boxes, callout bubbles, arrows and chat redaction.
//

import Foundation

/// Numbered step badge (`1@420,130` or `1@立即更新`).
public struct CLIStepBadgeSpec: Codable, Sendable, Equatable {
  public let number: Int
  /// Either `"x,y"`, `"x,y,w,h"`, or visible UI text matched via Vision OCR.
  public let target: String

  public init(number: Int, target: String) {
    self.number = number
    self.target = target
  }
}

/// Speech-bubble callout (`点击这里更新@立即更新` or `说明文字@320,180`).
public struct CLICalloutSpec: Codable, Sendable, Equatable {
  public let text: String
  public let target: String

  public init(text: String, target: String) {
    self.text = text
    self.target = target
  }
}

public struct AnnotateImageParams: Codable, Sendable, Equatable {
  public let sourcePath: String
  public let format: CLIImageFormat
  public let quality: Double?
  public let maxDimension: Int?
  /// `auto` (silk auto-palette), gradient preset name, `#HEX`, or `none`.
  public let beautify: String?
  /// `none`, `macos`, `macos-dark`, `arc`, `glass`, `hairline`.
  public let windowChrome: String?
  public let padding: Double?
  public let cornerRadius: Double?
  public let color: String?
  public let steps: [CLIStepBadgeSpec]
  public let boxes: [String]
  public let callouts: [CLICalloutSpec]
  public let arrows: [String]
  public let spotlights: [String]
  public let blurs: [String]

  public init(
    sourcePath: String,
    format: CLIImageFormat = .png,
    quality: Double? = nil,
    maxDimension: Int? = nil,
    beautify: String? = nil,
    windowChrome: String? = nil,
    padding: Double? = nil,
    cornerRadius: Double? = nil,
    color: String? = nil,
    steps: [CLIStepBadgeSpec] = [],
    boxes: [String] = [],
    callouts: [CLICalloutSpec] = [],
    arrows: [String] = [],
    spotlights: [String] = [],
    blurs: [String] = []
  ) {
    self.sourcePath = sourcePath
    self.format = format
    self.quality = quality
    self.maxDimension = maxDimension
    self.beautify = beautify
    self.windowChrome = windowChrome
    self.padding = padding
    self.cornerRadius = cornerRadius
    self.color = color
    self.steps = steps
    self.boxes = boxes
    self.callouts = callouts
    self.arrows = arrows
    self.spotlights = spotlights
    self.blurs = blurs
  }
}
