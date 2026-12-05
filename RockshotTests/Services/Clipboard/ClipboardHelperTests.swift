//
//  ClipboardHelperTests.swift
//  RockshotTests
//
//  Unit tests for ClipboardHelper format handling and file copy logic.
//

import AppKit
import XCTest
@testable import Rockshot

@MainActor
final class ClipboardHelperTests: XCTestCase {

  private var originalFormat: String?

  override func setUp() {
    super.setUp()
    originalFormat = UserDefaults.standard.string(forKey: PreferencesKeys.screenshotFormat)
  }

  override func tearDown() {
    if let originalFormat {
      UserDefaults.standard.set(originalFormat, forKey: PreferencesKeys.screenshotFormat)
    } else {
      UserDefaults.standard.removeObject(forKey: PreferencesKeys.screenshotFormat)
    }
    super.tearDown()
  }

  func testCopyFileURLs_emptyArray_noOp() {
    ClipboardHelper.copyFileURLs([])
    // Should not crash
  }

  func testCopyImageFromURL_missingFile_logsAndReturns() {
    let missingURL = URL(fileURLWithPath: "/tmp/\(UUID().uuidString)_nonexistent.png")
    ClipboardHelper.copyImage(from: missingURL)
    // Should not crash; pasteboard may be empty or unchanged
  }

  func testCopyImageFromURL_validFile_copiesToClipboard() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    guard let cgImage = TestImageFactory.solidColor(width: 10, height: 10) else {
      XCTFail("Failed to create test image")
      return
    }
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))
    guard let data = AnnotateExporter.imageData(from: nsImage, for: "png") else {
      XCTFail("Failed to encode test image")
      return
    }
    let fileURL = tempDir.appendingPathComponent("test.png")
    try data.write(to: fileURL)

    ClipboardHelper.copyImage(from: fileURL)
    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    
    // Core Sandbox Compatibility: writeObjects([NSURL]) registers the file URL type
    XCTAssertTrue(item.types.contains(.fileURL))
    
    // Image Augmentation: PNG omits explicit TIFF on the item so straight-alpha PNG is preferred,
    // while NSPasteboard still synthesizes TIFF on demand for legacy readers.
    XCTAssertTrue(item.types.contains(.png))
    XCTAssertFalse(item.types.contains(.tiff))
    XCTAssertTrue(pasteboard.types?.contains(.tiff) == true)
    XCTAssertNotNil(pasteboard.data(forType: .tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.count, 1)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
  }

  func testCopyRenderedImage_withPNGFormat() throws {
    UserDefaults.standard.set(ImageFormatOption.png.rawValue, forKey: PreferencesKeys.screenshotFormat)
    guard let cgImage = TestImageFactory.solidColor(width: 10, height: 10) else {
      XCTFail("Failed to create test image")
      return
    }
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))
    ClipboardHelper.copyImage(nsImage)
    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(.png))
    XCTAssertFalse(item.types.contains(.tiff))
    XCTAssertTrue(pasteboard.types?.contains(.tiff) == true)
    XCTAssertNotNil(pasteboard.data(forType: .tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.count, 1)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
  }

  func testCopyRenderedImage_withJPEGFormat() throws {
    UserDefaults.standard.set(ImageFormatOption.jpeg.rawValue, forKey: PreferencesKeys.screenshotFormat)
    guard let cgImage = TestImageFactory.solidColor(width: 10, height: 10) else {
      XCTFail("Failed to create test image")
      return
    }
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))
    ClipboardHelper.copyImage(nsImage)
    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    let jpegType = NSPasteboard.PasteboardType("public.jpeg")
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(jpegType))
    XCTAssertTrue(item.types.contains(.tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.count, 1)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
  }

  func testCopyRenderedImage_withWebPFormat() throws {
    UserDefaults.standard.set(ImageFormatOption.webp.rawValue, forKey: PreferencesKeys.screenshotFormat)
    guard let cgImage = TestImageFactory.solidColor(width: 10, height: 10) else {
      XCTFail("Failed to create test image")
      return
    }
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))
    ClipboardHelper.copyImage(nsImage)
    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    let webpType = NSPasteboard.PasteboardType("org.webmproject.webp")
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(webpType))
    XCTAssertTrue(item.types.contains(.tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.count, 1)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
  }

  func testCopyImageFromURL_undecodableWebP_keepsSingleFileAndOriginalDataItem() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("test.webp")
    try Data([0x52, 0x49, 0x46, 0x46]).write(to: fileURL)

    ClipboardHelper.copyImage(from: fileURL)
    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    let webPType = NSPasteboard.PasteboardType("org.webmproject.webp")

    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(webPType))
    XCTAssertFalse(item.types.contains(.tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.count, 1)
  }

  func testCopyMediaFile_validVideoFile_addsFileURLAndFallbackRepresentations() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("recording.mp4")
    try Data([0, 1, 2, 3]).write(to: fileURL)

    ClipboardHelper.copyMediaFile(from: fileURL)

    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(.URL))
    XCTAssertTrue(item.types.contains(.string))
    XCTAssertEqual(item.string(forType: .fileURL), fileURL.absoluteString)
    XCTAssertEqual(item.string(forType: .URL), fileURL.absoluteString)
    XCTAssertEqual(item.string(forType: .string), fileURL.path)
    XCTAssertEqual(
      (pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.first?.standardizedFileURL,
      fileURL.standardizedFileURL
    )
  }

  func testCopyFileURLs_multipleURLs_copiesAllToClipboard() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let url1 = tempDir.appendingPathComponent("file1.png")
    let url2 = tempDir.appendingPathComponent("file2.txt")
    try Data([1, 2, 3]).write(to: url1)
    try Data([4, 5, 6]).write(to: url2)

    ClipboardHelper.copyFileURLs([url1, url2])

    let pasteboard = NSPasteboard.general
    let items = try XCTUnwrap(pasteboard.pasteboardItems)
    XCTAssertEqual(items.count, 2)
    XCTAssertTrue(items[0].types.contains(.fileURL))
    XCTAssertTrue(items[1].types.contains(.fileURL))

    let readURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL]
    XCTAssertEqual(readURLs?.count, 2)
    XCTAssertEqual(readURLs?[0].standardizedFileURL, url1.standardizedFileURL)
    XCTAssertEqual(readURLs?[1].standardizedFileURL, url2.standardizedFileURL)
  }

  // MARK: - Image-only clipboard content (#699)
  // The mode is passed explicitly: the setting lives in shared UserDefaults, and
  // parallel test processes copying images would otherwise race on it.

  func testCopyImageFromURL_imageOnly_writesDataWithoutFileURL() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let cgImage = try XCTUnwrap(TestImageFactory.solidColor(width: 10, height: 10))
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))
    let data = try XCTUnwrap(AnnotateExporter.imageData(from: nsImage, for: "png"))
    let fileURL = tempDir.appendingPathComponent("test.png")
    try data.write(to: fileURL)

    ClipboardHelper.copyImage(from: fileURL, content: .imageOnly)

    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertFalse(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(.png))
    XCTAssertFalse(item.types.contains(.tiff))
    XCTAssertTrue(pasteboard.types?.contains(.tiff) == true)
    XCTAssertNotNil(pasteboard.data(forType: .tiff))
    XCTAssertEqual(item.data(forType: .png), data)
    XCTAssertTrue((pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL])?.isEmpty ?? true)
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
    XCTAssertFalse(ClipboardHelper.isReferencedByGeneralPasteboard(fileURL))
  }

  func testCopyRenderedImage_imageOnly_withJPEGFormat_writesDataWithoutFileURL() throws {
    UserDefaults.standard.set(ImageFormatOption.jpeg.rawValue, forKey: PreferencesKeys.screenshotFormat)
    let cgImage = try XCTUnwrap(TestImageFactory.solidColor(width: 10, height: 10))
    let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: 10, height: 10))

    ClipboardHelper.copyImage(nsImage, format: .jpeg, content: .imageOnly)

    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertEqual(pasteboard.pasteboardItems?.count, 1)
    XCTAssertFalse(item.types.contains(.fileURL))
    XCTAssertTrue(item.types.contains(NSPasteboard.PasteboardType("public.jpeg")))
    XCTAssertTrue(item.types.contains(.tiff))
    XCTAssertEqual((pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage])?.count, 1)
  }

  func testCopyImageFromURL_imageOnly_undecodableImage_keepsFileURL() throws {
    let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fileURL = tempDir.appendingPathComponent("test.webp")
    try Data([0x52, 0x49, 0x46, 0x46]).write(to: fileURL)

    ClipboardHelper.copyImage(from: fileURL, content: .imageOnly)

    let item = try XCTUnwrap(NSPasteboard.general.pasteboardItems?.first)
    XCTAssertEqual(NSPasteboard.general.pasteboardItems?.count, 1)
    XCTAssertTrue(item.types.contains(.fileURL))
  }

  func testCopyRenderedImage_transparentPNG_preservesAlphaInPNGAndSynthesizedTIFF() throws {
    let transparentImage = makeRoundedTransparentImage(width: 60, height: 60, cornerRadius: 16)
    ClipboardHelper.copyImage(transparentImage, format: .png, content: .imageOnly)

    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertTrue(item.types.contains(.png))
    XCTAssertFalse(item.types.contains(.tiff))

    let pngData = try XCTUnwrap(item.data(forType: .png))
    let pngRep = try XCTUnwrap(NSBitmapImageRep(data: pngData))
    XCTAssertEqual(pngRep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01)
    XCTAssertEqual(pngRep.colorAt(x: 30, y: 30)?.alphaComponent ?? 0, 1, accuracy: 0.01)

    let pngSource = try XCTUnwrap(CGImageSourceCreateWithData(pngData as CFData, nil))
    let pngCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(pngSource, 0, nil))
    let pngBytes = try XCTUnwrap(pngCG.dataProvider?.data as Data?)
    XCTAssertEqual(Array(pngBytes.prefix(4)), [255, 255, 255, 0])

    let tiffData = try XCTUnwrap(pasteboard.data(forType: .tiff))
    let tiffRep = try XCTUnwrap(NSBitmapImageRep(data: tiffData))
    XCTAssertEqual(tiffRep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01)
    XCTAssertEqual(tiffRep.colorAt(x: 30, y: 30)?.alphaComponent ?? 0, 1, accuracy: 0.01)

    let tiffSource = try XCTUnwrap(CGImageSourceCreateWithData(tiffData as CFData, nil))
    let tiffCG = try XCTUnwrap(CGImageSourceCreateImageAtIndex(tiffSource, 0, nil))
    let tiffBytes = try XCTUnwrap(tiffCG.dataProvider?.data as Data?)
    XCTAssertEqual(Array(tiffBytes.prefix(4)), [255, 255, 255, 0])
  }

  func testCopyRenderedImage_transparentJPEG_flattensBothJPEGAndTIFFOnWhite() throws {
    let transparentImage = makeRoundedTransparentImage(width: 60, height: 60, cornerRadius: 16)
    ClipboardHelper.copyImage(transparentImage, format: .jpeg, content: .imageOnly)

    let pasteboard = NSPasteboard.general
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    let jpegType = NSPasteboard.PasteboardType("public.jpeg")
    XCTAssertTrue(item.types.contains(jpegType))
    XCTAssertTrue(item.types.contains(.tiff))

    let jpegRep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(item.data(forType: jpegType))))
    let jpegCorner = try XCTUnwrap(jpegRep.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(jpegCorner.redComponent, 0.9)
    XCTAssertGreaterThan(jpegCorner.greenComponent, 0.9)
    XCTAssertGreaterThan(jpegCorner.blueComponent, 0.9)
    XCTAssertEqual(jpegCorner.alphaComponent, 1, accuracy: 0.01)

    let tiffRep = try XCTUnwrap(NSBitmapImageRep(data: try XCTUnwrap(item.data(forType: .tiff))))
    let tiffCorner = try XCTUnwrap(tiffRep.colorAt(x: 0, y: 0)?.usingColorSpace(.sRGB))
    XCTAssertGreaterThan(tiffCorner.redComponent, 0.9)
    XCTAssertGreaterThan(tiffCorner.greenComponent, 0.9)
    XCTAssertGreaterThan(tiffCorner.blueComponent, 0.9)
    XCTAssertEqual(tiffCorner.alphaComponent, 1, accuracy: 0.01)
  }

  func testRockshotPasteboardWritesDistinguishesOwnedFromSkipped() throws {
    RockshotPasteboardWrites.reset()
    defer { RockshotPasteboardWrites.reset() }

    let activeCount = ClipboardHelper.copyText("active-copy", skipClipboardLibrary: false)
    XCTAssertTrue(RockshotPasteboardWrites.isOwned(changeCount: activeCount))
    XCTAssertFalse(RockshotPasteboardWrites.shouldSkipClipboardLibrary(changeCount: activeCount))

    let skippedCount = ClipboardHelper.copyText("skipped-copy", skipClipboardLibrary: true)
    XCTAssertTrue(RockshotPasteboardWrites.isOwned(changeCount: skippedCount))
    XCTAssertTrue(RockshotPasteboardWrites.shouldSkipClipboardLibrary(changeCount: skippedCount))
  }

  private func makeRoundedTransparentImage(width: Int, height: Int, cornerRadius: CGFloat) -> NSImage {
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: width,
      pixelsHigh: height,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    )!
    rep.size = NSSize(width: width, height: height)
    let graphicsContext = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsContext
    let cg = graphicsContext.cgContext
    cg.addPath(CGPath(
      roundedRect: CGRect(x: 0, y: 0, width: width, height: height),
      cornerWidth: cornerRadius,
      cornerHeight: cornerRadius,
      transform: nil
    ))
    cg.clip()
    cg.setFillColor(NSColor.systemBlue.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()

    let image = NSImage(size: NSSize(width: width, height: height))
    image.addRepresentation(rep)
    return image
  }
}
