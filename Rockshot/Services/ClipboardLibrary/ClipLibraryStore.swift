//
//  ClipLibraryStore.swift
//  Rockshot
//
//  [INPUT]: DatabaseManager 的 dbPool（clipRecord / captureTextIndex / captureFavorite 表）；ClipPayloadStore；
//           ClipClassifier；ClipboardLibraryPreferences；DiagnosticLogger
//  [OUTPUT]: ClipLibraryStore（@Published records / captureTexts / favoriteCaptureIDs，入库、去重、收藏、标签、删除、仅清图片 clearImageClips、同步刷新 refreshRecords、条数/天数/磁盘配额保留策略）
//  [POS]: ClipboardLibrary 服务的唯一写入口。ClipboardMonitor 调 ingest，
//         面板经由它改收藏/标签/删除/清理，ClipOCRIndexer 经由它回写识别文字。
//         与 CaptureHistoryStore 并列：同库不同表，互不写对方的表。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Combine
import Foundation
import GRDB
import os.log

private let logger = Logger(subsystem: "Rockshot", category: "ClipLibraryStore")

extension Notification.Name {
  /// 新剪贴入库后发出，object 为 ClipRecord 的 id。OCR 索引器监听它。
  static let clipLibraryDidIngest = Notification.Name("clipLibraryDidIngest")
}

@MainActor
final class ClipLibraryStore: ObservableObject {
  static let shared = ClipLibraryStore()

  @Published private(set) var records: [ClipRecord] = []
  /// 截图 id → 识别文字。
  @Published private(set) var captureTexts: [UUID: String] = [:]
  /// 已收藏的截图 id 集合。
  @Published private(set) var favoriteCaptureIDs: Set<UUID> = []

  let payloads: ClipPayloadStore
  private let defaults: UserDefaults
  private var dbPool: DatabasePool?
  private var recordsCancellable: AnyDatabaseCancellable?
  private var textsCancellable: AnyDatabaseCancellable?
  private var favoritesCancellable: AnyDatabaseCancellable?

  init(dbPool: DatabasePool? = nil, payloads: ClipPayloadStore? = nil, defaults: UserDefaults = .standard) {
    self.payloads = payloads ?? .shared
    self.defaults = defaults
    if let dbPool {
      self.dbPool = dbPool
    } else {
      do {
        self.dbPool = try DatabaseManager.shared().dbPool
      } catch {
        logger.error("Clipboard library disabled; database unavailable: \(error.localizedDescription)")
        DiagnosticLogger.shared.logError(.clipboard, error, "Clipboard library database unavailable")
      }
    }
    startObservation()
  }

  // ============================================================
  // MARK: - Observation
  // ============================================================

  private func startObservation() {
    guard let dbPool, recordsCancellable == nil else { return }
    let scheduling: ValueObservationScheduler = DatabaseManager.isRunningUnderXCTest
      ? .immediate
      : .async(onQueue: .main)

    recordsCancellable = ValueObservation
      .tracking { db in try ClipRecord.order(Column("createdAt").desc).fetchAll(db) }
      .start(in: dbPool, scheduling: scheduling, onError: { error in
        logger.error("Clip observation error: \(error.localizedDescription)")
      }, onChange: { [weak self] newRecords in
        MainActor.assumeIsolated { self?.records = newRecords }
      })

    textsCancellable = ValueObservation
      .tracking { db in
        var map: [UUID: String] = [:]
        for row in try Row.fetchAll(db, sql: "SELECT captureID, text FROM captureTextIndex") {
          if let id: UUID = row["captureID"] { map[id] = row["text"] }
        }
        return map
      }
      .start(in: dbPool, scheduling: scheduling, onError: { error in
        logger.error("Capture text observation error: \(error.localizedDescription)")
      }, onChange: { [weak self] map in
        MainActor.assumeIsolated { self?.captureTexts = map }
      })

    favoritesCancellable = ValueObservation
      .tracking { db in
        var ids: Set<UUID> = []
        for row in try Row.fetchAll(db, sql: "SELECT captureID FROM captureFavorite") {
          if let id: UUID = row["captureID"] { ids.insert(id) }
        }
        return ids
      }
      .start(in: dbPool, scheduling: scheduling, onError: { error in
        logger.error("Capture favorite observation error: \(error.localizedDescription)")
      }, onChange: { [weak self] ids in
        MainActor.assumeIsolated { self?.favoriteCaptureIDs = ids }
      })
  }

  func fetchRecords() throws -> [ClipRecord] {
    guard let dbPool else { return [] }
    return try dbPool.read { db in try ClipRecord.order(Column("createdAt").desc).fetchAll(db) }
  }

  func refreshRecords() {
    guard let fetched = try? fetchRecords() else { return }
    records = fetched
  }

  // ============================================================
  // MARK: - Ingest
  // ============================================================

  /// 入库一次剪贴。内容相同的旧记录会被“顶到最前”，而不是新增一条。
  @discardableResult
  func ingest(_ snapshot: ClipboardSnapshot, now: Date = Date()) -> ClipRecord? {
    guard let dbPool else { return nil }
    let hash = snapshot.contentHash

    do {
      if var existing = try dbPool.read({ db in
        try ClipRecord.filter(Column("contentHash") == hash).fetchOne(db)
      }) {
        existing.createdAt = now
        existing.sourceAppBundleID = snapshot.sourceAppBundleID ?? existing.sourceAppBundleID
        existing.sourceAppName = snapshot.sourceAppName ?? existing.sourceAppName
        try dbPool.write { db in try existing.update(db) }
        return existing
      }

      let id = UUID()
      let kind = ClipClassifier.classify(snapshot)
      try payloads.save(snapshot, id: id)

      let record = ClipRecord(
        id: id,
        kind: kind,
        title: ClipTitleBuilder.title(for: snapshot, kind: kind),
        plainText: snapshot.fileURLs.isEmpty ? snapshot.plainText : nil,
        ocrText: nil,
        contentHash: hash,
        sourceAppBundleID: snapshot.sourceAppBundleID,
        sourceAppName: snapshot.sourceAppName,
        createdAt: now,
        lastUsedAt: now,
        useCount: 0,
        isFavorite: false,
        tagsStorage: "",
        byteSize: snapshot.totalBytes,
        imageWidth: snapshot.imageSize.map { Int($0.width) },
        imageHeight: snapshot.imageSize.map { Int($0.height) },
        filePaths: snapshot.fileURLs.isEmpty ? nil : snapshot.fileURLs.map(\.path).joined(separator: "\n")
      )
      try dbPool.write { db in try record.insert(db) }
      enforceMaxCount()
      enforceStorageQuota()
      NotificationCenter.default.post(name: .clipLibraryDidIngest, object: id)
      DiagnosticLogger.shared.log(
        .debug, .clipboard, "Clip ingested",
        context: ["kind": kind.rawValue, "bytes": "\(snapshot.totalBytes)"]
      )
      return record
    } catch {
      logger.error("Clip ingest failed: \(error.localizedDescription)")
      DiagnosticLogger.shared.logError(.clipboard, error, "Clip ingest failed")
      return nil
    }
  }

  // ============================================================
  // MARK: - Mutations
  // ============================================================

  func markUsed(id: UUID, now: Date = Date()) {
    update(id: id) { record in
      record.lastUsedAt = now
      record.useCount += 1
    }
  }

  func toggleFavorite(id: UUID) {
    update(id: id) { $0.isFavorite.toggle() }
  }

  func toggleCaptureFavorite(id: UUID, now: Date = Date()) {
    setCaptureFavorite(!favoriteCaptureIDs.contains(id), id: id, now: now)
  }

  func setCaptureFavorite(_ isFavorite: Bool, id: UUID, now: Date = Date()) {
    guard let dbPool else { return }
    do {
      try dbPool.write { db in
        if isFavorite {
          try db.execute(
            sql: "INSERT OR REPLACE INTO captureFavorite (captureID, createdAt) VALUES (?, ?)",
            arguments: [id, now]
          )
        } else {
          try db.execute(
            sql: "DELETE FROM captureFavorite WHERE captureID = ?",
            arguments: [id]
          )
        }
      }
      if isFavorite {
        favoriteCaptureIDs.insert(id)
      } else {
        favoriteCaptureIDs.remove(id)
      }
    } catch {
      logger.error("Capture favorite update failed: \(error.localizedDescription)")
      DiagnosticLogger.shared.logError(.clipboard, error, "Capture favorite update failed")
    }
  }

  func setTags(_ tags: [String], for id: UUID) {
    update(id: id) { $0.tagsStorage = ClipRecord.encodeTags(tags) }
  }

  func setOCRText(_ text: String, for id: UUID) {
    update(id: id) { $0.ocrText = text }
  }

  func setCaptureText(_ text: String, for captureID: UUID, now: Date = Date()) {
    guard let dbPool else { return }
    do {
      try dbPool.write { db in
        try db.execute(
          sql: "INSERT OR REPLACE INTO captureTextIndex (captureID, text, indexedAt) VALUES (?, ?, ?)",
          arguments: [captureID, text, now]
        )
      }
    } catch {
      logger.error("Capture text write failed: \(error.localizedDescription)")
    }
  }

  func clearCaptureText(for captureID: UUID) {
    captureTexts.removeValue(forKey: captureID)
    guard let dbPool else { return }
    do {
      try dbPool.write { db in
        try db.execute(
          sql: "DELETE FROM captureTextIndex WHERE captureID = ?",
          arguments: [captureID]
        )
      }
    } catch {
      logger.error("Capture text clear failed: \(error.localizedDescription)")
    }
  }

  private func update(id: UUID, _ mutate: (inout ClipRecord) -> Void) {
    guard let dbPool else { return }
    do {
      try dbPool.write { db in
        guard var record = try ClipRecord.fetchOne(db, id: id) else { return }
        mutate(&record)
        try record.update(db)
      }
    } catch {
      logger.error("Clip update failed: \(error.localizedDescription)")
      DiagnosticLogger.shared.logError(.clipboard, error, "Clip update failed")
    }
  }

  func delete(ids: [UUID]) {
    guard let dbPool, !ids.isEmpty else { return }
    do {
      _ = try dbPool.write { db in
        try ClipRecord.deleteAll(db, ids: ids)
      }
      ids.forEach(payloads.delete)
      refreshRecords()
    } catch {
      logger.error("Clip delete failed: \(error.localizedDescription)")
      DiagnosticLogger.shared.logError(.clipboard, error, "Clip delete failed")
    }
  }

  /// 清空历史。收藏默认保留。
  func clearAll(keepFavorites: Bool = true) {
    guard let dbPool else { return }
    do {
      let removed: [UUID] = try dbPool.write { db in
        let request = keepFavorites ? ClipRecord.filter(Column("isFavorite") == false) : ClipRecord.all()
        let ids = try request.fetchAll(db).map(\.id)
        try request.deleteAll(db)
        return ids
      }
      removed.forEach(payloads.delete)
      refreshRecords()
    } catch {
      logger.error("Clip clear failed: \(error.localizedDescription)")
    }
  }

  /// 仅清理外部复制的图片记录及载荷，保留全部文本、链接、代码、收藏以及截图历史。
  @discardableResult
  func clearImageClips(keepFavorites: Bool = true) -> Int {
    guard let dbPool else { return 0 }
    do {
      let removed: [UUID] = try dbPool.write { db in
        var request = ClipRecord.filter(Column("kind") == ClipKind.image.rawValue)
        if keepFavorites {
          request = request.filter(Column("isFavorite") == false)
        }
        let ids = try request.fetchAll(db).map(\.id)
        try request.deleteAll(db)
        return ids
      }
      removed.forEach(payloads.delete)
      refreshRecords()
      return removed.count
    } catch {
      logger.error("Clip image clear failed: \(error.localizedDescription)")
      return 0
    }
  }

  // ============================================================
  // MARK: - Retention
  // ============================================================

  /// 超出条数上限时删最旧的非收藏项。
  func enforceMaxCount() {
    let limit = ClipboardLibraryPreferences.maxCount(defaults)
    guard let dbPool, limit > 0 else { return }
    do {
      let overflow: [UUID] = try dbPool.read { db in
        try ClipRecord
          .filter(Column("isFavorite") == false)
          .order(Column("createdAt").desc)
          .limit(Int.max, offset: limit)
          .fetchAll(db)
          .map(\.id)
      }
      delete(ids: overflow)
    } catch {
      logger.error("Clip max-count sweep failed: \(error.localizedDescription)")
    }
  }

  /// 超出总磁盘配额（MB）时按时间从旧到新淘汰非收藏项，防止图片载荷无限堆积。
  func enforceStorageQuota() {
    let limitMB = ClipboardLibraryPreferences.maxStorageMB(defaults)
    guard let dbPool, limitMB > 0 else { return }
    let limitBytes = Int64(limitMB) * 1024 * 1024
    do {
      let candidates: [ClipRecord] = try dbPool.read { db in
        try ClipRecord
          .filter(Column("isFavorite") == false)
          .order(Column("createdAt").desc)
          .fetchAll(db)
      }
      var accumulated: Int64 = 0
      var overflow: [UUID] = []
      for record in candidates {
        let size = max(0, record.byteSize)
        if accumulated + size > limitBytes {
          overflow.append(record.id)
        } else {
          accumulated += size
        }
      }
      delete(ids: overflow)
    } catch {
      logger.error("Clip storage-quota sweep failed: \(error.localizedDescription)")
    }
  }

  private var retentionTimer: Timer?

  /// 启动时清理一次，之后每 24 小时一次。
  func startRetentionSchedule() {
    guard retentionTimer == nil else { return }
    sweep()
    let timer = Timer(timeInterval: 86_400, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.sweep() }
    }
    timer.tolerance = 3_600
    RunLoop.main.add(timer, forMode: .common)
    retentionTimer = timer
  }

  /// 删除超过保留天数的非收藏项，并清理孤儿目录与失效的截图文字。
  func sweep(now: Date = Date()) {
    guard let dbPool else { return }
    let days = ClipboardLibraryPreferences.retentionDays(defaults)
    do {
      if days > 0 {
        let cutoff = now.addingTimeInterval(-Double(days) * 86_400)
        let expired: [UUID] = try dbPool.read { db in
          try ClipRecord
            .filter(Column("isFavorite") == false && Column("createdAt") < cutoff)
            .fetchAll(db)
            .map(\.id)
        }
        delete(ids: expired)
      }
      enforceMaxCount()
      enforceStorageQuota()

      let liveIDs = Set(try fetchRecords().map(\.id))
      payloads.removeOrphans(keeping: liveIDs)

      try dbPool.write { db in
        try db.execute(sql: """
          DELETE FROM captureTextIndex
          WHERE captureID NOT IN (SELECT id FROM captureHistoryRecord)
          """)
        try db.execute(sql: """
          DELETE FROM captureFavorite
          WHERE captureID NOT IN (SELECT id FROM captureHistoryRecord)
          """)
      }
      favoriteCaptureIDs = try dbPool.read { db in
        var ids: Set<UUID> = []
        for row in try Row.fetchAll(db, sql: "SELECT captureID FROM captureFavorite") {
          if let id: UUID = row["captureID"] { ids.insert(id) }
        }
        return ids
      }
    } catch {
      logger.error("Clip retention sweep failed: \(error.localizedDescription)")
      DiagnosticLogger.shared.logError(.clipboard, error, "Clip retention sweep failed")
    }
  }
}
