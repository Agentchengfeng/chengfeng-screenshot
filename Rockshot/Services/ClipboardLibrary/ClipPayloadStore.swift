//
//  ClipPayloadStore.swift
//  Rockshot
//
//  [INPUT]: ClipboardSnapshot 的原始表示；ImageIO 生成缩略图；RockshotPasteboardWrites 标记自写
//  [OUTPUT]: ClipPayloadStore（存盘、读回、图片表示文件清单 imageRepresentationURLs、写回剪贴板、缩略图、
//            缺图自愈 ensureThumbnail、删除、占用统计）
//  [POS]: ClipboardLibrary 服务的磁盘层。数据库只存索引字段，原始字节都在这里。
//         ClipLibraryStore 入库/删除时调用它；ClipPasteService 复制时调用 write(to:)；
//         ClipThumbnailCache 发现缺缩略图时在后台调用 ensureThumbnail。
//         缩略图来源按 thumbnailCandidates 逐个试：图片文件 → 剪贴板图像表示（非 TIFF 优先、跨全部 item）。
//         原因：微信等 Qt 应用同时给临时文件 URL 和 TIFF，文件常读不出（他人容器的 App 数据保护、临时文件被清），
//         只试文件会让卡片永远没有预览。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import ImageIO
import UniformTypeIdentifiers
import os.log

private nonisolated let logger = Logger(subsystem: "Rockshot", category: "ClipPayloadStore")

/// 每条剪贴一个目录：
/// ```
/// ClipboardLibrary/<uuid>/manifest.json   [[{"type":…,"file":…}]]
/// ClipboardLibrary/<uuid>/0-0.bin …        各表示的原始字节
/// ClipboardLibrary/<uuid>/thumb.png | thumb.jpg   图片类的缩略图（含透明像素用 PNG）
/// ```
final class ClipPayloadStore: @unchecked Sendable {
  static let shared = ClipPayloadStore()

  nonisolated static let thumbnailMaxPixel = 480

  private nonisolated struct ManifestEntry: Codable {
    let type: String
    let file: String
  }

  nonisolated let rootURL: URL
  private nonisolated var fileManager: FileManager { .default }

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

  nonisolated func directory(for id: UUID) -> URL {
    rootURL.appendingPathComponent(id.uuidString, isDirectory: true)
  }

  nonisolated func thumbnailURL(for id: UUID) -> URL? {
    let dir = directory(for: id)
    let pngURL = dir.appendingPathComponent("thumb.png")
    if fileManager.fileExists(atPath: pngURL.path) { return pngURL }
    let jpgURL = dir.appendingPathComponent("thumb.jpg")
    return fileManager.fileExists(atPath: jpgURL.path) ? jpgURL : nil
  }

  // ============================================================
  // MARK: - Save
  // ============================================================

  @discardableResult
  func save(_ snapshot: ClipboardSnapshot, id: UUID) throws -> Int64 {
    let dir = directory(for: id)
    try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)

    let pngType = NSPasteboard.PasteboardType.png.rawValue
    let tiffType = NSPasteboard.PasteboardType.tiff.rawValue
    var compactedItems: [[ClipRepresentation]] = []
    var manifest: [[ManifestEntry]] = []
    var persistedBytes: Int64 = 0
    for (itemIndex, item) in snapshot.items.enumerated() {
      let hasPNG = item.contains { $0.type == pngType }
      var entries: [ManifestEntry] = []
      var storedReps: [ClipRepresentation] = []
      var writtenIndex = 0
      for rep in item {
        if hasPNG && rep.type == tiffType { continue }
        var effectiveType = rep.type
        var effectiveData = rep.data
        // Compact standalone uncompressed TIFFs (>64 KB, e.g. WeChat/Qt) into lossless PNG on disk.
        if !hasPNG, rep.type == tiffType, rep.data.count > 65_536,
           let compactedPNG = Self.compactTIFFToLosslessPNG(rep.data),
           compactedPNG.count < rep.data.count {
          effectiveType = pngType
          effectiveData = compactedPNG
        }
        let name = "\(itemIndex)-\(writtenIndex).bin"
        writtenIndex += 1
        try effectiveData.write(to: dir.appendingPathComponent(name), options: .atomic)
        persistedBytes += Int64(effectiveData.count)
        entries.append(ManifestEntry(type: effectiveType, file: name))
        storedReps.append(ClipRepresentation(type: effectiveType, data: effectiveData))
      }
      manifest.append(entries)
      compactedItems.append(storedReps)
    }
    let manifestData = try JSONEncoder().encode(manifest)
    try manifestData.write(to: dir.appendingPathComponent("manifest.json"), options: .atomic)
    persistedBytes += Int64(manifestData.count)

    writeThumbnail(fileURLs: snapshot.fileURLs, items: compactedItems, in: dir)
    if let thumbURL = thumbnailURL(for: id),
       let thumbSize = (try? thumbURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
      persistedBytes += Int64(thumbSize)
    }
    return persistedBytes
  }

  private nonisolated static func compactTIFFToLosslessPNG(_ tiffData: Data) -> Data? {
    autoreleasepool {
      guard let source = CGImageSourceCreateWithData(tiffData as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
            let cgImage = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
      else { return nil }
      return ImageEncoderSupport.encodePNG(cgImage)
    }
  }

  // ============================================================
  // MARK: - Thumbnail
  // ============================================================

  /// 缩略图来源，按优先级：
  /// 1. 单个图片文件（避免把 Finder 写入剪贴板的 512×512 文件图标当成原图）；
  /// 2. 剪贴板图像表示，非 TIFF 在前（TIFF 常是冗余大副本），遍历全部 item。
  /// 前一个解不出缩略图时继续试下一个。
  nonisolated static func thumbnailCandidates(
    fileURLs: [URL],
    items: [[ClipRepresentation]]
  ) -> [() -> CGImageSource?] {
    var candidates: [() -> CGImageSource?] = []
    if let url = fileURLs.first, UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true {
      candidates.append { CGImageSourceCreateWithURL(url as CFURL, nil) }
    }
    let tiff = NSPasteboard.PasteboardType.tiff.rawValue
    let reps = items.flatMap { $0 }.filter { ClipboardSnapshotReader.imageTypes.contains($0.type) && !$0.data.isEmpty }
    for rep in reps.filter({ $0.type != tiff }) + reps.filter({ $0.type == tiff }) {
      candidates.append { CGImageSourceCreateWithData(rep.data as CFData, nil) }
    }
    return candidates
  }

  /// 第一个能解出缩略图的来源给出的缩略图。
  nonisolated static func makeThumbnail(fileURLs: [URL], items: [[ClipRepresentation]]) -> CGImage? {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: thumbnailMaxPixel,
    ]
    for candidate in thumbnailCandidates(fileURLs: fileURLs, items: items) {
      guard let source = candidate(),
            let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { continue }
      return thumb
    }
    return nil
  }

  /// 已存条目缺缩略图时，用磁盘上的表示补一张（旧版只试文件、失败即放弃留下的空卡片）。
  /// 读整条表示，调用方须在后台线程执行。返回缩略图 URL；仍做不出时返回 nil。
  @discardableResult
  nonisolated func ensureThumbnail(id: UUID, fileURLs: [URL]) -> URL? {
    if let existing = thumbnailURL(for: id) { return existing }
    let dir = directory(for: id)
    guard fileManager.fileExists(atPath: dir.path) else { return nil }
    writeThumbnail(fileURLs: fileURLs, items: load(id: id), in: dir)
    return thumbnailURL(for: id)
  }

  private nonisolated func writeThumbnail(fileURLs: [URL], items: [[ClipRepresentation]], in dir: URL) {
    guard let thumb = Self.makeThumbnail(fileURLs: fileURLs, items: items) else {
      logger.debug("No decodable thumbnail source in \(dir.lastPathComponent)")
      return
    }
    writeThumbnail(thumb, in: dir)
  }

  private nonisolated func writeThumbnail(_ thumb: CGImage, in dir: URL) {
    let hasTransparency = ImageEncoderSupport.hasTransparentPixels(thumb)
    let targetURL = dir.appendingPathComponent(hasTransparency ? "thumb.png" : "thumb.jpg")
    let staleURL = dir.appendingPathComponent(hasTransparency ? "thumb.jpg" : "thumb.png")
    if hasTransparency {
      guard let pngData = ImageEncoderSupport.encodePNG(thumb) else { return }
      do {
        try pngData.write(to: targetURL, options: .atomic)
      } catch {
        return
      }
    } else {
      guard let dest = CGImageDestinationCreateWithURL(targetURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
        return
      }
      CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
      guard CGImageDestinationFinalize(dest) else { return }
    }
    try? fileManager.removeItem(at: staleURL)
  }

  // ============================================================
  // MARK: - Load
  // ============================================================

  /// 读回全部表示。目录缺失时返回空数组。
  nonisolated func load(id: UUID) -> [[ClipRepresentation]] {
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

  /// 图片类表示所在的文件，非 TIFF 排前（TIFF 体积大且常为冗余副本）。只读 manifest，不读图片字节。
  func imageRepresentationURLs(id: UUID) -> [URL] {
    let dir = directory(for: id)
    guard let data = try? Data(contentsOf: dir.appendingPathComponent("manifest.json")),
          let manifest = try? JSONDecoder().decode([[ManifestEntry]].self, from: data)
    else { return [] }
    let tiff = NSPasteboard.PasteboardType.tiff.rawValue
    let images = manifest.flatMap { $0 }.filter { UTType($0.type)?.conforms(to: .image) == true }
    return (images.filter { $0.type != tiff } + images.filter { $0.type == tiff })
      .map { dir.appendingPathComponent($0.file) }
  }

  /// 第一张可解码的图片（预览、OCR 用）。若是图片文件剪贴，优先读取真实文件而非 Finder 图标。
  func loadImage(id: UUID, fallbackFileURL: URL? = nil) -> NSImage? {
    if let fallbackFileURL,
       UTType(filenameExtension: fallbackFileURL.pathExtension)?.conforms(to: .image) == true,
       let fileImage = NSImage(contentsOf: fallbackFileURL) {
      return fileImage
    }
    for item in load(id: id) {
      for rep in item where ClipboardSnapshotReader.imageTypes.contains(rep.type) {
        if let image = NSImage(data: rep.data) { return image }
      }
    }
    if let fallbackFileURL { return NSImage(contentsOf: fallbackFileURL) }
    return nil
  }

  /// 为剪贴图片物化可供标注编辑器直接打开的本地文件 URL（已有可读磁盘图片直接复用，内存位图写入条目目录内 editor-source.png）。
  func materializeEditorImageURL(id: UUID, fallbackFileURL: URL? = nil) -> URL? {
    if let fallbackFileURL,
       fileManager.fileExists(atPath: fallbackFileURL.path),
       UTType(filenameExtension: fallbackFileURL.pathExtension)?.conforms(to: .image) == true,
       let source = CGImageSourceCreateWithURL(fallbackFileURL as CFURL, nil),
       CGImageSourceGetCount(source) > 0 {
      return fallbackFileURL
    }
    let dir = directory(for: id)
    let materializedURL = dir.appendingPathComponent("editor-source.png")
    if fileManager.fileExists(atPath: materializedURL.path) {
      return materializedURL
    }
    guard let image = loadImage(id: id, fallbackFileURL: fallbackFileURL),
          let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
          let pngData = ImageEncoderSupport.encodePNG(cgImage)
    else {
      return nil
    }
    do {
      try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
      try pngData.write(to: materializedURL, options: .atomic)
      return materializedURL
    } catch {
      return nil
    }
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
      let hasPNG = reps.contains { $0.type == NSPasteboard.PasteboardType.png.rawValue }
      for rep in reps {
        if hasPNG && rep.type == NSPasteboard.PasteboardType.tiff.rawValue {
          continue
        }
        item.setData(rep.data, forType: NSPasteboard.PasteboardType(rep.type))
      }
      return item
    }
    let ok = pasteboard.writeObjects(pbItems)
    RockshotPasteboardWrites.record(pasteboard, skipClipboardLibrary: true)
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
