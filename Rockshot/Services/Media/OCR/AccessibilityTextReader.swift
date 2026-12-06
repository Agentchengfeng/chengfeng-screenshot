//
//  AccessibilityTextReader.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、ApplicationServices（AXUIElement）与 PreferencesKeys.ocrPreferAccessibilityText。
 * [OUTPUT]: 提供 AccessibilityTextReader（按 AppKit 屏幕选区直读原生控件/终端/编辑器原文，命中时返回精确无损文本）。
 * [POS]: Services/Media/OCR 的原生文本快路径。仅在用户开启偏好且已授辅助功能权限时工作，不可用或无范围映射时静默回退 Vision OCR。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import ApplicationServices
import Foundation

nonisolated enum AccessibilityTextReader {
  private static let maxUnclippedCharacters = 2500
  private static let maxScannedLines = 240

  /// 按 AppKit 屏幕坐标（左下原点）尝试读取选区内应用原文。
  /// 未授权、关闭开关、或目标控件不支持可读文本/范围定位时返回 nil，由调用方无缝回退 Vision OCR。
  static func extractText(inAppKitRect screenRect: CGRect, defaults: UserDefaults = .standard) -> String? {
    let enabled = defaults.object(forKey: PreferencesKeys.ocrPreferAccessibilityText) as? Bool ?? true
    guard enabled, AXIsProcessTrusted() else { return nil }
    guard screenRect.width >= 8, screenRect.height >= 8 else { return nil }
    guard let axRect = appKitRectToAXRect(screenRect) else { return nil }

    let systemWide = AXUIElementCreateSystemWide()
    let ownPID = ProcessInfo.processInfo.processIdentifier
    let samplePoints = gridSamplePoints(in: axRect)

    var seenElements: [AXUIElement] = []
    for pt in samplePoints {
      var elementRef: AXUIElement?
      let status = AXUIElementCopyElementAtPosition(systemWide, Float(pt.x), Float(pt.y), &elementRef)
      guard status == .success, let element = elementRef else { continue }
      var pid: pid_t = 0
      AXUIElementGetPid(element, &pid)
      guard pid != ownPID else { continue }
      if !seenElements.contains(where: { CFEqual($0, element) }) {
        seenElements.append(element)
      }
    }

    guard !seenElements.isEmpty else { return nil }

    // 优先尝试带选区边界裁剪的文本容器（终端、Xcode、原生文本编辑区）
    for element in seenElements {
      if let clipped = extractClippedTextArea(from: element, within: axRect) {
        return clipped
      }
    }

    // 次选：收集完全或大部分落在选区内的静态文本节点（按视觉行排序拼接）
    var fragments: [(rect: CGRect, text: String)] = []
    for element in seenElements {
      guard let frame = axFrame(of: element), intersectsSignificantly(frame, with: axRect) else { continue }
      guard let text = axReadableString(of: element), !text.isEmpty else { continue }
      if text.count > maxUnclippedCharacters, !axRect.contains(frame.insetBy(dx: 4, dy: 4)) {
        continue
      }
      if !fragments.contains(where: { $0.text == text && abs($0.rect.minY - frame.minY) < 4 }) {
        fragments.append((frame, text))
      }
    }

    guard !fragments.isEmpty else { return nil }
    fragments.sort { lhs, rhs in
      if abs(lhs.rect.midY - rhs.rect.midY) > max(min(lhs.rect.height, rhs.rect.height) * 0.5, 6) {
        return lhs.rect.midY < rhs.rect.midY
      }
      return lhs.rect.minX < rhs.rect.minX
    }

    let joined = fragments.map(\.text).joined(separator: "\n")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    return joined.count >= 2 ? joined : nil
  }

  // MARK: - Clipped Text Area Extraction

  private static func extractClippedTextArea(from element: AXUIElement, within axRect: CGRect) -> String? {
    guard let fullValue = axStringAttribute(element, kAXValueAttribute as CFString),
          !fullValue.isEmpty
    else { return nil }

    // 若控件完整在选区内且体积合理，直接返回完整原文
    if let frame = axFrame(of: element),
       axRect.insetBy(dx: -8, dy: -8).contains(frame),
       fullValue.count <= maxUnclippedCharacters {
      let trimmed = fullValue.trimmingCharacters(in: .newlines)
      return trimmed.count >= 2 ? trimmed : nil
    }

    // 优先从可见字符范围出发，逐行查询 kAXBoundsForRangeParameterizedAttribute 精确裁切选区内行
    let visibleRange = axVisibleCharacterRange(of: element) ?? CFRange(location: 0, length: (fullValue as NSString).length)
    guard visibleRange.length > 0 else { return nil }

    let nsText = fullValue as NSString
    let safeStart = max(0, min(visibleRange.location, nsText.length))
    let safeEnd = max(safeStart, min(visibleRange.location + visibleRange.length, nsText.length))
    guard safeEnd > safeStart else { return nil }

    var extractedLines: [String] = []
    var cursor = safeStart
    var scanned = 0

    while cursor < safeEnd, scanned < maxScannedLines {
      scanned += 1
      let lineRange = nsText.lineRange(for: NSRange(location: cursor, length: 0))
      let clampedStart = max(lineRange.location, safeStart)
      let clampedEnd = min(NSMaxRange(lineRange), safeEnd)
      guard clampedEnd > clampedStart else { break }

      let contentRange = trimmedLineContentRange(in: nsText, range: NSRange(location: clampedStart, length: clampedEnd - clampedStart))
      if contentRange.length > 0,
         let lineBounds = axBounds(of: element, for: contentRange),
         lineBounds.width > 0,
         lineBounds.height > 0 {
        let overlap = lineBounds.intersection(axRect)
        let verticalCoverage = overlap.isNull ? 0 : overlap.height / max(lineBounds.height, 1)
        let horizontalCoverage = overlap.isNull ? 0 : overlap.width / max(lineBounds.width, 1)
        if verticalCoverage >= 0.45 && horizontalCoverage >= 0.2 {
          let lineText = nsText.substring(with: NSRange(location: clampedStart, length: clampedEnd - clampedStart))
            .trimmingCharacters(in: .newlines)
          extractedLines.append(lineText)
        }
      }
      cursor = max(NSMaxRange(lineRange), cursor + 1)
    }

    guard !extractedLines.isEmpty else { return nil }
    let result = extractedLines.joined(separator: "\n")
    return result.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 ? result : nil
  }

  private static func trimmedLineContentRange(in nsText: NSString, range: NSRange) -> NSRange {
    var length = range.length
    while length > 0 {
      let ch = nsText.character(at: range.location + length - 1)
      if ch == 10 || ch == 13 {
        length -= 1
      } else {
        break
      }
    }
    return NSRange(location: range.location, length: length)
  }

  // MARK: - AX Helpers

  private static func axReadableString(of element: AXUIElement) -> String? {
    if let value = axStringAttribute(element, kAXValueAttribute as CFString), !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return value
    }
    if let title = axStringAttribute(element, kAXTitleAttribute as CFString), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      return title
    }
    return nil
  }

  private static func axStringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success,
          let string = value as? String
    else { return nil }
    return string
  }

  private static func axVisibleCharacterRange(of element: AXUIElement) -> CFRange? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXVisibleCharacterRangeAttribute as CFString, &value) == .success,
          let axVal = value,
          CFGetTypeID(axVal) == AXValueGetTypeID()
    else { return nil }
    var range = CFRange(location: 0, length: 0)
    guard AXValueGetValue(axVal as! AXValue, .cfRange, &range) else { return nil }
    return range
  }

  private static func axBounds(of element: AXUIElement, for range: NSRange) -> CGRect? {
    var cfRange = CFRange(location: range.location, length: range.length)
    guard let rangeValue = AXValueCreate(.cfRange, &cfRange) else { return nil }
    var boundsRef: CFTypeRef?
    guard AXUIElementCopyParameterizedAttributeValue(
      element,
      kAXBoundsForRangeParameterizedAttribute as CFString,
      rangeValue,
      &boundsRef
    ) == .success,
      let axVal = boundsRef,
      CFGetTypeID(axVal) == AXValueGetTypeID()
    else { return nil }
    var rect = CGRect.zero
    guard AXValueGetValue(axVal as! AXValue, .cgRect, &rect) else { return nil }
    return rect
  }

  private static func axFrame(of element: AXUIElement) -> CGRect? {
    var posRef: CFTypeRef?
    var sizeRef: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
          AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
          let posVal = posRef, CFGetTypeID(posVal) == AXValueGetTypeID(),
          let sizeVal = sizeRef, CFGetTypeID(sizeVal) == AXValueGetTypeID()
    else { return nil }
    var origin = CGPoint.zero
    var size = CGSize.zero
    guard AXValueGetValue(posVal as! AXValue, .cgPoint, &origin),
          AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
    else { return nil }
    return CGRect(origin: origin, size: size)
  }

  private static func appKitRectToAXRect(_ appKitRect: CGRect) -> CGRect? {
    let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
    guard primaryHeight > 0 else { return nil }
    return CGRect(
      x: appKitRect.origin.x,
      y: primaryHeight - appKitRect.maxY,
      width: appKitRect.width,
      height: appKitRect.height
    )
  }

  private static func gridSamplePoints(in rect: CGRect) -> [CGPoint] {
    let xs = [0.2, 0.5, 0.8].map { rect.minX + rect.width * $0 }
    let ys = [0.2, 0.5, 0.8].map { rect.minY + rect.height * $0 }
    var points: [CGPoint] = []
    for y in ys {
      for x in xs {
        points.append(CGPoint(x: x, y: y))
      }
    }
    return points
  }

  private static func intersectsSignificantly(_ frame: CGRect, with selection: CGRect) -> Bool {
    let intersection = frame.intersection(selection)
    guard !intersection.isNull, frame.width > 0, frame.height > 0 else { return false }
    let areaRatio = (intersection.width * intersection.height) / (frame.width * frame.height)
    return areaRatio >= 0.45
  }
}
