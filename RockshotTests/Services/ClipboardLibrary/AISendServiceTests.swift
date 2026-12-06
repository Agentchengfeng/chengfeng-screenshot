//
//  AISendServiceTests.swift
//  RockshotTests
//

@testable import Rockshot
import XCTest

final class AISendServiceTests: XCTestCase {
  @MainActor
  func testInstalledTargets_discoversMockAppBundleFromCustomDirectory() throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("AISendServiceTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let fakeCursor = tempDir.appendingPathComponent("Cursor.app/Contents", isDirectory: true)
    try FileManager.default.createDirectory(at: fakeCursor, withIntermediateDirectories: true)
    let plist: [String: Any] = [
      "CFBundleIdentifier": "com.todesktop.230313mzl4w4u92",
      "CFBundleName": "Cursor",
    ]
    let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
    try data.write(to: fakeCursor.appendingPathComponent("Info.plist"))

    let targets = AISendService.installedTargets(applicationDirectories: [tempDir])
    XCTAssertFalse(targets.isEmpty)
    XCTAssertTrue(targets.contains(where: { $0.id == "cursor" }))
  }

  @MainActor
  func testAutomationPresetSendToAI_includesResizeCopyAndOpenSteps() {
    let automation = AutomationPreset.sendToAI.makeAutomation()
    XCTAssertEqual(automation.steps.count, 4)
    let hasResize = automation.steps.contains {
      if case .action(.resize) = $0.content { return true }
      return false
    }
    let hasCopy = automation.steps.contains {
      if case .action(.copyImage) = $0.content { return true }
      return false
    }
    let hasOpenInApp = automation.steps.contains {
      if case .action(.openInApp) = $0.content { return true }
      return false
    }
    XCTAssertTrue(hasResize)
    XCTAssertTrue(hasCopy)
    XCTAssertTrue(hasOpenInApp)
  }
}
