//
//  ClipboardPinService.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit `NSPasteboard`、`NSImage`、CoreGraphics 渲染上下文、`ColorPickerColor` 与 `QuickAccessManager`。
 * [OUTPUT]: 对外提供 `ClipboardPinService`，支持将剪贴板中的图片、色值（HEX / RGB）或文本代码块一键渲染并钉在桌面。
 * [POS]: `Rockshot/Features/QuickAccess/Services` 贴图入口服务，补齐 PixPin / Snipaste 肌肉记忆的剪贴板贴图工作流。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Foundation

@MainActor
final class ClipboardPinService {
  static let shared = ClipboardPinService()

  enum ClipboardPayload: Equatable {
    case image
    case color(ColorPickerColor)
    case text(String)
  }

  private init() {}

  /// Reads the general pasteboard (or an injected pasteboard in tests) and pins its content onto the desktop.
  @discardableResult
  func pinFromClipboard(pasteboard: NSPasteboard = .general) async -> Bool {
    guard let image = resolvePinImage(from: pasteboard),
          let fileURL = writeTemporaryPinPNG(image) else {
      AppToastManager.shared.show(
        message: L10n.ScreenCapture.clipboardPinEmpty,
        style: .warning,
        duration: 1.8,
        variant: .compact
      )
      return false
    }

    let pinned = await QuickAccessManager.shared.pinScreenshot(url: fileURL)
    return pinned != nil
  }

  /// Pure color-code parser supporting `#RGB`, `#RRGGBB`, `rgb(r, g, b)`, and `rgba(r, g, b, a)`.
  nonisolated static func parseColorString(_ raw: String) -> ColorPickerColor? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= 40, !trimmed.contains("\n") else { return nil }

    if trimmed.hasPrefix("#") {
      let hex = String(trimmed.dropFirst())
      if hex.count == 3, let val = UInt32(hex, radix: 16) {
        let r = UInt8(((val >> 8) & 0xF) * 17)
        let g = UInt8(((val >> 4) & 0xF) * 17)
        let b = UInt8((val & 0xF) * 17)
        return ColorPickerColor(red: r, green: g, blue: b)
      }
      if hex.count == 6, let val = UInt32(hex, radix: 16) {
        let r = UInt8((val >> 16) & 0xFF)
        let g = UInt8((val >> 8) & 0xFF)
        let b = UInt8(val & 0xFF)
        return ColorPickerColor(red: r, green: g, blue: b)
      }
      return nil
    }

    let lower = trimmed.lowercased()
    if (lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(")), lower.hasSuffix(")") {
      guard let openIdx = lower.firstIndex(of: "(") else { return nil }
      let inner = lower[lower.index(after: openIdx)..<lower.index(before: lower.endIndex)]
      let parts = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
      guard parts.count == 3 || parts.count == 4,
            let r = Int(parts[0]), (0...255).contains(r),
            let g = Int(parts[1]), (0...255).contains(g),
            let b = Int(parts[2]), (0...255).contains(b) else {
        return nil
      }
      return ColorPickerColor(red: UInt8(r), green: UInt8(g), blue: UInt8(b))
    }

    return nil
  }

  func resolvePinImage(from pasteboard: NSPasteboard) -> NSImage? {
    // 1. Direct copied image File URL (e.g. Finder file copy)
    if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
       let firstURL = urls.first,
       let fileImage = NSImage(contentsOf: firstURL),
       fileImage.size.width > 0, fileImage.size.height > 0 {
      return fileImage
    }

    // 2. Direct bitmap / image data on pasteboard
    if NSImage.canInit(with: pasteboard),
       let image = NSImage(pasteboard: pasteboard),
       image.size.width > 0, image.size.height > 0 {
      return image
    }

    // 3. String payload: color swatch card or formatted text reference card
    if let rawText = pasteboard.string(forType: .string) {
      let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmed.isEmpty else { return nil }
      if let color = Self.parseColorString(trimmed) {
        return Self.renderColorCard(for: color)
      }
      return Self.renderTextCard(for: trimmed)
    }

    return nil
  }

  static func renderColorCard(for color: ColorPickerColor) -> NSImage {
    let size = NSSize(width: 288, height: 112)
    let image = NSImage(size: size)
    image.lockFocus()
    defer { image.unlockFocus() }

    let bounds = NSRect(origin: .zero, size: size)
    NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14).fill()

    let swatchRect = NSRect(x: 16, y: 16, width: 80, height: 80)
    let swatchPath = NSBezierPath(roundedRect: swatchRect, xRadius: 10, yRadius: 10)
    NSColor(
      srgbRed: CGFloat(color.red) / 255.0,
      green: CGFloat(color.green) / 255.0,
      blue: CGFloat(color.blue) / 255.0,
      alpha: 1.0
    ).setFill()
    swatchPath.fill()
    NSColor.white.withAlphaComponent(0.22).setStroke()
    swatchPath.lineWidth = 1
    swatchPath.stroke()

    let hexAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedSystemFont(ofSize: 20, weight: .bold),
      .foregroundColor: NSColor.white,
    ]
    let rgbAttrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .medium),
      .foregroundColor: NSColor.white.withAlphaComponent(0.72),
    ]
    (color.hex as NSString).draw(at: NSPoint(x: 112, y: 58), withAttributes: hexAttrs)
    (ColorPickerFormat.rgb.string(for: color) as NSString).draw(at: NSPoint(x: 112, y: 32), withAttributes: rgbAttrs)

    return image
  }

  static func renderTextCard(for rawText: String) -> NSImage {
    let truncated = rawText.count > 1600 ? String(rawText.prefix(1600)) + "\n…" : rawText
    let looksLikeCode = truncated.contains("{") || truncated.contains("func ") || truncated.contains("const ") || truncated.contains("->")
    let font: NSFont = looksLikeCode
      ? .monospacedSystemFont(ofSize: 13, weight: .regular)
      : .systemFont(ofSize: 14, weight: .regular)

    let paragraph = NSMutableParagraphStyle()
    paragraph.lineSpacing = 4.5
    paragraph.lineBreakMode = .byWordWrapping

    let attrs: [NSAttributedString.Key: Any] = [
      .font: font,
      .foregroundColor: NSColor(calibratedWhite: 0.95, alpha: 1.0),
      .paragraphStyle: paragraph,
    ]

    let maxContentWidth: CGFloat = 432
    let minContentWidth: CGFloat = 200
    let measured = (truncated as NSString).boundingRect(
      with: NSSize(width: maxContentWidth, height: 680),
      options: [.usesLineFragmentOrigin, .usesFontLeading],
      attributes: attrs
    )

    let padX: CGFloat = 20
    let padY: CGFloat = 18
    let contentWidth = min(maxContentWidth, max(minContentWidth, ceil(measured.width) + 4))
    let contentHeight = min(680, max(32, ceil(measured.height) + 4))
    let cardSize = NSSize(width: contentWidth + padX * 2, height: contentHeight + padY * 2)

    let image = NSImage(size: cardSize)
    image.lockFocus()
    defer { image.unlockFocus() }

    let cardRect = NSRect(origin: .zero, size: cardSize)
    NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: cardRect, xRadius: 14, yRadius: 14).fill()

    let textRect = NSRect(x: padX, y: padY, width: contentWidth, height: contentHeight)
    (truncated as NSString).draw(with: textRect, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attrs)

    return image
  }

  private func writeTemporaryPinPNG(_ image: NSImage) -> URL? {
    let scale = ScreenUtility.activeScreen().backingScaleFactor
    let pixelWidth = max(1, Int((image.size.width * scale).rounded()))
    let pixelHeight = max(1, Int((image.size.height * scale).rounded()))

    guard let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixelWidth,
      pixelsHigh: pixelHeight,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ) else {
      return nil
    }
    bitmap.size = image.size

    NSGraphicsContext.saveGraphicsState()
    if let ctx = NSGraphicsContext(bitmapImageRep: bitmap) {
      NSGraphicsContext.current = ctx
      ctx.imageInterpolation = .high
      image.draw(in: NSRect(origin: .zero, size: image.size))
    }
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = bitmap.representation(using: .png, properties: [:]) else {
      return nil
    }

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("RockshotClipboardPins", isDirectory: true)
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fileURL = dir.appendingPathComponent("Pin-\(UUID().uuidString.prefix(8)).png")
    do {
      try pngData.write(to: fileURL, options: .atomic)
      return fileURL
    } catch {
      return nil
    }
  }
}
