//
//  ComposerImageIO.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 ImageIO / UniformTypeIdentifiers 解码与编码；依赖 Foundation 文件 API。
 * [OUTPUT]: 提供 ComposerImageIO：loadImage（带 EXIF 方向）、pixelSize（只读文件头）、pngData、numberedFileName、writeNumberedPNGs；
 *           ComposerImageBox（跨线程搬运 CGImage 的盒子）。
 * [POS]: Composer 的图片进出口。界面层与后台任务都经它读写，保证导出文件名 01.png、02.png… 的规则只有一处。
 *        全部 nonisolated，可在后台线程调用。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// CGImage 是不可变对象，跨线程只读安全；盒子只为让并发检查放行。
nonisolated struct ComposerImageBox: @unchecked Sendable {
  let image: CGImage
}

nonisolated enum ComposerImageIO {
  enum ExportError: Error {
    case encodeFailed(index: Int)
    case writeFailed(URL)
  }

  /// 解码并应用 EXIF 方向。长图最长边不设上限（原尺寸）。
  static func loadImage(at url: URL) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    let width = (properties?[kCGImagePropertyPixelWidth] as? Int) ?? 0
    let height = (properties?[kCGImagePropertyPixelHeight] as? Int) ?? 0
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: max(width, height, 1),
    ]
    return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
      ?? CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  /// 只读文件头得到像素尺寸，不解码。无法读取时返回 nil。
  static func pixelSize(of url: URL) -> CGSize? {
    guard
      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Int,
      let height = properties[kCGImagePropertyPixelHeight] as? Int,
      width > 0, height > 0
    else { return nil }
    // EXIF 方向 5...8 会交换宽高。
    let orientation = (properties[kCGImagePropertyOrientation] as? Int) ?? 1
    return (5 ... 8).contains(orientation)
      ? CGSize(width: height, height: width)
      : CGSize(width: width, height: height)
  }

  static func pngData(from image: CGImage) -> Data? {
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination) ? data as Data : nil
  }

  /// 01.png、02.png…；页数超过 99 时位数自动加宽，保证按文件名排序即页序。
  static func numberedFileName(index: Int, total: Int) -> String {
    let digits = max(2, String(total).count)
    return String(format: "%0\(digits)d.png", index + 1)
  }

  /// 把所有页写进 `folder`。任一页失败即抛错，已写出的文件保留。
  @discardableResult
  static func writeNumberedPNGs(_ images: [CGImage], to folder: URL) throws -> [URL] {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var urls: [URL] = []
    for (index, image) in images.enumerated() {
      guard let data = pngData(from: image) else { throw ExportError.encodeFailed(index: index) }
      let url = folder.appendingPathComponent(numberedFileName(index: index, total: images.count))
      do {
        try data.write(to: url, options: .atomic)
      } catch {
        throw ExportError.writeFailed(url)
      }
      urls.append(url)
    }
    return urls
  }
}
