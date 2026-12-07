//
//  ClipVisualStyle.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem；ClipPayloadStore（剪贴缩略图）；CaptureHistoryRecord.thumbnailURL；
//           NSWorkspace（App 图标）；Notification.Name.captureHistoryFileDidChange
//  [OUTPUT]: ClipVisualStyle（图标、色相、类型名、尺寸文案）、ClipThumbnailCache（缩略图/模糊底图/App 图标缓存）
//  [POS]: 剪贴板面板的视觉规则与缓存层，从 ClipCardView.swift 拆出。
//         侧栏、卡片、列表行、预览与灯箱共用同一份类型名与缩略图缓存。
//         图片剪贴缺缩略图时，loadThumbnailIfNeeded 在后台调 ClipPayloadStore.ensureThumbnail 补一次。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import AVFoundation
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

  private static let byteFormatter: ByteCountFormatter = {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter
  }()

  private static let relativeFormatter: RelativeDateTimeFormatter = {
    let formatter = RelativeDateTimeFormatter()
    return formatter
  }()

  /// 图片卡片底部的说明：尺寸 · 文件大小。
  static func imageCaption(of item: ClipFeedItem) -> String {
    let bytes: Int64
    switch item {
    case .clip(let r): bytes = r.byteSize
    case .capture(let r, _, _): bytes = r.fileSize
    }
    let byteLabel = bytes > 0 ? byteFormatter.string(fromByteCount: bytes) : nil
    return [pixelSize(of: item), byteLabel].compactMap { $0 }.joined(separator: " · ")
  }

  static func isImage(_ item: ClipFeedItem) -> Bool {
    switch item {
    case .clip(let r): return r.kind == .image
    case .capture(let r, _, _): return r.captureType != .video
    }
  }

  static func videoURL(of item: ClipFeedItem) -> URL? {
    switch item {
    case .capture(let r, _, _):
      return (r.captureType == .video && r.fileExists) ? r.fileURL : nil
    case .clip(let r):
      guard r.kind == .file, item.fileFamily == .video else { return nil }
      return r.fileURLs.first { FileManager.default.fileExists(atPath: $0.path) }
    }
  }

  static func isVideo(_ item: ClipFeedItem) -> Bool {
    videoURL(of: item) != nil
  }

  static func isVisualMedia(_ item: ClipFeedItem) -> Bool {
    isImage(item) || isVideo(item)
  }

  static func formatDuration(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded()))
    let hours = total / 3600
    let mins = (total % 3600) / 60
    let secs = total % 60
    if hours > 0 {
      return String(format: "%d:%02d:%02d", hours, mins, secs)
    }
    return String(format: "%d:%02d", mins, secs)
  }

  /// 图片或视频卡片底部的说明：时长 · 尺寸 · 文件大小。
  @MainActor
  static func mediaCaption(of item: ClipFeedItem) -> String {
    if isVideo(item) {
      let bytes: Int64
      let explicitDuration: TimeInterval?
      switch item {
      case .clip(let r):
        bytes = r.byteSize
        explicitDuration = ClipThumbnailCache.shared.videoDuration(for: item)
      case .capture(let r, _, _):
        bytes = r.fileSize
        explicitDuration = r.duration ?? ClipThumbnailCache.shared.videoDuration(for: item)
      }
      let durationLabel = explicitDuration.flatMap { $0 > 0 ? formatDuration($0) : nil }
      let resolutionLabel = pixelSize(of: item) ?? ClipThumbnailCache.shared.videoResolution(for: item)
      let byteLabel = bytes > 0 ? byteFormatter.string(fromByteCount: bytes) : nil
      return [durationLabel, resolutionLabel, byteLabel].compactMap { $0 }.joined(separator: " · ")
    }
    return imageCaption(of: item)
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
      return relativeFormatter.localizedString(for: min(date, now), relativeTo: now)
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
  private var videoDurations: [UUID: TimeInterval] = [:]
  private var videoResolutions: [UUID: String] = [:]
  /// 已尝试补过缩略图的剪贴，避免解不出的条目每次出现都重解原图。
  private var thumbnailRepairAttempted: Set<UUID> = []

  /// 模糊底图的边长。放大显示时双线性插值自然发虚，等于免费的模糊。
  static let backdropPixelSize = 20

  private var fileChangeObserver: NSObjectProtocol?

  private init() {
    images.countLimit = 96
    images.totalCostLimit = 16 * 1024 * 1024
    backdrops.countLimit = 96
    backdrops.totalCostLimit = 512 * 1024
    icons.countLimit = 64
    icons.totalCostLimit = 4 * 1024 * 1024
    fileChangeObserver = NotificationCenter.default.addObserver(
      forName: .captureHistoryFileDidChange,
      object: nil,
      queue: .main
    ) { [weak self] note in
      let ids = note.userInfo?["recordIDs"] as? [UUID]
      MainActor.assumeIsolated { self?.invalidate(recordIDs: ids) }
    }
  }

  /// Releases decoded thumbnail bitmaps when the panel is hidden or the OS reports memory pressure.
  func trimMemory(aggressive: Bool) {
    images.removeAllObjects()
    backdrops.removeAllObjects()
    if aggressive {
      icons.removeAllObjects()
    }
  }

  nonisolated static func estimatedByteCost(of image: NSImage) -> Int {
    if let rep = image.representations.first, rep.pixelsWide > 0, rep.pixelsHigh > 0 {
      return max(rep.pixelsWide * rep.pixelsHigh * 4, 1)
    }
    return max(Int(image.size.width * image.size.height * 4), 1)
  }

  /// Decodes a display-bounded `NSImage` without populating ImageIO's global compressed-data cache.
  nonisolated static func decodeImage(at url: URL, maxPixelSize: Int? = nil) -> NSImage? {
    autoreleasepool {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
        return nil
      }
      let cgImage: CGImage?
      if let maxPixelSize {
        let options: [CFString: Any] = [
          kCGImageSourceCreateThumbnailFromImageAlways: true,
          kCGImageSourceCreateThumbnailWithTransform: true,
          kCGImageSourceShouldCacheImmediately: true,
          kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      } else {
        cgImage = CGImageSourceCreateImageAtIndex(
          source,
          0,
          [kCGImageSourceShouldCache: false, kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        )
      }
      guard let cgImage else { return nil }
      return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }
  }

  func invalidate(recordIDs: [UUID]?) {
    guard let recordIDs, !recordIDs.isEmpty else {
      images.removeAllObjects()
      backdrops.removeAllObjects()
      videoDurations.removeAll()
      videoResolutions.removeAll()
      return
    }
    for id in recordIDs {
      let key = id.uuidString as NSString
      images.removeObject(forKey: key)
      backdrops.removeObject(forKey: key)
      videoDurations.removeValue(forKey: id)
      videoResolutions.removeValue(forKey: id)
    }
  }

  func videoDuration(for item: ClipFeedItem) -> TimeInterval? {
    if case .capture(let r, _, _) = item, let d = r.duration, d > 0 {
      return d
    }
    return videoDurations[item.id]
  }

  func videoResolution(for item: ClipFeedItem) -> String? {
    videoResolutions[item.id]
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
    guard let url, let image = Self.decodeImage(at: url) else { return nil }
    images.setObject(image, forKey: key, cost: Self.estimatedByteCost(of: image))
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
      if let vURL = ClipVisualStyle.videoURL(of: item) {
        let extracted = await Self.extractVideoPosterAndMeta(url: vURL)
        if let dur = extracted.duration, dur > 0 { videoDurations[item.id] = dur }
        if let res = extracted.resolution { videoResolutions[item.id] = res }
        resolvedImage = extracted.image
      } else {
        let payloads = ClipLibraryStore.shared.payloads
        let id = record.id
        // 图片类缺缩略图时（旧版入库只试文件）在后台补一张；每条只补一次，失败不反复解码。
        let fileURLs = ClipVisualStyle.isImage(item) && !thumbnailRepairAttempted.contains(id) ? record.fileURLs : nil
        if fileURLs != nil { thumbnailRepairAttempted.insert(id) }
        resolvedImage = await Task.detached(priority: .utility) {
          let url = fileURLs.map { payloads.ensureThumbnail(id: id, fileURLs: $0) } ?? payloads.thumbnailURL(for: id)
          guard let url else { return nil }
          return Self.decodeImage(at: url)
        }.value
      }
    case .capture(let record, _, _):
      if record.captureType == .video, record.duration == nil, record.fileExists {
        let meta = await Self.extractVideoPosterAndMeta(url: record.fileURL, generatePoster: false)
        if let dur = meta.duration, dur > 0 { videoDurations[item.id] = dur }
        if let res = meta.resolution { videoResolutions[item.id] = res }
      }
      resolvedImage = await HistoryThumbnailGenerator.shared.loadThumbnailImage(for: record)
    }
    guard let resolvedImage else { return (nil, nil) }
    images.setObject(resolvedImage, forKey: key, cost: Self.estimatedByteCost(of: resolvedImage))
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
    backdrops.setObject(result, forKey: key, cost: width * height * 4)
    return result
  }

  func appIcon(bundleID: String?) -> NSImage? {
    guard let bundleID else { return nil }
    if let cached = icons.object(forKey: bundleID as NSString) { return cached }
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    icons.setObject(icon, forKey: bundleID as NSString, cost: 32 * 32 * 4)
    return icon
  }

  func fileIcon(for url: URL) -> NSImage {
    NSWorkspace.shared.icon(forFile: url.path)
  }

  private nonisolated static func extractVideoPosterAndMeta(
    url: URL,
    generatePoster: Bool = true
  ) async -> (image: NSImage?, duration: TimeInterval?, resolution: String?) {
    let asset = AVURLAsset(url: url)
    let durationSec = (try? await asset.load(.duration)).map(CMTimeGetSeconds).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
    var resolutionText: String?
    if let vTrack = (try? await asset.loadTracks(withMediaType: .video))?.first,
       let natSize = try? await vTrack.load(.naturalSize),
       let prefTransform = try? await vTrack.load(.preferredTransform) {
      let transformed = natSize.applying(prefTransform)
      let w = Int(abs(transformed.width).rounded())
      let h = Int(abs(transformed.height).rounded())
      if w > 0, h > 0 {
        resolutionText = "\(w) × \(h)"
      }
    }
    guard generatePoster else { return (nil, durationSec, resolutionText) }

    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 640, height: 640)
    let sampleTime = CMTime(seconds: min(0.5, (durationSec ?? 0) * 0.12), preferredTimescale: 600)
    if let cgImage = try? generator.copyCGImage(at: sampleTime, actualTime: nil) {
      let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
      return (nsImage, durationSec, resolutionText)
    }
    if let cgFallback = try? generator.copyCGImage(at: .zero, actualTime: nil) {
      let nsImage = NSImage(cgImage: cgFallback, size: NSSize(width: cgFallback.width, height: cgFallback.height))
      return (nsImage, durationSec, resolutionText)
    }
    return (nil, durationSec, resolutionText)
  }
}
