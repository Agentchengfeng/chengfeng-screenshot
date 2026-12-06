//
//  CLIAnnotateHandler.swift
//  Rockshot
//
//  [INPUT]: 依赖 RockshotCLIProtocol 的 AnnotateImageParams、AnnotateState、AnnotateBeautifyStyle、AnnotateAgentImageAnalysis、AnnotateAgentToolbox 与 AnnotateExporter
//  [OUTPUT]: 提供 CLIAnnotateImageHandler（处理 `image.annotate`）与 HeadlessAnnotateRenderer（无头截图美化、窗口装饰与步骤/文字/坐标标注渲染）
//  [POS]: Services/CommandLine/Handlers 的无头渲染入口；供 `rockshot annotate` 与 `rockshot capture --beautify/--chrome` 共用，走常规 CLI 调用方授权
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Foundation
import ImageIO
import RockshotCLIProtocol
import SwiftUI

nonisolated struct CLIAnnotateImageHandler: CLIRequestHandling {
  func handle(_ params: AnnotateImageParams, context: CLIRequestContext) async throws -> CLICaptureResult {
    try await HeadlessAnnotateRenderer.annotateImage(params, caller: context.caller)
  }
}

@MainActor
enum HeadlessAnnotateRenderer {
  private static let defaultTutorialColor = "#EF4444"

  static func annotateImage(
    _ params: AnnotateImageParams,
    caller: CLICallerIdentity? = nil,
    requireOnboarding: Bool = true
  ) async throws -> CLICaptureResult {
    let startedAt = ContinuousClock.now
    if requireOnboarding {
      guard OnboardingFlowView.hasCompletedOnboarding else {
        throw CLICaptureBridge.cliError(.onboardingIncomplete)
      }
    }

    let (imageFormat, postFormat) = try resolveFormats(format: params.format, quality: params.quality)
    if let maxDimension = params.maxDimension, maxDimension <= 0 {
      throw CLIError(.invalidArguments, "maxDimension must be greater than 0")
    }
    if let padding = params.padding, !(0 ... 240).contains(padding) {
      throw CLIError(.invalidArguments, "padding must be between 0 and 240")
    }
    if let cornerRadius = params.cornerRadius, !(0 ... 80).contains(cornerRadius) {
      throw CLIError(.invalidArguments, "cornerRadius must be between 0 and 80")
    }
    if let rawColor = params.color {
      _ = try parseColorOrThrow(rawColor)
    }

    let sourcePath = (params.sourcePath as NSString).expandingTildeInPath
    let sourceURL = URL(fileURLWithPath: sourcePath)
    guard FileManager.default.fileExists(atPath: sourceURL.path) else {
      throw CLIError(.targetNotFound, "Image file not found: \(params.sourcePath)")
    }
    guard let sourceImage = AnnotateState.loadImageWithCorrectScale(from: sourceURL) else {
      throw CLIError(.invalidArguments, "Could not decode image file: \(params.sourcePath)")
    }

    CLIActivityIndicator.shared.begin(caller: caller)
    defer { CLIActivityIndicator.shared.end() }

    let state = AnnotateState(
      image: sourceImage,
      url: sourceURL,
      appliesDefaultCanvasPresetOnNewImages: false
    )
    try applyCanvasStyling(
      to: state,
      imageSize: sourceImage.size,
      beautify: params.beautify,
      windowChrome: params.windowChrome,
      padding: params.padding,
      cornerRadius: params.cornerRadius
    )

    let needsSceneAnalysis = requiresSceneAnalysis(params)
    let analysis: AnnotateAgentImageAnalysis = needsSceneAnalysis
      ? await AnnotateAgentImageAnalysis.analyze(image: sourceImage, languageIdentifier: nil)
      : .empty

    if hasAnnotationInstructions(params) {
      let toolbox = AnnotateAgentToolbox(state: state, analysis: analysis)
      toolbox.beginRun()
      try applyAnnotations(params, via: toolbox)
      _ = toolbox.finishRun()
      state.setSelectedAnnotationIds([])
    }

    guard let snapshot = state.makeRenderSnapshot() else {
      throw CLIError(.internal, "Could not prepare render snapshot")
    }

    do {
      try HeadlessCaptureStaging.prepare()
    } catch {
      throw CLIError(.internal, "Could not prepare CLI staging directory: \(error.localizedDescription)")
    }
    let stagedURL = HeadlessCaptureStaging.directory
      .appendingPathComponent("\(HeadlessCaptureStaging.makeFileName()).\(imageFormat.fileExtension)")

    let maxDimension = params.maxDimension
    let fileInfo = try await Task.detached(priority: .userInitiated) {
      try renderAndWrite(
        snapshot: snapshot,
        to: stagedURL,
        postFormat: postFormat,
        maxDimension: maxDimension
      )
    }.value

    let elapsed = startedAt.duration(to: .now)
    let durationMs = Int(elapsed.components.seconds * 1_000 + elapsed.components.attoseconds / 1_000_000_000_000_000)

    return CLICaptureResult(
      files: [
        CLICapturedFile(
          path: stagedURL.path,
          format: params.format,
          width: fileInfo.pixelWidth,
          height: fileInfo.pixelHeight,
          scale: fileInfo.scale,
          bytes: fileInfo.byteCount,
          displayID: nil,
          window: nil,
          matchedCandidates: nil
        )
      ],
      durationMs: max(durationMs, 1)
    )
  }

  /// Applies `--beautify` / `--chrome` in-place to freshly staged headless captures,
  /// then runs `--max-dimension` so final output dimensions stay exact.
  static func beautifyCapturedResult(
    _ result: HeadlessCaptureResult,
    options: CaptureOptions
  ) async throws -> HeadlessCaptureResult {
    guard options.beautify != nil || options.windowChrome != nil else {
      return result
    }
    let (_, postFormat) = try resolveFormats(format: options.format, quality: options.quality)

    var updatedFiles: [HeadlessCaptureResult.File] = []
    updatedFiles.reserveCapacity(result.files.count)

    for file in result.files {
      guard let sourceImage = AnnotateState.loadImageWithCorrectScale(from: file.url) else {
        throw CLIError(.internal, "Could not load captured image for beautify: \(file.url.lastPathComponent)")
      }
      let state = AnnotateState(
        image: sourceImage,
        url: file.url,
        appliesDefaultCanvasPresetOnNewImages: false
      )
      try applyCanvasStyling(
        to: state,
        imageSize: sourceImage.size,
        beautify: options.beautify,
        windowChrome: options.windowChrome,
        padding: nil,
        cornerRadius: nil
      )
      guard let snapshot = state.makeRenderSnapshot() else {
        throw CLIError(.internal, "Could not prepare beautify snapshot")
      }
      let maxDimension = options.maxDimension
      let targetURL = file.url
      let info = try await Task.detached(priority: .userInitiated) {
        try renderAndWrite(
          snapshot: snapshot,
          to: targetURL,
          postFormat: postFormat,
          maxDimension: maxDimension
        )
      }.value

      updatedFiles.append(
        HeadlessCaptureResult.File(
          url: file.url,
          pixelWidth: info.pixelWidth,
          pixelHeight: info.pixelHeight,
          scale: info.scale,
          byteCount: info.byteCount,
          displayID: file.displayID,
          window: file.window
        )
      )
    }

    return HeadlessCaptureResult(files: updatedFiles, durationMs: result.durationMs)
  }

  // MARK: - Canvas Styling

  static func validateStylingOptions(beautify: String?, windowChrome: String?) throws {
    if let beautify {
      _ = try resolveBackdropMode(beautify)
    }
    if let windowChrome {
      _ = try parseWindowChrome(windowChrome)
    }
  }

  private enum BackdropMode {
    case none
    case autoSilk
    case remembered
    case explicit(BackgroundStyle)
  }

  private static func resolveBackdropMode(_ raw: String) throws -> BackdropMode {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalized = trimmed.lowercased()
    switch normalized {
    case "none":
      return .none
    case "auto", "silk", "default":
      return .autoSilk
    case "remembered", "last":
      return .remembered
    default:
      do {
        return .explicit(try AnnotateAgentToolbox.parseBackground(trimmed))
      } catch let error as AnnotateAgentToolError {
        throw CLIError(.invalidArguments, error.message)
      }
    }
  }

  private static func parseWindowChrome(_ raw: String) throws -> CanvasFrameStyle {
    let normalized = raw
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
      .replacingOccurrences(of: "_", with: "-")
    switch normalized {
    case "none":
      return .none
    case "macos", "macos-light", "macoslight", "light":
      return .macosLight
    case "macos-dark", "macosdark", "dark":
      return .macosDark
    case "arc", "arc-minimal", "arcminimal":
      return .arcMinimal
    case "glass":
      return .glass
    case "hairline":
      return .hairline
    default:
      throw CLIError(
        .invalidArguments,
        "Unknown window chrome '\(raw)'",
        hint: "Use none, macos, macos-dark, arc, glass, or hairline"
      )
    }
  }

  private static func applyCanvasStyling(
    to state: AnnotateState,
    imageSize: CGSize,
    beautify: String?,
    windowChrome: String?,
    padding: Double?,
    cornerRadius: Double?
  ) throws {
    if let beautify {
      switch try resolveBackdropMode(beautify) {
      case .none:
        state.backgroundStyle = .none
        state.padding = 0
        state.shadowIntensity = 0
        state.cornerRadius = 0
        state.autoBalance = false
      case .autoSilk:
        let payload = AnnotateBeautifyStyle.defaultPayload(for: imageSize)
        state.backgroundStyle = payload.backgroundStyle.toBackgroundStyle()
        state.padding = payload.padding
        state.shadowIntensity = payload.shadowIntensity
        state.cornerRadius = payload.cornerRadius
        state.autoBalance = payload.autoBalance
      case .remembered:
        let payload = AnnotateBeautifyStyle.payload(for: imageSize)
        state.backgroundStyle = payload.backgroundStyle.toBackgroundStyle()
        state.padding = payload.padding
        state.shadowIntensity = payload.shadowIntensity
        state.cornerRadius = payload.cornerRadius
        state.autoBalance = payload.autoBalance
      case .explicit(let style):
        state.backgroundStyle = style
        if style != .none {
          state.padding = AnnotateBeautifyStyle.suggestedPadding(for: imageSize)
          state.shadowIntensity = AnnotateBeautifyStyle.defaultShadow
          state.cornerRadius = AnnotateBeautifyStyle.suggestedCornerRadius(for: imageSize)
        }
      }
    }

    if let windowChrome {
      let chrome = try parseWindowChrome(windowChrome)
      state.frameStyle = chrome
      if chrome != .none, beautify == nil, cornerRadius == nil {
        state.cornerRadius = AnnotateBeautifyStyle.suggestedCornerRadius(for: imageSize)
      }
    }

    if let padding {
      state.padding = CGFloat(padding)
    }
    if let cornerRadius {
      state.cornerRadius = CGFloat(cornerRadius)
    }
  }

  // MARK: - Annotations

  private static func hasAnnotationInstructions(_ params: AnnotateImageParams) -> Bool {
    !params.steps.isEmpty
      || !params.boxes.isEmpty
      || !params.callouts.isEmpty
      || !params.arrows.isEmpty
      || !params.spotlights.isEmpty
      || !params.blurs.isEmpty
  }

  private static func requiresSceneAnalysis(_ params: AnnotateImageParams) -> Bool {
    let singleTargets = params.steps.map(\.target)
      + params.boxes
      + params.callouts.map(\.target)
      + params.spotlights
      + params.blurs
    if singleTargets.contains(where: { !isNumericCoordinateTarget($0) }) {
      return true
    }
    for arrow in params.arrows {
      let parts = splitArrowEndpoints(arrow)
      if let from = parts.from, !isNumericCoordinateTarget(from) {
        return true
      }
      if !isNumericCoordinateTarget(parts.to) {
        return true
      }
    }
    return false
  }

  nonisolated static func isNumericCoordinateTarget(_ raw: String) -> Bool {
    parseNumericCoordinates(raw) != nil
  }

  nonisolated static func parseNumericCoordinates(_ raw: String) -> [Double]? {
    let parts = raw
      .split(separator: ",", omittingEmptySubsequences: false)
      .map { $0.trimmingCharacters(in: .whitespaces) }
    guard parts.count == 2 || parts.count == 4 else { return nil }
    var values: [Double] = []
    values.reserveCapacity(parts.count)
    for part in parts {
      guard let number = Double(part), number.isFinite else { return nil }
      values.append(number)
    }
    return values
  }

  nonisolated private static func targetJSONValue(_ raw: String) -> Any {
    if let coords = parseNumericCoordinates(raw) {
      return coords
    }
    return raw.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  nonisolated private static func splitArrowEndpoints(_ raw: String) -> (from: String?, to: String) {
    if let range = raw.range(of: "->") {
      let fromPart = raw[..<range.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
      let toPart = raw[range.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
      return (fromPart.isEmpty ? nil : fromPart, toPart)
    }
    return (nil, raw.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  private static func applyAnnotations(
    _ params: AnnotateImageParams,
    via toolbox: AnnotateAgentToolbox
  ) throws {
    let color = params.color ?? Self.defaultTutorialColor

    for target in params.spotlights {
      try runTool(
        "add_spotlight",
        arguments: ["target": targetJSONValue(target)],
        via: toolbox
      )
    }

    for target in params.blurs {
      try runTool(
        "add_blur",
        arguments: ["target": targetJSONValue(target)],
        via: toolbox
      )
    }

    for target in params.boxes {
      try runTool(
        "add_box",
        arguments: [
          "target": targetJSONValue(target),
          "color": color,
          "stroke_width": 3,
          "corner_radius": 8,
        ],
        via: toolbox
      )
    }

    for spec in params.arrows {
      let endpoints = splitArrowEndpoints(spec)
      guard !endpoints.to.isEmpty else {
        throw CLIError(.invalidArguments, "Arrow target cannot be empty")
      }
      var args: [String: Any] = [
        "to": targetJSONValue(endpoints.to),
        "color": color,
        "stroke_width": 3,
      ]
      if let from = endpoints.from {
        args["from"] = targetJSONValue(from)
      }
      try runTool("add_arrow", arguments: args, via: toolbox)
    }

    for step in params.steps {
      try runTool(
        "add_counter",
        arguments: [
          "target": targetJSONValue(step.target),
          "number": step.number,
          "color": color,
        ],
        via: toolbox
      )
    }

    for callout in params.callouts {
      try runTool(
        "add_text",
        arguments: [
          "text": callout.text,
          "target": targetJSONValue(callout.target),
          "style": "callout",
          "color": color,
        ],
        via: toolbox
      )
    }
  }

  private static func runTool(
    _ name: String,
    arguments: [String: Any],
    via toolbox: AnnotateAgentToolbox
  ) throws {
    let data = try JSONSerialization.data(withJSONObject: arguments)
    let result = toolbox.execute(name: name, arguments: data)
    guard result.isError else { return }

    let message = extractToolErrorMessage(from: result.text) ?? result.text
    if message.lowercased().hasPrefix("target not found") {
      throw CLIError(
        .targetNotFound,
        message,
        hint: "Pass visible UI text present in the image, or top-left coordinates x,y / x,y,w,h"
      )
    }
    throw CLIError(.invalidArguments, message)
  }

  nonisolated private static func extractToolErrorMessage(from jsonText: String) -> String? {
    guard
      let data = jsonText.data(using: .utf8),
      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let error = obj["error"] as? String
    else {
      return nil
    }
    return error
  }

  private static func parseColorOrThrow(_ raw: String) throws -> Color {
    do {
      return try AnnotateAgentToolbox.parseColor(raw)
    } catch let error as AnnotateAgentToolError {
      throw CLIError(.invalidArguments, error.message)
    }
  }

  // MARK: - Encoding

  private static func resolveFormats(
    format: CLIImageFormat,
    quality: Double?
  ) throws -> (ImageFormat, HeadlessCapturePostProcessor.Format) {
    if let quality, !(0 ... 1).contains(quality) {
      throw CLIError(.invalidArguments, "quality must be between 0 and 1")
    }
    let resolvedQuality = quality ?? Double(ImageEncoderSupport.defaultLossyQuality)
    let imageFormat: ImageFormat
    let postFormat: HeadlessCapturePostProcessor.Format
    switch format {
    case .png:
      imageFormat = .png
      postFormat = .png
    case .jpeg:
      imageFormat = .jpeg(quality: CGFloat(resolvedQuality))
      postFormat = .jpeg(quality: resolvedQuality)
    case .webp:
      imageFormat = .webp
      postFormat = .webp
    case .heic:
      imageFormat = .heic(quality: CGFloat(resolvedQuality))
      postFormat = .heic(quality: resolvedQuality)
    case .avif:
      imageFormat = .avif(quality: CGFloat(resolvedQuality))
      postFormat = .avif(quality: resolvedQuality)
    }

    guard imageFormat.isEncoderAvailable else {
      throw CLIError(
        .invalidArguments,
        "This version of macOS cannot encode \(imageFormat.fileExtension.uppercased()) images",
        hint: "Use png, jpg, webp or heic"
      )
    }
    return (imageFormat, postFormat)
  }

  nonisolated private static func renderAndWrite(
    snapshot: AnnotateRenderSnapshot,
    to url: URL,
    postFormat: HeadlessCapturePostProcessor.Format,
    maxDimension: Int?
  ) throws -> HeadlessCapturePostProcessor.FileInfo {
    guard
      let rendered = AnnotateExporter.renderFlatFinalImage(snapshot: snapshot),
      let cgImage = AnnotateExporter.bestCGImage(from: rendered)
    else {
      throw CLIError(.internal, "Failed to render image")
    }

    let pointWidth = max(rendered.size.width, 1)
    let scale = max(Double(cgImage.width) / Double(pointWidth), 1.0)
    try writeCGImage(cgImage, to: url, format: postFormat, scale: scale)
    return try HeadlessCapturePostProcessor.process(
      fileAt: url,
      format: postFormat,
      maxDimension: maxDimension,
      displayScale: scale
    )
  }

  nonisolated private static func writeCGImage(
    _ image: CGImage,
    to url: URL,
    format: HeadlessCapturePostProcessor.Format,
    scale: Double
  ) throws {
    let temporary = url.deletingLastPathComponent()
      .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: temporary) }

    let dpi = max(scale, 1.0) * 72.0
    switch format {
    case .webp:
      guard WebPEncoderService.write(image, to: temporary) else {
        throw CLIError(.internal, "Could not encode WebP image")
      }
    case .png:
      let props: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
      guard let data = ImageEncoderSupport.encodePNG(image, properties: props as CFDictionary) else {
        throw CLIError(.internal, "Could not encode PNG image")
      }
      try data.write(to: temporary, options: .atomic)
    case .jpeg(let quality):
      try writeImageDestination(
        ImageEncoderSupport.flattenedOnWhite(image),
        to: temporary,
        typeIdentifier: ImageEncoderSupport.jpegType,
        dpi: dpi,
        quality: quality
      )
    case .heic(let quality):
      try writeImageDestination(
        image,
        to: temporary,
        typeIdentifier: ImageEncoderSupport.heicType,
        dpi: dpi,
        quality: quality
      )
    case .avif(let quality):
      try writeImageDestination(
        image,
        to: temporary,
        typeIdentifier: ImageEncoderSupport.avifType,
        dpi: dpi,
        quality: quality
      )
    }

    if FileManager.default.fileExists(atPath: url.path) {
      _ = try FileManager.default.replaceItemAt(url, withItemAt: temporary)
    } else {
      try FileManager.default.moveItem(at: temporary, to: url)
    }
  }

  nonisolated private static func writeImageDestination(
    _ image: CGImage,
    to url: URL,
    typeIdentifier: String,
    dpi: Double,
    quality: Double
  ) throws {
    let properties: [CFString: Any] = [
      kCGImagePropertyDPIWidth: dpi,
      kCGImagePropertyDPIHeight: dpi,
      kCGImageDestinationLossyCompressionQuality: quality,
    ]
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, typeIdentifier as CFString, 1, nil) else {
      throw CLIError(.internal, "Could not create image encoder")
    }
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
      throw CLIError(.internal, "Could not finalize encoded image")
    }
  }
}
