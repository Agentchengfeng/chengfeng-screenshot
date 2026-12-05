//
//  ClipVisualStyle.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem；ClipPayloadStore（剪贴缩略图）；CaptureHistoryRecord.thumbnailURL；
//           NSWorkspace（App 图标）；Notification.Name.captureHistoryFileDidChange
//  [OUTPUT]: ClipVisualStyle（图标、色相、类型名、尺寸文案）、ClipThumbnailCache（缩略图/模糊底图/App 图标缓存）
//  [POS]: 剪贴板面板的视觉规则与缓存层，从 ClipCardView.swift 拆出。
//         侧栏、卡片、列表行、预览与灯箱共用同一份类型名与缩略图缓存。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI

// ============================================================
// MARK: - Visual style
// ============================================================

/// 每类条目的图标与色相。分类栏、卡片角标、预览头部共用。
enum ClipVisualStyle {
  static func icon(for item: ClipFeedItem) -> String {
    switch item {
    case .clip(let r) where r.kind == .file: return primaryCategory(of: item).systemIconName
    case .clip(let r): return r.kind.systemIconName
    case .capture(let r, _, _): return r.captureType == .screenshot ? "camera.viewfinder" : r.captureType.systemIconName
    }
  }

  static func tint(for item: ClipFeedItem) -> Color {
    switch item {
    case .clip(let r) where r.kind == .file: return tint(for: primaryCategory(of: item))
    case .clip(let r): return tint(for: r.kind)
    case .capture: return Color(hue: 0.58, saturation: 0.7, brightness: 0.95)
    }
  }

  static func tint(for kind: ClipKind) -> Color {
    switch kind {
    case .text, .richText: return Color(hue: 0.88, saturation: 0.6, brightness: 0.9)
    case .link: return Color(hue: 0.07, saturation: 0.75, brightness: 0.95)
    case .code: return Color(hue: 0.76, saturation: 0.6, brightness: 0.92)
    case .color: return Color(hue: 0.48, saturation: 0.6, brightness: 0.85)
    case .image: return Color(hue: 0.22, saturation: 0.7, brightness: 0.8)
    case .file: return Color(hue: 0.1, saturation: 0.55, brightness: 0.85)
    }
  }

  static func tint(for category: ClipFeedCategory) -> Color {
    switch category {
    case .all: return .secondary
    case .favorites: return .yellow
    case .text: return tint(for: ClipKind.text)
    case .link: return tint(for: ClipKind.link)
    case .code: return tint(for: ClipKind.code)
    case .color: return tint(for: ClipKind.color)
    case .image: return tint(for: ClipKind.image)
    case .video: return Color(hue: 0.97, saturation: 0.6, brightness: 0.9)
    case .audio: return Color(hue: 0.83, saturation: 0.5, brightness: 0.9)
    case .file, .archive: return tint(for: ClipKind.file)
    case .pdf: return Color(hue: 0.0, saturation: 0.65, brightness: 0.9)
    case .document: return Color(hue: 0.6, saturation: 0.65, brightness: 0.9)
    case .spreadsheet: return Color(hue: 0.38, saturation: 0.65, brightness: 0.75)
    case .presentation: return Color(hue: 0.06, saturation: 0.75, brightness: 0.95)
    case .webpage: return Color(hue: 0.53, saturation: 0.6, brightness: 0.85)
    case .captures: return Color(hue: 0.58, saturation: 0.7, brightness: 0.95)
    }
  }

  /// 条目最具体的分类：文件取细分族，卡片头部与预览都按它命名。
  static func primaryCategory(of item: ClipFeedItem) -> ClipFeedCategory {
    switch item {
    case .capture: return .captures
    case .clip(let r):
      switch r.kind {
      case .text, .richText: return .text
      case .link: return .link
      case .code: return .code
      case .color: return .color
      case .image: return .image
      case .file:
        let family = item.fileFamily
        return ClipFeedCategory.allCases.first { $0.fileFamily != nil && $0.fileFamily == family } ?? .file
      }
    }
  }

  /// 卡片头部的类型名，与侧栏分类同名；杂类文件叫「文件」。
  static func typeTitle(for item: ClipFeedItem) -> String {
    let category = primaryCategory(of: item)
    return category == .file ? L10n.ClipboardLibrary.categoryFiles : title(for: category)
  }

  static func title(for category: ClipFeedCategory) -> String {
    switch category {
    case .all: return L10n.ClipboardLibrary.categoryAll
    case .favorites: return L10n.ClipboardLibrary.categoryFavorites
    case .text: return L10n.ClipboardLibrary.categoryText
    case .link: return L10n.ClipboardLibrary.categoryLinks
    case .code: return L10n.ClipboardLibrary.categoryCode
    case .color: return L10n.ClipboardLibrary.categoryColors
    case .image: return L10n.ClipboardLibrary.categoryImages
    case .video: return L10n.ClipboardLibrary.categoryVideos
    case .audio: return L10n.ClipboardLibrary.categoryAudio
    case .file: return L10n.ClipboardLibrary.categoryAllFiles
    case .pdf: return L10n.ClipboardLibrary.categoryPDF
    case .document: return L10n.ClipboardLibrary.categoryDocuments
    case .spreadsheet: return L10n.ClipboardLibrary.categorySpreadsheets
    case .presentation: return L10n.ClipboardLibrary.categoryPresentations
    case .webpage: return L10n.ClipboardLibrary.categoryWebpages
    case .archive: return L10n.ClipboardLibrary.categoryArchives
    case .captures: return L10n.ClipboardLibrary.categoryCaptures
    }
  }

  /// 侧栏分组标题。资料库组（全部、收藏、截图）不加标题。
  static func title(for group: ClipFeedCategory.Group) -> String? {
    switch group {
    case .library: return nil
    case .content: return L10n.ClipboardLibrary.groupContent
    case .media: return L10n.ClipboardLibrary.groupMedia
    case .files: return L10n.ClipboardLibrary.categoryFiles
    }
  }

  /// 图片的像素尺寸，例如 `1920 × 1080`。没有记录时为 nil。
  static func pixelSize(of item: ClipFeedItem) -> String? {
    let size: (Int?, Int?)
    switch item {
    case .clip(let r): size = (r.imageWidth, r.imageHeight)
    case .capture(let r, _, _): size = (r.width, r.height)
    }
    guard let w = size.0, let h = size.1 else { return nil }
    return "\(w) × \(h)"
  }

  /// 图片卡片底部的说明：尺寸 · 文件大小。
  static func imageCaption(of item: ClipFeedItem) -> String {
    let bytes: Int64
    switch item {
    case .clip(let r): bytes = r.byteSize
    case .capture(let r, _, _): bytes = r.fileSize
    }
    let byteLabel = bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : nil
    return [pixelSize(of: item), byteLabel].compactMap { $0 }.joined(separator: " · ")
  }

  static func isImage(_ item: ClipFeedItem) -> Bool {
    switch item {
    case .clip(let r): return r.kind == .image
    case .capture(let r, _, _): return r.captureType != .video
    }
  }

  private static let timeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.timeStyle = .short
    formatter.dateStyle = .none
    return formatter
  }()

  /// 一分钟内显示“刚刚”式的相对时间，其余显示钟点。
  static func timeLabel(for date: Date, now: Date = Date()) -> String {
    if now.timeIntervalSince(date) < 60 {
      // 记录时间可能比渲染时刻晚几毫秒，夹到 now，避免显示“0 秒钟后”。
      return RelativeDateTimeFormatter().localizedString(for: min(date, now), relativeTo: now)
    }
    return timeFormatter.string(from: date)
  }
}

// ============================================================
// MARK: - Thumbnail & icon cache
// ============================================================

@MainActor
final class ClipThumbnailCache {
  static let shared = ClipThumbnailCache()

  private let images = NSCache<NSString, NSImage>()
  private let backdrops = NSCache<NSString, NSImage>()
  private let icons = NSCache<NSString, NSImage>()

  /// 模糊底图的边长。放大显示时双线性插值自然发虚，等于免费的模糊。
  static let backdropPixelSize = 20

  private var fileChangeObserver: NSObjectProtocol?

  private init() {
    images.countLimit = 300
    images.totalCostLimit = 64 * 1024 * 1024
    backdrops.countLimit = 300
    icons.countLimit = 120
    fileChangeObserver = NotificationCenter.default.addObserver(
      forName: .captureHistoryFileDidChange,
      object: nil,
      queue: .main
    ) { [weak self] note in
      let ids = note.userInfo?["recordIDs"] as? [UUID]
      MainActor.assumeIsolated { self?.invalidate(recordIDs: ids) }
    }
  }

  func invalidate(recordIDs: [UUID]?) {
    guard let recordIDs, !recordIDs.isEmpty else {
      images.removeAllObjects()
      backdrops.removeAllObjects()
      return
    }
    for id in recordIDs {
      let key = id.uuidString as NSString
      images.removeObject(forKey: key)
      backdrops.removeObject(forKey: key)
    }
  }

  func thumbnail(for item: ClipFeedItem) -> NSImage? {
    let key = item.id.uuidString as NSString
    if let cached = images.object(forKey: key) { return cached }
    let url: URL?
    switch item {
    case .clip(let r):
      url = ClipLibraryStore.shared.payloads.thumbnailURL(for: r.id)
    case .capture(let r, _, _):
      // 仅同步读取已生成的轻量缩略图；未生成时走异步 HistoryThumbnailGenerator，绝不在主线程同步解码 5K 原图。
      url = r.thumbnailURL
    }
    guard let url, let image = NSImage(contentsOf: url) else { return nil }
    let cost = max(Int(image.size.width * image.size.height * 4), 1)
    images.setObject(image, forKey: key, cost: cost)
    return image
  }

  /// 异步补齐截图 / GIF / 录屏缩略图与 20px 模糊底图，主线程零大图解码阻塞。
  func loadThumbnailIfNeeded(for item: ClipFeedItem) async -> (thumbnail: NSImage?, backdrop: NSImage?) {
    let key = item.id.uuidString as NSString
    if let cached = images.object(forKey: key) {
      return (cached, backdrop(for: item))
    }
    let resolvedImage: NSImage?
    switch item {
    case .clip(let record):
      let url = ClipLibraryStore.shared.payloads.thumbnailURL(for: record.id)
      resolvedImage = await Task.detached(priority: .utility) {
        guard let url else { return nil }
        return NSImage(contentsOf: url)
      }.value
    case .capture(let record, _, _):
      resolvedImage = await HistoryThumbnailGenerator.shared.loadThumbnailImage(for: record)
    }
    guard let resolvedImage else { return (nil, nil) }
    let cost = max(Int(resolvedImage.size.width * resolvedImage.size.height * 4), 1)
    images.setObject(resolvedImage, forKey: key, cost: cost)
    let resolvedBackdrop = backdrop(for: item)
    return (resolvedImage, resolvedBackdrop)
  }

  /// 缩略图缩到约 20px 的版本，作卡片的模糊底。
  /// 不用 SwiftUI .blur：每张卡片实时高斯模糊，滚动时整屏重算，面板会卡。
  func backdrop(for item: ClipFeedItem) -> NSImage? {
    let key = item.id.uuidString as NSString
    if let cached = backdrops.object(forKey: key) { return cached }
    guard let image = thumbnail(for: item),
          let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
    let side = CGFloat(Self.backdropPixelSize)
    let scale = side / max(CGFloat(cg.width), CGFloat(cg.height))
    let width = max(Int(CGFloat(cg.width) * scale), 1), height = max(Int(CGFloat(cg.height) * scale), 1)
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }
    context.interpolationQuality = .medium
    context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    guard let small = context.makeImage() else { return nil }
    let result = NSImage(cgImage: small, size: NSSize(width: width, height: height))
    backdrops.setObject(result, forKey: key)
    return result
  }

  func appIcon(bundleID: String?) -> NSImage? {
    guard let bundleID else { return nil }
    if let cached = icons.object(forKey: bundleID as NSString) { return cached }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    icons.setObject(icon, forKey: bundleID as NSString)
    return icon
  }

  func fileIcon(for url: URL) -> NSImage {
    NSWorkspace.shared.icon(forFile: url.path)
  }
}
