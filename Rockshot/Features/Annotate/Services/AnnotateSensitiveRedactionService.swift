//
//  AnnotateSensitiveRedactionService.swift
//  Rockshot
//
//  [INPUT]: 依赖 Vision、AppKit、Services/AnnotateSensitiveDataDetector.swift 与 VisionImageGeometry。
//  [OUTPUT]: 提供 AnnotateSensitiveRedactionService、AnnotateVisualRedactionTarget、
//            AnnotateSensitiveRedactionRegion 与 AnnotateSensitiveRedactionResult。
//  [POS]: 标注隐私脱敏服务层。负责本机 Vision OCR / 人脸人物检测与敏感区域几何映射，不上传任何像素。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import CoreGraphics
import Foundation
import Vision

/// What the Vision-based (non-text) auto-redaction looks for.
enum AnnotateVisualRedactionTarget: String, CaseIterable, Sendable {
  case faces
  case people

  var regionKind: AnnotateSensitiveDataKind {
    switch self {
    case .faces: return .face
    case .people: return .person
    }
  }
}

struct AnnotateSensitiveRedactionRegion: Equatable, Sendable {
  let kind: AnnotateSensitiveDataKind
  let bounds: CGRect
  let confidence: Float
}

struct AnnotateSensitiveRedactionResult: Equatable, Sendable {
  let regions: [AnnotateSensitiveRedactionRegion]

  var count: Int {
    regions.count
  }
}

struct AnnotateSensitiveOCRLine: Equatable, Sendable {
  let text: String
  let bounds: CGRect
  let confidence: Float
}

enum AnnotateSensitiveRedactionError: LocalizedError {
  case imageUnavailable
  case textRecognitionFailed
  case visualDetectionFailed

  var errorDescription: String? {
    switch self {
    case .imageUnavailable:
      return "Unable to load image data for sensitive-data detection."
    case .textRecognitionFailed:
      return "Unable to recognize text for sensitive-data detection."
    case .visualDetectionFailed:
      return "Unable to detect faces or people in this image."
    }
  }
}

final class AnnotateSensitiveRedactionService {
  static let shared = AnnotateSensitiveRedactionService()

  private static let fullLineMatchCoverageThreshold: CGFloat = 0.6

  private let detector: AnnotateSensitiveDataDetector

  init(detector: AnnotateSensitiveDataDetector = AnnotateSensitiveDataDetector()) {
    self.detector = detector
  }

  /// Returns regions in annotate image space (bottom-left origin), ready to be
  /// inserted as `AnnotationItem.bounds`.
  /// - Parameter preferredLanguageIdentifier: the user's OCR language, so Vision
  ///   reads e.g. Vietnamese diacritics or CJK the same way Capture Text does.
  func detectRegions(
    in image: NSImage,
    preferredLanguageIdentifier: String? = nil,
    policy: AnnotateRedactionPolicy = .load()
  ) async throws -> AnnotateSensitiveRedactionResult {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      throw AnnotateSensitiveRedactionError.imageUnavailable
    }

    let imageSize = image.size.width > 0 && image.size.height > 0
      ? image.size
      : CGSize(width: cgImage.width, height: cgImage.height)
    let detector = detector
    let languageProfile = VisionOCRProfile.resolve(
      for: OCRRequest(image: cgImage, preferredLanguageIdentifier: preferredLanguageIdentifier)
    )
    let recognitionLanguages = languageProfile.recognitionLanguages
    let automaticallyDetectsLanguage = languageProfile.automaticallyDetectsLanguage

    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let request = VNRecognizeTextRequest { request, error in
          if let error {
            continuation.resume(throwing: error)
            return
          }

          guard let observations = request.results as? [VNRecognizedTextObservation] else {
            continuation.resume(throwing: AnnotateSensitiveRedactionError.textRecognitionFailed)
            return
          }

          // Analysis runs in top-left space (its "below"/row heuristics read
          // downward); the canvas is bottom-left, so flip once at the boundary.
          let regions = Self.annotateRegions(
            fromTopLeftRegions: Self.extractRegions(
              from: observations,
              imageSize: imageSize,
              detector: detector,
              policy: policy
            ),
            imageSize: imageSize
          )
          continuation.resume(returning: AnnotateSensitiveRedactionResult(regions: regions))
        }

        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.minimumTextHeight = 0.01
        if !recognitionLanguages.isEmpty {
          request.recognitionLanguages = recognitionLanguages
        }
        if #available(macOS 13.0, *) {
          request.automaticallyDetectsLanguage = automaticallyDetectsLanguage
        }

        do {
          try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }

  /// Detects faces or people with on-device Vision and returns padded regions in
  /// annotate image space (bottom-left origin). No image data leaves the device.
  func detectVisualRegions(
    in image: NSImage,
    target: AnnotateVisualRedactionTarget
  ) async throws -> AnnotateSensitiveRedactionResult {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      throw AnnotateSensitiveRedactionError.imageUnavailable
    }

    let imageSize = image.size.width > 0 && image.size.height > 0
      ? image.size
      : CGSize(width: cgImage.width, height: cgImage.height)

    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let request: VNImageBasedRequest
        switch target {
        case .faces:
          request = VNDetectFaceRectanglesRequest()
        case .people:
          let humanRequest = VNDetectHumanRectanglesRequest()
          // macOS 12+: full-body boxes. Earlier systems only report upper bodies.
          if #available(macOS 12.0, *) {
            humanRequest.upperBodyOnly = false
          }
          request = humanRequest
        }

        do {
          try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
          continuation.resume(throwing: error)
          return
        }

        guard let observations = request.results as? [VNDetectedObjectObservation] else {
          continuation.resume(throwing: AnnotateSensitiveRedactionError.visualDetectionFailed)
          return
        }

        let regions = Self.visualRegions(
          fromVisionBoundingBoxes: observations.map { ($0.boundingBox, $0.confidence) },
          target: target,
          imageSize: imageSize
        )
        continuation.resume(returning: AnnotateSensitiveRedactionResult(regions: regions))
      }
    }
  }

  /// Normalized Vision boxes → padded, clamped annotate-space regions (bottom-left origin),
  /// ordered top-to-bottom then left-to-right. Faces get extra room above the box because
  /// Vision's face rectangle stops at the brow line and leaves out forehead and hair.
  static func visualRegions(
    fromVisionBoundingBoxes boxes: [(boundingBox: CGRect, confidence: Float)],
    target: AnnotateVisualRedactionTarget,
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    guard imageSize.width > 0, imageSize.height > 0 else { return [] }
    let imageBounds = CGRect(origin: .zero, size: imageSize)

    return boxes
      .compactMap { box -> AnnotateSensitiveRedactionRegion? in
        let rect = VisionImageGeometry.annotateRect(fromVisionBoundingBox: box.boundingBox, imageSize: imageSize)
        guard rect.width >= 2, rect.height >= 2 else { return nil }

        let padded: CGRect
        switch target {
        case .faces:
          let horizontal = rect.width * 0.2
          let above = rect.height * 0.45
          let below = rect.height * 0.15
          // Annotate space is bottom-left: "above" grows maxY.
          padded = CGRect(
            x: rect.minX - horizontal,
            y: rect.minY - below,
            width: rect.width + horizontal * 2,
            height: rect.height + above + below
          )
        case .people:
          padded = rect.insetBy(dx: -max(4, rect.width * 0.06), dy: -max(4, rect.height * 0.04))
        }

        let clamped = padded.standardized.intersection(imageBounds).standardized
        guard !clamped.isNull, clamped.width >= 2, clamped.height >= 2 else { return nil }
        return AnnotateSensitiveRedactionRegion(kind: target.regionKind, bounds: clamped, confidence: box.confidence)
      }
      .sorted {
        if abs($0.bounds.maxY - $1.bounds.maxY) > 0.5 {
          return $0.bounds.maxY > $1.bounds.maxY
        }
        return $0.bounds.minX < $1.bounds.minX
      }
  }

  /// Top-left image rect (y grows downward), used for the internal analysis only.
  /// Convert with `annotateRegions(fromTopLeftRegions:imageSize:)` before inserting.
  static func imageRect(fromVisionBoundingBox boundingBox: CGRect, imageSize: CGSize) -> CGRect {
    VisionImageGeometry.topLeftRect(fromVisionBoundingBox: boundingBox, imageSize: imageSize)
  }

  /// Top-left analysis regions → annotate canvas regions (bottom-left origin).
  static func annotateRegions(
    fromTopLeftRegions regions: [AnnotateSensitiveRedactionRegion],
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    regions.map { region in
      AnnotateSensitiveRedactionRegion(
        kind: region.kind,
        bounds: VisionImageGeometry.flippedVertically(region.bounds, imageHeight: imageSize.height),
        confidence: region.confidence
      )
    }
  }

  static func contextualRegions(
    from lines: [AnnotateSensitiveOCRLine],
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    let rows = groupedRows(from: lines)
    let cardRegions = rows.flatMap { paymentCardNumberRegions(in: $0, imageSize: imageSize) }
    guard !cardRegions.isEmpty else { return [] }

    return cardRegions
      + paymentCardExpirationRegions(in: lines, imageSize: imageSize)
      + paymentCardholderRegions(in: lines, cardRegions: cardRegions, imageSize: imageSize)
  }

  private static func extractRegions(
    from observations: [VNRecognizedTextObservation],
    imageSize: CGSize,
    detector: AnnotateSensitiveDataDetector,
    policy: AnnotateRedactionPolicy = .load()
  ) -> [AnnotateSensitiveRedactionRegion] {
    let lines = observations.compactMap { observation -> AnnotateSensitiveOCRLine? in
      guard let candidate = observation.topCandidates(1).first else { return nil }
      return AnnotateSensitiveOCRLine(
        text: candidate.string,
        bounds: imageRect(fromVisionBoundingBox: observation.boundingBox, imageSize: imageSize),
        confidence: observation.confidence
      )
    }

    var regions = policy.detectCardAndID ? contextualRegions(from: lines, imageSize: imageSize) : []

    for observation in observations {
      guard let candidate = observation.topCandidates(1).first else { continue }
      let text = candidate.string
      let matches = detector.detect(in: text, policy: policy)
      guard !matches.isEmpty else { continue }

      let lineRect = imageRect(fromVisionBoundingBox: observation.boundingBox, imageSize: imageSize)
      for match in matches {
        let matchRect: CGRect
        if let range = Range(match.range, in: text),
           let box = try? candidate.boundingBox(for: range) {
          matchRect = imageRect(fromVisionBoundingBox: box.boundingBox, imageSize: imageSize)
        } else {
          guard matchCoversMostLine(match.range, in: text) else { continue }
          matchRect = lineRect
        }

        let paddedRect = redactionRect(
          forMatchRect: matchRect,
          lineRect: lineRect,
          matchRange: match.range,
          text: text,
          kind: match.kind,
          imageSize: imageSize
        )
        guard paddedRect.width > 0, paddedRect.height > 0 else { continue }

        regions.append(
          AnnotateSensitiveRedactionRegion(
            kind: match.kind,
            bounds: paddedRect,
            confidence: min(observation.confidence, match.confidence)
          )
        )
      }
    }

    return mergeOverlappingRegions(regions)
  }

  private static func groupedRows(from lines: [AnnotateSensitiveOCRLine]) -> [[AnnotateSensitiveOCRLine]] {
    let sortedLines = lines.sorted {
      if abs($0.bounds.midY - $1.bounds.midY) < 0.5 {
        return $0.bounds.minX < $1.bounds.minX
      }
      return $0.bounds.midY < $1.bounds.midY
    }

    return sortedLines.reduce(into: [[AnnotateSensitiveOCRLine]]()) { rows, line in
      if let index = rows.firstIndex(where: { row in
        let rowBounds = rowBounds(row)
        let tolerance = max(line.bounds.height, rowBounds.height) * 0.85
        return abs(line.bounds.midY - rowBounds.midY) <= tolerance
      }) {
        rows[index].append(line)
      } else {
        rows.append([line])
      }
    }
    .map { $0.sorted { $0.bounds.minX < $1.bounds.minX } }
  }

  private static func paymentCardNumberRegions(
    in row: [AnnotateSensitiveOCRLine],
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    var regions: [AnnotateSensitiveRedactionRegion] = []
    var sequence: [AnnotateSensitiveOCRLine] = []

    func flushSequence() {
      guard !sequence.isEmpty else { return }
      defer { sequence.removeAll() }

      let combinedText = sequence.map(\.text).joined(separator: " ")
      let digits = combinedText.filter(\.isNumber)
      guard (13...19).contains(digits.count),
            AnnotateSensitiveDataDetector.passesLuhn(digits)
              || AnnotateSensitiveDataDetector.isGroupedPaymentCardNumber(combinedText) else { return }

      let bounds = clampedRect(rowBounds(sequence), imageSize: imageSize)
      guard !bounds.isEmpty else { return }
      regions.append(
        AnnotateSensitiveRedactionRegion(
          kind: .creditCard,
          bounds: paddedClampedRect(bounds, kind: .creditCard, imageSize: imageSize),
          confidence: min(sequence.map(\.confidence).min() ?? 0.95, 0.97)
        )
      )
    }

    for line in row {
      if isPaymentCardNumberFragment(line.text) {
        sequence.append(line)
      } else {
        flushSequence()
      }
    }
    flushSequence()

    return regions
  }

  private static func paymentCardExpirationRegions(
    in lines: [AnnotateSensitiveOCRLine],
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    let labels = lines.filter { isExpirationLabel($0.text) }
    guard !labels.isEmpty else { return [] }

    return lines.compactMap { line in
      guard isPaymentCardExpirationValue(line.text),
            labels.contains(where: { isNearbyExpirationLabel($0, value: line) }) else { return nil }

      return AnnotateSensitiveRedactionRegion(
        kind: .paymentCardExpiration,
        bounds: paddedClampedRect(line.bounds, imageSize: imageSize),
        confidence: min(line.confidence, 0.94)
      )
    }
  }

  private static func paymentCardholderRegions(
    in lines: [AnnotateSensitiveOCRLine],
    cardRegions: [AnnotateSensitiveRedactionRegion],
    imageSize: CGSize
  ) -> [AnnotateSensitiveRedactionRegion] {
    guard let lowestCardNumberY = cardRegions.map(\.bounds.maxY).max() else { return [] }
    let cardNumberMinX = cardRegions.map(\.bounds.minX).min() ?? 0
    let leftAlignmentTolerance = max(imageSize.width * 0.12, 48)

    return lines.compactMap { line in
      let normalized = normalizedWords(line.text)
      guard line.bounds.midY > lowestCardNumberY,
            abs(line.bounds.minX - cardNumberMinX) <= leftAlignmentTolerance,
            containsCardholderKeyword(normalized) || looksLikeCardholderName(normalized) else { return nil }

      return AnnotateSensitiveRedactionRegion(
        kind: .paymentCardholderName,
        bounds: paddedClampedRect(line.bounds, imageSize: imageSize),
        confidence: min(line.confidence, 0.92)
      )
    }
  }

  private static func isPaymentCardNumberFragment(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let digits = trimmed.filter(\.isNumber)
    guard digits.count >= 4 else { return false }
    return trimmed.allSatisfy { $0.isNumber || $0 == " " || $0 == "-" }
  }

  private static func isPaymentCardExpirationValue(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let pattern = #"^(?:0[0-9]|1[0-2]|[0-9]{2})[/-](?:[0-9]{2}|[0-9]{4})$"#
    return trimmed.range(of: pattern, options: .regularExpression) != nil
  }

  private static func isExpirationLabel(_ text: String) -> Bool {
    let normalized = normalizedWords(text)
    return normalized.contains("VALID")
      || normalized.contains("THRU")
      || normalized.contains("EXP")
      || normalized.contains("EXPIRES")
      || normalized.contains("EXPIRY")
  }

  private static func isNearbyExpirationLabel(
    _ label: AnnotateSensitiveOCRLine,
    value: AnnotateSensitiveOCRLine
  ) -> Bool {
    let verticalTolerance = max(label.bounds.height, value.bounds.height) * 2.4
    let sameBand = abs(label.bounds.midY - value.bounds.midY) <= verticalTolerance
    let horizontallyNear = value.bounds.minX >= label.bounds.minX
      && value.bounds.minX - label.bounds.maxX <= max(value.bounds.width * 1.4, 64)
    return sameBand && horizontallyNear
  }

  private static func containsCardholderKeyword(_ text: String) -> Bool {
    text.contains("CARDHOLDER") || text.contains("CARD HOLDER")
  }

  private static func looksLikeCardholderName(_ text: String) -> Bool {
    let excluded: Set<String> = ["BANK", "VALID", "THRU", "MEMBER", "SINCE", "CARD", "NAME"]
    let tokens = text
      .split(separator: " ")
      .map(String.init)
      .filter { !$0.isEmpty }

    guard (2...4).contains(tokens.count),
          tokens.allSatisfy({ token in
            token.count >= 2
              && token.allSatisfy(\.isLetter)
              && !excluded.contains(token)
          }) else { return false }

    return true
  }

  private static func normalizedWords(_ text: String) -> String {
    text
      .uppercased()
      .components(separatedBy: CharacterSet.alphanumerics.inverted)
      .filter { !$0.isEmpty }
      .joined(separator: " ")
  }

  private static func rowBounds(_ lines: [AnnotateSensitiveOCRLine]) -> CGRect {
    lines.reduce(CGRect.null) { $0.union($1.bounds) }.standardized
  }

  private static func clampedRect(_ rect: CGRect, imageSize: CGSize) -> CGRect {
    rect.standardized.intersection(CGRect(origin: .zero, size: imageSize)).standardized
  }

  static func redactionRect(
    forMatchRect matchRect: CGRect,
    lineRect: CGRect,
    matchRange: NSRange,
    text: String,
    kind: AnnotateSensitiveDataKind,
    imageSize: CGSize
  ) -> CGRect {
    let normalizedMatchRect = clampedRect(matchRect, imageSize: imageSize)
    let normalizedLineRect = clampedRect(lineRect, imageSize: imageSize)
    let baseRect = matchCoversMostLine(matchRange, in: text)
      ? normalizedMatchRect.union(normalizedLineRect).standardized
      : normalizedMatchRect

    return paddedClampedRect(baseRect, kind: kind, imageSize: imageSize)
  }

  private static func matchCoversMostLine(_ range: NSRange, in text: String) -> Bool {
    let fullLength = max((text as NSString).length, 1)
    let start = min(max(range.location, 0), fullLength)
    let end = min(start + max(range.length, 0), fullLength)
    let coveredLength = max(end - start, 0)
    return CGFloat(coveredLength) / CGFloat(fullLength) >= fullLineMatchCoverageThreshold
  }

  private static func paddedClampedRect(_ rect: CGRect, imageSize: CGSize) -> CGRect {
    let padding = max(4, min(12, max(rect.width, rect.height) * 0.18))
    let padded = rect.insetBy(dx: -padding, dy: -padding).standardized
    let imageBounds = CGRect(origin: .zero, size: imageSize)
    return padded.intersection(imageBounds).standardized
  }

  private static func paddedClampedRect(
    _ rect: CGRect,
    kind: AnnotateSensitiveDataKind,
    imageSize: CGSize
  ) -> CGRect {
    guard kind == .creditCard else {
      return paddedClampedRect(rect, imageSize: imageSize)
    }

    let horizontalPadding = max(8, min(18, rect.width * 0.06))
    let verticalPadding = max(8, min(18, rect.height * 0.85))
    let padded = rect.insetBy(dx: -horizontalPadding, dy: -verticalPadding).standardized
    return clampedRect(padded, imageSize: imageSize)
  }

  private static func mergeOverlappingRegions(
    _ regions: [AnnotateSensitiveRedactionRegion]
  ) -> [AnnotateSensitiveRedactionRegion] {
    regions.reduce(into: []) { merged, region in
      if let index = merged.firstIndex(where: { $0.bounds.insetBy(dx: -2, dy: -4).intersects(region.bounds) }) {
        let existing = merged[index]
        merged[index] = AnnotateSensitiveRedactionRegion(
          kind: existing.kind,
          bounds: existing.bounds.union(region.bounds).standardized,
          confidence: max(existing.confidence, region.confidence)
        )
      } else {
        merged.append(region)
      }
    }
  }
}
