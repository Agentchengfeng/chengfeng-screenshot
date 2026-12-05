//
//  ClipPayloadStore.swift
//  Rockshot
//
//  [INPUT]: ClipboardSnapshot 的原始表示；ImageIO 生成缩略图；RockshotPasteboardWrites 标记自写
//  [OUTPUT]: ClipPayloadStore（存盘、读回、写回剪贴板、缩略图、删除、占用统计）
//  [POS]: ClipboardLibrary 服务的磁盘层。数据库只存索引字段，原始字节都在这里。
//         ClipLibraryStore 入库/删除时调用它；ClipPasteService 复制时调用 write(to:)。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import ImageIO
import UniformTypeIdentifiers
import os.log

private let logger = Logger(subsystem: "Rockshot", category: "ClipPayloadStore")

/// 每条剪贴一个目录：
/// ```
/// ClipboardLibrary/<uuid>/manifest.json   [[{"type":…,"file":…}]]
/// ClipboardLibrary/<uuid>/0-0.bin …        各表示的原始字节
/// ClipboardLibrary/<uuid>/thumb.jpg        图片类的缩略图
/// ```
final class ClipPayloadStore: @unchecked Sendable {
  static let shared = ClipPayloadStore()

  static let thumbnailMaxPixel = 480

  private struct ManifestEntry: Codable {
    let type: String
    let file: String
  }

  let rootURL: URL
  private let fileManager = FileManager.default

  init(rootURL: URL? = nil) {
    if let rootURL {
      self.rootURL = rootURL
    } else {
      let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
      self.rootURL = appSupport
        .appendingPathComponent("Rockshot", isDirectory: true)
        .appendingPathComponent("ClipboardLibrary", isDirectory: true)
    }
  }

  func directory(for id: UUID) -> URL {
    rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
  }

  func thumbnailURL(for id: UUID) -> URL? {
    let url = directory(for: id).appendingPathComponent("thumb.jpg")
    return fileManager.fileExists(atPath: url.path) ? url : nil
  }

  // ============================================================
  // MARK: - Save
  // ============================================================

  func save(_ snapshot: ClipboardSnapshot, id: UUID) throws {
    let dir = directory(for: id)
    try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

    var manifest: [[ManifestEntry]] = []
    for (itemIndex, item) in snapshot.items.enumerated() {
      var entries: [ManifestEntry] = []
      for (repIndex, rep) in item.enumerated() {
        let name = "\(itemIndex)-\(repIndex).bin"
        try rep.data.write(to: dir.appendingPathComponent(name), options: .atomic)
        entries.append(ManifestEntry(type: rep.type, file: name))
      }
      manifest.append(entries)
    }
    let manifestData = try JSONEncoder().encode(manifest)
    try manifestData.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)

    if let source = thumbnailSource(for: snapshot) {
      writeThumbnail(from: source, to: dir.appendingPathComponent("thumb.jpg"))
    }
  }

  /// 图片数据优先；其次是单个图片文件。
  private func thumbnailSource(for snapshot: ClipboardSnapshot) -> CGImageSource? {
    if let rep = snapshot.items.first?.first(where: { ClipboardSnapshotReader.imageTypes.contains($0.type) }) {
      return CGImageSourceCreateWithData(rep.data as CFData, nil)
    }
    if let url = snapshot.fileURLs.first,
       UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
      return CGImageSourceCreateWithURL(url as CFURL, nil)
    }
    return nil
  }

  private func writeThumbnail(from source: CGImageSource, to url: URL) {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixel,
    ]
    guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
    CGImageDestinationFinalize(dest)
  }

  // ============================================================
  // MARK: - Load
  // ============================================================

  /// 读回全部表示。目录缺失时返回空数组。
  func load(id: UUID) -> [[ClipRepresentation]] {
    let dir = directory(for: id)
    guard let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
          let manifest = try? JSONDecoder().decode([[ManifestEntry]].self, from: data)
    else { return [] }
    return manifest.map { entries in
      entries.compactMap { entry in
        guard let bytes = try? Data(contentsOf: dir.appendingPathComponent(entry.file)) else { return nil }
        return ClipRepresentation(type: entry.type, data: bytes)
      }
    }
  }

  /// 第一张可解码的图片（预览、OCR 用）。
  func loadImage(id: UUID, fallbackFileURL: URL? = nil) -> NSImage? {
    for item in load(id: id) {
      for rep in item where ClipboardSnapshotReader.imageTypes.contains(rep.type) {
        if let image = NSImage(data: rep.data) { return image }
      }
    }
    if let fallbackFileURL { return NSImage(contentsOf: fallbackFileURL) }
    return nil
  }

  // ============================================================
  // MARK: - Pasteboard write
  // ============================================================

  /// 把保存的全部表示原样写回剪贴板，并登记为 Rockshot 自写，监听器会跳过它。
  @MainActor
  @discardableResult
  func write(id: UUID, to pasteboard: NSPasteboard = .general) -> Bool {
    let items = load(id: id)
    guard !items.isEmpty else { return false }
    pasteboard.clearContents()
    let pbItems: [NSPasteboardItem] = items.map { reps in
      let item = NSPasteboardItem()
      for rep in reps {
        item.setData(rep.data, forType: NSPasteboard.PasteboardType(rep.type))
      }
      return item
    }
    let ok = pasteboard.writeObjects(pbItems)
    RockshotPasteboardWrites.record(pasteboard)
    return ok
  }

  // ============================================================
  // MARK: - Delete & usage
  // ============================================================

  func delete(id: UUID) {
    try? fileManager.removeItem(at: directory(for: id))
  }

  func deleteAll() {
    try? fileManager.removeItem(at: rootURL)
  }

  /// 删除不在 `keep` 里的目录（数据库与磁盘对账）。
  func removeOrphans(keeping keep: Set<UUID>) {
    guard let children = try? fileManager.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil) else {
      return
    }
    for child in children {
      guard let id = UUID(uuidString: child.lastPathComponent), !keep.contains(id) else { continue }
      try? fileManager.removeItem(at: child)
      logger.debug("Removed orphan clip payload \(id.uuidString)")
    }
  }

  func diskUsageBytes() -> Int64 {
    guard let enumerator = fileManager.enumerator(
      at: rootURL,
      includingPropertiesForKeys: [.totalFileAllocatedSizeKey]
    ) else { return 0 }
    var total: Int64 = 0
    for case let url as URL in enumerator {
      let size = (try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0
      total += Int64(size)
    }
    return total
  }
}
