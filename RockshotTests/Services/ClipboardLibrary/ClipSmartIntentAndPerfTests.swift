//
//  ClipSmartIntentAndPerfTests.swift
//  RockshotTests
//
//  [INPUT]: ClipSmartIntentEngine, ClipLibraryStore (FTS5), OCRStructuredCache, ClipThumbnailCache
//  [OUTPUT]: ClipSmartIntentAndPerfTests（灵动意图引擎、零异常算式求值、FTS5 全文索引触发器与内存回收单测）
//  [POS]: 覆盖新增智能交互、检索索引一致性与内存回收行为的回归测试。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import GRDB
import XCTest
@testable import Rockshot

@MainActor
final class ClipSmartIntentAndPerfTests: XCTestCase {
  private static var retainedStores: [ClipLibraryStore] = []

  func testCleanTrackingURLStripsTrackersAndPreservesBusinessParams() {
    let dirty = "https://rockshot.qiaomu.ai/pricing?plan=pro&utm_source=twitter&utm_medium=social&fbclid=IwAR123&spm=a21bo.2017#faq"
    let cleaned = ClipSmartIntentEngine.cleanTrackingURL(dirty)
    XCTAssertNotNil(cleaned)
    XCTAssertEqual(cleaned?.strippedCount, 4)
    XCTAssertEqual(cleaned?.url, "https://rockshot.qiaomu.ai/pricing?plan=pro#faq")

    // Pure URL without tracking params returns nil (no noise)
    XCTAssertNil(ClipSmartIntentEngine.cleanTrackingURL("https://rockshot.qiaomu.ai/docs?page=2"))
  }

  func testMaskSensitiveCredentialsMasksAPIKeysWithoutDestroyingContext() {
    let secretText = "export OPENAI_API_KEY=sk-proj-AbCdEfGhIjKlMnOpQrStUvWxYz123456"
    let item = makeClipItem(secretText, kind: .code)
    XCTAssertTrue(ClipSmartIntentEngine.hasHighRiskSecret(item))

    let masked = ClipSmartIntentEngine.maskSensitiveCredentials(in: secretText)
    XCTAssertNotNil(masked)
    XCTAssertGreaterThanOrEqual(masked?.secretCount ?? 0, 1)
    XCTAssertFalse(masked?.maskedText.contains("AbCdEfGhIjKlMnOpQrStUvWxYz") ?? true)
    XCTAssertTrue(masked?.maskedText.contains("••••") ?? false)
  }

  func testUnixTimestampAndJWTAndJSONInsights() throws {
    let ts = ClipSmartIntentEngine.decodeUnixTimestamp("1765000000")
    XCTAssertNotNil(ts)
    XCTAssertTrue(ts?.iso8601.hasPrefix("2025-12-") == true)
    XCTAssertNil(ClipSmartIntentEngine.decodeUnixTimestamp("12345"))

    // Build a valid 3-part JWT with {"sub":"joe","role":"admin"}
    let header = Data("{\"alg\":\"HS256\"}".utf8).base64EncodedString()
    let payload = Data("{\"role\":\"admin\",\"sub\":\"joe\"}".utf8).base64EncodedString()
    let jwt = "\(header).\(payload).sig123456"
    let decodedJWT = try XCTUnwrap(ClipSmartIntentEngine.decodeJWTPayload(jwt))
    XCTAssertTrue(decodedJWT.contains("\"sub\" : \"joe\""))

    let compactJSON = "{\"z\":1,\"a\":[true,false]}"
    let pretty = try XCTUnwrap(ClipSmartIntentEngine.toggleJSONFormatting(compactJSON))
    XCTAssertFalse(pretty.isMinifying)
    XCTAssertTrue(pretty.output.contains("\n"))

    let minified = try XCTUnwrap(ClipSmartIntentEngine.toggleJSONFormatting(pretty.output))
    XCTAssertTrue(minified.isMinifying)
    XCTAssertEqual(minified.output, "{\"a\":[true,false],\"z\":1}")
  }

  func testSafeMathEvaluatorHandlesValidAndIncompleteExpressionsWithoutCrashing() {
    XCTAssertEqual(ClipSmartIntentEngine.evaluateQuickQuery("= 160.1 / 5")?.formattedResult, "32.02")
    XCTAssertEqual(ClipSmartIntentEngine.evaluateQuickQuery("(1920 * 1080 * 4) / 1048576")?.formattedResult, "7.910156")
    XCTAssertEqual(ClipSmartIntentEngine.evaluateQuickQuery("0xFF00")?.formattedResult, "65280")

    // Incomplete or division-by-zero or dates must return nil cleanly (never crash)
    XCTAssertNil(ClipSmartIntentEngine.evaluateQuickQuery("= 12 + "))
    XCTAssertNil(ClipSmartIntentEngine.evaluateQuickQuery("100 / 0"))
    XCTAssertNil(ClipSmartIntentEngine.evaluateQuickQuery("2026-12-06"))
    XCTAssertNil(ClipSmartIntentEngine.evaluateQuickQuery(">1000"))
  }

  func testOCRMatchSnippetExtractsContextAroundMatchedKeyword() {
    let record = ClipRecord(
      id: UUID(), kind: .image, title: "2560 × 1440", plainText: nil,
      ocrText: "商户名称：向阳乔木科技 发票号码：NO.88482026 金额：¥328.00",
      contentHash: "h1", sourceAppBundleID: nil, sourceAppName: nil,
      createdAt: Date(), lastUsedAt: Date(), useCount: 0, isFavorite: false,
      tagsStorage: "", byteSize: 1024, imageWidth: 2560, imageHeight: 1440, filePaths: nil
    )
    let snippet = ClipSmartIntentEngine.ocrMatchSnippet(for: .clip(record), highlightWords: ["88482026"])
    XCTAssertNotNil(snippet)
    XCTAssertTrue(snippet?.contains("88482026") == true)
  }

  func testExternalDatabaseMutationIsReconciledIncludingCaptureTextsAndFavorites() throws {
    let dir = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotSyncTest-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }

    let db = try DatabaseManager.openDatabase(at: dir.appendingPathComponent("sync.db"))
    defer { try? db.dbPool.close() }
    let store = ClipLibraryStore(
      dbPool: db.dbPool,
      payloads: ClipPayloadStore(rootURL: dir.appendingPathComponent("payloads", isDirectory: true))
    )
    Self.retainedStores.append(store)

    let captureID = UUID()
    try db.dbPool.write { conn in
      try conn.execute(
        sql: "INSERT INTO captureTextIndex (captureID, text, indexedAt) VALUES (?, ?, ?)",
        arguments: [captureID, "External CLI OCR text", Date()]
      )
      try conn.execute(
        sql: "INSERT INTO captureFavorite (captureID, createdAt) VALUES (?, ?)",
        arguments: [captureID, Date()]
      )
    }

    store.refreshRecords()
    XCTAssertEqual(store.captureTexts[captureID], "External CLI OCR text")
    XCTAssertTrue(store.favoriteCaptureIDs.contains(captureID))
  }

  private func makeClipItem(_ text: String, kind: ClipKind) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: kind, title: String(text.prefix(80)), plainText: text, ocrText: nil,
      contentHash: UUID().uuidString, sourceAppBundleID: nil, sourceAppName: nil,
      createdAt: Date(), lastUsedAt: Date(), useCount: 0, isFavorite: false,
      tagsStorage: "", byteSize: Int64(text.utf8.count), imageWidth: nil, imageHeight: nil, filePaths: nil
    ))
  }
}
