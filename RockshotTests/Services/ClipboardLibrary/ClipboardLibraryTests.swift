//
//  ClipboardLibraryTests.swift
//  RockshotTests
//
//  [INPUT]: Rockshot 的 ClipboardLibrary 服务（分类、搜索、变换、存储、存盘、监听采集）
//  [OUTPUT]: ClipClassifierTests / ClipSearchQueryTests / ClipTextTransformTests / ClipLibraryStoreTests / ClipboardMonitorCaptureTests
//  [POS]: 剪贴板历史的单元与集成测试。存储测试使用独立的临时数据库和目录，不碰用户数据。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import GRDB
import XCTest
@testable import Rockshot

// ============================================================
// MARK: - Helpers
// ============================================================

private func snapshot(
  text: String? = nil,
  extraTypes: [ClipRepresentation] = [],
  files: [URL] = [],
  source: String? = nil
) -> ClipboardSnapshot {
  var reps: [ClipRepresentation] = []
  if let text { reps.append(ClipRepresentation(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))) }
  reps += extraTypes
  for url in files {
    reps.append(ClipRepresentation(type: NSPasteboard.PasteboardType.fileURL.rawValue, data: Data(url.absoluteString.utf8)))
  }
  return ClipboardSnapshot(
    items: [reps],
    plainText: text,
    fileURLs: files,
    hasImageData: extraTypes.contains { ClipboardSnapshotReader.imageTypes.contains($0.type) },
    hasRichText: extraTypes.contains { ClipboardSnapshotReader.richTextTypes.contains($0.type) },
    imageSize: nil,
    sourceAppBundleID: source,
    sourceAppName: source.map { _ in "Xcode" }
  )
}

// ============================================================
// MARK: - Classifier
// ============================================================

@MainActor
final class ClipClassifierTests: XCTestCase {
  func testColors() {
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "#7B5CFF")), .color)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "rgb(12, 34, 56)")), .color)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "hsl(210, 50%, 40%)")), .color)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "#fff")), .color)
  }

  func testDigitsAreNotColors() {
    XCTAssertNil(ClipColorParser.parse("123456"))
    XCTAssertNil(ClipColorParser.parse("fff"))
    XCTAssertNotNil(ClipColorParser.parse("7B5CFF"))
  }

  func testLinks() {
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "https://designnotes.blog/morning-light")), .link)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "www.apple.com")), .link)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "obsidian://open?vault=a")), .link)
    XCTAssertNotEqual(ClipClassifier.classify(snapshot(text: "see https://a.com today")), .link)
  }

  func testCode() {
    let swift = """
    func fetchUser(id: UUID) async throws -> User {
        let request = Request.get("/users/\\(id)")
        return try await api.send(request)
    }
    """
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: swift)), .code)
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "brew install ffmpeg", source: "com.apple.Terminal")), .code)
  }

  func testProseIsText() {
    let prose = "Hey Tom — following up on the proposal. The deck is attached and the numbers are final, let me know what you think."
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: prose)), .text)
  }

  func testRichText() {
    let rtf = ClipRepresentation(type: NSPasteboard.PasteboardType.rtf.rawValue, data: Data("{\\rtf1 hi}".utf8))
    XCTAssertEqual(ClipClassifier.classify(snapshot(text: "hi there", extraTypes: [rtf])), .richText)
  }

  func testFiles() {
    let pdf = URL(fileURLWithPath: "/tmp/Invoice_2026-0184.pdf")
    let png = URL(fileURLWithPath: "/tmp/highlands.png")
    XCTAssertEqual(ClipClassifier.classify(snapshot(files: [pdf])), .file)
    XCTAssertEqual(ClipClassifier.classify(snapshot(files: [png])), .image)
    XCTAssertEqual(ClipTitleBuilder.title(for: snapshot(files: [pdf, png]), kind: .file), "Invoice_2026-0184.pdf +1")
  }
}

// ============================================================
// MARK: - Search
// ============================================================

@MainActor
final class ClipSearchQueryTests: XCTestCase {
  private func record(_ text: String, kind: ClipKind, tags: [String] = [], favorite: Bool = false, app: String? = nil) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: kind, title: text, plainText: text, ocrText: nil, contentHash: UUID().uuidString,
      sourceAppBundleID: app.map { "com.example.\($0.lowercased())" }, sourceAppName: app,
      createdAt: Date(), lastUsedAt: Date(), useCount: 0, isFavorite: favorite,
      tagsStorage: ClipRecord.encodeTags(tags), byteSize: 0, imageWidth: nil, imageHeight: nil, filePaths: nil
    ))
  }

  func testParsesTokens() {
    let query = ClipSearchQuery("#Design type:png from:Safari is:fav Sunset")
    XCTAssertEqual(query.tokens, [.tag("design"), .type("png"), .from("safari"), .favorite, .word("sunset")])
  }

  func testMatching() {
    let item = record("Café menu", kind: .text, tags: ["design"], favorite: true, app: "Notes")
    XCTAssertTrue(ClipSearchQuery("#design").matches(item))
    XCTAssertTrue(ClipSearchQuery("cafe").matches(item), "diacritic-insensitive")
    XCTAssertTrue(ClipSearchQuery("type:text from:notes is:fav").matches(item))
    XCTAssertFalse(ClipSearchQuery("#code").matches(item))
    XCTAssertFalse(ClipSearchQuery("type:link").matches(item))
    XCTAssertFalse(ClipSearchQuery("menu dinner").matches(item), "every word must match")
  }

  func testCategories() {
    let link = record("https://a.com", kind: .link)
    XCTAssertTrue(ClipFeedCategory.link.contains(link))
    XCTAssertFalse(ClipFeedCategory.captures.contains(link))
    XCTAssertTrue(ClipFeedCategory.text.contains(record("x", kind: .richText)))
  }

  func testTagNormalization() {
    XCTAssertEqual(ClipRecord.encodeTags(["#Design", "design", " my tag ", ""]), ",design,my-tag,")
  }

  private func fileRecord(_ paths: [String]) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: .file, title: paths[0], plainText: nil, ocrText: nil, contentHash: UUID().uuidString,
      sourceAppBundleID: nil, sourceAppName: nil, createdAt: Date(), lastUsedAt: Date(), useCount: 0,
      isFavorite: false, tagsStorage: "", byteSize: 0, imageWidth: nil, imageHeight: nil,
      filePaths: paths.joined(separator: "\n")
    ))
  }

  func testFileFamilies() {
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/report.PDF")), .pdf)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/plan.docx")), .document)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/budget.xlsx")), .spreadsheet)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/deck.key")), .presentation)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/index.html")), .webpage)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/clip.mp4")), .video)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/song.mp3")), .audio)
    XCTAssertEqual(ClipFileFamily.of(URL(fileURLWithPath: "/a/src.zip")), .archive)
    XCTAssertEqual(ClipFileFamily.of([URL(fileURLWithPath: "/a.pdf"), URL(fileURLWithPath: "/b.mp4")]), .other)
  }

  func testFileCategories() {
    let video = fileRecord(["/a/clip.mov"])
    XCTAssertTrue(ClipFeedCategory.video.contains(video))
    XCTAssertFalse(ClipFeedCategory.file.contains(video), "media is not counted as a file")

    let pdf = fileRecord(["/a/report.pdf"])
    XCTAssertTrue(ClipFeedCategory.file.contains(pdf))
    XCTAssertTrue(ClipFeedCategory.pdf.contains(pdf))
    XCTAssertFalse(ClipFeedCategory.document.contains(pdf))
    XCTAssertTrue(ClipSearchQuery("type:excel").matches(fileRecord(["/a/b.xlsx"])))
  }

  func testCaptureCategoriesIncludeImageAndVideo() {
    let screenshot = ClipFeedItem.capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/shot.png", fileName: "shot.png",
        captureType: .screenshot, fileSize: 100, capturedAt: Date(),
        width: 100, height: 100, duration: nil, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: nil,
      isFavorite: true
    )
    XCTAssertEqual(
      ClipFeedCategory.memberships(of: screenshot),
      [.all, .captures, .image, .favorites]
    )

    let gif = ClipFeedItem.capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/anim.gif", fileName: "anim.gif",
        captureType: .gif, fileSize: 100, capturedAt: Date(),
        width: 100, height: 100, duration: nil, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: nil,
      isFavorite: false
    )
    XCTAssertEqual(ClipFeedCategory.memberships(of: gif), [.all, .captures, .image])

    let video = ClipFeedItem.capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/rec.mov", fileName: "rec.mov",
        captureType: .video, fileSize: 100, capturedAt: Date(),
        width: 100, height: 100, duration: 2, thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: nil,
      isFavorite: false
    )
    XCTAssertEqual(ClipFeedCategory.memberships(of: video), [.all, .captures, .video])
  }
}

// ============================================================
// MARK: - Transforms
// ============================================================

final class ClipTextTransformTests: XCTestCase {
  func testCaseTransforms() {
    XCTAssertEqual(ClipTextTransform.snakeCase.apply("fetchUser ID value"), "fetch_user_id_value")
    XCTAssertEqual(ClipTextTransform.camelCase.apply("hello world_again"), "helloWorldAgain")
    XCTAssertEqual(ClipTextTransform.noWhitespace.apply(" a b\tc\n"), "abc")
  }

  func testBase64RoundTrip() {
    let encoded = ClipTextTransform.base64Encode.apply("hello world")
    XCTAssertEqual(encoded, "aGVsbG8gd29ybGQ=")
    XCTAssertEqual(ClipTextTransform.base64Decode.apply("aGVsbG8gd29ybGQ"), "hello world")
    XCTAssertNil(ClipTextTransform.base64Decode.apply("%%%"))
  }

  func testJSON() {
    XCTAssertEqual(ClipTextTransform.prettyJSON.apply("{\"b\":1,\"a\":[1,2]}"), "{\n  \"a\" : [\n    1,\n    2\n  ],\n  \"b\" : 1\n}")
    XCTAssertNil(ClipTextTransform.prettyJSON.apply("not json"))
  }
}

// ============================================================
// MARK: - Store
// ============================================================

@MainActor
final class ClipLibraryStoreTests: XCTestCase {
  private var directory: URL!
  private var store: ClipLibraryStore!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotTests_ClipLibrary_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let manager = try DatabaseManager.openDatabase(at: directory.appendingPathComponent("test.db"))
    store = ClipLibraryStore(
      dbPool: manager.dbPool,
      payloads: ClipPayloadStore(rootURL: directory.appendingPathComponent("payloads", isDirectory: true))
    )
  }

  override func tearDownWithError() throws {
    store = nil
    try? FileManager.default.removeItem(at: directory)
  }

  func testIngestStoresRecordAndPayload() throws {
    let record = try XCTUnwrap(store.ingest(snapshot(text: "#7B5CFF")))
    XCTAssertEqual(record.kind, .color)
    XCTAssertEqual(try store.fetchRecords().count, 1)
    let reps = store.payloads.load(id: record.id)
    XCTAssertEqual(reps.first?.first?.data, Data("#7B5CFF".utf8))
  }

  func testSameContentIsDeduplicated() throws {
    let first = try XCTUnwrap(store.ingest(snapshot(text: "same"), now: Date(timeIntervalSince1970: 100)))
    let second = try XCTUnwrap(store.ingest(snapshot(text: "same"), now: Date(timeIntervalSince1970: 200)))
    XCTAssertEqual(first.id, second.id)
    let records = try store.fetchRecords()
    XCTAssertEqual(records.count, 1)
    XCTAssertEqual(records.first?.createdAt, Date(timeIntervalSince1970: 200))
  }

  func testClearKeepsFavoritesAndRemovesPayloads() throws {
    let keep = try XCTUnwrap(store.ingest(snapshot(text: "keep me")))
    let drop = try XCTUnwrap(store.ingest(snapshot(text: "drop me")))
    store.toggleFavorite(id: keep.id)
    store.clearAll(keepFavorites: true)

    let records = try store.fetchRecords()
    XCTAssertEqual(records.map(\.id), [keep.id])
    XCTAssertTrue(records.first?.isFavorite == true)
    XCTAssertFalse(FileManager.default.fileExists(atPath: store.payloads.directory(for: drop.id).path))
  }

  func testTagsAndOCRUpdates() throws {
    let record = try XCTUnwrap(store.ingest(snapshot(text: "invoice 42")))
    store.setTags(["#Invoice", "client"], for: record.id)
    store.setOCRText("recognized", for: record.id)
    let updated = try XCTUnwrap(try store.fetchRecords().first)
    XCTAssertEqual(updated.tags, ["invoice", "client"])
    XCTAssertEqual(updated.ocrText, "recognized")
  }

  func testPayloadWritesAllRepresentationsBack() throws {
    let rtf = ClipRepresentation(type: NSPasteboard.PasteboardType.rtf.rawValue, data: Data("{\\rtf1 bold}".utf8))
    let record = try XCTUnwrap(store.ingest(snapshot(text: "bold", extraTypes: [rtf])))
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("RockshotTests.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }

    XCTAssertTrue(store.payloads.write(id: record.id, to: pasteboard))
    XCTAssertEqual(pasteboard.string(forType: .string), "bold")
    XCTAssertEqual(pasteboard.data(forType: .rtf), rtf.data)
  }

  func testPayloadStoreThumbnailPreservesTransparencyAndUsesJPEGWhenOpaque() throws {
    let transparentPNG = try makePNGData(width: 80, height: 80, roundedCorner: 20)
    let transparentRep = ClipRepresentation(type: NSPasteboard.PasteboardType.png.rawValue, data: transparentPNG)
    let transparentSnapshot = ClipboardSnapshot(
      items: [[transparentRep]],
      plainText: nil,
      fileURLs: [],
      hasImageData: true,
      hasRichText: false,
      imageSize: CGSize(width: 80, height: 80),
      sourceAppBundleID: nil,
      sourceAppName: nil
    )
    let transparentRecord = try XCTUnwrap(store.ingest(transparentSnapshot))
    let transparentThumbURL = try XCTUnwrap(store.payloads.thumbnailURL(for: transparentRecord.id))
    XCTAssertEqual(transparentThumbURL.lastPathComponent, "thumb.png")
    let transparentThumbRep = try XCTUnwrap(NSBitmapImageRep(data: try Data(contentsOf: transparentThumbURL)))
    XCTAssertEqual(transparentThumbRep.colorAt(x: 0, y: 0)?.alphaComponent ?? 1, 0, accuracy: 0.01)

    let opaquePNG = try makePNGData(width: 80, height: 80, roundedCorner: 0)
    let opaqueRep = ClipRepresentation(type: NSPasteboard.PasteboardType.png.rawValue, data: opaquePNG)
    let opaqueSnapshot = ClipboardSnapshot(
      items: [[opaqueRep]],
      plainText: nil,
      fileURLs: [],
      hasImageData: true,
      hasRichText: false,
      imageSize: CGSize(width: 80, height: 80),
      sourceAppBundleID: nil,
      sourceAppName: nil
    )
    let opaqueRecord = try XCTUnwrap(store.ingest(opaqueSnapshot))
    let opaqueThumbURL = try XCTUnwrap(store.payloads.thumbnailURL(for: opaqueRecord.id))
    XCTAssertEqual(opaqueThumbURL.lastPathComponent, "thumb.jpg")
  }

  func testPayloadWriteOmitsRedundantTIFFWhenPNGPresent() throws {
    let pngData = try makePNGData(width: 40, height: 40, roundedCorner: 12)
    let fakeTIFF = Data([0x4D, 0x4D, 0x00, 0x2A])
    let snapshot = ClipboardSnapshot(
      items: [[
        ClipRepresentation(type: NSPasteboard.PasteboardType.png.rawValue, data: pngData),
        ClipRepresentation(type: NSPasteboard.PasteboardType.tiff.rawValue, data: fakeTIFF),
      ]],
      plainText: nil,
      fileURLs: [],
      hasImageData: true,
      hasRichText: false,
      imageSize: CGSize(width: 40, height: 40),
      sourceAppBundleID: nil,
      sourceAppName: nil
    )
    let record = try XCTUnwrap(store.ingest(snapshot))
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("RockshotTests.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }

    XCTAssertTrue(store.payloads.write(id: record.id, to: pasteboard))
    let item = try XCTUnwrap(pasteboard.pasteboardItems?.first)
    XCTAssertTrue(item.types.contains(.png))
    XCTAssertFalse(item.types.contains(.tiff))
    XCTAssertNotNil(pasteboard.data(forType: .tiff))
  }

  func testCaptureFavoritesPersistAndSweepOrphans() throws {
    let dbURL = directory.appendingPathComponent("fav.db")
    let db = try DatabaseManager.openDatabase(at: dbURL)
    let payloads = ClipPayloadStore(rootURL: directory.appendingPathComponent("fav-payloads", isDirectory: true))
    let localStore = ClipLibraryStore(dbPool: db.dbPool, payloads: payloads)
    let validID = UUID()
    let orphanID = UUID()
    let capture = CaptureHistoryRecord(
      id: validID, filePath: "/tmp/a.png", fileName: "a.png",
      captureType: .screenshot, fileSize: 10, capturedAt: Date(),
      width: 10, height: 10, duration: nil, thumbnailPath: nil, isDeleted: false
    )
    try db.dbPool.write { dbConn in
      try capture.insert(dbConn)
    }

    localStore.toggleCaptureFavorite(id: validID)
    XCTAssertTrue(localStore.favoriteCaptureIDs.contains(validID))

    localStore.setCaptureFavorite(true, id: orphanID)
    XCTAssertTrue(localStore.favoriteCaptureIDs.contains(orphanID))

    // Verify a fresh store reads persisted favorites from SQLite
    let reloaded = ClipLibraryStore(dbPool: db.dbPool, payloads: payloads)
    XCTAssertTrue(reloaded.favoriteCaptureIDs.contains(validID))
    XCTAssertTrue(reloaded.favoriteCaptureIDs.contains(orphanID))

    localStore.sweep()
    XCTAssertTrue(localStore.favoriteCaptureIDs.contains(validID))
    XCTAssertFalse(localStore.favoriteCaptureIDs.contains(orphanID))

    localStore.toggleCaptureFavorite(id: validID)
    XCTAssertFalse(localStore.favoriteCaptureIDs.contains(validID))
  }

  func testSnapshotReaderReadsImageSizeEvenWhenFileURLPresent() throws {
    let pngData = try makePNGData(width: 40, height: 30, roundedCorner: 0)
    let fileURL = directory.appendingPathComponent("shot.png")
    try pngData.write(to: fileURL)

    let pasteboard = NSPasteboard(name: NSPasteboard.Name("RockshotTests.\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    pasteboard.clearContents()
    pasteboard.writeObjects([fileURL as NSURL])
    pasteboard.addTypes([.png], owner: nil)
    pasteboard.setData(pngData, forType: .png)

    let snap = try XCTUnwrap(ClipboardSnapshotReader.read(from: pasteboard, sourceApp: nil))
    XCTAssertEqual(snap.fileURLs.count, 1)
    XCTAssertEqual(snap.imageSize, CGSize(width: 40, height: 30))
  }

  private func makePNGData(width: Int, height: Int, roundedCorner: CGFloat) throws -> Data {
    let rep = try XCTUnwrap(NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: width,
      pixelsHigh: height,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ))
    let graphicsContext = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: rep))
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsContext
    let cg = graphicsContext.cgContext
    if roundedCorner > 0 {
      cg.addPath(CGPath(
        roundedRect: CGRect(x: 0, y: 0, width: width, height: height),
        cornerWidth: roundedCorner,
        cornerHeight: roundedCorner,
        transform: nil
      ))
      cg.clip()
    }
    cg.setFillColor(NSColor.systemBlue.cgColor)
    cg.fill(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
  }
}

// ============================================================
// MARK: - Monitor & self-write separation
// ============================================================

@MainActor
final class ClipboardMonitorCaptureTests: XCTestCase {
  private static var retainedStores: [ClipLibraryStore] = []
  private static var retainedMonitors: [ClipboardMonitor] = []
  private var directory: URL!
  private var store: ClipLibraryStore!
  private var pasteboard: NSPasteboard!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("RockshotTests_ClipMonitor_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let manager = try DatabaseManager.openDatabase(at: directory.appendingPathComponent("test.db"))
    store = ClipLibraryStore(
      dbPool: manager.dbPool,
      payloads: ClipPayloadStore(rootURL: directory.appendingPathComponent("payloads", isDirectory: true))
    )
    pasteboard = NSPasteboard(name: NSPasteboard.Name("RockshotTests.Monitor.\(UUID().uuidString)"))
    Self.retainedStores.append(store)
  }

  override func tearDownWithError() throws {
    pasteboard?.releaseGlobally()
    pasteboard = nil
    try? FileManager.default.removeItem(at: directory)
  }

  func testRockshotActiveImageCopyIsIngestedWhilePanelRewriteIsSkipped() throws {
    let rep = try XCTUnwrap(NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: 24, pixelsHigh: 18,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ))
    let pngData = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    let fileURL = directory.appendingPathComponent("capture-\(UUID().uuidString).png")
    try pngData.write(to: fileURL)

    var ownedChangeCount: Int?
    var skipChangeCount: Int?
    let monitor = ClipboardMonitor(
      pasteboard: pasteboard,
      store: store,
      isOwnedWrite: { $0 == ownedChangeCount },
      shouldSkipWrite: { $0 == skipChangeCount }
    )
    Self.retainedMonitors.append(monitor)

    // 1. Active Rockshot copy (skipClipboardLibrary: false) MUST be ingested
    pasteboard.clearContents()
    pasteboard.writeObjects([fileURL as NSURL])
    pasteboard.addTypes([.png], owner: nil)
    pasteboard.setData(pngData, forType: .png)
    ownedChangeCount = pasteboard.changeCount

    monitor.poll()
    let recordsAfterActive = try store.fetchRecords()
    XCTAssertEqual(recordsAfterActive.count, 1)
    XCTAssertEqual(recordsAfterActive.first?.kind, .image)
    XCTAssertEqual(recordsAfterActive.first?.imageWidth, 24)
    XCTAssertEqual(recordsAfterActive.first?.imageHeight, 18)

    // 2. History-backed copy / panel rewrite (shouldSkipWrite: true) must NOT create a duplicate clipRecord
    let fileURL2 = directory.appendingPathComponent("capture2-\(UUID().uuidString).png")
    try pngData.write(to: fileURL2)
    pasteboard.clearContents()
    pasteboard.writeObjects([fileURL2 as NSURL])
    pasteboard.addTypes([.png], owner: nil)
    pasteboard.setData(pngData, forType: .png)
    ownedChangeCount = pasteboard.changeCount
    skipChangeCount = pasteboard.changeCount

    monitor.poll()
    XCTAssertEqual(try store.fetchRecords().count, 1)

    // 3. Panel re-write (ClipPayloadStore.write) marks skipChangeCount when polled
    let id = try XCTUnwrap(recordsAfterActive.first?.id)
    XCTAssertTrue(store.payloads.write(id: id, to: pasteboard))
    ownedChangeCount = pasteboard.changeCount
    skipChangeCount = pasteboard.changeCount
    monitor.poll()
    XCTAssertEqual(try store.fetchRecords().count, 1)
  }
}
