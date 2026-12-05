//
//  PasteQueueManager.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem（队列条目）；PasteQueueOutput（写剪贴板 + 模拟 ⌘V，默认走 ClipPasteService）；
//           PasteQueueKeyObserving（用户手按 ⌘V 的全局观察，默认 PasteQueueKeyMonitor）；
//           ClipLibraryStore.records + CaptureHistoryStore.records（连续收集的新条目来源）；UserDefaults（顺序偏好）
//  [OUTPUT]: PasteQueueManager（连续粘贴栈状态机）、PasteQueueOrder、PasteQueueOutcome、
//           PasteQueueOutput / PasteQueueKeyObserving 协议、SystemPasteQueueOutput
//  [POS]: 「连续粘贴栈」的唯一状态源。面板多选、右键、⌘⇧S 与连续收集都经 enqueue / setCollecting 进来；
//         浮动胶囊 HUD 只读它的 @Published 并回调 pasteNext / skip / clear。
//         有辅助功能权限时：队首条目先「上膛」写入剪贴板，用户手按 ⌘V 或点「粘贴下一项」都会消费它，
//         随后延时给下一项上膛；没有权限时：点一次复制一项并前进，用户自己按 ⌘V，绝不主动弹授权。
//         所有写入都经 ClipPasteService.copy，已登记自写并跳过入库，ClipboardMonitor 不会回环收录。
//         连续收集时不上膛，否则用户的每次新复制都会被队首覆盖。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine
import Foundation

// ============================================================
// MARK: - Types
// ============================================================

enum PasteQueueOrder: String, CaseIterable {
  /// 先进先出：按加入顺序粘贴。
  case fifo
  /// 后进先出：从最后加入的开始粘贴。
  case lifo
}

enum PasteQueueOutcome: Equatable {
  /// 已写入剪贴板并发出 ⌘V。
  case pasted(UUID)
  /// 已写入剪贴板，等待用户自己按 ⌘V（没有辅助功能权限）。
  case copiedForManualPaste(UUID)
  /// 队列里已没有可粘贴的条目。
  case empty
}

/// 粘贴栈对系统的写操作。测试用假实现替换。
@MainActor
protocol PasteQueueOutput: AnyObject {
  /// 能否向前台 App 发送 ⌘V（辅助功能已授权）。只读，不弹窗。
  var canSendPaste: Bool { get }
  /// 把条目写入剪贴板（登记自写）。失败返回 false。
  func write(_ item: ClipFeedItem) -> Bool
  func sendPaste()
}

/// 观察用户在其他 App 里按下的 ⌘V。
@MainActor
protocol PasteQueueKeyObserving: AnyObject {
  func start(onPasteKey: @escaping @MainActor () -> Void)
  func stop()
}

@MainActor
final class SystemPasteQueueOutput: PasteQueueOutput {
  var canSendPaste: Bool { ClipPasteService.canPostKeystrokes }

  func write(_ item: ClipFeedItem) -> Bool {
    ClipPasteService.copy(item)
  }

  func sendPaste() {
    ClipPasteService.postCommandV()
  }
}

// ============================================================
// MARK: - Manager
// ============================================================

@MainActor
final class PasteQueueManager: ObservableObject {
  static let shared = PasteQueueManager()

  nonisolated deinit {}

  static let orderDefaultsKey = "clipboardLibrary.pasteQueueOrder"
  /// 目标 App 读取剪贴板需要时间，给下一项上膛前先等一等。
  static let rearmDelay: TimeInterval = 0.3
  /// 自己发出的 ⌘V 会被全局观察看到，这段时间内忽略。
  static let syntheticKeyWindow: TimeInterval = 0.5

  /// 待粘贴条目，按加入顺序排列。
  @Published private(set) var pending: [ClipFeedItem] = []
  /// 已粘贴或已跳过的条目数，用于 [n/N] 进度。
  @Published private(set) var completedCount = 0
  @Published private(set) var order: PasteQueueOrder
  @Published private(set) var isCollecting = false
  /// 当前已写在剪贴板上、等待 ⌘V 消费的条目。
  @Published private(set) var armedItemID: UUID?
  @Published private(set) var lastOutcome: PasteQueueOutcome?

  private let output: PasteQueueOutput
  private let keyObserver: PasteQueueKeyObserving
  private let defaults: UserDefaults
  private let changeCount: () -> Int
  private let clock: () -> Date
  private let schedule: (TimeInterval, @escaping @MainActor () -> Void) -> Void
  private let sourcesProvider: () -> (clips: AnyPublisher<[ClipRecord], Never>, captures: AnyPublisher<[CaptureHistoryRecord], Never>)
  private var armedChangeCount: Int?
  private var ignoreKeysUntil = Date.distantPast
  private var collectStartedAt = Date.distantPast
  private var collectedDates: [UUID: Date] = [:]
  private var collectCancellable: AnyCancellable?

  init(
    output: PasteQueueOutput? = nil,
    keyObserver: PasteQueueKeyObserving? = nil,
    defaults: UserDefaults = .standard,
    changeCount: @escaping () -> Int = { NSPasteboard.general.changeCount },
    clock: @escaping () -> Date = Date.init,
    schedule: @escaping (TimeInterval, @escaping @MainActor () -> Void) -> Void = PasteQueueManager.scheduleOnMain,
    sourcesProvider: (() -> (clips: AnyPublisher<[ClipRecord], Never>, captures: AnyPublisher<[CaptureHistoryRecord], Never>))? = nil
  ) {
    self.output = output ?? SystemPasteQueueOutput()
    self.keyObserver = keyObserver ?? PasteQueueKeyMonitor()
    self.defaults = defaults
    self.changeCount = changeCount
    self.clock = clock
    self.schedule = schedule
    self.sourcesProvider = sourcesProvider ?? {
      (
        ClipLibraryStore.shared.$records.eraseToAnyPublisher(),
        CaptureHistoryStore.shared.$records.eraseToAnyPublisher()
      )
    }
    order = defaults.string(forKey: Self.orderDefaultsKey).flatMap(PasteQueueOrder.init(rawValue:)) ?? .fifo
  }

  // ============================================================
  // MARK: - Derived state
  // ============================================================

  var isActive: Bool { !pending.isEmpty || isCollecting }
  var canSendPaste: Bool { output.canSendPaste }

  /// 下一个会被粘贴的条目。
  var nextItem: ClipFeedItem? {
    guard !pending.isEmpty else { return nil }
    return order == .fifo ? pending.first : pending.last
  }

  /// 按粘贴顺序排列的待粘贴条目，首项即 nextItem。
  var upcoming: [ClipFeedItem] {
    order == .fifo ? pending : pending.reversed()
  }

  var totalCount: Int { completedCount + pending.count }
  /// 下一项在整个队列中的序号（从 1 开始）。队列空时等于 totalCount。
  var position: Int { min(completedCount + 1, max(totalCount, 1)) }

  // ============================================================
  // MARK: - Queue editing
  // ============================================================

  /// 追加条目。已在队列里的条目忽略。返回实际加入的数量。
  @discardableResult
  func enqueue(_ items: [ClipFeedItem]) -> Int {
    var known = Set(pending.map(\.id))
    var added: [ClipFeedItem] = []
    for item in items where known.insert(item.id).inserted { added.append(item) }
    guard !added.isEmpty else { return 0 }
    pending.append(contentsOf: added)
    lastOutcome = nil
    refreshArming()
    return added.count
  }

  func setOrder(_ newOrder: PasteQueueOrder) {
    guard newOrder != order else { return }
    order = newOrder
    defaults.set(newOrder.rawValue, forKey: Self.orderDefaultsKey)
    refreshArming()
  }

  func toggleOrder() {
    setOrder(order == .fifo ? .lifo : .fifo)
  }

  /// 跳过下一项，不粘贴。
  func skip() {
    guard let next = nextItem else { return }
    remove(next)
    lastOutcome = nil
    finishIfDrained()
    refreshArming()
  }

  /// 清空队列。连续收集的开关不变。
  func clear() {
    pending.removeAll()
    completedCount = 0
    lastOutcome = nil
    disarm()
    finishIfDrained()
  }

  /// 清空队列并关闭连续收集，HUD 随之消失。
  func stop() {
    clear()
    setCollecting(false)
    keyObserver.stop()
  }

  // ============================================================
  // MARK: - Live collect
  // ============================================================

  func setCollecting(_ enabled: Bool) {
    guard enabled != isCollecting else { return }
    isCollecting = enabled
    if enabled {
      collectStartedAt = clock()
      collectedDates.removeAll()
      disarm()
      let sources = sourcesProvider()
      collectCancellable = Publishers.CombineLatest(sources.clips, sources.captures)
        .sink { [weak self] clips, captures in
          MainActor.assumeIsolated { self?.collect(clips: clips, captures: captures) }
        }
    } else {
      collectCancellable = nil
      finishIfDrained()
      refreshArming()
    }
  }

  func toggleCollecting() {
    setCollecting(!isCollecting)
  }

  /// 把开始收集之后新出现（或被重新复制而顶到最前）的剪贴与截图按时间顺序追加到队尾。
  func collect(clips: [ClipRecord], captures: [CaptureHistoryRecord]) {
    guard isCollecting else { return }
    var fresh: [(date: Date, item: ClipFeedItem)] = []
    for record in clips where isNew(id: record.id, date: record.createdAt) {
      fresh.append((record.createdAt, .clip(record)))
    }
    for record in captures where !record.isDeleted && isNew(id: record.id, date: record.capturedAt) {
      fresh.append((record.capturedAt, .capture(record, recognizedText: nil, isFavorite: false)))
    }
    guard !fresh.isEmpty else { return }
    enqueue(fresh.sorted { $0.date < $1.date }.map(\.item))
  }

  private func isNew(id: UUID, date: Date) -> Bool {
    guard date > collectStartedAt, date > (collectedDates[id] ?? .distantPast) else { return false }
    collectedDates[id] = date
    return true
  }

  // ============================================================
  // MARK: - Paste
  // ============================================================

  /// 粘贴下一项。有辅助功能权限时写入并发出 ⌘V；否则只写入，由用户自己按 ⌘V。
  @discardableResult
  func pasteNext() -> PasteQueueOutcome {
    let outcome = output.canSendPaste ? pasteWithKeystroke() : copyForManualPaste()
    lastOutcome = outcome
    return outcome
  }

  private func pasteWithKeystroke() -> PasteQueueOutcome {
    while let next = nextItem {
      let isArmedAndFresh = armedItemID == next.id && armedChangeCount == changeCount()
      guard isArmedAndFresh || output.write(next) else {
        remove(next)
        continue
      }
      ignoreKeysUntil = clock().addingTimeInterval(Self.syntheticKeyWindow)
      output.sendPaste()
      remove(next)
      disarm()
      finishIfDrained()
      scheduleRearm()
      return .pasted(next.id)
    }
    disarm()
    return .empty
  }

  private func copyForManualPaste() -> PasteQueueOutcome {
    while let next = nextItem {
      guard output.write(next) else {
        remove(next)
        continue
      }
      remove(next)
      finishIfDrained()
      return .copiedForManualPaste(next.id)
    }
    return .empty
  }

  /// 用户在其他 App 手按了 ⌘V。只有上膛条目仍在剪贴板上时才算消费它。
  func handleUserPasteKey() {
    guard let armedID = armedItemID,
          clock() >= ignoreKeysUntil,
          armedChangeCount == changeCount(),
          let item = pending.first(where: { $0.id == armedID })
    else { return }
    remove(item)
    disarm()
    lastOutcome = .pasted(item.id)
    finishIfDrained()
    scheduleRearm()
  }

  // ============================================================
  // MARK: - Arming
  // ============================================================

  private var canArm: Bool {
    !isCollecting && !pending.isEmpty && output.canSendPaste
  }

  /// 保证「剪贴板上放着的就是队首」。队首没变且剪贴板没被别人改过时不重写。
  private func refreshArming() {
    guard canArm else {
      if pending.isEmpty || isCollecting { disarm() }
      if !pending.isEmpty { observeKeysIfPossible() }
      return
    }
    observeKeysIfPossible()
    while let next = nextItem {
      if armedItemID == next.id, armedChangeCount == changeCount() { return }
      if output.write(next) {
        armedItemID = next.id
        armedChangeCount = changeCount()
        return
      }
      remove(next)
    }
    disarm()
    finishIfDrained()
  }

  private func disarm() {
    armedItemID = nil
    armedChangeCount = nil
  }

  private func scheduleRearm() {
    schedule(Self.rearmDelay) { [weak self] in self?.refreshArming() }
  }

  private func observeKeysIfPossible() {
    guard output.canSendPaste else { return }
    keyObserver.start { [weak self] in self?.handleUserPasteKey() }
  }

  // ============================================================
  // MARK: - Bookkeeping
  // ============================================================

  private func remove(_ item: ClipFeedItem) {
    guard let index = pending.firstIndex(where: { $0.id == item.id }) else { return }
    pending.remove(at: index)
    completedCount += 1
    if armedItemID == item.id { disarm() }
  }

  /// 队列走完且不在收集：进度归零，停止按键观察，HUD 由 isActive 变 false 收起。
  private func finishIfDrained() {
    guard pending.isEmpty, !isCollecting else { return }
    completedCount = 0
    disarm()
    keyObserver.stop()
  }

  // ============================================================
  // MARK: - Scheduling
  // ============================================================

  static func scheduleOnMain(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
    Task { @MainActor in
      try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
      work()
    }
  }
}
