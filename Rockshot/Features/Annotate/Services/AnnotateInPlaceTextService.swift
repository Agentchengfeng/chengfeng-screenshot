//
//  AnnotateInPlaceTextService.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Vision、CoreText、AppKit、CoreGraphics；依赖 AnnotateTextFont、AnnotateTextLayout、
 *          AnnotateVisualFontMatcher、AnnotateSampledColor、VisionImageGeometry 与 VisionOCRProfile。
 * [OUTPUT]: 提供 AnnotateInPlaceTextService、AnnotateInPlaceTextCandidate 与 AnnotateInPlaceTextError
 *           （Vision 局部 OCR、四边拉普拉斯/Coons 边缘插值无缝净版补丁合成、前景色采样与「以字比字」光学字体字重字号匹配）。
 * [POS]: 「原位改字」核心算法服务层。输出无损 .embeddedImage 净版补丁 + 可编辑 .text 标注，预览与导出共用同一套 CoreGraphics 渲染管线。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import CoreText
import Foundation
import Vision

nonisolated enum AnnotateInPlaceTextError: LocalizedError, Equatable {
  case imageUnavailable
  case noTextFound

  var errorDescription: String? {
    switch self {
    case .imageUnavailable:
      return L10n.AnnotateUI.autoRedactionImageUnavailable
    case .noTextFound:
      return L10n.SuperAnnotate.editImageTextNoText
    }
  }
}

/// Complete non-destructive payload produced by In-Place Magic Text Surgery.
struct AnnotateInPlaceTextCandidate: Sendable {
  let text: String
  /// Detected tight glyph box in annotate image space (bottom-left origin).
  let glyphBounds: CGRect
  /// Slightly expanded patch rect covering glyph anti-aliasing fringes (bottom-left origin).
  let patchBounds: CGRect
  /// Synthesized seamless edge-interpolated clean-plate patch image.
  let cleanPlateImage: NSImage
  /// PNG-encoded clean plate for lossless session persistence and undo snapshots.
  let cleanPlatePNGData: Data?
  /// Sampled foreground ink color in sRGB.
  let foregroundColor: AnnotateSampledColor
  /// Matched PostScript font name resolved optically via AnnotateVisualFontMatcher (with text-heuristic fallback).
  let matchedFontName: String
  /// Matched point size calibrated via CoreText optical glyph bounds.
  let matchedFontSize: CGFloat
  /// Target `AnnotationItem.bounds` for the editable `.text` annotation.
  let textAnnotationBounds: CGRect
}

nonisolated enum AnnotateInPlaceTextService {
  struct RecognizedLine: Equatable, Sendable {
    let text: String
    /// Bounds in annotate space (bottom-left origin).
    let bounds: CGRect
    let confidence: Float
  }

  private struct RGBPixel {
    var r: CGFloat
    var g: CGFloat
    var b: CGFloat

    func distance(to other: RGBPixel) -> CGFloat {
      let dr = r - other.r
      let dg = g - other.g
      let db = b - other.b
      return sqrt((dr * dr + dg * dg + db * db) / 3)
    }

    var sampledColor: AnnotateSampledColor {
      AnnotateSampledColor(
        red: min(max(r, 0), 1),
        green: min(max(g, 0), 1),
        blue: min(max(b, 0), 1)
      )
    }
  }

  // MARK: - Async Vision OCR + Clean-Plate Synthesis

  static func performSurgery(
    in image: NSImage,
    targetRegion: CGRect? = nil,
    hitPoint: CGPoint? = nil,
    preferredLanguageIdentifier: String? = nil
  ) async throws -> AnnotateInPlaceTextCandidate {
    guard let cgImage = AnnotateExporter.bestCGImage(from: image) else {
      throw AnnotateInPlaceTextError.imageUnavailable
    }
    let imageSize = image.size.width > 0 && image.size.height > 0
      ? image.size
      : CGSize(width: cgImage.width, height: cgImage.height)
    let imageBounds = CGRect(origin: .zero, size: imageSize)

    let searchRegion: CGRect?
    if let targetRegion, targetRegion.width >= 4, targetRegion.height >= 4 {
      searchRegion = targetRegion.standardized
        .insetBy(dx: -8, dy: -6)
        .intersection(imageBounds)
    } else if let hitPoint, imageBounds.contains(hitPoint) {
      let localWindow = CGRect(
        x: hitPoint.x - 220,
        y: hitPoint.y - 64,
        width: 440,
        height: 128
      ).intersection(imageBounds)
      searchRegion = localWindow.width >= 16 && localWindow.height >= 12 ? localWindow : nil
    } else {
      searchRegion = nil
    }

    var lines = try await recognizeLines(
      in: cgImage,
      imageSize: imageSize,
      region: searchRegion,
      preferredLanguageIdentifier: preferredLanguageIdentifier
    )

    // Fallback to full-image scan if a tight hit-point window missed a very wide headline.
    if lines.isEmpty, searchRegion != nil, targetRegion == nil {
      lines = try await recognizeLines(
        in: cgImage,
        imageSize: imageSize,
        region: nil,
        preferredLanguageIdentifier: preferredLanguageIdentifier
      )
    }

    guard let chosen = selectTargetLine(from: lines, targetRegion: targetRegion, hitPoint: hitPoint),
          let candidate = buildCandidate(
            from: chosen.text,
            glyphBounds: chosen.bounds,
            in: cgImage,
            imageSize: imageSize
          ) else {
      throw AnnotateInPlaceTextError.noTextFound
    }

    return candidate
  }

  /// Deterministic synchronous builder from a known text + glyph box. Used by `performSurgery`
  /// and directly testable on synthetic gradient/UI bitmaps.
  static func buildCandidate(
    from rawText: String,
    glyphBounds: CGRect,
    in cgImage: CGImage,
    imageSize: CGSize
  ) -> AnnotateInPlaceTextCandidate? {
    let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty,
          imageSize.width > 0,
          imageSize.height > 0 else { return nil }

    let imageBounds = CGRect(origin: .zero, size: imageSize)
    let clampedGlyph = glyphBounds.standardized.intersection(imageBounds)
    guard !clampedGlyph.isNull, clampedGlyph.width >= 3, clampedGlyph.height >= 4 else {
      return nil
    }

    let padX = min(max(3, clampedGlyph.height * 0.18), 12)
    let padY = min(max(2.5, clampedGlyph.height * 0.16), 10)
    let patchBounds = clampedGlyph
      .insetBy(dx: -padX, dy: -padY)
      .intersection(imageBounds)
      .standardized
    guard !patchBounds.isNull, patchBounds.width >= 4, patchBounds.height >= 4 else {
      return nil
    }

    guard let synthesis = synthesizeCleanPlate(
      cgImage: cgImage,
      imageSize: imageSize,
      glyphBounds: clampedGlyph,
      patchBounds: patchBounds
    ) else {
      return nil
    }

    let fontName = AnnotateVisualFontMatcher.matchFont(
      for: text,
      glyphBounds: clampedGlyph,
      in: cgImage,
      imageSize: imageSize,
      cleanPlateCGImage: synthesis.cgImage,
      patchBounds: synthesis.alignedPatchBounds
    )?.postScriptName ?? matchFontName(for: text)
    let typography = matchFontSizeAndBounds(
      for: text,
      fontName: fontName,
      glyphBounds: clampedGlyph,
      imageBounds: imageBounds
    )

    return AnnotateInPlaceTextCandidate(
      text: text,
      glyphBounds: clampedGlyph,
      patchBounds: synthesis.alignedPatchBounds,
      cleanPlateImage: synthesis.image,
      cleanPlatePNGData: synthesis.pngData,
      foregroundColor: synthesis.foregroundColor,
      matchedFontName: fontName,
      matchedFontSize: typography.fontSize,
      textAnnotationBounds: typography.bounds
    )
  }

  // MARK: - Vision Recognition & Line Selection

  static func recognizeLines(
    in cgImage: CGImage,
    imageSize: CGSize,
    region: CGRect?,
    preferredLanguageIdentifier: String?
  ) async throws -> [RecognizedLine] {
    let cropInfo = region.flatMap { AnnotateAutoTranslateLayout.regionCrop(of: cgImage, imageSize: imageSize, region: $0) }
    if region != nil, cropInfo == nil {
      return []
    }

    let targetImage = cropInfo?.image ?? cgImage
    let mapSize = cropInfo?.size ?? imageSize
    let mapOrigin = cropInfo?.origin ?? .zero

    let (languages, autoDetect): ([String], Bool) = await MainActor.run {
      let profile = VisionOCRProfile.resolve(
        for: OCRRequest(image: targetImage, preferredLanguageIdentifier: preferredLanguageIdentifier)
      )
      let resolvedLanguages = profile.recognitionLanguages.isEmpty
        ? ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]
        : profile.recognitionLanguages
      return (resolvedLanguages, profile.automaticallyDetectsLanguage)
    }

    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let request = VNRecognizeTextRequest { req, error in
          if let error {
            continuation.resume(throwing: error)
            return
          }
          let observations = (req.results as? [VNRecognizedTextObservation]) ?? []
          let recognized: [RecognizedLine] = observations.compactMap { obs in
            guard let top = obs.topCandidates(1).first else { return nil }
            let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }
            let rect = VisionImageGeometry.annotateRect(fromVisionBoundingBox: obs.boundingBox, imageSize: mapSize)
              .offsetBy(dx: mapOrigin.x, dy: mapOrigin.y)
            guard rect.width >= 3, rect.height >= 4 else { return nil }
            return RecognizedLine(text: trimmed, bounds: rect, confidence: obs.confidence)
          }
          continuation.resume(returning: recognized)
        }
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.008
        request.recognitionLanguages = languages
        if #available(macOS 13.0, *) {
          request.automaticallyDetectsLanguage = autoDetect
        }

        do {
          try VNImageRequestHandler(cgImage: targetImage, options: [:]).perform([request])
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }

  static func selectTargetLine(
    from lines: [RecognizedLine],
    targetRegion: CGRect?,
    hitPoint: CGPoint?
  ) -> RecognizedLine? {
    guard !lines.isEmpty else { return nil }

    if let targetRegion, targetRegion.width >= 4, targetRegion.height >= 4 {
      let standardizedTarget = targetRegion.standardized
      let overlapping = lines.filter { line in
        let intersection = line.bounds.intersection(standardizedTarget)
        guard !intersection.isNull else { return false }
        let lineArea = max(line.bounds.width * line.bounds.height, 1)
        return (intersection.width * intersection.height) / lineArea >= 0.25
          || standardizedTarget.contains(CGPoint(x: line.bounds.midX, y: line.bounds.midY))
      }
      if !overlapping.isEmpty {
        return mergeLinesInReadingOrder(overlapping)
      }
    }

    if let hitPoint {
      if let directHit = lines
        .filter({ $0.bounds.insetBy(dx: -6, dy: -6).contains(hitPoint) })
        .min(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }) {
        return directHit
      }
      let nearest = lines.min { lhs, rhs in
        distance(from: hitPoint, to: lhs.bounds) < distance(from: hitPoint, to: rhs.bounds)
      }
      if let nearest, distance(from: hitPoint, to: nearest.bounds) <= 28 {
        return nearest
      }
      return nil
    }

    // Default: topmost prominent line (in bottom-left annotate space, higher maxY is higher on screen).
    return lines.sorted {
      if abs($0.bounds.maxY - $1.bounds.maxY) > 4 {
        return $0.bounds.maxY > $1.bounds.maxY
      }
      return $0.bounds.minX < $1.bounds.minX
    }.first
  }

  private static func mergeLinesInReadingOrder(_ lines: [RecognizedLine]) -> RecognizedLine? {
    guard let first = lines.first else { return nil }
    if lines.count == 1 { return first }

    // Sort top-to-bottom (higher midY first in bottom-left coords), then left-to-right.
    let sorted = lines.sorted { lhs, rhs in
      let rowTolerance = max(lhs.bounds.height, rhs.bounds.height) * 0.6
      if abs(lhs.bounds.midY - rhs.bounds.midY) <= rowTolerance {
        return lhs.bounds.minX < rhs.bounds.minX
      }
      return lhs.bounds.midY > rhs.bounds.midY
    }

    var rows: [[RecognizedLine]] = []
    for line in sorted {
      if let lastRow = rows.last,
         let anchor = lastRow.first,
         abs(line.bounds.midY - anchor.bounds.midY) <= max(line.bounds.height, anchor.bounds.height) * 0.6 {
        rows[rows.count - 1].append(line)
      } else {
        rows.append([line])
      }
    }

    let mergedText = rows.map { row in
      row.sorted { $0.bounds.minX < $1.bounds.minX }
        .map(\.text)
        .joined(separator: " ")
    }.joined(separator: "\n")

    let unionBounds = sorted.reduce(CGRect.null) { $0.union($1.bounds) }.standardized
    let minConfidence = sorted.map(\.confidence).min() ?? 1
    return RecognizedLine(text: mergedText, bounds: unionBounds, confidence: minConfidence)
  }

  private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
    let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
    let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
    return hypot(dx, dy)
  }

  // MARK: - Seamless Edge-Interpolated Clean Plate + Ink Color Sampling

  private struct CleanPlateSynthesis {
    let image: NSImage
    let cgImage: CGImage
    let pngData: Data?
    let alignedPatchBounds: CGRect
    let foregroundColor: AnnotateSampledColor
  }

  private static func synthesizeCleanPlate(
    cgImage: CGImage,
    imageSize: CGSize,
    glyphBounds: CGRect,
    patchBounds: CGRect
  ) -> CleanPlateSynthesis? {
    let scaleX = CGFloat(cgImage.width) / imageSize.width
    let scaleY = CGFloat(cgImage.height) / imageSize.height
    guard scaleX > 0, scaleY > 0 else { return nil }

    let imagePixelBounds = CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height))
    let patchPixelRect = CGRect(
      x: floor(patchBounds.minX * scaleX),
      y: floor((imageSize.height - patchBounds.maxY) * scaleY),
      width: max(2, ceil(patchBounds.width * scaleX)),
      height: max(2, ceil(patchBounds.height * scaleY))
    ).intersection(imagePixelBounds).integral

    guard !patchPixelRect.isNull, patchPixelRect.width >= 2, patchPixelRect.height >= 2 else {
      return nil
    }

    let alignedPatchBounds = CGRect(
      x: patchPixelRect.minX / scaleX,
      y: imageSize.height - patchPixelRect.maxY / scaleY,
      width: patchPixelRect.width / scaleX,
      height: patchPixelRect.height / scaleY
    )

    let ringPx = max(2, min(6, Int(ceil(max(scaleX, scaleY) * 3))))
    let samplePixelRect = patchPixelRect
      .insetBy(dx: -CGFloat(ringPx), dy: -CGFloat(ringPx))
      .intersection(imagePixelBounds)
      .integral
    guard let sampleCrop = cgImage.cropping(to: samplePixelRect) else { return nil }

    let sampleW = Int(samplePixelRect.width)
    let sampleH = Int(samplePixelRect.height)
    var srcBytes = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    let readOK = srcBytes.withUnsafeMutableBytes { ptr -> Bool in
      guard let ctx = CGContext(
        data: ptr.baseAddress,
        width: sampleW,
        height: sampleH,
        bitsPerComponent: 8,
        bytesPerRow: sampleW * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      ctx.interpolationQuality = .none
      ctx.draw(sampleCrop, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))
      return true
    }
    guard readOK else { return nil }

    func readSamplePixel(sx: Int, sy: Int) -> RGBPixel {
      let cx = min(max(sx, 0), sampleW - 1)
      let cy = min(max(sy, 0), sampleH - 1)
      let idx = (cy * sampleW + cx) * 4
      return RGBPixel(
        r: CGFloat(srcBytes[idx]) / 255,
        g: CGFloat(srcBytes[idx + 1]) / 255,
        b: CGFloat(srcBytes[idx + 2]) / 255
      )
    }

    let patchOffsetX = Int(patchPixelRect.minX - samplePixelRect.minX)
    let patchOffsetY = Int(patchPixelRect.minY - samplePixelRect.minY)
    let patchW = Int(patchPixelRect.width)
    let patchH = Int(patchPixelRect.height)

    // Extract clean boundary strips right outside each of the 4 edges of the patch.
    var topEdge = [RGBPixel](repeating: RGBPixel(r: 1, g: 1, b: 1), count: patchW)
    var bottomEdge = [RGBPixel](repeating: RGBPixel(r: 1, g: 1, b: 1), count: patchW)
    var leftEdge = [RGBPixel](repeating: RGBPixel(r: 1, g: 1, b: 1), count: patchH)
    var rightEdge = [RGBPixel](repeating: RGBPixel(r: 1, g: 1, b: 1), count: patchH)

    for x in 0 ..< patchW {
      let sx = patchOffsetX + x
      topEdge[x] = medianRingPixel(
        samples: (1 ... max(1, patchOffsetY)).map { readSamplePixel(sx: sx, sy: patchOffsetY - $0) },
        fallback: readSamplePixel(sx: sx, sy: patchOffsetY)
      )
      let bottomAvail = sampleH - (patchOffsetY + patchH)
      bottomEdge[x] = medianRingPixel(
        samples: (0 ..< max(1, bottomAvail)).map { readSamplePixel(sx: sx, sy: patchOffsetY + patchH + $0) },
        fallback: readSamplePixel(sx: sx, sy: patchOffsetY + patchH - 1)
      )
    }
    for y in 0 ..< patchH {
      let sy = patchOffsetY + y
      leftEdge[y] = medianRingPixel(
        samples: (1 ... max(1, patchOffsetX)).map { readSamplePixel(sx: patchOffsetX - $0, sy: sy) },
        fallback: readSamplePixel(sx: patchOffsetX, sy: sy)
      )
      let rightAvail = sampleW - (patchOffsetX + patchW)
      rightEdge[y] = medianRingPixel(
        samples: (0 ..< max(1, rightAvail)).map { readSamplePixel(sx: patchOffsetX + patchW + $0, sy: sy) },
        fallback: readSamplePixel(sx: patchOffsetX + patchW - 1, sy: sy)
      )
    }

    // Smooth 1D outliers along each boundary (e.g. an adjacent border line or stray punctuation).
    topEdge = despikeBoundary(topEdge)
    bottomEdge = despikeBoundary(bottomEdge)
    leftEdge = despikeBoundary(leftEdge)
    rightEdge = despikeBoundary(rightEdge)

    let cTL = RGBPixel(r: (topEdge[0].r + leftEdge[0].r) * 0.5, g: (topEdge[0].g + leftEdge[0].g) * 0.5, b: (topEdge[0].b + leftEdge[0].b) * 0.5)
    let cTR = RGBPixel(r: (topEdge[patchW - 1].r + rightEdge[0].r) * 0.5, g: (topEdge[patchW - 1].g + rightEdge[0].g) * 0.5, b: (topEdge[patchW - 1].b + rightEdge[0].b) * 0.5)
    let cBL = RGBPixel(r: (bottomEdge[0].r + leftEdge[patchH - 1].r) * 0.5, g: (bottomEdge[0].g + leftEdge[patchH - 1].g) * 0.5, b: (bottomEdge[0].b + leftEdge[patchH - 1].b) * 0.5)
    let cBR = RGBPixel(r: (bottomEdge[patchW - 1].r + rightEdge[patchH - 1].r) * 0.5, g: (bottomEdge[patchW - 1].g + rightEdge[patchH - 1].g) * 0.5, b: (bottomEdge[patchW - 1].b + rightEdge[patchH - 1].b) * 0.5)

    // Glyph box in patch-local pixel coordinates for foreground ink extraction.
    let glyphPixelRect = CGRect(
      x: floor(glyphBounds.minX * scaleX) - patchPixelRect.minX,
      y: floor((imageSize.height - glyphBounds.maxY) * scaleY) - patchPixelRect.minY,
      width: ceil(glyphBounds.width * scaleX),
      height: ceil(glyphBounds.height * scaleY)
    )

    var outBytes = [UInt8](repeating: 0, count: patchW * patchH * 4)
    var inkCandidates: [(pixel: RGBPixel, contrast: CGFloat)] = []
    inkCandidates.reserveCapacity(max(32, (patchW * patchH) / 4))
    var bgAccumulatorR: CGFloat = 0
    var bgAccumulatorG: CGFloat = 0
    var bgAccumulatorB: CGFloat = 0

    let featherMarginPx = min(2.0, CGFloat(min(patchW, patchH)) * 0.15)
    let touchesLeft = patchOffsetX == 0
    let touchesRight = (patchOffsetX + patchW) >= sampleW
    let touchesTop = patchOffsetY == 0
    let touchesBottom = (patchOffsetY + patchH) >= sampleH

    for y in 0 ..< patchH {
      let v = patchH > 1 ? CGFloat(y) / CGFloat(patchH - 1) : 0.5
      let leftP = leftEdge[y]
      let rightP = rightEdge[y]

      for x in 0 ..< patchW {
        let u = patchW > 1 ? CGFloat(x) / CGFloat(patchW - 1) : 0.5
        let topP = topEdge[x]
        let botP = bottomEdge[x]

        // Coons bilinear patch blended with inverse-distance harmonic weights for seamless C0 edges.
        let coonsR = (1 - v) * topP.r + v * botP.r + (1 - u) * leftP.r + u * rightP.r
          - ((1 - u) * (1 - v) * cTL.r + u * (1 - v) * cTR.r + (1 - u) * v * cBL.r + u * v * cBR.r)
        let coonsG = (1 - v) * topP.g + v * botP.g + (1 - u) * leftP.g + u * rightP.g
          - ((1 - u) * (1 - v) * cTL.g + u * (1 - v) * cTR.g + (1 - u) * v * cBL.g + u * v * cBR.g)
        let coonsB = (1 - v) * topP.b + v * botP.b + (1 - u) * leftP.b + u * rightP.b
          - ((1 - u) * (1 - v) * cTL.b + u * (1 - v) * cTR.b + (1 - u) * v * cBL.b + u * v * cBR.b)

        let eps: CGFloat = 0.015
        let wT = 1 / (v + eps)
        let wB = 1 / (1 - v + eps)
        let wL = 1 / (u + eps)
        let wR = 1 / (1 - u + eps)
        let wSum = wT + wB + wL + wR
        let harmR = (wT * topP.r + wB * botP.r + wL * leftP.r + wR * rightP.r) / wSum
        let harmG = (wT * topP.g + wB * botP.g + wL * leftP.g + wR * rightP.g) / wSum
        let harmB = (wT * topP.b + wB * botP.b + wL * leftP.b + wR * rightP.b) / wSum

        let bg = RGBPixel(
          r: min(max(coonsR * 0.65 + harmR * 0.35, 0), 1),
          g: min(max(coonsG * 0.65 + harmG * 0.35, 0), 1),
          b: min(max(coonsB * 0.65 + harmB * 0.35, 0), 1)
        )
        bgAccumulatorR += bg.r
        bgAccumulatorG += bg.g
        bgAccumulatorB += bg.b

        // Compare original pixel against reconstructed local plate to isolate glyph ink!
        if CGFloat(x) >= glyphPixelRect.minX, CGFloat(x) <= glyphPixelRect.maxX,
           CGFloat(y) >= glyphPixelRect.minY, CGFloat(y) <= glyphPixelRect.maxY {
          let original = readSamplePixel(sx: patchOffsetX + x, sy: patchOffsetY + y)
          let contrast = original.distance(to: bg)
          if contrast > 0.14 {
            inkCandidates.append((original, contrast))
          }
        }

        // Feather outer 1.5px skirt only on interior edges (never over glyph core).
        var alpha: CGFloat = 1.0
        if featherMarginPx >= 1.0 {
          var edgeDist: CGFloat = .greatestFiniteMagnitude
          if !touchesLeft { edgeDist = min(edgeDist, CGFloat(x) + 0.5) }
          if !touchesRight { edgeDist = min(edgeDist, CGFloat(patchW - 1 - x) + 0.5) }
          if !touchesTop { edgeDist = min(edgeDist, CGFloat(y) + 0.5) }
          if !touchesBottom { edgeDist = min(edgeDist, CGFloat(patchH - 1 - y) + 0.5) }
          if edgeDist < featherMarginPx {
            let t = min(max(edgeDist / featherMarginPx, 0), 1)
            alpha = t * t * (3 - 2 * t)
          }
        }

        let outIdx = (y * patchW + x) * 4
        // Premultiplied RGBA bytes.
        outBytes[outIdx] = UInt8((bg.r * alpha * 255).rounded())
        outBytes[outIdx + 1] = UInt8((bg.g * alpha * 255).rounded())
        outBytes[outIdx + 2] = UInt8((bg.b * alpha * 255).rounded())
        outBytes[outIdx + 3] = UInt8((alpha * 255).rounded())
      }
    }

    let totalCount = CGFloat(max(patchW * patchH, 1))
    let meanBackground = AnnotateSampledColor(
      red: bgAccumulatorR / totalCount,
      green: bgAccumulatorG / totalCount,
      blue: bgAccumulatorB / totalCount
    )
    let foregroundColor = resolveForegroundColor(from: inkCandidates, against: meanBackground)

    guard let patchCGImage = outBytes.withUnsafeMutableBytes({ ptr -> CGImage? in
      guard let ctx = CGContext(
        data: ptr.baseAddress,
        width: patchW,
        height: patchH,
        bitsPerComponent: 8,
        bytesPerRow: patchW * 4,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return nil }
      return ctx.makeImage()
    }) else {
      return nil
    }

    let rep = NSBitmapImageRep(cgImage: patchCGImage)
    rep.size = alignedPatchBounds.size
    let nsImage = NSImage(size: alignedPatchBounds.size)
    nsImage.addRepresentation(rep)
    let pngData = rep.representation(using: .png, properties: [:])

    return CleanPlateSynthesis(
      image: nsImage,
      cgImage: patchCGImage,
      pngData: pngData,
      alignedPatchBounds: alignedPatchBounds,
      foregroundColor: foregroundColor
    )
  }

  private static func medianRingPixel(samples: [RGBPixel], fallback: RGBPixel) -> RGBPixel {
    guard !samples.isEmpty else { return fallback }
    return RGBPixel(
      r: median(samples.map(\.r)),
      g: median(samples.map(\.g)),
      b: median(samples.map(\.b))
    )
  }

  private static func despikeBoundary(_ edge: [RGBPixel]) -> [RGBPixel] {
    guard edge.count >= 5 else { return edge }
    let globalMedian = RGBPixel(
      r: median(edge.map(\.r)),
      g: median(edge.map(\.g)),
      b: median(edge.map(\.b))
    )
    var cleaned = edge
    for i in edge.indices {
      let lo = max(0, i - 3)
      let hi = min(edge.count - 1, i + 3)
      let window = Array(edge[lo ... hi])
      let localMed = RGBPixel(
        r: median(window.map(\.r)),
        g: median(window.map(\.g)),
        b: median(window.map(\.b))
      )
      if edge[i].distance(to: localMed) > 0.16 {
        cleaned[i] = localMed.distance(to: globalMedian) < 0.35 ? localMed : globalMedian
      }
    }
    return cleaned
  }

  private static func resolveForegroundColor(
    from inkCandidates: [(pixel: RGBPixel, contrast: CGFloat)],
    against background: AnnotateSampledColor
  ) -> AnnotateSampledColor {
    guard !inkCandidates.isEmpty else {
      return background.luminance > 0.45 ? .black : .white
    }
    let sorted = inkCandidates.sorted { $0.contrast > $1.contrast }
    let topSlice = sorted.prefix(max(1, sorted.count * 3 / 10))
    var color = AnnotateSampledColor(
      red: median(topSlice.map(\.pixel.r)),
      green: median(topSlice.map(\.pixel.g)),
      blue: median(topSlice.map(\.pixel.b))
    )
    if color.contrastRatio(with: background) < 2.6 {
      color = AnnotateSampledColor.black.contrastRatio(with: background)
        >= AnnotateSampledColor.white.contrastRatio(with: background) ? .black : .white
    }
    return color
  }

  // MARK: - Bundled Font & Optical Height Calibration

  static func matchFontName(for text: String) -> String {
    AnnotateTextFont.registerBundledFonts()

    if looksLikeCodeOrMonospace(text) {
      return "JetBrainsMono-Medium"
    }
    if containsCJK(text) {
      // Literary / quote-styled CJK uses LXGW WenKai; crisp UI/heading CJK uses Noto Sans SC.
      if looksLikeEditorialProseCJK(text) {
        return "LXGWWenKaiLite-Medium"
      }
      return "NotoSansSC-Bold"
    }
    return AnnotateTextFont.systemFontName
  }

  static func looksLikeCodeOrMonospace(_ text: String) -> Bool {
    let codeTokens = [
      "->", "=>", "::", "==", "!=", "<=", ">=", "&&", "||",
      "func ", "let ", "var ", "const ", "import ", "return ",
      "0x", "sk-", "ghp_", "AKIA", "http://", "https://", "git ",
      "npm ", "xcodebuild", "--", "{", "}", "</",
    ]
    if codeTokens.contains(where: { text.contains($0) }) {
      return true
    }
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.contains("_"), !containsCJK(trimmed), !trimmed.contains(" ") {
      return true
    }
    return false
  }

  private static func containsCJK(_ text: String) -> Bool {
    text.unicodeScalars.contains { scalar in
      switch scalar.value {
      case 0x3400 ... 0x4DBF, 0x4E00 ... 0x9FFF, 0xF900 ... 0xFAFF, 0x3040 ... 0x30FF, 0xAC00 ... 0xD7AF:
        return true
      default:
        return false
      }
    }
  }

  private static func looksLikeEditorialProseCJK(_ text: String) -> Bool {
    let editorialMarkers: [Character] = ["《", "》", "「", "」", "『", "』", "——", "；", "诗词"].flatMap { Array($0) }
    return text.contains(where: { editorialMarkers.contains($0) }) && text.count >= 10
  }

  private static func matchFontSizeAndBounds(
    for text: String,
    fontName: String,
    glyphBounds: CGRect,
    imageBounds: CGRect
  ) -> (fontSize: CGFloat, bounds: CGRect) {
    let lines = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
    let lineCount = max(lines.count, 1)
    let singleLineTargetHeight = glyphBounds.height / CGFloat(lineCount)

    let refSize: CGFloat = 24
    let refFont = AnnotateTextLayout.font(size: refSize, fontName: fontName)
    let sampleLine = lines.first ?? text
    let opticalRatio = opticalGlyphHeightRatio(for: sampleLine, font: refFont)
    let rawFontSize = singleLineTargetHeight / max(opticalRatio, 0.55)
    let matchedFontSize = AnnotateTextLayout.clampedFontSize(rawFontSize.rounded())

    let finalFont = AnnotateTextLayout.font(size: matchedFontSize, fontName: fontName)
    let naturalBounds = AnnotateTextLayout.bounds(
      text: text,
      font: finalFont,
      origin: .zero,
      constrainedWidth: lineCount > 1 ? max(glyphBounds.width + 16, AnnotateTextLayout.minWidth) : nil,
      presentation: .plain
    )
    let finalWidth = max(naturalBounds.width, glyphBounds.width + AnnotateTextLayout.horizontalPadding * 2)
    let finalHeight = max(naturalBounds.height, glyphBounds.height + AnnotateTextLayout.verticalPadding * 2)

    var placedOrigin = CGPoint(
      x: glyphBounds.minX - AnnotateTextLayout.horizontalPadding,
      y: glyphBounds.midY - finalHeight / 2
    )
    placedOrigin.x = min(max(placedOrigin.x, imageBounds.minX), max(imageBounds.minX, imageBounds.maxX - finalWidth))
    placedOrigin.y = min(max(placedOrigin.y, imageBounds.minY), max(imageBounds.minY, imageBounds.maxY - finalHeight))

    return (
      matchedFontSize,
      CGRect(origin: placedOrigin, size: CGSize(width: finalWidth, height: finalHeight))
    )
  }

  private static func opticalGlyphHeightRatio(for sample: String, font: NSFont) -> CGFloat {
    let ctFont = font as CTFont
    let attr = NSAttributedString(string: sample, attributes: [.font: ctFont])
    let line = CTLineCreateWithAttributedString(attr)
    let optical = CTLineGetImageBounds(line, nil)
    if optical.height > 2, font.pointSize > 0 {
      return min(max(optical.height / font.pointSize, 0.55), 1.05)
    }
    return containsCJK(sample) ? 0.88 : 0.76
  }

  private static func median(_ values: [CGFloat]) -> CGFloat {
    guard !values.isEmpty else { return 0 }
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }
}
