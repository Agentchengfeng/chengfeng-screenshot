/**
 * [INPUT]: 依赖 Vision 的 VNRecognizeTextRequest / VNImageRequestHandler；依赖 AppKit 的 NSImage 取 CGImage。
 * [OUTPUT]: 提供 QuickAccessPinTextRecognizer：recognize(image:) 异步识别钉图文字，
 *           orderedText(from:) 把识别片段排成阅读顺序。
 * [POS]: 钉图即时 OCR 的唯一识别器。QuickAccessSuperPinController 调用它，复制交给 ClipboardHelper。
 *        与 Services/Media/OCR 的完整 OCR 管线相互独立：钉图只要一次快速、本地、无界面的识别。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Vision

nonisolated enum QuickAccessPinTextRecognizer {
  /// 一个识别片段：文字与 Vision 归一化坐标框（原点左下）。
  struct Fragment: Equatable, Sendable {
    let text: String
    let box: CGRect
  }

  /// 识别结果：排好序的文字与行数。
  struct Result: Equatable, Sendable {
    let text: String
    let lineCount: Int

    var isEmpty: Bool { text.isEmpty }
  }

  /// 钉图常见文字的语言优先级。实际使用前会与系统支持的语言求交集。
  static let preferredLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]

  /// 在后台线程识别，主线程不等待。
  static func recognize(image: NSImage) async -> Result {
    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
      return Result(text: "", lineCount: 0)
    }
    let box = ImageBox(image: cgImage)
    return await Task.detached(priority: .userInitiated) {
      recognizeSynchronously(box.image)
    }.value
  }

  static func recognizeSynchronously(_ image: CGImage) -> Result {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    if let supported = try? request.supportedRecognitionLanguages() {
      let languages = preferredLanguages.filter(supported.contains)
      if !languages.isEmpty { request.recognitionLanguages = languages }
    }
    request.automaticallyDetectsLanguage = true

    let handler = VNImageRequestHandler(cgImage: image, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return Result(text: "", lineCount: 0)
    }
    let fragments = (request.results ?? []).compactMap { observation -> Fragment? in
      guard let candidate = observation.topCandidates(1).first else { return nil }
      let text = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
      return text.isEmpty ? nil : Fragment(text: text, box: observation.boundingBox)
    }
    return orderedText(from: fragments)
  }

  /// 按阅读顺序拼接：自上而下分行，同一视觉行内自左向右，用空格相连。
  /// 两个片段的竖直中心差小于较矮者高度的一半，就算同一行。
  static func orderedText(from fragments: [Fragment]) -> Result {
    let sorted = fragments.sorted { lhs, rhs in
      if abs(lhs.box.midY - rhs.box.midY) > 0.000_1 { return lhs.box.midY > rhs.box.midY }
      return lhs.box.minX < rhs.box.minX
    }
    var lines: [[Fragment]] = []
    for fragment in sorted {
      if let reference = lines.last?.first,
         abs(reference.box.midY - fragment.box.midY) < min(reference.box.height, fragment.box.height) / 2 {
        lines[lines.count - 1].append(fragment)
      } else {
        lines.append([fragment])
      }
    }
    let text = lines
      .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: " ") }
      .joined(separator: "\n")
    return Result(text: text, lineCount: lines.count)
  }

  /// CGImage 不可变，跨到后台识别线程是安全的。
  private struct ImageBox: @unchecked Sendable {
    let image: CGImage
  }
}
