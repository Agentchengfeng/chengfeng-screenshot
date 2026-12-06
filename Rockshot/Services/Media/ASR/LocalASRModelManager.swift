//
//  LocalASRModelManager.swift
//  Rockshot
//
/**
 * [INPUT]: depends on PreferencesKeys, CryptoKit, Foundation, and AppKit/System filesystem paths
 * [OUTPUT]: provides LocalASRModelSpec, LocalASRModelStatus, LocalASRModelManager (@MainActor ObservableObject + nonisolated static resolution helpers)
 * [POS]: local ASR model lifecycle manager inside Services/Media/ASR; zero-copy symlinks existing Qwen3-ASR 0.6B, Qwen3-Forced-Aligner 0.6B, and Whisper GGUF/GGML models from SubCast, Capwise, Screen Studio, and Hugging Face cache, and downloads missing models or CrispASR on demand
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import Combine
import CryptoKit
import Foundation

nonisolated enum LocalASREngineKind: String, Codable, Sendable {
  case qwen3
  case aligner
  case whisper
}

nonisolated struct LocalASRModelSpec: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let engine: LocalASREngineKind
  let repo: String
  let fileName: String
  let sizeMB: Int
  let exactByteCount: UInt64?
  let expectedSHA256: String?
  let note: String

  static let catalog: [LocalASRModelSpec] = [
    LocalASRModelSpec(
      id: "qwen3-asr",
      name: "Qwen3-ASR 0.6B",
      engine: .qwen3,
      repo: "cstr/qwen3-asr-0.6b-GGUF",
      fileName: "qwen3-asr-0.6b-q8_0.gguf",
      sizeMB: 960,
      exactByteCount: nil,
      expectedSHA256: nil,
      note: "Bilingual Chinese & English with native punctuation and Apple Silicon GPU acceleration."
    ),
    LocalASRModelSpec(
      id: "qwen3-aligner",
      name: "Qwen3-Forced-Aligner 0.6B",
      engine: .aligner,
      repo: "cstr/qwen3-forced-aligner-0.6b-GGUF",
      fileName: "qwen3-forced-aligner-0.6b-q4_k.gguf",
      sizeMB: 505,
      exactByteCount: 529_001_216,
      expectedSHA256: "a7bb4cbeacc6414f11a5d23dc7661a51a941a71e6d559dc7b408b52473f2ae84",
      note: "80 ms word-level timestamp aligner paired with Qwen3-ASR 0.6B."
    ),
    LocalASRModelSpec(
      id: "whisper-large-v3-turbo",
      name: "Whisper large-v3-turbo",
      engine: .whisper,
      repo: "ggerganov/whisper.cpp",
      fileName: "ggml-large-v3-turbo-q5_0.bin",
      sizeMB: 547,
      exactByteCount: nil,
      expectedSHA256: nil,
      note: "99-language multilingual speech recognition on Apple Silicon."
    ),
    LocalASRModelSpec(
      id: "whisper-small",
      name: "Whisper small",
      engine: .whisper,
      repo: "ggerganov/whisper.cpp",
      fileName: "ggml-small-q5_1.bin",
      sizeMB: 181,
      exactByteCount: nil,
      expectedSHA256: nil,
      note: "Compact multilingual Whisper model with low memory footprint."
    ),
    LocalASRModelSpec(
      id: "whisper-base",
      name: "Whisper base",
      engine: .whisper,
      repo: "ggerganov/whisper.cpp",
      fileName: "ggml-base-q5_1.bin",
      sizeMB: 57,
      exactByteCount: nil,
      expectedSHA256: nil,
      note: "Fastest lightweight Whisper model."
    ),
  ]

  static func spec(for id: String) -> LocalASRModelSpec? {
    catalog.first { $0.id == id }
  }
}

nonisolated struct LocalASRModelStatus: Identifiable, Equatable, Sendable {
  let id: String
  let name: String
  let engine: LocalASREngineKind
  let fileName: String
  let sizeMB: Int
  let note: String
  let isInstalled: Bool
  let fileURL: URL?
  /// Non-nil when zero-copy linked from another local app ("SubCast", "Capwise", "Screen Studio", "Hugging Face").
  let linkedFromApp: String?
}

nonisolated struct LocalASRResolvedModel: Equatable, Sendable {
  let id: String
  let engine: LocalASREngineKind
  let modelURL: URL
  /// Non-nil when running Capwise's split GGUF (`Qwen3-ASR-0.6B-Q8_0.gguf` + `mmproj-*`) via `llama-server`.
  let mmprojURL: URL?
}

nonisolated struct LocalASRDownloadState: Equatable, Sendable {
  var fraction: Double
  var receivedBytes: Int64
  var totalBytes: Int64?
  var statusText: String?
}

@MainActor
final class LocalASRModelManager: ObservableObject {
  static let shared = LocalASRModelManager()

  nonisolated static let crispASRVersion = "v0.8.54"

  @Published private(set) var models: [LocalASRModelStatus] = []
  @Published private(set) var downloads: [String: LocalASRDownloadState] = [:]
  @Published private(set) var errors: [String: String] = [:]
  @Published private(set) var isScanning = false

  let storageRoot: URL
  private var downloadTasks: [String: Task<Void, Never>] = [:]
  private var lastScanDate: Date?

  init(storageRoot: URL = LocalASRModelManager.defaultStorageRoot()) {
    self.storageRoot = storageRoot
    self.models = Self.collectStatuses(storageRoot: storageRoot)
  }

  nonisolated static func defaultStorageRoot() -> URL {
    let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
      ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
    return appSupport.appendingPathComponent("Rockshot/Models", isDirectory: true)
  }

  nonisolated static func modelsDirectory(in storageRoot: URL = defaultStorageRoot()) -> URL {
    storageRoot.appendingPathComponent("ASR", isDirectory: true)
  }

  nonisolated static func binDirectory(in storageRoot: URL = defaultStorageRoot()) -> URL {
    storageRoot.appendingPathComponent("bin", isDirectory: true)
  }

  // ============================================================
  // MARK: - Discovery & Zero-Copy Symlink Adoption
  // ============================================================

  func refreshIfNeeded(force: Bool = false) {
    if !force, let lastScanDate, Date().timeIntervalSince(lastScanDate) < 60, !models.isEmpty {
      return
    }
    rescan(force: force)
  }

  func rescan(force: Bool = true) {
    guard !isScanning else { return }
    isScanning = true
    let root = storageRoot
    let customRoots = Self.defaultScanRoots()
    Task.detached(priority: .utility) {
      Self.adoptFoundModels(storageRoot: root, scanRoots: customRoots)
      let statuses = Self.collectStatuses(storageRoot: root)
      await MainActor.run {
        self.models = statuses
        self.lastScanDate = Date()
        self.isScanning = false
      }
    }
  }

  func removeModel(id: String) {
    let dir = Self.modelsDirectory(in: storageRoot)
    let fileName: String?
    if let spec = LocalASRModelSpec.spec(for: id) {
      fileName = spec.fileName
    } else if id.hasPrefix("file:") {
      fileName = String(id.dropFirst("file:".count))
    } else {
      fileName = nil
    }
    guard let fileName, !fileName.contains("/"), !fileName.contains("..") else { return }
    let target = dir.appendingPathComponent(fileName)
    // Removing a symbolic link deletes only the link in Rockshot/Models/ASR, never the external source file.
    try? FileManager.default.removeItem(at: target)
    models = Self.collectStatuses(storageRoot: storageRoot)
  }

  // ============================================================
  // MARK: - Model & Runner Resolution (Thread-Safe)
  // ============================================================

  nonisolated static func resolveModel(
    id: String,
    storageRoot: URL = defaultStorageRoot(),
    scanIfNeeded: Bool = true
  ) -> LocalASRResolvedModel? {
    let dir = modelsDirectory(in: storageRoot)
    if scanIfNeeded, !FileManager.default.fileExists(atPath: dir.path) {
      adoptFoundModels(storageRoot: storageRoot, scanRoots: defaultScanRoots())
    }

    if let spec = LocalASRModelSpec.spec(for: id) {
      let path = dir.appendingPathComponent(spec.fileName)
      if isInstalledFileValid(at: path, spec: spec) {
        return LocalASRResolvedModel(id: spec.id, engine: spec.engine, modelURL: path, mmprojURL: nil)
      }
      if scanIfNeeded {
        adoptFoundModels(storageRoot: storageRoot, scanRoots: defaultScanRoots())
        if isInstalledFileValid(at: path, spec: spec) {
          return LocalASRResolvedModel(id: spec.id, engine: spec.engine, modelURL: path, mmprojURL: nil)
        }
      }
      // Fallback: if Qwen3-ASR single-file GGUF is absent, check Capwise's split GGUF + mmproj pair.
      if spec.id == "qwen3-asr", let split = findCapwiseSplitQwenPair(), findLlamaServer() != nil {
        return LocalASRResolvedModel(id: spec.id, engine: .qwen3, modelURL: split.model, mmprojURL: split.mmproj)
      }
      return nil
    }

    if id.hasPrefix("file:") {
      let name = String(id.dropFirst("file:".count))
      guard !name.contains("/"), !name.contains(".."), let engine = engineKind(forFileName: name) else { return nil }
      let path = dir.appendingPathComponent(name)
      guard looksLikeModel(at: path, engine: engine) else { return nil }
      return LocalASRResolvedModel(id: id, engine: engine, modelURL: path, mmprojURL: nil)
    }
    return nil
  }

  nonisolated static func resolveAlignerURL(
    storageRoot: URL = defaultStorageRoot(),
    defaults: UserDefaults = .standard
  ) -> URL? {
    let alignEnabled = defaults.object(forKey: PreferencesKeys.asrAlignWordsEnabled) as? Bool ?? true
    guard alignEnabled, let spec = LocalASRModelSpec.spec(for: "qwen3-aligner") else { return nil }
    let url = modelsDirectory(in: storageRoot).appendingPathComponent(spec.fileName)
    return isInstalledFileValid(at: url, spec: spec) ? url : nil
  }

  nonisolated static func findCrispASR(storageRoot: URL = defaultStorageRoot()) -> URL? {
    let fm = FileManager.default
    let home = URL(fileURLWithPath: NSHomeDirectory())
    let searchDirs: [URL] = [
      binDirectory(in: storageRoot).appendingPathComponent("crispasr-\(crispASRVersion)"),
      home.appendingPathComponent("Library/Application Support/ai.qiaomu.subcast/bin/crispasr-\(crispASRVersion)"),
      home.appendingPathComponent("Library/Application Support/ai.qiaomu.subcast/bin"),
    ]
    for dir in searchDirs {
      if let found = findExecutable(named: "crispasr", under: dir, maxDepth: 3) {
        return found
      }
    }
    for fixed in ["/opt/homebrew/bin/crispasr", "/usr/local/bin/crispasr"] {
      if fm.isExecutableFile(atPath: fixed) {
        return URL(fileURLWithPath: fixed)
      }
    }
    return nil
  }

  nonisolated static func findWhisperCLI() -> URL? {
    for path in ["/opt/homebrew/bin/whisper-cli", "/usr/local/bin/whisper-cli"] {
      if FileManager.default.isExecutableFile(atPath: path) {
        return URL(fileURLWithPath: path)
      }
    }
    return nil
  }

  nonisolated static func findLlamaServer() -> URL? {
    let candidates = [
      "/Applications/Capwise.app/Contents/Helpers/llama-server/llama-server",
      "\(NSHomeDirectory())/Applications/Capwise.app/Contents/Helpers/llama-server/llama-server",
      "/opt/homebrew/bin/llama-server",
      "/usr/local/bin/llama-server",
    ]
    for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
      return URL(fileURLWithPath: path)
    }
    return nil
  }

  nonisolated static func findCapwiseSplitQwenPair() -> (model: URL, mmproj: URL)? {
    let dir = URL(fileURLWithPath: NSHomeDirectory())
      .appendingPathComponent("Library/Application Support/so.cap.desktop/transcription_models/qwen3-asr-0.6b")
    let model = dir.appendingPathComponent("Qwen3-ASR-0.6B-Q8_0.gguf")
    let mmproj = dir.appendingPathComponent("mmproj-Qwen3-ASR-0.6B-Q8_0.gguf")
    guard looksLikeModel(at: model, engine: .qwen3),
          FileManager.default.fileExists(atPath: mmproj.path)
    else { return nil }
    return (model, mmproj)
  }

  // ============================================================
  // MARK: - Resumable Downloads (HF Mirror + CrispASR Runner)
  // ============================================================

  func startDownload(modelID: String) {
    guard downloadTasks[modelID] == nil, let spec = LocalASRModelSpec.spec(for: modelID) else { return }
    errors[modelID] = nil
    downloads[modelID] = LocalASRDownloadState(fraction: 0, receivedBytes: 0, totalBytes: nil, statusText: nil)

    let root = storageRoot
    let mirrorFirst = UserDefaults.standard.object(forKey: PreferencesKeys.asrMirrorFirstEnabled) as? Bool ?? true

    downloadTasks[modelID] = Task { [weak self] in
      do {
        if (spec.engine == .qwen3 || spec.engine == .aligner || spec.engine == .whisper),
           Self.findCrispASR(storageRoot: root) == nil {
          try await Self.installCrispASR(storageRoot: root) { fraction in
            Task { @MainActor [weak self] in
              self?.downloads[modelID] = LocalASRDownloadState(
                fraction: fraction * 0.1,
                receivedBytes: 0,
                totalBytes: nil,
                statusText: "CrispASR"
              )
            }
          }
        }

        let dest = Self.modelsDirectory(in: root).appendingPathComponent(spec.fileName)
        try await Self.downloadModelFile(spec: spec, destination: dest, mirrorFirst: mirrorFirst) { received, total in
          let frac: Double
          if let total, total > 0 {
            frac = min(1.0, Double(received) / Double(total))
          } else {
            frac = min(0.99, Double(received) / Double(max(spec.sizeMB, 1) * 1_048_576))
          }
          Task { @MainActor [weak self] in
            self?.downloads[modelID] = LocalASRDownloadState(
              fraction: frac,
              receivedBytes: received,
              totalBytes: total,
              statusText: nil
            )
          }
        }

        await MainActor.run {
          guard let self else { return }
          self.downloads[modelID] = nil
          self.downloadTasks[modelID] = nil
          self.models = Self.collectStatuses(storageRoot: root)
        }
      } catch is CancellationError {
        await MainActor.run {
          self?.downloads[modelID] = nil
          self?.downloadTasks[modelID] = nil
        }
      } catch {
        await MainActor.run {
          self?.downloads[modelID] = nil
          self?.downloadTasks[modelID] = nil
          self?.errors[modelID] = error.localizedDescription
        }
      }
    }
  }

  func cancelDownload(modelID: String) {
    downloadTasks[modelID]?.cancel()
    downloadTasks[modelID] = nil
    downloads[modelID] = nil
  }

  nonisolated static func installCrispASR(
    storageRoot: URL = defaultStorageRoot(),
    progress: (@Sendable (Double) -> Void)? = nil
  ) async throws -> URL {
    if let existing = findCrispASR(storageRoot: storageRoot) { return existing }
    #if arch(arm64)
    let asset = "crispasr-macos-arm64.tar.gz"
    #else
    let asset = "crispasr-macos-x86_64.tar.gz"
    #endif
    let url = URL(string: "https://github.com/CrispStrobe/CrispASR/releases/download/\(crispASRVersion)/\(asset)")!
    let binDir = binDirectory(in: storageRoot)
    try FileManager.default.createDirectory(at: binDir, withIntermediateDirectories: true)
    let archive = binDir.appendingPathComponent(asset)
    defer { try? FileManager.default.removeItem(at: archive) }

    try await streamDownload(from: [url], to: archive) { received, total in
      if let total, total > 0 { progress?(Double(received) / Double(total)) }
    }

    let extractDir = binDir.appendingPathComponent("crispasr-\(crispASRVersion)", isDirectory: true)
    try? FileManager.default.removeItem(at: extractDir)
    try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

    let tar = Process()
    tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
    tar.arguments = ["-xzf", archive.path, "-C", extractDir.path]
    try tar.run()
    tar.waitUntilExit()
    guard tar.terminationStatus == 0,
          let binary = findExecutable(named: "crispasr", under: extractDir, maxDepth: 3)
    else {
      throw VideoEditorTranscriptError.failed("CrispASR installation failed")
    }
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
    return binary
  }

  nonisolated static func downloadModelFile(
    spec: LocalASRModelSpec,
    destination: URL,
    mirrorFirst: Bool,
    progress: (@Sendable (Int64, Int64?) -> Void)? = nil
  ) async throws {
    let hosts = mirrorFirst ? ["hf-mirror.com", "huggingface.co"] : ["huggingface.co", "hf-mirror.com"]
    let urls = hosts.compactMap { URL(string: "https://\($0)/\(spec.repo)/resolve/main/\(spec.fileName)") }
    try FileManager.default.createDirectory(
      at: destination.deletingLastPathComponent(),
      withIntermediateDirectories: true
    )
    try await streamDownload(from: urls, to: destination, expectedSHA256: spec.expectedSHA256, progress: progress)
  }

  private nonisolated static func streamDownload(
    from candidateURLs: [URL],
    to destination: URL,
    expectedSHA256: String? = nil,
    progress: (@Sendable (Int64, Int64?) -> Void)? = nil
  ) async throws {
    let partURL = destination.appendingPathExtension("part")
    var lastError: Error = URLError(.cannotLoadFromNetwork)

    for url in candidateURLs {
      try Task.checkCancellation()
      do {
        let existingSize = (try? FileManager.default.attributesOfItem(atPath: partURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        if existingSize > 0 {
          request.setValue("bytes=\(existingSize)-", forHTTPHeaderField: "Range")
        }

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200 ... 299).contains(http.statusCode) else {
          let code = (response as? HTTPURLResponse)?.statusCode ?? 0
          throw URLError(.badServerResponse, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }

        let isPartial = http.statusCode == 206 && existingSize > 0
        if !isPartial {
          FileManager.default.createFile(atPath: partURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: partURL)
        defer { try? handle.close() }
        if isPartial { try handle.seekToEnd() }

        let expectedTotal: Int64? = http.expectedContentLength > 0
          ? http.expectedContentLength + (isPartial ? existingSize : 0)
          : nil
        var received: Int64 = isPartial ? existingSize : 0
        var chunk = Data(capacity: 262_144)
        var lastReport = Date.distantPast

        for try await byte in bytes {
          chunk.append(byte)
          if chunk.count >= 262_144 {
            try Task.checkCancellation()
            try handle.write(contentsOf: chunk)
            received += Int64(chunk.count)
            chunk.removeAll(keepingCapacity: true)
            let now = Date()
            if now.timeIntervalSince(lastReport) >= 0.08 {
              lastReport = now
              progress?(received, expectedTotal)
            }
          }
        }
        if !chunk.isEmpty {
          try handle.write(contentsOf: chunk)
          received += Int64(chunk.count)
        }
        try handle.close()
        progress?(received, expectedTotal)

        if let expectedSHA256 {
          let actual = try sha256Hex(of: partURL)
          guard actual.lowercased() == expectedSHA256.lowercased() else {
            try? FileManager.default.removeItem(at: partURL)
            throw URLError(.cannotDecodeRawData, userInfo: [NSLocalizedDescriptionKey: "SHA-256 mismatch"])
          }
        }

        if FileManager.default.fileExists(atPath: destination.path) {
          try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: partURL, to: destination)
        return
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        lastError = error
      }
    }
    throw lastError
  }

  // ============================================================
  // MARK: - Internal Filesystem Scanner & Verification
  // ============================================================

  nonisolated static func adoptFoundModels(storageRoot: URL, scanRoots: [(url: URL, depth: Int)]) {
    let fm = FileManager.default
    let targetDir = modelsDirectory(in: storageRoot)
    try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
    let canonicalOwn = targetDir.resolvingSymlinksInPath().path

    var candidates: [URL] = []
    var budget = 40_000

    func walk(_ dir: URL, depth: Int) {
      guard budget > 0 else { return }
      guard let entries = try? fm.contentsOfDirectory(
        at: dir,
        includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey],
        options: []
      ) else { return }

      for entry in entries {
        budget -= 1
        if budget <= 0 { return }
        if entry.resolvingSymlinksInPath().path.hasPrefix(canonicalOwn) { continue }
        let name = entry.lastPathComponent
        let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
        let isSymlink = values?.isSymbolicLink == true
        let isDir = values?.isDirectory == true
        let isFile = values?.isRegularFile == true

        if (isFile || isSymlink), engineKind(forFileName: name) != nil {
          if !isSymlink || entry.path.contains("huggingface") || entry.path.contains("subcast") {
            candidates.append(entry)
          }
          continue
        }

        guard isDir, depth > 0 else { continue }
        let allowDotDir = name == ".cache" || name.hasPrefix("models--")
        if name.hasPrefix(".") && !allowDotDir { continue }
        if ["node_modules", "Caches", "Logs", "CrashReporter", "Photos", "MobileSync", "DerivedData"].contains(name) {
          continue
        }
        walk(entry, depth: depth - 1)
      }
    }

    for (root, depth) in scanRoots {
      walk(root, depth: depth)
    }

    for source in candidates {
      let name = source.lastPathComponent
      guard let engine = engineKind(forFileName: name) else { continue }
      let resolvedSource = source.resolvingSymlinksInPath()
      let destination = targetDir.appendingPathComponent(name)
      guard !fm.fileExists(atPath: destination.path),
            looksLikeModel(at: resolvedSource, engine: engine)
      else { continue }

      // CrispASR requires the single-file Qwen3-ASR GGUF; skip split llama.cpp folders that carry mmproj-*.gguf.
      if engine == .qwen3, hasSiblingMMProj(in: resolvedSource.deletingLastPathComponent()) {
        continue
      }
      try? fm.createSymbolicLink(at: destination, withDestinationURL: resolvedSource)
    }
  }

  nonisolated static func collectStatuses(storageRoot: URL) -> [LocalASRModelStatus] {
    let dir = modelsDirectory(in: storageRoot)
    var list: [LocalASRModelStatus] = LocalASRModelSpec.catalog.map { spec in
      let url = dir.appendingPathComponent(spec.fileName)
      let valid = isInstalledFileValid(at: url, spec: spec)
      if !valid, spec.id == "qwen3-asr", let split = findCapwiseSplitQwenPair(), findLlamaServer() != nil {
        return LocalASRModelStatus(
          id: spec.id,
          name: spec.name,
          engine: spec.engine,
          fileName: split.model.lastPathComponent,
          sizeMB: spec.sizeMB,
          note: spec.note,
          isInstalled: true,
          fileURL: split.model,
          linkedFromApp: "Capwise"
        )
      }
      return LocalASRModelStatus(
        id: spec.id,
        name: spec.name,
        engine: spec.engine,
        fileName: spec.fileName,
        sizeMB: spec.sizeMB,
        note: spec.note,
        isInstalled: valid,
        fileURL: valid ? url : nil,
        linkedFromApp: valid ? sourceAppLabel(for: url) : nil
      )
    }

    let knownFiles = Set(LocalASRModelSpec.catalog.map(\.fileName))
    if let entries = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
      for entry in entries.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
        let name = entry.lastPathComponent
        guard !knownFiles.contains(name),
              let engine = engineKind(forFileName: name),
              engine != .aligner,
              looksLikeModel(at: entry, engine: engine)
        else { continue }
        let sizeBytes = (try? FileManager.default.attributesOfItem(atPath: entry.resolvingSymlinksInPath().path)[.size] as? NSNumber)?.intValue ?? 0
        let cleanLabel = name
          .replacingOccurrences(of: "ggml-", with: "")
          .replacingOccurrences(of: ".bin", with: "")
          .replacingOccurrences(of: ".gguf", with: "")
        list.append(LocalASRModelStatus(
          id: "file:\(name)",
          name: engine == .qwen3 ? "Qwen3-ASR (\(cleanLabel))" : "Whisper \(cleanLabel)",
          engine: engine,
          fileName: name,
          sizeMB: max(1, sizeBytes / 1_048_576),
          note: "",
          isInstalled: true,
          fileURL: entry,
          linkedFromApp: sourceAppLabel(for: entry) ?? "Mac"
        ))
      }
    }
    return list
  }

  nonisolated static func engineKind(forFileName name: String) -> LocalASREngineKind? {
    let lower = name.lowercased()
    if lower == "qwen3-forced-aligner-0.6b-q4_k.gguf" || (lower.contains("forced-aligner") && lower.hasSuffix(".gguf")) {
      return .aligner
    }
    if lower.hasPrefix("qwen3-asr") && lower.hasSuffix(".gguf") {
      return .qwen3
    }
    if lower.hasPrefix("ggml-") && lower.hasSuffix(".bin") && !lower.contains("silero") && !lower.contains("vad") {
      return .whisper
    }
    return nil
  }

  nonisolated static func looksLikeModel(at url: URL, engine: LocalASREngineKind) -> Bool {
    let resolved = url.resolvingSymlinksInPath()
    guard let attrs = try? FileManager.default.attributesOfItem(atPath: resolved.path),
          let size = (attrs[.size] as? NSNumber)?.uint64Value
    else { return false }

    switch engine {
    case .aligner:
      guard size == 529_001_216 else { return false }
    case .qwen3:
      guard size >= 300 * 1_048_576 else { return false }
    case .whisper:
      guard size >= 30 * 1_048_576 else { return false }
    }

    guard let handle = try? FileHandle(forReadingFrom: resolved),
          let header = try? handle.read(upToCount: 4),
          header.count == 4
    else { return false }
    try? handle.close()

    let magic = String(decoding: header, as: UTF8.self)
    switch engine {
    case .qwen3, .aligner:
      return magic == "GGUF"
    case .whisper:
      return magic == "lmgg" || magic == "ggjt" || magic == "GGUF"
    }
  }

  private nonisolated static func isInstalledFileValid(at url: URL, spec: LocalASRModelSpec) -> Bool {
    if let exact = spec.exactByteCount {
      let resolved = url.resolvingSymlinksInPath()
      guard let size = (try? FileManager.default.attributesOfItem(atPath: resolved.path)[.size] as? NSNumber)?.uint64Value,
            size == exact
      else { return false }
    }
    return looksLikeModel(at: url, engine: spec.engine)
  }

  private nonisolated static func hasSiblingMMProj(in directory: URL) -> Bool {
    guard let items = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return false }
    return items.contains { $0.lowercased().hasPrefix("mmproj") }
  }

  private nonisolated static func sourceAppLabel(for url: URL) -> String? {
    guard let dest = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { return nil }
    let full = dest.hasPrefix("/")
      ? dest
      : url.deletingLastPathComponent().appendingPathComponent(dest).standardizedFileURL.path
    if full.contains("ai.qiaomu.subcast") { return "SubCast" }
    if full.contains("so.cap.desktop") { return "Capwise" }
    if full.contains("Screen Studio") { return "Screen Studio" }
    if full.contains("huggingface") { return "Hugging Face" }
    for marker in ["Application Support/", "Containers/", "Group Containers/"] {
      if let range = full.range(of: marker) {
        let tail = full[range.upperBound...]
        if let app = tail.split(separator: "/").first {
          return String(app)
        }
      }
    }
    return URL(fileURLWithPath: full).deletingLastPathComponent().lastPathComponent
  }

  private nonisolated static func defaultScanRoots() -> [(url: URL, depth: Int)] {
    let home = URL(fileURLWithPath: NSHomeDirectory())
    var roots: [(URL, Int)] = [
      (home.appendingPathComponent("Library/Application Support/ai.qiaomu.subcast/models"), 2),
      (home.appendingPathComponent("Library/Application Support/Screen Studio"), 3),
      (home.appendingPathComponent("Library/Application Support"), 3),
      (home.appendingPathComponent(".cache/huggingface/hub"), 5),
      (home.appendingPathComponent("whisper.cpp/models"), 1),
      (home.appendingPathComponent("Downloads"), 1),
    ]
    let fm = FileManager.default
    for containerBase in ["Library/Containers", "Library/Group Containers"] {
      let base = home.appendingPathComponent(containerBase)
      if let entries = try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
        for entry in entries {
          roots.append((entry.appendingPathComponent("Data/Library/Application Support"), 3))
          roots.append((entry.appendingPathComponent("Library/Application Support"), 3))
        }
      }
    }
    return roots
  }

  private nonisolated static func findExecutable(named name: String, under directory: URL, maxDepth: Int) -> URL? {
    let fm = FileManager.default
    let direct = directory.appendingPathComponent(name)
    if fm.isExecutableFile(atPath: direct.path) { return direct }
    guard maxDepth > 0,
          let entries = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])
    else { return nil }
    for entry in entries {
      if entry.lastPathComponent == name, fm.isExecutableFile(atPath: entry.path) {
        return entry
      }
      if (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
         let nested = findExecutable(named: name, under: entry, maxDepth: maxDepth - 1) {
        return nested
      }
    }
    return nil
  }

  private nonisolated static func sha256Hex(of fileURL: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: fileURL)
    defer { try? handle.close() }
    var hasher = SHA256()
    while let data = try handle.read(upToCount: 1_048_576), !data.isEmpty {
      hasher.update(data: data)
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }
}
