//
//  AnnotateCommand.swift
//  RockshotCLICore
//
//  Headless screenshot beautification & tutorial step markup (`rockshot annotate`).
//  Targets accept either image-point coordinates (`x,y` / `x,y,w,h` from top-left)
//  or visible UI text recognized on-device with Vision OCR (e.g. `1@立即更新`).
//

import ArgumentParser
import Foundation
import RockshotCLIClient
import RockshotCLIProtocol

struct AnnotateCommand: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "annotate",
    abstract: "Beautify an image and add numbered step badges, highlight boxes, callouts or arrows headlessly.",
    discussion: """
    Targets accept top-left point coordinates (x,y or x,y,w,h) OR visible UI text \
    matched via on-device OCR (for example: --step "1@立即更新" --box "立即更新"). \
    The source file is never modified unless --output points to it with --force.
    """
  )

  @OptionGroup var global: GlobalOptions

  @Argument(help: "Source image file (.png, .jpg, .webp, .heic).")
  var input: String

  @Option(
    name: [.short, .long],
    help: "Where to write the result: a file, a directory (trailing /), or - for stdout."
  )
  var output: String?

  @Option(help: "Image format. Defaults to --output extension, else png.")
  var format: CLIImageFormat?

  @Option(help: "JPEG, HEIC or AVIF quality, 0 to 1.")
  var quality: Double?

  @Option(name: .customLong("max-dimension"), help: "Downscale so the longest edge is at most this many pixels.")
  var maxDimension: Int?

  @Option(
    help: ArgumentHelp(
      "Canvas backdrop style: auto (silk fluid auto-palette), gradient preset, #HEX, or none.",
      valueName: "style"
    )
  )
  var beautify: String?

  @Option(
    help: ArgumentHelp(
      "Window frame chrome: none, macos, macos-dark, arc, glass, hairline.",
      valueName: "frame"
    )
  )
  var chrome: String?

  @Option(help: "Canvas backdrop padding in points (0 to 120).")
  var padding: Double?

  @Option(name: .customLong("corner-radius"), help: "Screenshot corner radius in points (0 to 32).")
  var cornerRadius: Double?

  @Option(help: "Accent color for annotations (e.g. red, blue, #FF3B30).")
  var color: String?

  @Option(
    name: .customLong("step"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Add numbered step badge: N@target (e.g. 1@240,120 or \"1@立即更新\"). Repeatable.",
      valueName: "N@target"
    )
  )
  var steps: [String] = []

  @Option(
    name: .customLong("box"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Draw rounded highlight box around x,y,w,h or OCR text. Repeatable.",
      valueName: "target"
    )
  )
  var boxes: [String] = []

  @Option(
    name: .customLong("callout"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Add speech-bubble callout: label@target (e.g. \"点击升级@立即更新\"). Repeatable.",
      valueName: "text@target"
    )
  )
  var callouts: [String] = []

  @Option(
    name: .customLong("arrow"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Draw arrow pointing at target (or x1,y1->x2,y2). Repeatable.",
      valueName: "target"
    )
  )
  var arrows: [String] = []

  @Option(
    name: .customLong("spotlight"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Spotlight a region or OCR text, dimming the rest. Repeatable.",
      valueName: "target"
    )
  )
  var spotlights: [String] = []

  @Option(
    name: .customLong("blur"),
    parsing: .unconditionalSingleValue,
    help: ArgumentHelp(
      "Redact/blur a region or OCR text. Repeatable.",
      valueName: "target"
    )
  )
  var blurs: [String] = []

  @Flag(help: "Overwrite existing file at --output.")
  var force = false

  mutating func validate() throws {
    let resolved = try resolvedFormat()
    if let quality {
      guard (0 ... 1).contains(quality) else { throw ValidationError("--quality must be between 0 and 1.") }
      guard resolved.acceptsQuality else { throw ValidationError("--quality only applies to jpg, heic and avif.") }
    }
    if let maxDimension, maxDimension <= 0 {
      throw ValidationError("--max-dimension must be greater than 0.")
    }
    _ = try parsedSteps()
    _ = try parsedCallouts()
    let hasEdit = beautify != nil || chrome != nil || padding != nil || cornerRadius != nil
      || !steps.isEmpty || !boxes.isEmpty || !callouts.isEmpty || !arrows.isEmpty
      || !spotlights.isEmpty || !blurs.isEmpty
    guard hasEdit else {
      throw ValidationError("Pass at least one edit option (e.g. --beautify auto, --step, --box, --callout).")
    }
  }

  private func resolvedFormat() throws -> CLIImageFormat {
    let outputExtension = output
      .flatMap { $0 == "-" || $0.hasSuffix("/") ? nil : URL(fileURLWithPath: $0).pathExtension }
      .flatMap(CLIImageFormat.init(fileExtension:))

    switch (format, outputExtension) {
    case let (format?, outputExtension?) where format != outputExtension:
      throw ValidationError(
        "--format \(format.fileExtension) does not match --output extension .\(outputExtension.fileExtension)."
      )
    case let (format?, _):
      return format
    case let (nil, outputExtension?):
      return outputExtension
    case (nil, nil):
      return .png
    }
  }

  private func parsedSteps() throws -> [CLIStepBadgeSpec] {
    try steps.enumerated().map { idx, raw in
      if let atIndex = raw.firstIndex(of: "@") {
        let left = raw[..<atIndex].trimmingCharacters(in: .whitespaces)
        let right = raw[raw.index(after: atIndex)...].trimmingCharacters(in: .whitespaces)
        guard let num = Int(left), (1 ... 999).contains(num), !right.isEmpty else {
          throw ValidationError("--step '\(raw)' must be N@target (1–999), for example 1@200,120 or \"1@立即更新\".")
        }
        return CLIStepBadgeSpec(number: num, target: right)
      }
      let trimmed = raw.trimmingCharacters(in: .whitespaces)
      guard !trimmed.isEmpty else {
        throw ValidationError("--step cannot be empty.")
      }
      return CLIStepBadgeSpec(number: idx + 1, target: trimmed)
    }
  }

  private func parsedCallouts() throws -> [CLICalloutSpec] {
    try callouts.map { raw in
      guard let atIndex = raw.lastIndex(of: "@") else {
        throw ValidationError("--callout '\(raw)' must be text@target, for example \"点击这里@立即更新\".")
      }
      let text = raw[..<atIndex].trimmingCharacters(in: .whitespaces)
      let target = raw[raw.index(after: atIndex)...].trimmingCharacters(in: .whitespaces)
      guard !text.isEmpty, !target.isEmpty else {
        throw ValidationError("--callout '\(raw)' needs non-empty text and target around '@'.")
      }
      return CLICalloutSpec(text: text, target: target)
    }
  }

  func run() async throws {
    let currentDirectory = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
    let destination = OutputDestination.resolve(output, currentDirectory: currentDirectory)
    let writer = OutputWriter()
    var resolvedInputPath = ""
    let formatValue = try resolvedFormat()
    let stepSpecs = try parsedSteps()
    let calloutSpecs = try parsedCallouts()

    try await CommandRunner.reportingErrors(global.renderer) {
      let resolvedPaths = try AutomationCommand.resolveFiles([input], currentDirectory: currentDirectory)
      resolvedInputPath = resolvedPaths[0]
      try writer.preflight(destination, force: force)
    }

    let params = AnnotateImageParams(
      sourcePath: resolvedInputPath,
      format: formatValue,
      quality: quality,
      maxDimension: maxDimension,
      beautify: beautify,
      windowChrome: chrome,
      padding: padding,
      cornerRadius: cornerRadius,
      color: color,
      steps: stepSpecs,
      boxes: boxes,
      callouts: calloutSpecs,
      arrows: arrows,
      spotlights: spotlights,
      blurs: blurs
    )

    try await CommandRunner.run(global) { client, renderer in
      if client.hello.protocolVersion < .annotate {
        throw CLIError(
          .unknownMethod,
          "Update Rockshot to use `rockshot annotate`",
          hint: "Running Rockshot \(client.hello.appVersion) is older than this CLI"
        )
      }
      let result = try client.call(.imageAnnotate, params: params, as: CLICaptureResult.self)
      let written = try writer.apply(result, to: destination, force: force) { data in
        do {
          try FileHandle.standardOutput.write(contentsOf: data)
        } catch {
          throw CLIError(.internal, "Could not write the image to stdout: \(error.localizedDescription)")
        }
      }

      if destination == .standardOutput {
        if global.json {
          try StandardStreams.writeError(OutputRenderer(mode: .json(pretty: false)).render(written))
        }
      } else {
        try StandardStreams.write(renderer.render(written))
      }
    }
  }
}
