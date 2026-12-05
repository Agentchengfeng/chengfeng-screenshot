//
//  ClipboardPanelViewModelTests.swift
//  RockshotTests
//
//  [INPUT]: ClipboardPanelViewModel, ClipLibraryStore, DatabaseManager, ClipboardLibraryPreferences
//  [OUTPUT]: ClipboardPanelViewModelTests（多选模式、复选框切换、按天全选、截图收藏、删除确认、偏好热更新）
//  [POS]: 剪贴板面板视图模型的回归测试，使用独立临时数据库，不碰用户数据。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI
import XCTest
@testable import Rockshot

@MainActor
final class ClipboardPanelViewModelTests: XCTestCase {
  // Retain ObservableObjects for process lifetime to avoid macOS 15+ back-deployed XCTest deinit crash.
  private static var retainedViewModels: [ClipboardPanelViewModel] = []
  private static var retainedStores: [ClipLibraryStore] = []

  private var directory: URL!
  private var store: ClipLibraryStore!
  private var viewModel: ClipboardPanelViewModel!
  private var originalIncludeCaptures: Any?

  override func setUpWithError() throws {
    originalIncludeCaptures = UserDefaults.standard.object(forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)
    UserDefaults.standard.set(true, forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)

    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotTests-ClipVM-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let dbManager = try DatabaseManager.openDatabase(at: directory.appendingPathComponent("test.db"))
    store = ClipLibraryStore(
      dbPool: dbManager.dbPool,
      payloads: ClipPayloadStore(rootURL: directory.appendingPathComponent("payloads", isDirectory: true))
    )
    Self.retainedStores.append(store)

    viewModel = ClipboardPanelViewModel(store: store, monitor: .shared)
    Self.retainedViewModels.append(viewModel)
  }

  override func tearDownWithError() throws {
    if let originalIncludeCaptures {
      UserDefaults.standard.set(originalIncludeCaptures, forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)
    } else {
      UserDefaults.standard.removeObject(forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)
    }
    try? FileManager.default.removeItem(at: directory)
  }

  private func waitForFeedCount(_ expectedAtLeast: Int) async {
    for _ in 0..<25 where viewModel.flatItems.count < expectedAtLeast {
      try? await Task.sleep(nanoseconds: 25_000_000)
    }
  }

  private func makeTextSnapshot(_ text: String) -> ClipboardSnapshot {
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

  func testCheckboxAndSelectionModeClickNeverCopyOrClearSelection() async throws {
    let now = Date()
    let r1 = try XCTUnwrap(store.ingest(makeTextSnapshot("Alpha-\(UUID().uuidString)"), now: now))
    let r2 = try XCTUnwrap(store.ingest(makeTextSnapshot("Beta-\(UUID().uuidString)"), now: now.addingTimeInterval(1)))
    let r3 = try XCTUnwrap(store.ingest(makeTextSnapshot("Gamma-\(UUID().uuidString)"), now: now.addingTimeInterval(2)))
    await waitForFeedCount(3)

    let item1 = try XCTUnwrap(viewModel.flatItems.first { $0.id == r1.id })
    let item2 = try XCTUnwrap(viewModel.flatItems.first { $0.id == r2.id })
    let item3 = try XCTUnwrap(viewModel.flatItems.first { $0.id == r3.id })

    // 1. Direct checkbox toggle never sets lastCopiedID
    viewModel.toggleSelection(item1)
    XCTAssertTrue(viewModel.isSelectionActive)
    XCTAssertEqual(viewModel.selectedIDs, [item1.id])
    XCTAssertNil(viewModel.lastCopiedID)

    // 2. Ordinary click while selection is active toggles item2 without clearing item1 and without copying
    viewModel.click(item2, modifiers: [])
    XCTAssertEqual(viewModel.selectedIDs, [item1.id, item2.id])
    XCTAssertNil(viewModel.lastCopiedID)

    // 3. Clicking already selected item1 deselects only item1
    viewModel.click(item1, modifiers: [])
    XCTAssertEqual(viewModel.selectedIDs, [item2.id])
    XCTAssertNil(viewModel.lastCopiedID)

    // 4. Explicit selection mode stays active even if selectedIDs becomes empty; ordinary click adds item3
    viewModel.toggleSelectionMode()
    XCTAssertTrue(viewModel.isSelectionMode)
    viewModel.click(item2, modifiers: [])
    XCTAssertTrue(viewModel.selectedIDs.isEmpty)
    XCTAssertTrue(viewModel.isSelectionActive)
    viewModel.click(item3, modifiers: [])
    XCTAssertEqual(viewModel.selectedIDs, [item3.id])
    XCTAssertNil(viewModel.lastCopiedID)

    // 5. clearSelection exits selection mode and clears selectedIDs
    viewModel.clearSelection()
    XCTAssertFalse(viewModel.isSelectionActive)
    XCTAssertTrue(viewModel.selectedIDs.isEmpty)
  }

  func testSectionSelectionAndBatchFavoriteAndDeleteConfirmation() async throws {
    let now = Date()
    let r1 = try XCTUnwrap(store.ingest(makeTextSnapshot("One-\(UUID().uuidString)"), now: now))
    let r2 = try XCTUnwrap(store.ingest(makeTextSnapshot("Two-\(UUID().uuidString)"), now: now.addingTimeInterval(1)))
    await waitForFeedCount(2)

    let section = try XCTUnwrap(viewModel.sections.first)
    viewModel.toggleSectionSelection(section)
    XCTAssertTrue(viewModel.isSectionFullySelected(section))
    XCTAssertTrue(viewModel.selectedIDs.isSuperset(of: [r1.id, r2.id]))

    // Batch favorite turns on for both
    viewModel.toggleFavoriteSelection()
    try? await Task.sleep(nanoseconds: 50_000_000)
    let fetchedAfterFav = try store.fetchRecords().filter { $0.id == r1.id || $0.id == r2.id }
    XCTAssertTrue(fetchedAfterFav.allSatisfy(\.isFavorite))

    // Batch delete sets pendingDeletion instead of deleting immediately
    viewModel.requestDelete()
    XCTAssertEqual(viewModel.pendingDeletion?.count, viewModel.selectedIDs.count)
    XCTAssertEqual(try store.fetchRecords().filter { $0.id == r1.id || $0.id == r2.id }.count, 2)

    viewModel.confirmPendingDeletion()
    XCTAssertNil(viewModel.pendingDeletion)
    XCTAssertEqual(try store.fetchRecords().filter { $0.id == r1.id || $0.id == r2.id }.count, 0)
  }

  func testSingleDeleteDeletesWithoutConfirmation() async throws {
    let r1 = try XCTUnwrap(store.ingest(makeTextSnapshot("Single-\(UUID().uuidString)")))
    await waitForFeedCount(1)
    let item1 = try XCTUnwrap(viewModel.flatItems.first { $0.id == r1.id })

    viewModel.requestDelete(item1)
    XCTAssertNil(viewModel.pendingDeletion)
    XCTAssertTrue(try store.fetchRecords().filter { $0.id == r1.id }.isEmpty)
  }

  func testCaptureFavoriteAndIncludeCapturesPreferenceReload() async throws {
    let captureID = UUID()
    let captureRecord = CaptureHistoryRecord(
      id: captureID, filePath: "/tmp/shot-\(captureID.uuidString).png",
      fileName: "shot.png", captureType: .screenshot, fileSize: 100,
      capturedAt: Date(), width: 100, height: 100, duration: nil,
      thumbnailPath: nil, isDeleted: false
    )
    let item = ClipFeedItem.capture(captureRecord, recognizedText: nil, isFavorite: false)

    viewModel.toggleFavorite(item)
    XCTAssertTrue(store.favoriteCaptureIDs.contains(captureID))
    viewModel.toggleFavorite(.capture(captureRecord, recognizedText: nil, isFavorite: true))
    XCTAssertFalse(store.favoriteCaptureIDs.contains(captureID))

    // Toggle includeCaptures preference and verify NotificationCenter triggers viewModel refresh path
    UserDefaults.standard.set(false, forKey: PreferencesKeys.clipboardLibraryIncludeCaptures)
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    XCTAssertFalse(viewModel.flatItems.contains {
      if case .capture = $0 { return true }
      return false
    })
  }

  func testCardHoverButtonsAndCheckboxNeverTriggerPrimaryCopyOnMouseClick() throws {
    let record = ClipRecord(
      id: UUID(), kind: .text, title: "Click test", plainText: "Click test",
      ocrText: nil, contentHash: UUID().uuidString, sourceAppBundleID: nil,
      sourceAppName: nil, createdAt: Date(), lastUsedAt: Date(), useCount: 0,
      isFavorite: false, tagsStorage: "", byteSize: 10, imageWidth: nil,
      imageHeight: nil, filePaths: nil
    )
    var primaryTapCount = 0
    var toggleSelectCount = 0
    var copyCount = 0
    var favoriteCount = 0
    var deleteCount = 0

    let card = ClipCardView(
      item: .clip(record),
      isFocused: false,
      isSelected: false,
      isSelectionActive: false,
      isJustCopied: false,
      shortcutIndex: nil,
      actions: ClipCardActions(
        primaryTap: { _, _ in primaryTapCount += 1 },
        toggleSelect: { _ in toggleSelectCount += 1 },
        copy: { copyCount += 1 },
        favorite: { favoriteCount += 1 },
        delete: { deleteCount += 1 },
        enlarge: {}
      ),
      initialHoveringForTesting: true
    )

    let cardSize = NSSize(width: 240, height: 178)
    let hostingView = NSHostingView(rootView: card.frame(width: cardSize.width, height: cardSize.height))
    let window = NSWindow(
      contentRect: NSRect(origin: NSPoint(x: 100, y: 100), size: cardSize),
      styleMask: [.borderless],
      backing: .buffered,
      defer: false
    )
    window.contentView = hostingView
    window.orderFrontRegardless()
    hostingView.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    defer { window.orderOut(nil) }

    func click(at point: NSPoint) throws {
      let down = try XCTUnwrap(NSEvent.mouseEvent(
        with: .leftMouseDown,
        location: point,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 1,
        clickCount: 1,
        pressure: 1
      ))
      let up = try XCTUnwrap(NSEvent.mouseEvent(
        with: .leftMouseUp,
        location: point,
        modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime + 0.01,
        windowNumber: window.windowNumber,
        context: nil,
        eventNumber: 2,
        clickCount: 1,
        pressure: 0
      ))
      window.sendEvent(down)
      window.sendEvent(up)
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    // NSWindow coordinates have origin at bottom-left; header is at top (y ≈ 157).
    // Delete (top-trailing): right=230, 22×22 -> midX=219, midY=157
    try click(at: NSPoint(x: 219, y: 157))
    XCTAssertEqual(deleteCount, 1)
    XCTAssertEqual(primaryTapCount, 0, "Clicking delete must NOT trigger card primaryTap/copy")

    // Favorite (middle of 3 buttons, spacing 2): midX=195, midY=157
    try click(at: NSPoint(x: 195, y: 157))
    XCTAssertEqual(favoriteCount, 1)
    XCTAssertEqual(primaryTapCount, 0, "Clicking favorite must NOT trigger card primaryTap/copy")

    // Copy (leftmost of 3 buttons): midX=171, midY=157
    try click(at: NSPoint(x: 171, y: 157))
    XCTAssertEqual(copyCount, 1)
    XCTAssertEqual(primaryTapCount, 0, "Clicking copy button must NOT trigger card primaryTap")

    // Selection checkbox (top-leading padding top 9, leading 8, 22×22): midX=19, midY=158
    try click(at: NSPoint(x: 19, y: 158))
    XCTAssertEqual(toggleSelectCount, 1)
    XCTAssertEqual(primaryTapCount, 0, "Clicking selection checkbox must NOT trigger card primaryTap/copy")

    // Card body center MUST trigger primaryTap
    try click(at: NSPoint(x: 120, y: 80))
    XCTAssertEqual(primaryTapCount, 1, "Clicking card surface should trigger primaryTap")
  }
}
