//
//  ClipOCRIndexer.swift
//  Rockshot
//
//  [INPUT]: OCRService.recognizeWithVision（只走本机 Vision）；ClipLibraryStore；CaptureHistoryStore；
//           ClipboardLibraryPreferences.recognizeImageText
//  [OUTPUT]: ClipOCRIndexer（start；串行为图片剪贴和截图补齐识别文字）
//  [POS]: 让“图片里的字”能被面板搜到。剪贴入库通知和截图历史变化都会排队，一次只跑一张。
//         刻意不用用户配置的自定义 OCR 端点：剪贴板内容不得离开本机。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Combine
import ImageIO

@MainActor
final class ClipOCRIndexer {
  static let shared = ClipOCRIndexer()

  nonisolated deinit {}

  private enum Job: Hashable {
    case clip(UUID)
    case capture(UUID)
  }

  private var queue: [Job] = []
  private var queued: Set<Job> = []
  private var isRunning = false
  private var cancellables: Set<AnyCancellable> = []

  private let store: ClipLibraryStore
  private let captures: CaptureHistoryStore

  init(store: ClipLibraryStore? = nil, captures: CaptureHistoryStore? = nil) {
    self.store = store ?? .shared
    self.captures = captures ?? .shared
  }

  func start() {
    guard cancellables.isEmpty else { return }

    NotificationCenter.default.publisher(for: .clipLibraryDidIngest)
      .compactMap { $0.object as? UUID }
      .sink { [weak self] id in self?.enqueue(.clip(id)) }
      .store(in: &cancellables)

    // 截图被原地标注/打码保存后，立即清空旧识别文本并重新识别，杜绝已打码敏感词残留在索引中。
    NotificationCenter.default.publisher(for: .captureHistoryFileDidChange)
      .compactMap { $0.userInfo?["recordIDs"] as? [UUID] }
      .sink { [weak self] ids in
        guard let self else { return }
        for id in ids {
          self.store.clearCaptureText(for: id)
          self.enqueue(.capture(id))
        }
      }
      .store(in: &cancellables)

    // 截图历史变化（含启动后首次发布）时，补齐尚未识别的截图。
    captures.$records
      .debounce(for: .seconds(1.5), scheduler: RunLoop.main)
      .sink { [weak self] _ in self?.enqueueMissingCaptures() }
      .store(in: &cancellables)

    store.$records
      .first(where: { !$0.isEmpty })
      .sink { [weak self] records in
        for record in records where record.kind == .image && record.ocrText == nil {
          self?.enqueue(.clip(record.id))
        }
      }
      .store(in: &cancellables)
  }

  private func enqueueMissingCaptures() {
    let indexed = store.captureTexts
    for record in captures.records where record.captureType == .screenshot && indexed[record.id] == nil {
      enqueue(.capture(record.id))
    }
  }

  private func enqueue(_ job: Job) {
    guard ClipboardLibraryPreferences.recognizeImageText(), !queued.contains(job) else { return }
    queued.insert(job)
    queue.append(job)
    drain()
  }

  private func drain() {
    guard !isRunning, !queue.isEmpty else { return }
    isRunning = true
    let job = queue.removeFirst()
    Task { @MainActor in
      defer { self.queued.remove(job) }
      await self.run(job)
      self.isRunning = false
      self.drain()
    }
  }

  // ============================================================
  // MARK: - Recognition
  // ============================================================

  /// Maximum long edge fed into background clipboard/history OCR indexing.
  /// Caps transient bitmap memory to ~14 MB instead of decoding raw 5K/8K images on main actor.
  nonisolated private static let maxIndexingPixelSize = 2400

  private func run(_ job: Job) async {
    switch job {
    case .clip(let id):
      guard let record = store.records.first(where: { $0.id == id }) ?? (try? store.fetchRecords())?.first(where: { $0.id == id }),
            record.kind == .image
      else { return }
      let payloads = store.payloads
      let fallbackURL = record.fileURLs.first
      let candidateURLs = payloads.imageRepresentationURLs(id: id)
      guard let image = await OCRWorkQueue.run({
        Self.decodeDownsampledCGImage(fallbackFileURL: fallbackURL, representationURLs: candidateURLs)
      }) else { return }
      store.setOCRText(await recognize(image), for: id)

    case .capture(let id):
      guard let record = captures.records.first(where: { $0.id == id }), record.fileExists else { return }
      let fileURL = record.fileURL
      guard let image = await OCRWorkQueue.run({
        Self.decodeDownsampledCGImage(from: fileURL)
      }) else { return }
      store.setCaptureText(await recognize(image), for: id)
    }
  }

  nonisolated private static func decodeDownsampledCGImage(
    fallbackFileURL: URL?,
    representationURLs: [URL]
  ) -> CGImage? {
    if let fallbackFileURL, let img = decodeDownsampledCGImage(from: fallbackFileURL) {
      return img
    }
    for url in representationURLs {
      if let img = decodeDownsampledCGImage(from: url) {
        return img
      }
    }
    return nil
  }

  nonisolated private static func decodeDownsampledCGImage(from url: URL) -> CGImage? {
    autoreleasepool {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
        return nil
      }
      let options: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceCreateThumbnailWithTransform: true,
        kCGImageSourceShouldCacheImmediately: true,
        kCGImageSourceThumbnailMaxPixelSize: maxIndexingPixelSize,
      ]
      return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        ?? CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary)
    }
  }

  /// 识别失败或无文字时返回空串：同一张图不再重试。
  private func recognize(_ image: CGImage) async -> String {
    do {
      let result = try await OCRService.shared.recognizeWithVision(OCRRequest(image: image))
      return result.text
    } catch {
      return ""
    }
  }
}
