/**
 * [INPUT]: 依赖 OCRResult.swift 的 OCRTextLine；依赖 OCRStructuredAnalyzer 的 analyze
 * [OUTPUT]: 导出 OCRStructuredCache.shared（record 记录一次排版输入，content(forClipboardText:) 按文本取回结构）
 * [POS]: OCRTextLayoutFormatter 与交付层之间的侧信道。格式化器写入带坐标的行，OCRResultNotifier 按剪贴板文本取回，二者无需改动 OCRService 与 CaptureViewModel。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

/// Remembers the positioned lines behind the last few OCR texts. Entries expire, so a
/// structure is only offered for a capture the user just took.
nonisolated final class OCRStructuredCache: @unchecked Sendable {
  static let shared = OCRStructuredCache()

  private struct Entry {
    let text: String
    let lines: [OCRTextLine]
    let aspectRatio: CGFloat
    let recordedAt: Date
  }

  static let capacity = 6
  static let lifetime: TimeInterval = 180

  private let lock = NSLock()
  private var entries: [Entry] = []

  init() {}

  func record(text: String, lines: [OCRTextLine], aspectRatio: CGFloat, now: Date = Date()) {
    let key = Self.normalized(text)
    guard !key.isEmpty, lines.count >= 2 else { return }
    lock.lock()
    defer { lock.unlock() }
    entries.removeAll { $0.text == key || now.timeIntervalSince($0.recordedAt) > Self.lifetime }
    entries.append(Entry(text: key, lines: lines, aspectRatio: aspectRatio, recordedAt: now))
    if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
  }

  func purgeExpired(forceAll: Bool = false, now: Date = Date()) {
    lock.lock()
    defer { lock.unlock() }
    if forceAll {
      entries.removeAll()
    } else {
      entries.removeAll { now.timeIntervalSince($0.recordedAt) > Self.lifetime }
    }
  }

  /// Analyzes the lines recorded for `text`. Without a record (custom OCR endpoint), only the
  /// text itself is inspected. Returns nil for prose.
  func content(forClipboardText text: String, now: Date = Date()) -> OCRStructuredContent? {
    let key = Self.normalized(text)
    guard !key.isEmpty else { return nil }
    lock.lock()
    let hit = entries.last {
      now.timeIntervalSince($0.recordedAt) <= Self.lifetime && (key == $0.text || (key.contains($0.text) && $0.text.count * 2 >= key.count))
    }
    lock.unlock()

    guard let hit else { return OCRStructuredAnalyzer.analyze(plainText: text) }
    return OCRStructuredAnalyzer.analyze(lines: hit.lines, aspectRatio: hit.aspectRatio)
  }

  private static func normalized(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
