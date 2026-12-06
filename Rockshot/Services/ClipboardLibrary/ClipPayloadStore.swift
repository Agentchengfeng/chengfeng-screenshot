//
//  ClipPayloadStore.swift
//  Rockshot
//
//  [INPUT]: ClipboardSnapshot 的原始表示；ImageIO 生成缩略图；RockshotPasteboardWrites 标记自写
//  [OUTPUT]: ClipPayloadStore（存盘、读回、图片表示文件清单 imageRepresentationURLs、写回剪贴板、缩略图、删除、占用统计）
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
/// ClipboardLibrary/<uuid>/thumb.png | thumb.jpg   图片类的缩略图（含透明像素用 PNG）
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
    let dir = directory(for: id)
    let pngURL = dir.appendingPathComponent("thumb.png")
    if fileManager.fileExists(atPath: pngURL.path) { return pngURL }
    let jpgURL = dir.appendingPathComponent("thumb.jpg")
    return fileManager.fileExists(atPath: jpgURL.path) ? jpgURL : nil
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
      writeThumbnail(from: source, in: dir)
    }
  }

  /// 单个图片文件优先读原文件（避免把 Finder 写入剪贴板的 512×512 文件图标当成原图）；否则读剪贴板图像字节。
  private func thumbnailSource(for snapshot: ClipboardSnapshot) -> CGImageSource? {
    if let url = snapshot.fileURLs.first,
       UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
       let fileSource = CGImageSourceCreateWithURL(url as CFURL, nil) {
      return fileSource
    }
    if let rep = snapshot.items.first?.first(where: { ClipboardSnapshotReader.imageTypes.contains($0.type) }) {
      return CGImageSourceCreateWithData(rep.data as CFData, nil)
    }
    return nil
  }

  private func writeThumbnail(from source: CGImageSource, in dir: URL) {
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailMaxPixel,
    ]
    guard let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      return
    }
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

  /// 为剪贴图片物化可供标注编辑器直接打开的本地文件 URL（已有磁盘图片直接复用，内存位图写入条目目录内 editor-source.png）。
  func materializeEditorImageURL(id: UUID, fallbackFileURL: URL? = nil) -> URL? {
    if let fallbackFileURL,
       fileManager.fileExists(atPath: fallbackFileURL.path),
       UTType(filenameExtension: fallbackFileURL.pathExtension)?.conforms(to: .image) == true {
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
