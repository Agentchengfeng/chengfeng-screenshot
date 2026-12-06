//
//  LocalASRAndModelHubTests.swift
//  RockshotTests
//
/**
 * [INPUT]: depends on LocalASRModelManager, Qwen3ASREngine, CloudASREngine, FreeWebTranslator, ClipVisualStyle, RockshotConfigurationExporter/Importer, and XCTest
 * [OUTPUT]: provides LocalASRAndModelHubTests verifying GGUF/GGML magic checks, zero-copy symlink discovery, CrispASR & Cloud ASR JSON parsing, FreeWebTranslator anchor parsing, Clipboard video helpers, and TOML config sync
 * [POS]: unit test suite inside RockshotTests/Services/Media
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import XCTest
@testable import Rockshot

@MainActor
final class LocalASRAndModelHubTests: XCTestCase {
  private var tempDir: URL!
  private var suiteName: String!
  private var defaults: UserDefaults!

  override func setUpWithError() throws {
    tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("asr-hub-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    suiteName = "LocalASRAndModelHubTests.\(UUID().uuidString)"
    defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
  }

  override func tearDownWithError() throws {
    if let suiteName {
      defaults?.removePersistentDomain(forName: suiteName)
    }
    if let tempDir {
      try? FileManager.default.removeItem(at: tempDir)
    }
  }

  func testZeroCopySymlinkDiscoveryAndSafeRemovalPreservesExternalModel() throws {
    let externalDir = tempDir.appendingPathComponent("Application Support/Screen Studio/models", isDirectory: true)
    let storageRoot = tempDir.appendingPathComponent("Rockshot/Models", isDirectory: true)
    try FileManager.default.createDirectory(at: externalDir, withIntermediateDirectories: true)

    // Create a sparse >30 MB fake Whisper GGML file starting with "lmgg".
    let fakeWhisper = externalDir.appendingPathComponent("ggml-base-q5_1.bin")
    FileManager.default.createFile(atPath: fakeWhisper.path, contents: Data("lmgg".utf8))
    let handle = try FileHandle(forWritingTo: fakeWhisper)
    try handle.truncate(atOffset: 35 * 1_048_576)
    try handle.close()

    XCTAssertTrue(LocalASRModelManager.looksLikeModel(at: fakeWhisper, engine: .whisper))
    XCTAssertFalse(LocalASRModelManager.looksLikeModel(at: fakeWhisper, engine: .qwen3))

    LocalASRModelManager.adoptFoundModels(storageRoot: storageRoot, scanRoots: [(externalDir, 1)])
    let statuses = LocalASRModelManager.collectStatuses(storageRoot: storageRoot)
    let baseModel = try XCTUnwrap(statuses.first { $0.id == "whisper-base" })
    XCTAssertTrue(baseModel.isInstalled)
    XCTAssertEqual(baseModel.linkedFromApp, "Screen Studio")

    let manager = LocalASRModelManager(storageRoot: storageRoot)
    manager.removeModel(id: "whisper-base")
    XCTAssertFalse(manager.models.first(where: { $0.id == "whisper-base" })?.isInstalled ?? true)
    // Original file in Screen Studio MUST remain untouched.
    XCTAssertTrue(FileManager.default.fileExists(atPath: fakeWhisper.path))
  }

  func testCrispASRWordLevelJSONAndControlTagStripping() {
    let json: [String: Any] = [
      "transcription": [
        [
          "offsets": ["from": 200, "to": 1400],
          "text": "<|zh|><|Speech|>你好，世界。",
          "words": [
            ["text": "你", "offsets": ["from": 200, "to": 420]],
            ["text": "好", "offsets": ["from": 420, "to": 700]],
            ["text": "世", "offsets": ["from": 800, "to": 1050]],
            ["text": "界", "offsets": ["from": 1050, "to": 1400]],
          ],
        ],
      ],
    ]

    let words = Qwen3ASREngine.parseCrispJSON(json, chunkOffset: 10.0, chunkEnd: 12.0)
    XCTAssertEqual(words.map(\.text), ["你", "好，", "世", "界。"])
    XCTAssertEqual(words[0].start, 10.2, accuracy: 0.001)
    XCTAssertEqual(words[3].end, 11.4, accuracy: 0.001)
  }

  func testCloudASRResponsesParseDoubaoAndOpenAIVerboseAndPlainJSON() throws {
    let doubaoData = try JSONSerialization.data(withJSONObject: [
      "result": [
        "utterances": [
          [
            "start_time": 500,
            "end_time": 1500,
            "text": "Hello cloud",
            "words": [
              ["text": "Hello", "start_time": 500, "end_time": 950],
              ["text": "cloud", "start_time": 980, "end_time": 1500],
            ],
          ],
        ],
      ],
    ])
    let doubaoWords = try CloudASREngine.parseDoubaoResponse(doubaoData, chunkStart: 5.0, chunkEnd: 8.0)
    XCTAssertEqual(doubaoWords.map(\.text), ["Hello", "cloud"])
    XCTAssertEqual(doubaoWords[0].start, 5.5, accuracy: 0.001)

    let plainJSON = try JSONSerialization.data(withJSONObject: ["text": "<|en|>Fast subtitle test."])
    let plainWords = try CloudASREngine.parseOpenAIResponse(plainJSON, chunkStart: 2.0, chunkEnd: 5.0)
    XCTAssertEqual(plainWords.map(\.text), ["Fast", "subtitle", "test."])
    XCTAssertEqual(plainWords.first?.start ?? 0, 2.0, accuracy: 0.001)
    XCTAssertEqual(plainWords.last?.end ?? 0, 5.0, accuracy: 0.001)
  }

  func testFreeWebTranslatorParsesMergedAndFullWidthAnchors() {
    let raw = "[0] 第一句字幕\n换行合并了 【 1 】 第二句字幕 [2] 第三句字幕"
    let parsed = FreeWebTranslator.parseAnchored(raw, expectedCount: 3)
    XCTAssertEqual(parsed, ["第一句字幕 换行合并了", "第二句字幕", "第三句字幕"])
    XCTAssertNil(FreeWebTranslator.parseAnchored("[0] 只有一句", expectedCount: 2))
  }

  func testClipboardVideoDetectionAndDurationFormatting() throws {
    let videoFile = tempDir.appendingPathComponent("demo.mp4")
    try Data("mp4".utf8).write(to: videoFile)

    let record = ClipRecord(
      id: UUID(),
      kind: .file,
      title: "demo.mp4",
      plainText: nil,
      ocrText: nil,
      contentHash: "h1",
      sourceAppBundleID: "com.apple.finder",
      sourceAppName: "Finder",
      createdAt: Date(),
      lastUsedAt: Date(),
      useCount: 1,
      isFavorite: false,
      tagsStorage: "",
      byteSize: 1024,
      imageWidth: nil,
      imageHeight: nil,
      filePaths: videoFile.path
    )
    let item = ClipFeedItem.clip(record)
    XCTAssertTrue(ClipVisualStyle.isVideo(item))
    XCTAssertEqual(ClipVisualStyle.videoURL(of: item), videoFile)
    XCTAssertEqual(ClipVisualStyle.formatDuration(74.2), "1:14")
    XCTAssertEqual(ClipVisualStyle.formatDuration(3665), "1:01:05")
  }

  func testTOMLConfigurationRoundTripsAutoPreparationAndModelHubKeys() {
    VideoEditorAutoPreparationPreferences.setAutoZoomEnabled(false, defaults: defaults)
    VideoEditorAutoPreparationPreferences.setAutoZoomStyle(.subtle, defaults: defaults)
    VideoEditorAutoPreparationPreferences.setAutoCaptionsEnabled(false, defaults: defaults)
    defaults.set("local:qwen3-asr", forKey: PreferencesKeys.videoEditorCaptionRecognizer)
    defaults.set("cli:antigravity", forKey: PreferencesKeys.aiGlobalDefaultProvider)

    let exported = RockshotConfigurationExporter.exportTOML(defaults: defaults)
    XCTAssertTrue(exported.contains("video_editor_auto_zoom = false"))
    XCTAssertTrue(exported.contains("video_editor_auto_zoom_style = \"subtle\""))
    XCTAssertTrue(exported.contains("video_editor_caption_recognizer = \"local:qwen3-asr\""))
    XCTAssertTrue(exported.contains("global_default_provider = \"cli:antigravity\""))

    let targetSuite = "LocalASRAndModelHubTests.Import.\(UUID().uuidString)"
    let importedDefaults = UserDefaults(suiteName: targetSuite)!
    defer { importedDefaults.removePersistentDomain(forName: targetSuite) }

    let result = RockshotConfigurationImporter.importTOML(exported, defaults: importedDefaults)
    XCTAssertFalse(result.issues.contains { $0.severity == .error })
    XCTAssertFalse(VideoEditorAutoPreparationPreferences.isAutoZoomEnabled(defaults: importedDefaults))
    XCTAssertEqual(VideoEditorAutoPreparationPreferences.autoZoomStyle(defaults: importedDefaults), .subtle)
    XCTAssertFalse(VideoEditorAutoPreparationPreferences.isAutoCaptionsEnabled(defaults: importedDefaults))
    XCTAssertEqual(importedDefaults.string(forKey: PreferencesKeys.videoEditorCaptionRecognizer), "local:qwen3-asr")
    XCTAssertEqual(importedDefaults.string(forKey: PreferencesKeys.aiGlobalDefaultProvider), "cli:antigravity")
  }
}
