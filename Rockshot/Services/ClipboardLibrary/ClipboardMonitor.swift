//
//  ClipboardMonitor.swift
//  Rockshot
//
//  [INPUT]: NSPasteboard.general 的 changeCount；ClipboardAccess（读取授权）；
//           RockshotPasteboardWrites（自写判定与面板回写跳过判定）；
//           AutomationClipboardWatcher.privateTypes（nspasteboard.org 隐私标记）；
//           ClipboardLibraryPreferences；ClipboardSnapshotReader；ClipLibraryStore
//  [OUTPUT]: ClipboardMonitor（start/stop、暂停、跳过下一次、@Published readAccess）
//  [POS]: ClipboardLibrary 服务的唯一采集入口，由 AppCoordinator 启动。
//         轮询 changeCount 与 accessBehavior 都不触发系统询问；只有读内容会。
//         只在「始终允许」或本进程刚写入（shouldSkipClipboardLibrary == false）时读内容；
//         其余状态跳过并发布 readAccess，由界面引导用户授权。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine

@MainActor
final class ClipboardMonitor: ObservableObject {
  static let shared = ClipboardMonitor()

  /// 与 AutomationClipboardWatcher 一致：显式 nonisolated deinit，规避 macOS 13–15 的回部署崩溃。
  nonisolated deinit {}

  static let pollInterval: TimeInterval = 0.5

  /// 面板上的暂停按钮：仅本次运行有效，重启自动恢复。
  @Published var isPaused = false
  /// 剪贴板读取授权。不是 .allowed 时不采集，面板与偏好页据此显示引导。
  @Published private(set) var readAccess: ClipboardReadAccess = .allowed

  private let pasteboard: NSPasteboard
  private let store: ClipLibraryStore
  private let isOwnedWrite: (Int) -> Bool
  private let shouldSkipWrite: (Int) -> Bool
  private var timer: Timer?
  private var lastChangeCount: Int
  private var skipNext = false
  private var defaultsObserver: NSObjectProtocol?

  init(
    pasteboard: NSPasteboard = .general,
    store: ClipLibraryStore? = nil,
    isOwnedWrite: @escaping (Int) -> Bool = { RockshotPasteboardWrites.isOwned(changeCount: $0) },
    shouldSkipWrite: @escaping (Int) -> Bool = { RockshotPasteboardWrites.shouldSkipClipboardLibrary(changeCount: $0) }
  ) {
    self.pasteboard = pasteboard
    self.store = store ?? .shared
    self.isOwnedWrite = isOwnedWrite
    self.shouldSkipWrite = shouldSkipWrite
    lastChangeCount = pasteboard.changeCount
  }

  var isRunning: Bool { timer != nil }

  /// 按偏好启停；偏好变化时自动跟随。
  func startIfEnabled() {
    applyEnabledPreference()
    guard defaultsObserver == nil else { return }
    defaultsObserver = NotificationCenter.default.addObserver(
      forName: UserDefaults.didChangeNotification,
      object: nil,
      queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.applyEnabledPreference() }
    }
  }

  private func applyEnabledPreference() {
    if ClipboardLibraryPreferences.isEnabled() {
      start()
    } else {
      stop()
    }
  }

  func start() {
    guard timer == nil else { return }
    // 启动时剪贴板里已有的内容不入库，避免把旧内容当成新复制。
    lastChangeCount = pasteboard.changeCount
    refreshReadAccess()
    let timer = Timer(timeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.poll(asyncLargePayloads: true) }
    }
    timer.tolerance = Self.pollInterval * 0.4
    RunLoop.main.add(timer, forMode: .common)
    self.timer = timer
    DiagnosticLogger.shared.log(.info, .clipboard, "Clipboard monitor started")
  }

  func stop() {
    guard timer != nil else { return }
    timer?.invalidate()
    timer = nil
    DiagnosticLogger.shared.log(.info, .clipboard, "Clipboard monitor stopped")
  }

  /// 下一次复制不入库（菜单里的“忽略下一次复制”）。
  func ignoreNextCopy() {
    skipNext = true
  }

  // ============================================================
  // MARK: - Poll
  // ============================================================

  /// 系统设置里改了授权不会通知 app；面板唤出、app 激活时调用。
  func refreshReadAccess() {
    let access = ClipboardAccess.current(pasteboard)
    if access != readAccess { readAccess = access }
  }

  func poll(asyncLargePayloads: Bool = false) {
    let count = pasteboard.changeCount
    guard count != lastChangeCount else { return }
    lastChangeCount = count

    let isRockshotWrite = isOwnedWrite(count)

    // 未获「始终允许」时读外部分复制会让系统每次复制都弹询问，宁可不采集；
    // 本进程刚写入剪贴板的内容读回不弹询问，允许按策略入库。
    refreshReadAccess()
    guard readAccess.canCapture || isRockshotWrite else { return }

    if skipNext {
      skipNext = false
      return
    }
    guard !isPaused, !shouldSkipWrite(count) else { return }

    let types = Set(pasteboard.types ?? [])
    guard !types.isEmpty, types.isDisjoint(with: AutomationClipboardWatcher.privateTypes) else { return }

    let frontmost = NSWorkspace.shared.frontmostApplication
    if !isRockshotWrite,
       let bundleID = frontmost?.bundleIdentifier,
       ClipboardLibraryPreferences.excludedBundleIDs().contains(bundleID) {
      return
    }

    // Rockshot 主动写入（如截图/标注/OCR）标为 Rockshot；面板回写已在上面跳过。
    // 自己在前台但非 RockshotPasteboardWrites 的情况（如用户在搜索框内手动复制）来源未知，不记成 Rockshot。
    let isSelf = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier
    let sourceApp: NSRunningApplication? = isRockshotWrite ? .current : (isSelf ? nil : frontmost)
    guard let snapshot = ClipboardSnapshotReader.read(from: pasteboard, sourceApp: sourceApp) else { return }
    if asyncLargePayloads && (snapshot.hasImageData || snapshot.totalBytes > 65_536) {
      store.ingestAsync(snapshot)
    } else {
      store.ingest(snapshot)
    }
  }
}
