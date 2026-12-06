//
//  PasteQueueManagerTests.swift
//  RockshotTests
//
//  [INPUT]: Rockshot 的 PasteQueueManager、PasteQueueOutput / PasteQueueKeyObserving 协议、ClipFeedItem
//  [OUTPUT]: PasteQueueManagerTests
//  [POS]: 连续粘贴栈状态机测试：顺序 / 逆序、上膛与 ⌘V 消费、无辅助功能的退路、跳过 / 清空 / 收尾、
//         写入失败丢弃、连续收集（新条目、重复复制、不上膛）、顺序偏好持久化。
//         用假输出、假按键观察、假剪贴板计数与手动调度，不碰系统剪贴板与全局事件。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Combine
import XCTest
@testable import Rockshot

// ============================================================
// MARK: - Fakes
// ============================================================

@MainActor
private final class FakePasteboard {
  var changeCount = 0
}

@MainActor
private final class FakeOutput: PasteQueueOutput {
  let pasteboard: FakePasteboard
  var canSendPaste = true
  var failingIDs: Set<UUID> = []
  private(set) var written: [UUID] = []
  private(set) var keystrokes = 0

  init(pasteboard: FakePasteboard) { self.pasteboard = pasteboard }

  func write(_ item: ClipFeedItem) -> Bool {
    guard !failingIDs.contains(item.id) else { return false }
    written.append(item.id)
    pasteboard.changeCount += 1
    return true
  }

  func sendPaste() { keystrokes += 1 }
}

@MainActor
private final class FakeKeyObserver: PasteQueueKeyObserving {
  private(set) var isRunning = false
  private(set) var startCount = 0
  private var handler: (@MainActor () -> Void)?

  func start(onPasteKey: @escaping @MainActor () -> Void) {
    isRunning = true
    startCount += 1
    handler = onPasteKey
  }

  func stop() {
    isRunning = false
    handler = nil
  }

  /// 模拟用户在别的 App 里按下 ⌘V。
  func pressPaste() { handler?() }
}

/// 手动调度器：记录延时任务，由测试决定何时执行。
@MainActor
private final class ManualScheduler {
  private(set) var delays: [TimeInterval] = []
  private var jobs: [@MainActor () -> Void] = []

  func schedule(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
    delays.append(delay)
    jobs.append(work)
  }

  func flush() {
    let current = jobs
    jobs.removeAll()
    current.forEach { $0() }
  }
}

@MainActor
private final class ClockBox {
  var now = Date(timeIntervalSince1970: 1_000_000)
}

// ============================================================
// MARK: - Tests
// ============================================================

@MainActor
final class PasteQueueManagerTests: XCTestCase {
  private var pasteboard = FakePasteboard()
  private var output: FakeOutput!
  private var keys: FakeKeyObserver!
  private var scheduler = ManualScheduler()
  private var clock = ClockBox()
  private var defaults: UserDefaults!
  private var suiteName = ""
  private var clipsSubject = CurrentValueSubject<[ClipRecord], Never>([])
  private var capturesSubject = CurrentValueSubject<[CaptureHistoryRecord], Never>([])

  override func setUp() {
    super.setUp()
    pasteboard = FakePasteboard()
    output = FakeOutput(pasteboard: pasteboard)
    keys = FakeKeyObserver()
    scheduler = ManualScheduler()
    clock = ClockBox()
    clipsSubject = CurrentValueSubject([])
    capturesSubject = CurrentValueSubject([])
    suiteName = "PasteQueueManagerTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
    super.tearDown()
  }

  private func makeManager() -> PasteQueueManager {
    let pasteboard = self.pasteboard
    let clock = self.clock
    let scheduler = self.scheduler
    let clips = clipsSubject
    let captures = capturesSubject
    return PasteQueueManager(
      output: output,
      keyObserver: keys,
      defaults: defaults,
      changeCount: { pasteboard.changeCount },
      clock: { clock.now },
      schedule: { delay, work in scheduler.schedule(delay, work) },
      sourcesProvider: { (clips.eraseToAnyPublisher(), captures.eraseToAnyPublisher()) }
    )
  }

  private func clipRecord(_ text: String, createdAt: Date? = nil) -> ClipRecord {
    ClipRecord(
      id: UUID(), kind: .text, title: text, plainText: text, ocrText: nil, contentHash: UUID().uuidString,
      sourceAppBundleID: nil, sourceAppName: nil, createdAt: createdAt ?? clock.now, lastUsedAt: clock.now,
      useCount: 0, isFavorite: false, tagsStorage: "", byteSize: 0, imageWidth: nil, imageHeight: nil, filePaths: nil
    )
  }

  private func clip(_ text: String) -> ClipFeedItem { .clip(clipRecord(text)) }

  private func captureRecord(at date: Date) -> CaptureHistoryRecord {
    CaptureHistoryRecord(
      id: UUID(), filePath: "/tmp/\(UUID().uuidString).png", fileName: "shot.png", captureType: .screenshot,
      fileSize: 10, capturedAt: date, width: 100, height: 100, duration: nil, thumbnailPath: nil, isDeleted: false
    )
  }

  // ------------------------------------------------------------
  // 入队与顺序
  // ------------------------------------------------------------

  func testEnqueueIgnoresDuplicatesAndTracksProgress() {
    let manager = makeManager()
    let a = clip("a"), b = clip("b")
    XCTAssertEqual(manager.enqueue([a, b, a]), 2)
    XCTAssertEqual(manager.enqueue([b]), 0)
    XCTAssertEqual(manager.pending.map(\.id), [a.id, b.id])
    XCTAssertEqual(manager.totalCount, 2)
    XCTAssertEqual(manager.position, 1)
    XCTAssertTrue(manager.isActive)
  }

  func testFIFOPastesInInsertionOrder() {
    let manager = makeManager()
    let items = ["a", "b", "c"].map(clip)
    manager.enqueue(items)

    XCTAssertEqual(manager.nextItem?.id, items[0].id)
    XCTAssertEqual(manager.pasteNext(), .pasted(items[0].id))
    scheduler.flush()
    XCTAssertEqual(manager.position, 2)
    XCTAssertEqual(manager.totalCount, 3)
    XCTAssertEqual(manager.pasteNext(), .pasted(items[1].id))
    scheduler.flush()
    XCTAssertEqual(manager.pasteNext(), .pasted(items[2].id))
    XCTAssertEqual(output.keystrokes, 3)
  }

  func testLIFOPastesNewestFirst() {
    let manager = makeManager()
    let items = ["a", "b", "c"].map(clip)
    manager.setOrder(.lifo)
    manager.enqueue(items)

    XCTAssertEqual(manager.nextItem?.id, items[2].id)
    XCTAssertEqual(manager.upcoming.map(\.id), items.reversed().map(\.id))
    XCTAssertEqual(manager.pasteNext(), .pasted(items[2].id))
    scheduler.flush()
    XCTAssertEqual(manager.pasteNext(), .pasted(items[1].id))
  }

  func testOrderPersistsAndToggles() {
    let manager = makeManager()
    XCTAssertEqual(manager.order, .fifo)
    manager.toggleOrder()
    XCTAssertEqual(manager.order, .lifo)
    XCTAssertEqual(makeManager().order, .lifo, "a new manager reads the saved order")
    manager.toggleOrder()
    XCTAssertEqual(makeManager().order, .fifo)
  }

  func testSwitchingOrderRearmsTheNewHead() {
    let manager = makeManager()
    let items = ["a", "b"].map(clip)
    manager.enqueue(items)
    XCTAssertEqual(manager.armedItemID, items[0].id)
    manager.setOrder(.lifo)
    XCTAssertEqual(manager.armedItemID, items[1].id)
    XCTAssertEqual(output.written, [items[0].id, items[1].id])
  }

  // ------------------------------------------------------------
  // 上膛与手按 ⌘V
  // ------------------------------------------------------------

  func testEnqueueArmsHeadAndStartsKeyObservation() {
    let manager = makeManager()
    let a = clip("a")
    manager.enqueue([a, clip("b")])
    XCTAssertEqual(manager.armedItemID, a.id)
    XCTAssertEqual(output.written, [a.id])
    XCTAssertTrue(keys.isRunning)
  }

  func testAppendingInFIFOKeepsTheArmedHeadUntouched() {
    let manager = makeManager()
    manager.enqueue([clip("a")])
    manager.enqueue([clip("b")])
    XCTAssertEqual(output.written.count, 1, "head did not change, no rewrite")
  }

  func testUserPasteKeyConsumesArmedItemThenRearmsNext() {
    let manager = makeManager()
    let items = ["a", "b"].map(clip)
    manager.enqueue(items)
    clock.now.addTimeInterval(1)

    keys.pressPaste()
    XCTAssertEqual(manager.position, 2)
    XCTAssertNil(manager.armedItemID, "waiting for the target app to read the pasteboard")
    XCTAssertEqual(scheduler.delays, [PasteQueueManager.rearmDelay])

    scheduler.flush()
    XCTAssertEqual(manager.armedItemID, items[1].id)
    XCTAssertEqual(output.written, [items[0].id, items[1].id])
    XCTAssertEqual(output.keystrokes, 0, "manual paste never synthesizes a keystroke")
  }

  func testUserPasteKeyIgnoredWhenClipboardChangedUnderneath() {
    let manager = makeManager()
    manager.enqueue([clip("a"), clip("b")])
    pasteboard.changeCount += 1 // 用户在别处复制了别的东西
    keys.pressPaste()
    XCTAssertEqual(manager.position, 1)
    XCTAssertEqual(manager.pending.count, 2)
  }

  func testPasteNextRewritesWhenClipboardWasChanged() {
    let manager = makeManager()
    let a = clip("a")
    manager.enqueue([a])
    pasteboard.changeCount += 1
    XCTAssertEqual(manager.pasteNext(), .pasted(a.id))
    XCTAssertEqual(output.written, [a.id, a.id], "stale armed item is written again before ⌘V")
    XCTAssertEqual(output.keystrokes, 1)
  }

  func testPasteNextReusesFreshArmedItem() {
    let manager = makeManager()
    let a = clip("a")
    manager.enqueue([a])
    manager.pasteNext()
    XCTAssertEqual(output.written, [a.id], "armed item is already on the clipboard")
  }

  func testOwnSyntheticKeystrokeIsNotCountedTwice() {
    let manager = makeManager()
    let items = ["a", "b", "c"].map(clip)
    manager.enqueue(items)
    manager.pasteNext()
    keys.pressPaste() // 全局观察看到了我们自己发的 ⌘V：此刻没有上膛条目
    XCTAssertEqual(manager.pending.count, 2)

    scheduler.flush() // 下一项上膛后，0.5 秒窗口内的 ⌘V 仍算自己发的
    XCTAssertEqual(manager.armedItemID, items[1].id)
    keys.pressPaste()
    XCTAssertEqual(manager.position, 2)
    XCTAssertEqual(manager.pending.count, 2)

    clock.now.addTimeInterval(PasteQueueManager.syntheticKeyWindow + 0.1)
    keys.pressPaste() // 窗口过后才是用户真的按了 ⌘V
    XCTAssertEqual(manager.pending.count, 1)
  }

  // ------------------------------------------------------------
  // 没有辅助功能权限
  // ------------------------------------------------------------

  func testWithoutAccessibilityNothingIsArmedAndPasteNextCopiesAndAdvances() {
    output.canSendPaste = false
    let manager = makeManager()
    let items = ["a", "b"].map(clip)
    manager.enqueue(items)

    XCTAssertTrue(output.written.isEmpty, "never touch the clipboard until the user asks")
    XCTAssertNil(manager.armedItemID)
    XCTAssertFalse(keys.isRunning)

    XCTAssertEqual(manager.pasteNext(), .copiedForManualPaste(items[0].id))
    XCTAssertEqual(output.written, [items[0].id])
    XCTAssertEqual(output.keystrokes, 0)
    XCTAssertEqual(manager.position, 2)
    XCTAssertEqual(manager.lastOutcome, .copiedForManualPaste(items[0].id))

    XCTAssertEqual(manager.pasteNext(), .copiedForManualPaste(items[1].id))
    XCTAssertFalse(manager.isActive, "queue drained")
  }

  // ------------------------------------------------------------
  // 跳过、清空、收尾
  // ------------------------------------------------------------

  func testSkipDropsHeadWithoutPastingAndRearms() {
    let manager = makeManager()
    let items = ["a", "b", "c"].map(clip)
    manager.enqueue(items)
    manager.skip()
    XCTAssertEqual(manager.pending.map(\.id), [items[1].id, items[2].id])
    XCTAssertEqual(manager.position, 2)
    XCTAssertEqual(manager.armedItemID, items[1].id)
    XCTAssertEqual(output.keystrokes, 0)
  }

  func testSkipRespectsLIFO() {
    let manager = makeManager()
    let items = ["a", "b", "c"].map(clip)
    manager.setOrder(.lifo)
    manager.enqueue(items)
    manager.skip()
    XCTAssertEqual(manager.pending.map(\.id), [items[0].id, items[1].id])
    XCTAssertEqual(manager.nextItem?.id, items[1].id)
  }

  func testClearEmptiesQueueAndDisarms() {
    let manager = makeManager()
    manager.enqueue(["a", "b"].map(clip))
    manager.clear()
    XCTAssertTrue(manager.pending.isEmpty)
    XCTAssertEqual(manager.totalCount, 0)
    XCTAssertNil(manager.armedItemID)
    XCTAssertFalse(manager.isActive)
    XCTAssertFalse(keys.isRunning)
  }

  func testDrainingTheQueueResetsProgressAndStopsObserving() {
    let manager = makeManager()
    let items = ["a", "b"].map(clip)
    manager.enqueue(items)
    manager.pasteNext()
    scheduler.flush()
    manager.pasteNext()
    scheduler.flush()
    XCTAssertFalse(manager.isActive)
    XCTAssertEqual(manager.completedCount, 0)
    XCTAssertEqual(manager.pasteNext(), .empty)
    XCTAssertFalse(keys.isRunning)
  }

  func testSkippingTheLastItemDrainsTheQueue() {
    let manager = makeManager()
    manager.enqueue([clip("a")])
    manager.skip()
    XCTAssertFalse(manager.isActive)
    XCTAssertEqual(manager.completedCount, 0)
  }

  func testFailedWritesAreDroppedAndNextItemIsUsed() {
    let manager = makeManager()
    output.canSendPaste = false
    let bad = clip("gone"), good = clip("ok")
    output.failingIDs = [bad.id]
    manager.enqueue([bad, good])
    XCTAssertEqual(manager.pasteNext(), .copiedForManualPaste(good.id))
    XCTAssertFalse(manager.isActive)
  }

  func testAllWritesFailingYieldsEmpty() {
    let manager = makeManager()
    let bad = clip("gone")
    output.failingIDs = [bad.id]
    manager.enqueue([bad])
    XCTAssertEqual(manager.pasteNext(), .empty)
    XCTAssertFalse(manager.isActive)
  }

  func testStopClearsEverythingIncludingCollecting() {
    let manager = makeManager()
    manager.setCollecting(true)
    manager.enqueue([clip("a")])
    manager.stop()
    XCTAssertFalse(manager.isCollecting)
    XCTAssertFalse(manager.isActive)
    XCTAssertFalse(keys.isRunning)
  }

  // ------------------------------------------------------------
  // 连续收集
  // ------------------------------------------------------------

  func testCollectingKeepsPillActiveEvenWhenEmptyAndNeverArms() {
    let manager = makeManager()
    manager.setCollecting(true)
    XCTAssertTrue(manager.isActive)
    XCTAssertTrue(manager.pending.isEmpty)

    manager.enqueue([clip("a")])
    XCTAssertNil(manager.armedItemID, "arming while collecting would overwrite the user's next copy")
    XCTAssertTrue(output.written.isEmpty)
  }

  func testCollectAppendsOnlyNewItemsInTimeOrder() {
    let manager = makeManager()
    let old = clipRecord("old", createdAt: clock.now.addingTimeInterval(-60))
    manager.setCollecting(true)

    let first = clipRecord("first", createdAt: clock.now.addingTimeInterval(2))
    let shot = captureRecord(at: clock.now.addingTimeInterval(3))
    let second = clipRecord("second", createdAt: clock.now.addingTimeInterval(4))
    // 故意乱序给出，验证按时间排序。
    manager.collect(clips: [second, first, old], captures: [shot])

    XCTAssertEqual(manager.pending.map(\.id), [first.id, shot.id, second.id])
    if case .capture = manager.pending[1] {} else { XCTFail("screenshots are collected too") }
  }

  func testCollectViaPublishersAfterEnabling() {
    let manager = makeManager()
    manager.setCollecting(true)
    let fresh = clipRecord("fresh", createdAt: clock.now.addingTimeInterval(1))
    clipsSubject.send([fresh])
    XCTAssertEqual(manager.pending.map(\.id), [fresh.id])
    capturesSubject.send([captureRecord(at: clock.now.addingTimeInterval(2))])
    XCTAssertEqual(manager.pending.count, 2)
  }

  func testCollectDoesNotDuplicateButTakesRecopyAfterConsumption() {
    let manager = makeManager()
    manager.setCollecting(true)
    var record = clipRecord("x", createdAt: clock.now.addingTimeInterval(1))
    manager.collect(clips: [record], captures: [])
    manager.collect(clips: [record], captures: [])
    XCTAssertEqual(manager.pending.count, 1, "same record emitted twice")

    manager.pasteNext()
    XCTAssertTrue(manager.pending.isEmpty)

    // 内容相同的再次复制：ClipLibraryStore 去重后只刷新 createdAt。
    record.createdAt = clock.now.addingTimeInterval(5)
    manager.collect(clips: [record], captures: [])
    XCTAssertEqual(manager.pending.map(\.id), [record.id])
  }

  func testCollectIgnoresDeletedCapturesAndWhenDisabled() {
    let manager = makeManager()
    var deleted = captureRecord(at: clock.now.addingTimeInterval(1))
    deleted.isDeleted = true
    manager.collect(clips: [clipRecord("early", createdAt: clock.now.addingTimeInterval(1))], captures: [])
    XCTAssertTrue(manager.pending.isEmpty, "not collecting yet")

    manager.setCollecting(true)
    manager.collect(clips: [], captures: [deleted])
    XCTAssertTrue(manager.pending.isEmpty)
  }

  func testStoppingCollectionStopsIngestAndArmsTheQueue() {
    let manager = makeManager()
    manager.setCollecting(true)
    let a = clipRecord("a", createdAt: clock.now.addingTimeInterval(1))
    clipsSubject.send([a])
    manager.setCollecting(false)
    XCTAssertEqual(manager.armedItemID, a.id, "leaving collect mode arms the head")

    clipsSubject.send([a, clipRecord("late", createdAt: clock.now.addingTimeInterval(9))])
    XCTAssertEqual(manager.pending.count, 1)
  }

  func testStoppingCollectionWithEmptyQueueHidesThePill() {
    let manager = makeManager()
    manager.setCollecting(true)
    manager.setCollecting(false)
    XCTAssertFalse(manager.isActive)
  }

  func testCollectedItemsPasteInFIFOAfterCollectingEnds() {
    let manager = makeManager()
    manager.setCollecting(true)
    let first = clipRecord("1", createdAt: clock.now.addingTimeInterval(1))
    let second = clipRecord("2", createdAt: clock.now.addingTimeInterval(2))
    manager.collect(clips: [first, second], captures: [])
    manager.setCollecting(false)

    XCTAssertEqual(manager.pasteNext(), .pasted(first.id))
    scheduler.flush()
    XCTAssertEqual(manager.pasteNext(), .pasted(second.id))
  }
}
