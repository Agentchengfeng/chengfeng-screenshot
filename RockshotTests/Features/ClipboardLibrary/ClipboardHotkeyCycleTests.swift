//
//  ClipboardHotkeyCycleTests.swift
//  RockshotTests
//
//  [INPUT]: ClipboardPanelController, ClipboardHotkeyCycleState, ClipboardPanel, ClipboardPanelViewModel, ClipLibraryStore, DatabaseManager, CaptureHistoryStore
//  [OUTPUT]: Tests for ClipboardPanel window level above AnnotateWindow, Maccy-style hold/repeat hotkey state transitions, and linear focus cycling
//  [POS]: Unit tests for clipboard hotkey cycling & overlay ordering over Annotate
//  [PROTOCOL]: Update this header on change, then check CLAUDE.md
//

import AppKit
import Carbon.HIToolbox
import XCTest
@testable import Rockshot

@MainActor
final class ClipboardHotkeyCycleTests: XCTestCase {
  // Retain ObservableObjects for process lifetime to avoid macOS 15+ back-deployed XCTest deinit crash.
  private static var retainedViewModels: [ClipboardPanelViewModel] = []
  private static var retainedStores: [ClipLibraryStore] = []

  func testClipboardPanelWindowLevelSitsAboveAnnotatePinnedAndStatusBarWindows() {
    XCTAssertGreaterThan(
      ClipboardPanel.defaultLevel.rawValue,
      NSWindow.Level.floating.rawValue + 1,
      "ClipboardPanel must appear above active AnnotateWindow (.floating + 1)"
    )
    XCTAssertGreaterThan(
      ClipboardPanel.defaultLevel.rawValue,
      NSWindow.Level.floating.rawValue + 2,
      "ClipboardPanel must appear above pinned floating windows (.floating + 2)"
    )
    XCTAssertGreaterThan(
      ClipboardPanel.defaultLevel.rawValue,
      NSWindow.Level.statusBar.rawValue,
      "ClipboardPanel must appear above modal Alerts and statusBar HUD overlays"
    )
    XCTAssertLessThan(
      ClipboardPanel.defaultLevel.rawValue,
      NSWindow.Level.popUpMenu.rawValue,
      "ClipboardPanel must stay below NSMenu context menus and SwiftUI Menu popups"
    )
    XCTAssertGreaterThan(
      ClipboardPanel.pinnedLevel.rawValue,
      ClipboardPanel.defaultLevel.rawValue
    )
    XCTAssertLessThan(
      ClipboardPanel.pinnedLevel.rawValue,
      NSWindow.Level.popUpMenu.rawValue,
      "Pinned ClipboardPanel must also stay below NSMenu context menus and tooltips"
    )
  }

  func testTriggerActionArmsCyclesAndTogglesClose() {
    let required: NSEvent.ModifierFlags = [.command, .shift]

    // Opening from hidden arms hold/repeat cycling.
    XCTAssertEqual(
      ClipboardHotkeyCycleState.actionForTrigger(
        isVisible: false,
        session: nil,
        currentModifiers: required
      ),
      .openAndArm
    )

    // Repeated trigger while panel is visible and modifiers stay held advances selection.
    let session = ClipboardHotkeyCycleState(
      requiredModifiers: required,
      keyCode: UInt32(kVK_ANSI_V),
      hasCycled: false
    )
    XCTAssertEqual(
      ClipboardHotkeyCycleState.actionForTrigger(
        isVisible: true,
        session: session,
        currentModifiers: [.command, .shift, .capsLock]
      ),
      .cycleNext
    )

    // Pressing shortcut again when no cycling session is active toggles closed.
    XCTAssertEqual(
      ClipboardHotkeyCycleState.actionForTrigger(
        isVisible: true,
        session: nil,
        currentModifiers: required
      ),
      .toggleClose
    )
  }

  func testReleaseActionCopiesOnlyWhenCycled() {
    let quickTapSession = ClipboardHotkeyCycleState(
      requiredModifiers: [.command, .shift],
      keyCode: UInt32(kVK_ANSI_V),
      hasCycled: false
    )
    XCTAssertEqual(
      ClipboardHotkeyCycleState.actionForModifierRelease(session: quickTapSession),
      .keepOpen
    )

    let cycledSession = ClipboardHotkeyCycleState(
      requiredModifiers: [.command, .shift],
      keyCode: UInt32(kVK_ANSI_V),
      hasCycled: true
    )
    XCTAssertEqual(
      ClipboardHotkeyCycleState.actionForModifierRelease(session: cycledSession),
      .copyAndClose
    )
    XCTAssertEqual(ClipboardHotkeyCycleState.actionForModifierRelease(session: nil), .none)
  }

  func testStepFocusLinearWrapsForwardAndBackward() async throws {
    let tempDir = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotTests-ClipCycle-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: tempDir) }

    let dbManager = try DatabaseManager.openDatabase(at: tempDir.appendingPathComponent("test.db"))
    let store = ClipLibraryStore(
      dbPool: dbManager.dbPool,
      payloads: ClipPayloadStore(rootURL: tempDir.appendingPathComponent("payloads", isDirectory: true))
    )
    Self.retainedStores.append(store)

    let now = Date()
    _ = store.ingest(makeClipboardSnapshot(text: "First"), now: now)
    _ = store.ingest(makeClipboardSnapshot(text: "Second"), now: now.addingTimeInterval(1))
    _ = store.ingest(makeClipboardSnapshot(text: "Third"), now: now.addingTimeInterval(2))

    let viewModel = ClipboardPanelViewModel(store: store, monitor: .shared)
    Self.retainedViewModels.append(viewModel)

    // Allow GRDB ValueObservation on dbPool to deliver initial records to Combine pipeline.
    for _ in 0..<20 where viewModel.flatItems.count < 3 {
      try? await Task.sleep(nanoseconds: 25_000_000)
    }

    let items = viewModel.flatItems
    XCTAssertGreaterThanOrEqual(items.count, 3)
    viewModel.focusedID = items[0].id
    XCTAssertEqual(viewModel.focusedID, items[0].id)

    viewModel.stepFocusLinear(by: 1, wrap: true)
    XCTAssertEqual(viewModel.focusedID, items[1].id)

    viewModel.stepFocusLinear(by: 1, wrap: true)
    XCTAssertEqual(viewModel.focusedID, items[2].id)

    for _ in 2..<items.count {
      viewModel.stepFocusLinear(by: 1, wrap: true)
    }
    XCTAssertEqual(viewModel.focusedID, items[0].id)

    viewModel.stepFocusLinear(by: -1, wrap: true)
    XCTAssertEqual(viewModel.focusedID, items.last?.id)
  }

  private func makeClipboardSnapshot(text: String) -> ClipboardSnapshot {
    ClipboardSnapshot(
      items: [[ClipRepresentation(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))]],
      plainText: text,
      fileURLs: [],
      hasImageData: false,
      hasRichText: false,
      imageSize: nil,
      sourceAppBundleID: "com.apple.Notes",
      sourceAppName: "Notes"
    )
  }
}
