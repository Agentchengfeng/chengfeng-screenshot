//
//  ImageEncoderSupport.swift
//  Rockshot
//
//  Which still-image formats ImageIO can encode on this Mac, and the shared
//  extension → type mapping for the formats Rockshot writes through ImageIO.
//

import Accelerate
import CoreGraphics
import Foundation
import ImageIO
import zlib

nonisolated enum ImageEncoderSupport {
  static let pngType = "public.png"
  static let jpegType = "public.jpeg"
  static let heicType = "public.heic"
  static let avifType = "public.avif"

  /// Default lossy quality for JPEG, HEIC and AVIF screenshots.
  static let defaultLossyQuality: CGFloat = 0.9

  /// Read once: the system encoder list does not change while the app runs.
  private static let encodableTypes: Set<String> = {
    let identifiers = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
    return Set(identifiers)
  }()

  static func canEncode(typeIdentifier: String) -> Bool {
    encodableTypes.contains(typeIdentifier)
  }

  /// HEIC encoding ships with macOS 10.13+, but stays a runtime check.
  static var canEncodeHEIC: Bool { canEncode(typeIdentifier: heicType) }

  /// AVIF encoding depends on the macOS release; older systems only decode it.
  static var canEncodeAVIF: Bool { canEncode(typeIdentifier: avifType) }

  /// ImageIO type for an extension Rockshot encodes through ImageIO. `nil` for
  /// WebP (own encoder) and for anything else.
  static func typeIdentifier(forExtension fileExtension: String) -> String? {
    switch fileExtension.lowercased() {
    case "png": pngType
    case "jpg", "jpeg": jpegType
    case "heic", "heif": heicType
    case "avif": avifType
    default: nil
    }
  }

  /// Whether this Mac can write the given extension (WebP is always available).
  static func canEncode(fileExtension: String) -> Bool {
    let ext = fileExtension.lowercased()
    if ext == "webp" { return true }
    guard let type = typeIdentifier(forExtension: ext) else { return false }
    return canEncode(typeIdentifier: type)
  }

  static func isLossy(fileExtension: String) -> Bool {
    ["jpg", "jpeg", "webp", "heic", "heif", "avif"].contains(fileExtension.lowercased())
  }

  /// JPEG is the only output format without an alpha channel.
  static func supportsAlpha(fileExtension: String) -> Bool {
    !["jpg", "jpeg"].contains(fileExtension.lowercased())
  }

  /// Whether the CGImage declares an alpha channel in its pixel format.
  static func hasAlphaChannel(_ image: CGImage) -> Bool {
    switch image.alphaInfo {
    case .none, .noneSkipFirst, .noneSkipLast:
      return false
    default:
      return true
    }
  }

  /// Inspect actual pixel alpha values; returns true if any pixel has alpha < 255.
  static func hasTransparentPixels(_ image: CGImage) -> Bool {
    guard hasAlphaChannel(image), image.width > 0, image.height > 0 else {
      return false
    }

    var alpha = [UInt8](repeating: 255, count: image.width * image.height)
    guard let context = CGContext(
      data: &alpha,
      width: image.width,
      height: image.height,
      bitsPerComponent: 8,
      bytesPerRow: image.width,
      space: CGColorSpaceCreateDeviceGray(),
      bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue
    ) else {
      return true
    }

    context.setBlendMode(.copy)
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return alpha.contains { $0 < 255 }
  }

  /// Opaque copy of `image` composited over white. Returns `image` when it has no alpha.
  static func flattenedOnWhite(_ image: CGImage) -> CGImage {
    guard hasAlphaChannel(image) else {
      return image
    }

    let colorSpace = (image.colorSpace?.model == .rgb ? image.colorSpace : nil)
      ?? CGColorSpace(name: CGColorSpace.sRGB)!
    guard let context = CGContext(
      data: nil,
      width: image.width,
      height: image.height,
      bitsPerComponent: 8,
      bytesPerRow: 0,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
    ) else {
      return image
    }

    let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(rect)
    context.draw(image, in: rect)
    return context.makeImage() ?? image
  }

  /// Convert premultiplied RGBA to straight RGBA and fill fully transparent pixels' hidden
  /// RGB channels with white (255, 255, 255, 0) instead of black (0, 0, 0, 0).
  static func straightAlphaWithWhiteHiddenRGB(_ image: CGImage) -> CGImage {
    guard hasAlphaChannel(image), image.width > 0, image.height > 0 else {
      return image
    }

    let width = image.width
    let height = image.height
    let bytesPerRow = width * 4
    let colorSpace = (image.colorSpace?.model == .rgb ? image.colorSpace : nil)
      ?? CGColorSpace(name: CGColorSpace.sRGB)!

    var buffer = Data(count: bytesPerRow * height)
    let didConvert = buffer.withUnsafeMutableBytes { raw -> Bool in
      guard let base = raw.baseAddress else { return false }
      guard let context = CGContext(
        data: base,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
      ) else {
        return false
      }
      context.setBlendMode(.copy)
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

      var vImageBuffer = vImage_Buffer(
        data: base,
        height: vImagePixelCount(height),
        width: vImagePixelCount(width),
        rowBytes: bytesPerRow
      )
      guard vImageUnpremultiplyData_RGBA8888(&vImageBuffer, &vImageBuffer, vImage_Flags(kvImageNoFlags)) == kvImageNoError else {
        return false
      }

      let pixels = base.assumingMemoryBound(to: UInt8.self)
      let byteCount = bytesPerRow * height
      var index = 0
      while index < byteCount {
        if pixels[index + 3] == 0 {
          pixels[index] = 255
          pixels[index + 1] = 255
          pixels[index + 2] = 255
        }
        index += 4
      }
      return true
    }

    guard didConvert, let provider = CGDataProvider(data: buffer as CFData) else {
      return image
    }
    return CGImage(
      width: width,
      height: height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: bytesPerRow,
      space: colorSpace,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
      provider: provider,
      decode: nil,
      shouldInterpolate: image.shouldInterpolate,
      intent: image.renderingIntent
    ) ?? image
  }

  /// Inject a standard white `bKGD` chunk before the first `IDAT` chunk of an 8-bit RGBA PNG.
  static func injectingWhiteBackgroundChunk(into pngData: Data) -> Data {
    let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
    guard pngData.count >= 33,
          pngData.starts(with: pngSignature),
          pngData[24] == 8,
          pngData[25] == 6 else {
      return pngData
    }

    var offset = 8
    while offset + 12 <= pngData.count {
      let b0 = Int(pngData[offset]) << 24
      let b1 = Int(pngData[offset + 1]) << 16
      let b2 = Int(pngData[offset + 2]) << 8
      let b3 = Int(pngData[offset + 3])
      let chunkLength = b0 | b1 | b2 | b3
      guard chunkLength >= 0, offset <= pngData.count - 12 - chunkLength else {
        break
      }

      let typeStart = offset + 4
      let typeEnd = offset + 8
      let chunkType = String(bytes: pngData[typeStart..<typeEnd], encoding: .ascii)
      if chunkType == "bKGD" {
        return pngData
      }
      if chunkType == "IDAT" {
        let payload = Data([0x62, 0x4B, 0x47, 0x44, 0x00, 0xFF, 0x00, 0xFF, 0x00, 0xFF])
        let crc = payload.withUnsafeBytes { ptr -> UInt32 in
          UInt32(zlib.crc32(0, ptr.bindMemory(to: Bytef.self).baseAddress, uInt(ptr.count)))
        }
        var bkgdChunk = Data(capacity: 18)
        var lengthBE = UInt32(6).bigEndian
        var crcBE = crc.bigEndian
        bkgdChunk.append(Data(bytes: &lengthBE, count: 4))
        bkgdChunk.append(payload)
        bkgdChunk.append(Data(bytes: &crcBE, count: 4))

        var result = pngData
        result.insert(contentsOf: bkgdChunk, at: offset)
        return result
      }

      offset += 12 + chunkLength
    }

    return pngData
  }

  /// Encode a CGImage to PNG. Transparent images use straight alpha with white hidden RGB
  /// `(255, 255, 255, 0)` plus a white `bKGD` chunk so alpha-stripping receivers flatten to white.
  static func encodePNG(_ image: CGImage, properties: CFDictionary? = nil) -> Data? {
    let hasAlpha = hasAlphaChannel(image)
    let prepared = hasAlpha ? straightAlphaWithWhiteHiddenRGB(image) : image

    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, pngType as CFString, 1, nil) else {
      return nil
    }
    CGImageDestinationAddImage(destination, prepared, properties)
    guard CGImageDestinationFinalize(destination) else {
      return nil
    }

    let rawPNG = data as Data
    return hasAlpha ? injectingWhiteBackgroundChunk(into: rawPNG) : rawPNG
  }
}
