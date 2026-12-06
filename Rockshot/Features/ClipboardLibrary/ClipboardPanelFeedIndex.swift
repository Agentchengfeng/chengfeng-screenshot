//
//  ClipboardPanelFeedIndex.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem、ClipRecord、CaptureHistoryRecord、ClipFeedCategory、ClipSearchQuery
//  [OUTPUT]: ClipFeedIndexedEntry、ClipFeedIndexCache（O(1) 增量索引复用、文件可用性短期缓存、原地元数据快路径）
//  [POS]: Features/ClipboardLibrary 的增量检索索引层，供 ClipboardPanelViewModel 调用。
//         将单条新增/收藏/计数变更从 O(N) 全量 ICU 变音折叠与同步磁盘 stat 降为 O(1) 增量更新。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

struct ClipFeedIndexedEntry {
  var item: ClipFeedItem
  let categories: Set<ClipFeedCategory>
  let typeNames: Set<String>
  let foldedText: String
  let appKey: String?
}

@MainActor
final class ClipFeedIndexCache {
  private struct EntrySignature: Equatable {
    let date: Date
    let isFavorite: Bool
    let title: String
    let tagsStorage: String
    let plainTextLength: Int
    let ocrTextHash: Int
    let appKey: String?
    let fileSignature: String?
  }

  private struct CachedRecord {
    let signature: EntrySignature
    var entry: ClipFeedIndexedEntry
  }

  private struct AvailabilityStamp {
    let exists: Bool
    let checkedAtUptime: TimeInterval
  }

  /// 文件存在性缓存有效期（秒）；面板唤出时 reconcileDeletedFiles 会显式清空强制重验。
  private static let availabilityTTL: TimeInterval = 6.0

  private var cache: [UUID: CachedRecord] = [:]
  private var availabilityCache: [String: AvailabilityStamp] = [:]

  func invalidateFileAvailability() {
    availabilityCache.removeAll()
  }

  func updateItemMetadataOnly(_ item: ClipFeedItem) {
    if var hit = cache[item.id] {
      hit.entry.item = item
      cache[item.id] = hit
    }
  }

  func trimColdEntries(keeping liveIDs: Set<UUID>) {
    if cache.count > liveIDs.count + 64 {
      cache = cache.filter { liveIDs.contains($0.key) }
    }
  }

  func isAvailableClip(_ record: ClipRecord) -> Bool {
    guard record.kind == .file else { return true }
    guard let rawPaths = record.filePaths, !rawPaths.isEmpty else { return true }
    if rawPaths.contains("/Volumes/") { return true }

    let now = ProcessInfo.processInfo.systemUptime
    if let cached = availabilityCache[rawPaths], now - cached.checkedAtUptime < Self.availabilityTTL {
      return cached.exists
    }
    let exists = record.fileURLs.contains { FileManager.default.fileExists(atPath: $0.path) }
    availabilityCache[rawPaths] = AvailabilityStamp(exists: exists, checkedAtUptime: now)
    return exists
  }

  func isAvailableCapture(_ record: CaptureHistoryRecord) -> Bool {
    guard !record.isDeleted else { return false }
    let path = record.filePath
    let now = ProcessInfo.processInfo.systemUptime
    if let cached = availabilityCache[path], now - cached.checkedAtUptime < Self.availabilityTTL {
      return cached.exists
    }
    let exists = record.fileExists
    availabilityCache[path] = AvailabilityStamp(exists: exists, checkedAtUptime: now)
    return exists
  }

  /// 判断是否只是非索引字段（如 useCount / lastUsedAt）的原地微改；若是则 O(N) 原地刷新 item，跳过重排、折叠与分组。
  func tryUpdateInPlaceIfOrderAndIndexUnchanged(
    current: inout [ClipFeedIndexedEntry],
    clips: [ClipRecord],
    captureRecords: [CaptureHistoryRecord],
    includeCaptures: Bool,
    texts: [UUID: String],
    favoriteCaptureIDs: Set<UUID>
  ) -> Bool {
    guard !current.isEmpty else { return false }
    let expectedTotal = clips.count + (includeCaptures ? captureRecords.count : 0)
    guard expectedTotal == current.count else { return false }

    if !includeCaptures {
      for (index, record) in clips.enumerated() {
        let existing = current[index]
        guard existing.item.id == record.id else { return false }
        let item = ClipFeedItem.clip(record)
        let sig = signature(for: item)
        guard cache[record.id]?.signature == sig else { return false }
      }
      for (index, record) in clips.enumerated() {
        let updatedItem = ClipFeedItem.clip(record)
        current[index].item = updatedItem
        if var cached = cache[record.id] {
          cached.entry.item = updatedItem
          cache[record.id] = cached
        }
      }
      return true
    }

    var byID: [UUID: ClipFeedItem] = [:]
    byID.reserveCapacity(expectedTotal)
    for clip in clips {
      byID[clip.id] = .clip(clip)
    }
    for cap in captureRecords where !cap.isDeleted {
      byID[cap.id] = .capture(cap, recognizedText: texts[cap.id], isFavorite: favoriteCaptureIDs.contains(cap.id))
    }
    guard byID.count == current.count else { return false }

    var prevDate = Date.distantFuture
    for existing in current {
      guard let fresh = byID[existing.item.id] else { return false }
      if fresh.date > prevDate { return false }
      prevDate = fresh.date
      let sig = signature(for: fresh)
      guard cache[fresh.id]?.signature == sig else { return false }
    }

    for i in current.indices {
      if let fresh = byID[current[i].item.id] {
        current[i].item = fresh
        if var cached = cache[fresh.id] {
          cached.entry.item = fresh
          cache[fresh.id] = cached
        }
      }
    }
    return true
  }

  func buildEntries(
    clips: [ClipRecord],
    captureRecords: [CaptureHistoryRecord],
    includeCaptures: Bool,
    texts: [UUID: String],
    favoriteCaptureIDs: Set<UUID>
  ) -> [ClipFeedIndexedEntry] {
    var items: [ClipFeedItem] = []
    items.reserveCapacity(clips.count + (includeCaptures ? captureRecords.count : 0))

    for record in clips where isAvailableClip(record) {
      items.append(.clip(record))
    }
    if includeCaptures {
      for record in captureRecords where isAvailableCapture(record) {
        items.append(.capture(
          record,
          recognizedText: texts[record.id],
          isFavorite: favoriteCaptureIDs.contains(record.id)
        ))
      }
    }

    // Both `clips` and `captureRecords` arrive pre-sorted descending by timestamp;
    // when captures are excluded or empty, skip O(N log N) sort if already monotonic.
    var isMonotonic = true
    if items.count > 1 {
      for i in 1..<items.count where items[i].date > items[i - 1].date {
        isMonotonic = false
        break
      }
    }
    if !isMonotonic {
      items.sort { $0.date > $1.date }
    }

    var liveIDs = Set<UUID>()
    liveIDs.reserveCapacity(items.count)
    let built: [ClipFeedIndexedEntry] = items.map { item in
      liveIDs.insert(item.id)
      let sig = signature(for: item)
      if var hit = cache[item.id], hit.signature == sig {
        hit.entry.item = item
        cache[item.id] = hit
        return hit.entry
      }
      let fresh = ClipFeedIndexedEntry(
        item: item,
        categories: ClipFeedCategory.memberships(of: item),
        typeNames: item.typeNames,
        foldedText: ClipSearchQuery.fold(item.searchableText),
        appKey: item.sourceAppBundleID ?? item.sourceAppName
      )
      cache[item.id] = CachedRecord(signature: sig, entry: fresh)
      return fresh
    }

    trimColdEntries(keeping: liveIDs)
    return built
  }

  private func signature(for item: ClipFeedItem) -> EntrySignature {
    switch item {
    case .clip(let r):
      return EntrySignature(
        date: r.createdAt,
        isFavorite: r.isFavorite,
        title: r.title,
        tagsStorage: r.tagsStorage,
        plainTextLength: r.plainText?.utf8.count ?? 0,
        ocrTextHash: r.ocrText?.hashValue ?? 0,
        appKey: r.sourceAppBundleID ?? r.sourceAppName,
        fileSignature: r.filePaths
      )
    case .capture(let r, let text, let fav):
      return EntrySignature(
        date: r.capturedAt,
        isFavorite: fav,
        title: r.fileName,
        tagsStorage: "",
        plainTextLength: 0,
        ocrTextHash: text?.hashValue ?? 0,
        appKey: item.sourceAppBundleID,
        fileSignature: r.filePath
      )
    }
  }
}
