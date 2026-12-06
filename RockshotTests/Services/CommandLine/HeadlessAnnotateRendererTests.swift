//
//  HeadlessAnnotateRendererTests.swift
//  RockshotTests
//

import AppKit
@testable import Rockshot
import RockshotCLIProtocol
import XCTest

final class HeadlessAnnotateRendererTests: XCTestCase {
  @MainActor
  func testAnnotateImage_rendersSilkBackdropWindowChromeAndCoordinateSteps() async throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("HeadlessAnnotateTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let rawURL = tempDir.appendingPathComponent("sample-window.png")
    try writeSyntheticWindowPNG(to: rawURL, width: 640, height: 420)

    let params = AnnotateImageParams(
      sourcePath: rawURL.path,
      format: .png,
      maxDimension: 1200,
      beautify: "auto",
      windowChrome: "macos",
      steps: [
        CLIStepBadgeSpec(number: 1, target: "140,120"),
        CLIStepBadgeSpec(number: 2, target: "420,260"),
      ],
      boxes: ["110,96,180,52"],
      callouts: [
        CLICalloutSpec(text: "点击这里检查更新", target: "420,260"),
      ],
      arrows: ["220,180->400,250"]
    )

    let result = try await HeadlessAnnotateRenderer.annotateImage(
      params,
      caller: nil,
      requireOnboarding: false
    )
    XCTAssertEqual(result.files.count, 1)
    let output = result.files[0]
    defer { try? FileManager.default.removeItem(atPath: output.path) }

    XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    // Silk backdrop + macOS window chrome expands dimensions beyond 640x420 while staying <= maxDimension (1200)
    XCTAssertGreaterThan(output.width, 640)
    XCTAssertGreaterThan(output.height, 420)
    XCTAssertLessThanOrEqual(max(output.width, output.height), 1200)
    XCTAssertGreaterThan(output.bytes, 1_000)
  }

  @MainActor
  func testAnnotateImage_matchesVisibleTextViaVisionOCR() async throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("HeadlessAnnotateOCRTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let rawURL = tempDir.appendingPathComponent("ui-dialog.png")
    try writeSyntheticWindowPNG(to: rawURL, width: 720, height: 440, buttonLabel: "Check for Updates")

    let params = AnnotateImageParams(
      sourcePath: rawURL.path,
      format: .png,
      beautify: "auto",
      steps: [CLIStepBadgeSpec(number: 1, target: "Check for Updates")],
      boxes: ["Check for Updates"],
      callouts: [CLICalloutSpec(text: "Click to upgrade", target: "Check for Updates")]
    )

    let result = try await HeadlessAnnotateRenderer.annotateImage(
      params,
      caller: nil,
      requireOnboarding: false
    )
    XCTAssertEqual(result.files.count, 1)
    let output = result.files[0]
    defer { try? FileManager.default.removeItem(atPath: output.path) }
    XCTAssertTrue(FileManager.default.fileExists(atPath: output.path))
    XCTAssertGreaterThan(output.width, 720)
  }

  private func writeSyntheticWindowPNG(
    to url: URL,
    width: Int,
    height: Int,
    buttonLabel: String = "Update Now"
  ) throws {
    let image = NSImage(size: NSSize(width: width, height: height))
    image.lockFocus()
    NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).setFill()
    NSBezierPath(rect: NSRect(x: 0, y: 0, width: width, height: height)).fill()

    let buttonRect = NSRect(x: 220, y: 180, width: 280, height: 56)
    NSColor(calibratedRed: 0.12, green: 0.35, blue: 0.88, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: buttonRect, xRadius: 12, yRadius: 12).fill()

    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.systemFont(ofSize: 24, weight: .semibold),
      .foregroundColor: NSColor.white,
      .paragraphStyle: paragraph,
    ]
    let textRect = NSRect(x: buttonRect.minX, y: buttonRect.minY + 12, width: buttonRect.width, height: 32)
    (buttonLabel as NSString).draw(in: textRect, withAttributes: attrs)
    image.unlockFocus()

    guard
      let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:])
    else {
      throw NSError(domain: "HeadlessAnnotateRendererTests", code: 1)
    }
    try png.write(to: url)
  }
}
