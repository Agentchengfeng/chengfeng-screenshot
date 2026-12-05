//
//  ClipCardView.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem；ClipPayloadStore（剪贴缩略图）；CaptureHistoryRecord.thumbnailURL；NSWorkspace（App 图标）
//  [OUTPUT]: ClipCardView（网格卡片）、ClipRowView（列表行）、ClipCardActions、ClipKindBadge、ClipImageThumbnail、
//            ClipSelectionCheck（多选勾）、ClipVisualStyle、ClipThumbnailCache
//  [POS]: 剪贴板面板的条目视图。只负责展示与点击/拖出，动作经由 ClipboardPanelViewModel。
//         卡片头部学 EcoPaste：左边来源 App + 类型，右边时间；悬停时时间让位给复制、收藏、删除。
//         图片：同图模糊铺底，原图整张浮在上面；长图改为宽度铺满、从顶部显示；悬停右下角出现放大按钮开灯箱。
//         多选：卡片左上角打勾、底色加深；列表行首的类型角标换成勾。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

// ============================================================
// MARK: - Visual style
// ============================================================

/// 每类条目的图标与色相。分类栏、卡片角标、预览头部共用。
enum ClipVisualStyle {
  static func icon(for item: ClipFeedItem) -> String {
    switch item {
    case .clip(let r) where r.kind == .file: return primaryCategory(of: item).systemIconName
    case .clip(let r): return r.kind.systemIconName
    case .capture(let r, _): return r.captureType == .screenshot ? "camera.viewfinder" : r.captureType.systemIconName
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
    case .capture(let r, _): size = (r.width, r.height)
    }
    guard let w = size.0, let h = size.1 else { return nil }
    return "\(w) × \(h)"
  }

  /// 图片卡片底部的说明：尺寸 · 文件大小。
  static func imageCaption(of item: ClipFeedItem) -> String {
    let bytes: Int64
    switch item {
    case .clip(let r): bytes = r.byteSize
    case .capture(let r, _): bytes = r.fileSize
    }
    let byteLabel = bytes > 0 ? ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) : nil
    return [pixelSize(of: item), byteLabel].compactMap { $0 }.joined(separator: " · ")
  }

  static func isImage(_ item: ClipFeedItem) -> Bool {
    switch item {
    case .clip(let r): return r.kind == .image
    case .capture: return true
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

  private init() {
    images.countLimit = 300
    backdrops.countLimit = 300
    icons.countLimit = 120
  }

  func thumbnail(for item: ClipFeedItem) -> NSImage? {
    let key = item.id.uuidString as NSString
    if let cached = images.object(forKey: key) { return cached }
    let url: URL?
    switch item {
    case .clip(let r): url = ClipLibraryStore.shared.payloads.thumbnailURL(for: r.id)
    case .capture(let r, _): url = r.thumbnailURL ?? (r.captureType == .screenshot && r.fileExists ? r.fileURL : nil)
    }
    guard let url, let image = NSImage(contentsOf: url) else { return nil }
    images.setObject(image, forKey: key)
    return image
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

// ============================================================
// MARK: - Shared parts
// ============================================================

struct ClipKindBadge: View {
  let item: ClipFeedItem
  var size: CGFloat = 20

  var body: some View {
    let tint = ClipVisualStyle.tint(for: item)
    Image(systemName: ClipVisualStyle.icon(for: item))
      .font(.system(size: size * 0.5, weight: .semibold))
      .foregroundStyle(tint)
      .frame(width: size, height: size)
      .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
  }
}

struct ClipTagChips: View {
  let tags: [String]
  var limit = 2

  var body: some View {
    HStack(spacing: 4) {
      ForEach(tags.prefix(limit), id: \.self) { tag in
        Text("#\(tag)")
          .font(.system(size: 11.5, weight: .semibold))
          .lineLimit(1)
          .padding(.horizontal, 6)
          .padding(.vertical, 2)
          .background(Color.accentColor.opacity(0.22), in: Capsule())
          .foregroundStyle(Color.accentColor)
      }
      if tags.count > limit {
        Text("+\(tags.count - limit)")
          .font(.system(size: 11.5, weight: .medium))
          .foregroundStyle(.secondary)
      }
    }
  }
}

struct ClipAppIcon: View {
  let bundleID: String?
  var size: CGFloat = 14

  var body: some View {
    if let icon = ClipThumbnailCache.shared.appIcon(bundleID: bundleID) {
      Image(nsImage: icon)
        .resizable()
        .frame(width: size, height: size)
    }
  }
}

/// 条目主体：按类别画色块、缩略图、代码、文件图标或文字。
struct ClipContentPreview: View {
  let item: ClipFeedItem
  var lineLimit = 4

  var body: some View {
    switch item {
    case .clip(let record):
      clipBody(record)
    case .capture:
      ClipImageThumbnail(item: item)
    }
  }

  @ViewBuilder
  private func clipBody(_ record: ClipRecord) -> some View {
    switch record.kind {
    case .color:
      HStack(spacing: 10) {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
          .fill(Color(nsColor: ClipColorParser.parse(record.title) ?? .clear))
          .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color.primary.opacity(0.12)))
          .frame(width: 44, height: 44)
        Text(record.title)
          .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
          .lineLimit(1)
        Spacer(minLength: 0)
      }
      .frame(maxHeight: .infinity, alignment: .top)
    case .image:
      ClipImageThumbnail(item: item)
    case .file:
      HStack(alignment: .top, spacing: 8) {
        if let url = record.fileURLs.first {
          Image(nsImage: ClipThumbnailCache.shared.fileIcon(for: url))
            .resizable()
            .frame(width: 36, height: 36)
        }
        Text(record.title)
          .font(.system(size: 13.5, weight: .medium))
          .lineLimit(lineLimit)
        Spacer(minLength: 0)
      }
      .frame(maxHeight: .infinity, alignment: .top)
    case .code:
      Text(record.title)
        .font(.system(size: 12.5, design: .monospaced))
        .lineLimit(lineLimit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    case .link:
      HStack(alignment: .top, spacing: 8) {
        Image(systemName: "globe")
          .font(.system(size: 18))
          .foregroundStyle(.secondary)
        Text(record.title)
          .font(.system(size: 13.5, weight: .medium))
          .lineLimit(lineLimit)
        Spacer(minLength: 0)
      }
      .frame(maxHeight: .infinity, alignment: .top)
    case .text, .richText:
      // 开头的空行会把正文挤出可见行数，卡片上去掉首尾空白。
      Text(record.title.trimmingCharacters(in: .whitespacesAndNewlines))
        .font(.system(size: 13.5))
        .lineLimit(lineLimit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
  }

}

// ============================================================
// MARK: - Image thumbnail
// ============================================================

/// 图片缩略图。同一张图缩到 20px 再放大铺满底层（ClipThumbnailCache.backdrop），原图浮在上面。
/// 比例接近卡片的图整张可见；比卡片窄很多的长图（竖屏截图、长文）
/// 改为宽度铺满、从顶部开始显示，否则会缩成看不清的细条。
struct ClipImageThumbnail: View {
  let item: ClipFeedItem
  var cornerRadius: CGFloat = 8
  /// 原图与卡片边的间距。列表行的小缩略图用 2。
  var inset: CGFloat = 6

  /// 整图显示时宽度至少占框宽的比例，低于它就改为顶部铺满。
  static let minimumFitWidthFraction: CGFloat = 0.55

  var body: some View {
    // 每层各挂一个 overlay：overlay 只按 Color.clear 的尺寸提议，
    // fill 的底图再大也撑不破外框，也不会把上层的 fit 图一起拉大（ZStack 会）。
    Color.clear
      .overlay {
        if let backdrop = ClipThumbnailCache.shared.backdrop(for: item) {
          Image(nsImage: backdrop)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(contentMode: .fill)
            .saturation(1.2)
            .overlay(Color.black.opacity(0.08))
        } else {
          Color.primary.opacity(0.04)
        }
      }
      .overlay {
        if let image = ClipThumbnailCache.shared.thumbnail(for: item) {
          GeometryReader { proxy in
            foreground(image, in: proxy.size)
          }
        } else {
          Image(systemName: ClipVisualStyle.icon(for: item))
            .font(.system(size: 22, weight: .light))
            .foregroundStyle(.secondary)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
      )
  }

  @ViewBuilder
  private func foreground(_ image: NSImage, in size: CGSize) -> some View {
    let box = CGSize(width: max(size.width - inset * 2, 1), height: max(size.height - inset * 2, 1))
    if Self.fitsWhole(image: image.size, in: box) {
      Image(nsImage: image)
        .resizable()
        .aspectRatio(contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
        .frame(width: box.width, height: box.height)
        .position(x: size.width / 2, y: size.height / 2)
    } else {
      // 顶部铺满：底边贴着卡片边被裁掉，像一页纸从模糊底座里露出来。
      Image(nsImage: image)
        .resizable()
        .aspectRatio(contentMode: .fill)
        .frame(width: box.width, height: size.height - inset, alignment: .top)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous))
        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
        .position(x: size.width / 2, y: inset + (size.height - inset) / 2)
    }
  }

  /// 等比放进 `box` 后宽度占比够大，才整图显示。
  nonisolated static func fitsWhole(image: CGSize, in box: CGSize) -> Bool {
    guard image.width > 0, image.height > 0, box.width > 0, box.height > 0 else { return true }
    let fittedWidth = min(box.width, box.height * image.width / image.height)
    return fittedWidth / box.width >= minimumFitWidthFraction
  }
}

// ============================================================
// MARK: - Grid card
// ============================================================

/// 卡片悬停按钮的回调。三个动作总是一起传，打成一组。
struct ClipCardActions {
  let copy: () -> Void
  let favorite: () -> Void
  let delete: () -> Void
  /// 图片专有：打开灯箱大图。
  let enlarge: () -> Void
}

struct ClipCardView: View {
  let item: ClipFeedItem
  let isFocused: Bool
  /// 在多选集合里：右上角打勾，底色加深。
  let isSelected: Bool
  /// 刚被复制：内容上方浮一枚「已复制」，边框转绿。
  let isJustCopied: Bool
  /// 前 9 条显示 ⌘1…⌘9，按下即粘贴。
  let shortcutIndex: Int?
  let actions: ClipCardActions

  @State private var isHovering = false

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      header

      // 所有类型同高：网格一行的卡片必须齐平。
      ClipContentPreview(item: item)
        .frame(height: 104)
        .overlay { ClipCopiedBadge(isVisible: isJustCopied) }
        .overlay(alignment: .bottomTrailing) { enlargeButton }

      footer
    }
    .padding(10)
    .background(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(backgroundColor)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .strokeBorder(borderColor, lineWidth: isFocused || isSelected || isJustCopied ? 1.5 : 1)
    )
    .overlay(alignment: .topLeading) { ClipSelectionCheck(isVisible: isSelected).offset(x: -5, y: -5) }
    .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .animation(.easeOut(duration: 0.18), value: isJustCopied)
    .onHover { hovering in
      withAnimation(.easeOut(duration: 0.14)) { isHovering = hovering }
    }
  }

  private var backgroundColor: Color {
    if isSelected { return Color.accentColor.opacity(0.22) }
    if isFocused { return Color.accentColor.opacity(0.14) }
    return Color.primary.opacity(isHovering ? 0.075 : 0.05)
  }

  private var borderColor: Color {
    if isJustCopied { return Color.green.opacity(0.85) }
    return isFocused || isSelected ? Color.accentColor.opacity(0.9) : Color.primary.opacity(0.06)
  }

  /// 图片悬停时右下角的放大按钮。常驻、只换透明度。
  @ViewBuilder
  private var enlargeButton: some View {
    if ClipVisualStyle.isImage(item) {
      Button(action: actions.enlarge) {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
          .font(.system(size: 11, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 24, height: 24)
          .background(Circle().fill(Color.black.opacity(0.55)))
          .contentShape(Circle())
      }
      .buttonStyle(ClipPressStyle())
      .help(L10n.ClipboardLibrary.viewLarge)
      .accessibilityLabel(L10n.ClipboardLibrary.viewLarge)
      .padding(10)
      .opacity(isHovering ? 1 : 0)
      .allowsHitTesting(isHovering)
    }
  }

  /// 左：来源 App + 类型名。右：时间，悬停时换成动作按钮。
  /// 两者叠在同一格里、只换透明度，按钮常驻，指针下不插入新视图，就不会闪。
  private var header: some View {
    HStack(spacing: 5) {
      if item.sourceAppBundleID != nil {
        ClipAppIcon(bundleID: item.sourceAppBundleID, size: 14)
      } else {
        Image(systemName: ClipVisualStyle.icon(for: item))
          .font(.system(size: 11.5, weight: .semibold))
          .foregroundStyle(ClipVisualStyle.tint(for: item))
          .frame(width: 14, height: 14)
      }
      Text(ClipVisualStyle.typeTitle(for: item))
        .font(.system(size: 12.5, weight: .medium))
        .foregroundStyle(.secondary)
        .lineLimit(1)
      if item.isFavorite {
        Image(systemName: "star.fill")
          .font(.system(size: 10.5))
          .foregroundStyle(.yellow)
      }
      Spacer(minLength: 4)
      if let shortcutIndex {
        ClipShortcutHint(index: shortcutIndex)
          .opacity(isHovering ? 0 : 1)
      }
      ZStack(alignment: .trailing) {
        Text(ClipVisualStyle.timeLabel(for: item.date))
          .font(.system(size: 11.5).monospacedDigit())
          .foregroundStyle(.secondary)
          .opacity(isHovering ? 0 : 1)
          .offset(x: isHovering ? -4 : 0)
        actionButtons
          .opacity(isHovering ? 1 : 0)
          .offset(x: isHovering ? 0 : 4)
          .allowsHitTesting(isHovering)
      }
    }
    .frame(height: 22)
  }

  private var actionButtons: some View {
    HStack(spacing: 1) {
      ClipHoverButton(symbol: "doc.on.doc", help: L10n.ClipboardLibrary.copy, action: actions.copy)
      if case .clip = item {
        ClipHoverButton(
          symbol: item.isFavorite ? "star.fill" : "star",
          help: item.isFavorite ? L10n.ClipboardLibrary.unfavorite : L10n.ClipboardLibrary.favorite,
          tint: item.isFavorite ? .yellow : nil,
          action: actions.favorite
        )
      }
      ClipHoverButton(symbol: "trash", help: L10n.ClipboardLibrary.delete, tint: nil, action: actions.delete)
    }
  }

  /// 图片显示尺寸与大小；其他类型显示标签。
  private var footer: some View {
    HStack(spacing: 6) {
      if ClipVisualStyle.isImage(item) {
        Text(ClipVisualStyle.imageCaption(of: item))
          .font(.system(size: 11.5).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
      ClipTagChips(tags: item.tags)
      Spacer(minLength: 0)
    }
    .frame(height: 18)
  }
}

/// 多选勾。网格卡片左上角与列表行首共用。
struct ClipSelectionCheck: View {
  let isVisible: Bool

  var body: some View {
    Image(systemName: "checkmark.circle.fill")
      .font(.system(size: 17, weight: .semibold))
      .symbolRenderingMode(.palette)
      .foregroundStyle(.white, Color.accentColor)
      .background(Circle().fill(Color.white).padding(2))
      .scaleEffect(isVisible ? 1 : 0.6)
      .opacity(isVisible ? 1 : 0)
      .animation(.easeOut(duration: 0.12), value: isVisible)
      .allowsHitTesting(false)
  }
}

/// ⌘1…⌘9 键帽提示。网格与列表共用。
struct ClipShortcutHint: View {
  let index: Int

  var body: some View {
    Text("⌘\(index)")
      .font(.system(size: 10.5, weight: .semibold, design: .rounded).monospacedDigit())
      .foregroundStyle(.tertiary)
      .padding(.horizontal, 4)
      .frame(height: 15)
      .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.primary.opacity(0.06)))
  }
}

/// 复制成功的就地反馈。常驻、只换透明度与缩放。
struct ClipCopiedBadge: View {
  let isVisible: Bool

  var body: some View {
    Label(L10n.ClipboardLibrary.copied, systemImage: "checkmark")
      .font(.system(size: 12.5, weight: .semibold))
      .foregroundStyle(.white)
      .padding(.horizontal, 10)
      .frame(height: 24)
      .background(Capsule().fill(Color.green.opacity(0.92)))
      .shadow(color: .black.opacity(0.18), radius: 4, y: 1)
      .scaleEffect(isVisible ? 1 : 0.9)
      .opacity(isVisible ? 1 : 0)
      .allowsHitTesting(false)
  }
}

/// 剪贴板面板所有按钮的按压反馈：按下缩到 0.9、压暗，80ms 回弹。
/// 没有按压态的按钮，点了像没点上。快捷访问的 QuickAccessPressStyle 同一思路。
struct ClipPressStyle: ButtonStyle {
  var pressedScale: CGFloat = 0.9

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed ? pressedScale : 1)
      .brightness(configuration.isPressed ? -0.1 : 0)
      .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
  }
}

/// 卡片头部的 20pt 小按钮。悬停只给平涂底色。
private struct ClipHoverButton: View {
  let symbol: String
  let help: String
  var tint: Color? = nil
  let action: () -> Void

  @State private var isHovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(tint ?? (isHovering ? Color.primary : Color.secondary))
        .frame(width: 20, height: 20)
        .background(
          RoundedRectangle(cornerRadius: 5, style: .continuous)
            .fill(Color.primary.opacity(isHovering ? 0.1 : 0))
        )
        .contentShape(Rectangle())
    }
    .buttonStyle(ClipPressStyle())
    .onHover { isHovering = $0 }
    .help(help)
    .accessibilityLabel(help)
  }
}

// ============================================================
// MARK: - List row
// ============================================================

struct ClipRowView: View {
  let item: ClipFeedItem
  let isFocused: Bool
  let isSelected: Bool
  let isJustCopied: Bool
  let shortcutIndex: Int?

  var body: some View {
    HStack(spacing: 10) {
      ZStack {
        ClipKindBadge(item: item, size: 22).opacity(isSelected ? 0 : 1)
        ClipSelectionCheck(isVisible: isSelected)
      }
      rowContent
      Spacer(minLength: 6)
      ClipTagChips(tags: item.tags, limit: 3)
      if item.isFavorite {
        Image(systemName: "star.fill").font(.system(size: 11.5)).foregroundStyle(.yellow)
      }
      ClipAppIcon(bundleID: item.sourceAppBundleID)
      ZStack(alignment: .trailing) {
        Text(ClipVisualStyle.timeLabel(for: item.date))
          .font(.system(size: 11.5))
          .foregroundStyle(.secondary)
          .opacity(isJustCopied ? 0 : 1)
        Label(L10n.ClipboardLibrary.copied, systemImage: "checkmark")
          .font(.system(size: 11.5, weight: .semibold))
          .foregroundStyle(.green)
          .opacity(isJustCopied ? 1 : 0)
      }
      .frame(width: 64, alignment: .trailing)
      .animation(.easeOut(duration: 0.18), value: isJustCopied)
      ClipShortcutHint(index: shortcutIndex ?? 0)
        .opacity(shortcutIndex == nil ? 0 : 1)
        .frame(width: 28)
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 7)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(isSelected ? Color.accentColor.opacity(0.24) : (isFocused ? Color.accentColor.opacity(0.14) : Color.clear))
    )
    .contentShape(Rectangle())
  }

  @ViewBuilder
  private var rowContent: some View {
    switch item {
    case .capture:
      imageRowContent
    case .clip(let record) where record.kind == .image:
      imageRowContent
    case .clip(let r) where r.kind == .color:
      HStack(spacing: 8) {
        RoundedRectangle(cornerRadius: 4)
          .fill(Color(nsColor: ClipColorParser.parse(r.title) ?? .clear))
          .frame(width: 16, height: 16)
        Text(r.title).font(.system(size: 13.5, design: .monospaced))
      }
    case .clip(let r):
      Text(r.title.replacingOccurrences(of: "\n", with: " ⏎ "))
        .font(.system(size: 13.5, design: r.kind == .code ? .monospaced : .default))
        .lineLimit(1)
    }
  }

  private var imageRowContent: some View {
    HStack(spacing: 8) {
      ClipImageThumbnail(item: item, cornerRadius: 5, inset: 2)
        .frame(width: 52, height: 32)
      VStack(alignment: .leading, spacing: 1) {
        Text(item.title).font(.system(size: 13.5)).lineLimit(1)
        Text(ClipVisualStyle.imageCaption(of: item))
          .font(.system(size: 11.5).monospacedDigit())
          .foregroundStyle(.secondary)
          .lineLimit(1)
      }
    }
  }
}

// ============================================================
// MARK: - Drag out
// ============================================================

enum ClipDragProvider {
  @MainActor
  static func provider(for item: ClipFeedItem) -> NSItemProvider {
    switch item {
    case .capture(let record, _):
      return NSItemProvider(contentsOf: record.fileURL) ?? NSItemProvider()
    case .clip(let record):
      if let url = record.fileURLs.first, FileManager.default.fileExists(atPath: url.path) {
        return NSItemProvider(contentsOf: url) ?? NSItemProvider()
      }
      if record.kind == .image,
         let image = ClipLibraryStore.shared.payloads.loadImage(id: record.id),
         let tiff = image.tiffRepresentation {
        return NSItemProvider(item: tiff as NSData, typeIdentifier: UTType.tiff.identifier)
      }
      return NSItemProvider(object: (record.plainText ?? record.title) as NSString)
    }
  }
}
