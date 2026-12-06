//
//  RecordingDesktopWallpaperShieldWindow.swift
//  Rockshot
//
/**
 * [INPUT]: Depends on AppKit, CoreGraphics (`CGWindowLevelForKey(.desktopIconWindow)`), ImageIO, and NSWorkspace desktop wallpaper APIs.
 * [OUTPUT]: Exports RecordingDesktopWallpaperShieldWindow and RecordingDesktopWallpaperShieldController for 0ms Finder-free desktop icon hiding.
 * [POS]: Clean-Stage backdrop layer in Features/Recording/Managers; sits immediately above desktop icons (`desktopIconWindow + 1`) and below all app windows, captured into recordings and torn down on stop/cancel.
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import AppKit
import CoreGraphics
import ImageIO

// MARK: - Pure Wallpaper Geometry Math

nonisolated enum DesktopWallpaperDrawLayout {
  struct Placement: Equatable, Sendable {
    let drawRect: CGRect
    let clipsToBounds: Bool
  }

  static func placement(
    imageSize: CGSize,
    in bounds: CGRect,
    scaling: NSImageScaling,
    allowClipping: Bool
  ) -> Placement {
    guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
      return Placement(drawRect: bounds, clipsToBounds: true)
    }

    switch scaling {
    case .scaleAxesIndependently:
      return Placement(drawRect: bounds, clipsToBounds: true)

    case .scaleNone:
      let rect = CGRect(
        x: bounds.midX - imageSize.width / 2,
        y: bounds.midY - imageSize.height / 2,
        width: imageSize.width,
        height: imageSize.height
      )
      return Placement(drawRect: rect, clipsToBounds: true)

    case .scaleProportionallyDown:
      let scale = min(1.0, min(bounds.width / imageSize.width, bounds.height / imageSize.height))
      let width = imageSize.width * scale
      let height = imageSize.height * scale
      return Placement(
        drawRect: CGRect(
          x: bounds.midX - width / 2,
          y: bounds.midY - height / 2,
          width: width,
          height: height
        ),
        clipsToBounds: true
      )

    case .scaleProportionallyUpOrDown:
      let scale = allowClipping
        ? max(bounds.width / imageSize.width, bounds.height / imageSize.height)
        : min(bounds.width / imageSize.width, bounds.height / imageSize.height)
      let width = imageSize.width * scale
      let height = imageSize.height * scale
      return Placement(
        drawRect: CGRect(
          x: bounds.midX - width / 2,
          y: bounds.midY - height / 2,
          width: width,
          height: height
        ),
        clipsToBounds: true
      )

    @unknown default:
      let scale = max(bounds.width / imageSize.width, bounds.height / imageSize.height)
      let width = imageSize.width * scale
      let height = imageSize.height * scale
      return Placement(
        drawRect: CGRect(
          x: bounds.midX - width / 2,
          y: bounds.midY - height / 2,
          width: width,
          height: height
        ),
        clipsToBounds: true
      )
    }
  }
}

// MARK: - Wallpaper Rendering View

private final class DesktopWallpaperShieldContentView: NSView {
  var wallpaperImage: NSImage?
  var imageScaling: NSImageScaling = .scaleProportionallyUpOrDown
  var allowClipping: Bool = true
  var fillColor: NSColor = NSColor(srgbRed: 0.11, green: 0.13, blue: 0.17, alpha: 1.0)

  override var isOpaque: Bool { true }

  override func draw(_ dirtyRect: NSRect) {
    guard let context = NSGraphicsContext.current?.cgContext else { return }
    context.saveGState()
    defer { context.restoreGState() }

    context.setFillColor(fillColor.cgColor)
    context.fill(bounds)

    guard let wallpaperImage else { return }
    let layout = DesktopWallpaperDrawLayout.placement(
      imageSize: wallpaperImage.size,
      in: bounds,
      scaling: imageScaling,
      allowClipping: allowClipping
    )
    if layout.clipsToBounds {
      context.clip(to: bounds)
    }
    NSGraphicsContext.current?.imageInterpolation = .high
    wallpaperImage.draw(
      in: layout.drawRect,
      from: .zero,
      operation: .sourceOver,
      fraction: 1.0
    )
  }
}

// MARK: - Per-Screen Wallpaper Shield Window

@MainActor
final class RecordingDesktopWallpaperShieldWindow: NSWindow {
  static var desktopShieldWindowLevel: NSWindow.Level {
    NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
  }

  private let wallpaperView = DesktopWallpaperShieldContentView()

  var shieldWindowID: CGWindowID {
    CGWindowID(max(0, windowNumber))
  }

  init(screen: NSScreen, customWallpaperImage: NSImage? = nil) {
    super.init(
      contentRect: screen.frame,
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )

    level = Self.desktopShieldWindowLevel
    collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
    isOpaque = true
    backgroundColor = .black
    hasShadow = false
    ignoresMouseEvents = true
    hidesOnDeactivate = false
    isReleasedWhenClosed = false
    // Must stay `.readOnly` (never `.none`) and NOT registered as `.recordingControls`
    // so both live screen and recorded frames see the clean wallpaper stage.
    sharingType = .readOnly

    wallpaperView.frame = CGRect(origin: .zero, size: screen.frame.size)
    wallpaperView.autoresizingMask = [.width, .height]
    contentView = wallpaperView

    reloadWallpaper(for: screen, customImage: customWallpaperImage)
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  func reloadWallpaper(for screen: NSScreen, customImage: NSImage? = nil) {
    setFrame(screen.frame, display: false)
    let options = NSWorkspace.shared.desktopImageOptions(for: screen)
    let scalingRaw = (options?[.imageScaling] as? NSNumber)?.uintValue
    let scaling = scalingRaw.flatMap(NSImageScaling.init(rawValue:)) ?? .scaleProportionallyUpOrDown
    let allowClipping = (options?[.allowClipping] as? NSNumber)?.boolValue ?? true
    let fillColor = (options?[.fillColor] as? NSColor)
      ?? NSColor(srgbRed: 0.11, green: 0.13, blue: 0.17, alpha: 1.0)

    wallpaperView.imageScaling = scaling
    wallpaperView.allowClipping = allowClipping
    wallpaperView.fillColor = fillColor
    wallpaperView.wallpaperImage = customImage ?? Self.loadDesktopWallpaperImage(for: screen)
    wallpaperView.needsDisplay = true
  }

  static func loadDesktopWallpaperImage(for screen: NSScreen) -> NSImage? {
    guard let url = NSWorkspace.shared.desktopImageURL(for: screen) else {
      return nil
    }

    var isDirectory: ObjCBool = false
    if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue {
      let candidates = (try? FileManager.default.contentsOfDirectory(
        at: url,
        includingPropertiesForKeys: nil,
        options: [.skipsHiddenFiles]
      )) ?? []
      let imageExtensions: Set<String> = ["heic", "jpg", "jpeg", "png", "tiff", "webp"]
      if let firstImageURL = candidates
        .sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        .first(where: { imageExtensions.contains($0.pathExtension.lowercased()) }) {
        return loadImage(from: firstImageURL)
      }
      return nil
    }

    return loadImage(from: url)
  }

  private static func loadImage(from url: URL) -> NSImage? {
    if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
       let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) {
      return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
    return NSImage(contentsOf: url)
  }
}

// MARK: - Multi-Screen Clean-Stage Shield Controller

@MainActor
final class RecordingDesktopWallpaperShieldController {
  static let shared = RecordingDesktopWallpaperShieldController()

  private(set) var shieldWindows: [RecordingDesktopWallpaperShieldWindow] = []
  private var screenObserver: NSObjectProtocol?
  private var spaceObserver: NSObjectProtocol?

  init() {}

  var isActive: Bool {
    !shieldWindows.isEmpty
  }

  var activeWindowIDs: [CGWindowID] {
    shieldWindows.compactMap { window in
      let id = window.shieldWindowID
      return id > 0 ? id : nil
    }
  }

  func activate(
    screens: [NSScreen] = NSScreen.screens,
    customWallpaperImage: NSImage? = nil
  ) {
    if customWallpaperImage == nil,
       shieldWindows.count == screens.count,
       zip(shieldWindows, screens).allSatisfy({ $0.0.frame == $0.1.frame && $0.0.isVisible }) {
      installObserversIfNeeded()
      return
    }
    rebuildShieldWindows(for: screens, customWallpaperImage: customWallpaperImage)
    installObserversIfNeeded()
  }

  func deactivate() {
    removeObservers()
    for window in shieldWindows {
      window.orderOut(nil)
      window.close()
    }
    shieldWindows.removeAll()
  }

  private func rebuildShieldWindows(for screens: [NSScreen], customWallpaperImage: NSImage? = nil) {
    for existing in shieldWindows {
      existing.orderOut(nil)
      existing.close()
    }
    shieldWindows.removeAll()

    for screen in screens {
      let shield = RecordingDesktopWallpaperShieldWindow(
        screen: screen,
        customWallpaperImage: customWallpaperImage
      )
      shield.orderFrontRegardless()
      shieldWindows.append(shield)
    }
  }

  private func installObserversIfNeeded() {
    guard screenObserver == nil else { return }
    screenObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.isActive else { return }
        self.rebuildShieldWindows(for: NSScreen.screens)
      }
    }

    spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        guard let self, self.isActive else { return }
        for (window, screen) in zip(self.shieldWindows, NSScreen.screens) {
          window.reloadWallpaper(for: screen)
        }
      }
    }
  }

  private func removeObservers() {
    if let screenObserver {
      NotificationCenter.default.removeObserver(screenObserver)
      self.screenObserver = nil
    }
    if let spaceObserver {
      NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver)
      self.spaceObserver = nil
    }
  }
}
