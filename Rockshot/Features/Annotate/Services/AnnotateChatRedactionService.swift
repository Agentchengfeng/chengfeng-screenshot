//
//  AnnotateChatRedactionService.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、CoreGraphics、Vision、AnnotateExporter、VisionImageGeometry、VisionOCRProfile
 *          与 Services/AnnotateChatAvatarDetector.swift。
 * [OUTPUT]: 提供 AnnotateChatRedactionService、AnnotateChatRedactionKind、
 *           AnnotateChatRedactionRegion 与 AnnotateChatRedactionResult
 *           （协调 Vision 识别、左右聊天边距头像色块检测与锚定头像顶部的发送者昵称/群标题识别）。
 * [POS]: 一键聊天隐私脱敏核心编排服务层。严格排除居中时间戳与聊天气泡正文，输出单步可撤销脱敏区域。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import Foundation
import Vision

nonisolated enum AnnotateChatRedactionKind: String, Sendable, Equatable {
  case avatar
  case nickname
  case chatTitle
}

nonisolated struct AnnotateChatRedactionRegion: Sendable, Equatable {
  let kind: AnnotateChatRedactionKind
  /// Region in annotate canvas coordinates (bottom-left origin).
  let bounds: CGRect
  let confidence: Float
}

nonisolated struct AnnotateChatRedactionResult: Sendable, Equatable {
  let regions: [AnnotateChatRedactionRegion]

  var count: Int { regions.count }

  var avatarRegions: [AnnotateChatRedactionRegion] {
    regions.filter { $0.kind == .avatar }
  }

  var nameRegions: [AnnotateChatRedactionRegion] {
    regions.filter { $0.kind == .nickname || $0.kind == .chatTitle }
  }
}

nonisolated enum AnnotateChatRedactionService {
  struct OCRLine: Sendable, Equatable {
    let text: String
    /// Bounds in top-left image coordinates (y grows downward).
    let topLeftBounds: CGRect
    let confidence: Float
  }

  // MARK: - Async Vision Entry Point

  static func detectChatElements(
    in image: NSImage,
    preferredLanguageIdentifier: String? = nil
  ) async throws -> AnnotateChatRedactionResult {
    guard let cgImage = await MainActor.run(body: { AnnotateExporter.bestCGImage(from: image) }) else {
      throw AnnotateSensitiveRedactionError.imageUnavailable
    }
    let imageSize = image.size.width > 0 && image.size.height > 0
      ? image.size
      : CGSize(width: cgImage.width, height: cgImage.height)

    let (recognitionLanguages, autoDetect): ([String], Bool) = await MainActor.run {
      let profile = VisionOCRProfile.resolve(
        for: OCRRequest(image: cgImage, preferredLanguageIdentifier: preferredLanguageIdentifier)
      )
      let langs = profile.recognitionLanguages.isEmpty
        ? ["zh-Hans", "zh-Hant", "en-US", "ja-JP"]
        : profile.recognitionLanguages
      return (langs, profile.automaticallyDetectsLanguage)
    }

    return try await withCheckedThrowingContinuation { continuation in
      DispatchQueue.global(qos: .userInitiated).async {
        let faceRequest = VNDetectFaceRectanglesRequest()
        let textRequest = VNRecognizeTextRequest()
        textRequest.recognitionLevel = .accurate
        textRequest.usesLanguageCorrection = true
        textRequest.minimumTextHeight = 0.008
        textRequest.recognitionLanguages = recognitionLanguages
        if #available(macOS 13.0, *) {
          textRequest.automaticallyDetectsLanguage = autoDetect
        }

        do {
          try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([faceRequest, textRequest])
        } catch {
          continuation.resume(throwing: error)
          return
        }

        let faceObs = (faceRequest.results as? [VNDetectedObjectObservation]) ?? []
        let faceBoxes = faceObs.map { ($0.boundingBox, $0.confidence) }

        let textObs = (textRequest.results as? [VNRecognizedTextObservation]) ?? []
        let ocrLines: [OCRLine] = textObs.compactMap { obs in
          guard let top = obs.topCandidates(1).first else { return nil }
          let trimmed = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !trimmed.isEmpty else { return nil }
          let rect = VisionImageGeometry.topLeftRect(fromVisionBoundingBox: obs.boundingBox, imageSize: imageSize)
          guard rect.width >= 2, rect.height >= 3 else { return nil }
          return OCRLine(text: trimmed, topLeftBounds: rect, confidence: obs.confidence)
        }

        let result = analyzeChatLayout(
          cgImage: cgImage,
          imageSize: imageSize,
          visionFaceBoxes: faceBoxes,
          ocrLines: ocrLines
        )
        continuation.resume(returning: result)
      }
    }
  }

  // MARK: - Deterministic Core Layout & Gutter Tile Analyzer

  static func analyzeChatLayout(
    cgImage: CGImage,
    imageSize: CGSize,
    visionFaceBoxes: [(boundingBox: CGRect, confidence: Float)],
    ocrLines: [OCRLine]
  ) -> AnnotateChatRedactionResult {
    guard imageSize.width >= 80, imageSize.height >= 80,
          let raster = AnnotateChatAvatarDetector.buildWorkingRaster(cgImage: cgImage, imageSize: imageSize) else {
      return AnnotateChatRedactionResult(regions: [])
    }

    let imageBounds = CGRect(origin: .zero, size: imageSize)
    let chatPane = AnnotateChatAvatarDetector.detectChatPaneBounds(raster: raster, imageSize: imageSize)
    let leftBg = AnnotateChatAvatarDetector.estimateMarginBackground(
      raster: raster,
      pointRect: CGRect(x: chatPane.minX + 2, y: chatPane.height * 0.10, width: chatPane.width * 0.25, height: chatPane.height * 0.80)
    )
    let rightBg = AnnotateChatAvatarDetector.estimateMarginBackground(
      raster: raster,
      pointRect: CGRect(x: chatPane.maxX - chatPane.width * 0.25 - 2, y: chatPane.height * 0.10, width: chatPane.width * 0.25, height: chatPane.height * 0.80)
    )

    let avatars = AnnotateChatAvatarDetector.detectAvatars(
      raster: raster,
      imageSize: imageSize,
      chatPane: chatPane,
      leftBg: leftBg,
      rightBg: rightBg,
      visionFaceBoxes: visionFaceBoxes,
      ocrLines: ocrLines
    )

    let nameRegionsTopLeft = detectNicknamesAndChatTitle(
      raster: raster,
      imageSize: imageSize,
      chatPane: chatPane,
      leftBg: leftBg,
      rightBg: rightBg,
      avatars: avatars,
      ocrLines: ocrLines
    )

    var finalRegions: [AnnotateChatRedactionRegion] = []
    finalRegions.reserveCapacity(avatars.count + nameRegionsTopLeft.count)

    for avatar in avatars {
      let padded = avatar.topLeftRect
        .insetBy(dx: -2, dy: -2)
        .intersection(imageBounds)
        .standardized
      guard !padded.isNull, padded.width >= 12, padded.height >= 12 else { continue }
      finalRegions.append(
        AnnotateChatRedactionRegion(
          kind: .avatar,
          bounds: VisionImageGeometry.flippedVertically(padded, imageHeight: imageSize.height),
          confidence: avatar.confidence
        )
      )
    }

    for item in nameRegionsTopLeft {
      let padded = item.rect
        .insetBy(dx: -4, dy: -2.5)
        .intersection(imageBounds)
        .standardized
      guard !padded.isNull, padded.width >= 6, padded.height >= 5 else { continue }
      finalRegions.append(
        AnnotateChatRedactionRegion(
          kind: item.kind,
          bounds: VisionImageGeometry.flippedVertically(padded, imageHeight: imageSize.height),
          confidence: item.confidence
        )
      )
    }

    finalRegions.sort {
      if abs($0.bounds.maxY - $1.bounds.maxY) > 2 {
        return $0.bounds.maxY > $1.bounds.maxY
      }
      return $0.bounds.minX < $1.bounds.minX
    }

    return AnnotateChatRedactionResult(regions: finalRegions)
  }

  // MARK: - Sender Nickname & Optional Group Header Title Detection

  private static func detectNicknamesAndChatTitle(
    raster: AnnotateChatAvatarDetector.RasterBuffer,
    imageSize: CGSize,
    chatPane: CGRect,
    leftBg: AnnotateChatAvatarDetector.RGBColor,
    rightBg: AnnotateChatAvatarDetector.RGBColor,
    avatars: [AnnotateChatAvatarDetector.AvatarCandidate],
    ocrLines: [OCRLine]
  ) -> [(kind: AnnotateChatRedactionKind, rect: CGRect, confidence: Float)] {
    var results: [(kind: AnnotateChatRedactionKind, rect: CGRect, confidence: Float)] = []
    var claimedLineIndices = Set<Int>()

    for avatar in avatars {
      let aRect = avatar.topLeftRect
      let refBg = avatar.isLeftColumn ? leftBg : rightBg

      var bestIdx: Int?
      var bestVerticalDist: CGFloat = .greatestFiniteMagnitude

      for (idx, line) in ocrLines.enumerated() where !claimedLineIndices.contains(idx) {
        let lRect = line.topLeftBounds

        let overlap = lRect.intersection(aRect)
        if !overlap.isNull, (overlap.width * overlap.height) / max(lRect.width * lRect.height, 1) > 0.35 {
          continue
        }

        if isTimestampOrSystemNotice(line: line, chatPane: chatPane, imageHeight: imageSize.height) {
          continue
        }

        let maxHorizGap = max(32, aRect.width * 0.90)
        let horizAnchored: Bool
        if avatar.isLeftColumn {
          horizAnchored = lRect.minX >= aRect.maxX - 3 && (lRect.minX - aRect.maxX) <= maxHorizGap
        } else {
          horizAnchored = lRect.maxX <= aRect.minX + 3 && (aRect.minX - lRect.maxX) <= maxHorizGap
        }
        guard horizAnchored else { continue }

        let maxAbove = max(10, aRect.height * 0.28)
        guard lRect.minY >= aRect.minY - maxAbove,
              lRect.midY <= aRect.minY + aRect.height * 0.50 else {
          continue
        }

        guard lRect.height <= max(24, aRect.height * 0.58),
              lRect.width <= chatPane.width * 0.58,
              line.text.count <= 30 else {
          continue
        }

        let textSample = AnnotateChatAvatarDetector.sampleLineBackgroundAndInk(
          raster: raster,
          lineRect: lRect,
          refBg: refBg
        )
        guard textSample.backgroundDistanceToChatBg < 0.048 else {
          continue
        }

        let hasBubbleBelow = AnnotateChatAvatarDetector.hasContrastingBubbleBelow(
          raster: raster,
          lineRect: lRect,
          avatarRect: aRect,
          isLeftColumn: avatar.isLeftColumn,
          refBg: refBg
        )
        let hasBodyTextBelow = ocrLines.contains { other in
          let oRect = other.topLeftBounds
          guard oRect != lRect else { return false }
          let verticallyBelow = oRect.minY >= lRect.maxY - 2 && oRect.minY <= aRect.maxY + max(24, aRect.height * 0.6)
          let sameSide = avatar.isLeftColumn
            ? (oRect.minX >= aRect.maxX - 4 && oRect.minX <= lRect.minX + 48)
            : (oRect.maxX <= aRect.minX + 4 && oRect.maxX >= lRect.maxX - 48)
          return verticallyBelow && sameSide && lRect.height <= oRect.height * 1.08
        }

        guard hasBubbleBelow || hasBodyTextBelow || textSample.isMutedHeaderInk else {
          continue
        }

        let vDist = abs(lRect.minY - aRect.minY)
        if vDist < bestVerticalDist {
          bestVerticalDist = vDist
          bestIdx = idx
        }
      }

      if let chosenIdx = bestIdx {
        claimedLineIndices.insert(chosenIdx)
        let chosenLine = ocrLines[chosenIdx]
        let trimmedRect = trimTrailingInlineTimestampIfNeeded(from: chosenLine, chatPane: chatPane)
        results.append((kind: .nickname, rect: trimmedRect, confidence: max(0.85, chosenLine.confidence)))
      }
    }

    let topAvatarMinY = avatars.map(\.topLeftRect.minY).min() ?? (imageSize.height * 0.25)
    let headerMaxY = min(min(72, imageSize.height * 0.13), topAvatarMinY - 6)
    if headerMaxY > 14 {
      for (idx, line) in ocrLines.enumerated() where !claimedLineIndices.contains(idx) {
        let lRect = line.topLeftBounds
        guard lRect.maxY <= headerMaxY else { continue }
        guard !isTimestampOrSystemNotice(line: line, chatPane: chatPane, imageHeight: imageSize.height) else {
          continue
        }
        if looksLikeGroupChatHeaderTitle(line.text) {
          claimedLineIndices.insert(idx)
          results.append((kind: .chatTitle, rect: lRect, confidence: max(0.84, line.confidence)))
        }
      }
    }

    return results
  }

  /// Strictly identifies centered chat timestamps (`星期四 23:43`, `昨天 00:07`, `12:30`, `Yesterday 10:24`)
  /// and system divider notices so they are NEVER redacted.
  static func isTimestampOrSystemNotice(
    line: OCRLine,
    chatPane: CGRect,
    imageHeight: CGFloat
  ) -> Bool {
    let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !text.isEmpty else { return true }

    let compactCount = text.filter { !$0.isWhitespace }.count
    if compactCount <= 20,
       text.range(of: #"(?:^|\D)(?:[01]?\d|2[0-3])[:：][0-5]\d(?:\D|$)"#, options: .regularExpression) != nil {
      return true
    }

    let systemPattern = #"^(?:刚刚|昨天|前天|今天|星期[一二三四五六日天]|周[一二三四五六日天]|Yesterday|Today|\d{1,2}月\d{1,2}日|\d{4}[/-]\d{1,2}[/-]\d{1,2}|以下为新消息|以上是打招呼的内容|.*撤回了一条消息.*)$"#
    if text.range(of: systemPattern, options: [.regularExpression, .caseInsensitive]) != nil {
      return true
    }

    let lRect = line.topLeftBounds
    let headerCutoff = min(68, imageHeight * 0.12)
    if lRect.minY > headerCutoff,
       abs(lRect.midX - chatPane.midX) <= chatPane.width * 0.12,
       lRect.minX > chatPane.minX + chatPane.width * 0.25,
       lRect.maxX < chatPane.maxX - chatPane.width * 0.25 {
      return true
    }

    return false
  }

  private static func looksLikeGroupChatHeaderTitle(_ text: String) -> Bool {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.range(of: #".+[\(（]\d{1,4}[\)）]$"#, options: .regularExpression) != nil
  }

  private static func trimTrailingInlineTimestampIfNeeded(from line: OCRLine, chatPane: CGRect) -> CGRect {
    let text = line.text
    guard let match = text.range(of: #"\s+(?:[01]?\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) else {
      return line.topLeftBounds
    }
    let prefixChars = text[..<match.lowerBound].count
    let totalChars = max(text.count, 1)
    guard prefixChars >= 1 else { return line.topLeftBounds }
    let ratio = min(max(CGFloat(prefixChars) / CGFloat(totalChars) + 0.04, 0.25), 1.0)
    return CGRect(
      x: line.topLeftBounds.minX,
      y: line.topLeftBounds.minY,
      width: max(12, line.topLeftBounds.width * ratio),
      height: line.topLeftBounds.height
    ).intersection(chatPane)
  }
}
