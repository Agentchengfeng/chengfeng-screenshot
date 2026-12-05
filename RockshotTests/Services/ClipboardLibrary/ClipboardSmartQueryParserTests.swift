//
//  ClipboardSmartQueryParserTests.swift
//  RockshotTests
//
//  [INPUT]: Rockshot 的 ClipSmartQueryParser / ClipSmartQuery / ClipSmartFilter / ClipFeedItem
//  [OUTPUT]: ClipboardSmartQueryParserTests
//  [POS]: 搜索智能令牌的解析与匹配测试：斜杠分类、app:、尺寸、横竖图、今天 / 昨天、前缀补全、与全文 + OCR 并用。
//         纯内存条目，注入固定的 now 与日历，不依赖系统时区与当前时间。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import XCTest
@testable import Rockshot

@MainActor
final class ClipboardSmartQueryParserTests: XCTestCase {
  private var calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
  }()

  /// 2026-03-15 12:00 UTC。
  private let now = Date(timeIntervalSince1970: 1_773_576_000)

  // ------------------------------------------------------------
  // 条目工厂
  // ------------------------------------------------------------

  private func clip(
    _ text: String = "x", kind: ClipKind = .text, app: String? = nil, favorite: Bool = false,
    size: (Int, Int)? = nil, ocr: String? = nil, date: Date? = nil
  ) -> ClipFeedItem {
    .clip(ClipRecord(
      id: UUID(), kind: kind, title: text, plainText: kind == .image ? nil : text, ocrText: ocr,
      contentHash: UUID().uuidString,
      sourceAppBundleID: app.map { "com.example.\($0.lowercased().replacingOccurrences(of: " ", with: ""))" },
      sourceAppName: app, createdAt: date ?? now, lastUsedAt: now, useCount: 0, isFavorite: favorite,
      tagsStorage: "", byteSize: 0, imageWidth: size?.0, imageHeight: size?.1, filePaths: nil
    ))
  }

  private func shot(size: (Int, Int) = (2880, 1800), text: String? = nil, date: Date? = nil) -> ClipFeedItem {
    .capture(
      CaptureHistoryRecord(
        id: UUID(), filePath: "/tmp/shot.png", fileName: "Screenshot.png", captureType: .screenshot,
        fileSize: 100, capturedAt: date ?? now, width: size.0, height: size.1, duration: nil,
        thumbnailPath: nil, isDeleted: false
      ),
      recognizedText: text
    )
  }

  private func matches(_ raw: String, _ item: ClipFeedItem) -> Bool {
    ClipSmartQuery(raw).matches(item, now: now, calendar: calendar)
  }

  // ------------------------------------------------------------
  // 解析
  // ------------------------------------------------------------

  func testSlashTokensParseToFilters() {
    XCTAssertEqual(ClipSmartQuery("/shot").filters, [.category(.captures)])
    XCTAssertEqual(ClipSmartQuery("/img").filters, [.category(.image)])
    XCTAssertEqual(ClipSmartQuery("/code").filters, [.category(.code)])
    XCTAssertEqual(ClipSmartQuery("/link").filters, [.category(.link)])
    XCTAssertEqual(ClipSmartQuery("/color").filters, [.category(.color)])
    XCTAssertEqual(ClipSmartQuery("/file").filters, [.category(.file)])
    XCTAssertEqual(ClipSmartQuery("/fav").filters, [.favorite])
    XCTAssertEqual(ClipSmartQuery("/today").filters, [.day(.today)])
    XCTAssertEqual(ClipSmartQuery("/yesterday").filters, [.day(.yesterday)])
    XCTAssertEqual(ClipSmartQuery("/SHOT").filters, [.category(.captures)], "case-insensitive")
    XCTAssertEqual(ClipSmartQuery("/screenshot").filters, [.category(.captures)], "alias")
  }

  func testPlainWordsStayFullText() {
    let query = ClipSmartQuery("invoice #work")
    XCTAssertTrue(query.filters.isEmpty)
    XCTAssertEqual(query.base.tokens, [.word("invoice"), .tag("work")])
  }

  func testSizeTokens() {
    XCTAssertEqual(ClipSmartQuery(">1000").filters, [.longSide(.greater, 1000)])
    XCTAssertEqual(ClipSmartQuery("<500").filters, [.longSide(.less, 500)])
    XCTAssertEqual(ClipSmartQuery(">=1568px").filters, [.longSide(.greaterOrEqual, 1568)])
    XCTAssertEqual(ClipSmartQuery("<=64").filters, [.longSide(.lessOrEqual, 64)])
    XCTAssertTrue(ClipSmartQuery(">abc").filters.isEmpty, "not a number")
    XCTAssertEqual(ClipSmartQuery(">abc").base.tokens, [.word(">abc")])
  }

  func testShapeTokensAcceptBareAndSlashForms() {
    XCTAssertEqual(ClipSmartQuery("wide").filters, [.shape(.wide)])
    XCTAssertEqual(ClipSmartQuery("tall").filters, [.shape(.tall)])
    XCTAssertEqual(ClipSmartQuery("/wide").filters, [.shape(.wide)])
    XCTAssertEqual(ClipSmartQuery("/tall").filters, [.shape(.tall)])
  }

  func testAppTokenWithQuotes() {
    XCTAssertEqual(ClipSmartQuery("app:Safari").filters, [.app("safari")])
    XCTAssertEqual(ClipSmartQuery("app:\"Visual Studio Code\" /code").filters, [.app("visual studio code"), .category(.code)])
    XCTAssertTrue(ClipSmartQuery("app:").isEmpty, "empty value is dropped")
  }

  func testQuotedPhraseBecomesOneWord() {
    XCTAssertEqual(ClipSmartQuery("\"hello world\"").base.tokens, [.word("hello world")])
  }

  func testUniquePrefixResolvesAndAmbiguousIsPending() {
    XCTAssertEqual(ClipSmartQuery("/sho").filters, [.category(.captures)], "unique prefix")
    XCTAssertEqual(ClipSmartQuery("/yest").filters, [.day(.yesterday)])
    // 「/co」同时是 code 与 color 的前缀：还没敲完，既不过滤也不当全文。
    XCTAssertTrue(ClipSmartQuery("/co").isEmpty)
    XCTAssertTrue(ClipSmartQuery("/").isEmpty)
    XCTAssertTrue(ClipSmartQuery("/c").isEmpty)
  }

  func testPathsAreFullText() {
    let query = ClipSmartQuery("/Users/joe/notes")
    XCTAssertTrue(query.filters.isEmpty)
    XCTAssertEqual(query.base.tokens, [.word("/users/joe/notes")])
    XCTAssertEqual(ClipSmartQuery("/zzz").base.tokens, [.word("/zzz")], "unknown slash word is plain text")
  }

  func testExistingSyntaxStillWorks() {
    let query = ClipSmartQuery("#design type:png from:Safari is:fav sunset")
    XCTAssertEqual(query.base.tokens, [.tag("design"), .type("png"), .from("safari"), .favorite, .word("sunset")])
    XCTAssertTrue(query.filters.isEmpty)
  }

  // ------------------------------------------------------------
  // 匹配
  // ------------------------------------------------------------

  func testCategoryFilters() {
    let screenshot = shot()
    let image = clip("pic", kind: .image, size: (800, 600))
    let code = clip("let a = 1", kind: .code)
    let link = clip("https://a.com", kind: .link)
    let color = clip("#7B5CFF", kind: .color)
    let text = clip("hello")

    XCTAssertTrue(matches("/shot", screenshot))
    XCTAssertFalse(matches("/shot", image), "a copied image is not a screenshot")
    XCTAssertTrue(matches("/img", image))
    XCTAssertTrue(matches("/img", screenshot), "screenshots are images too")
    XCTAssertFalse(matches("/img", text))
    XCTAssertTrue(matches("/code", code))
    XCTAssertFalse(matches("/code", link))
    XCTAssertTrue(matches("/link", link))
    XCTAssertTrue(matches("/color", color))
    XCTAssertFalse(matches("/file", text))
  }

  func testFavoriteFilter() {
    XCTAssertTrue(matches("/fav", clip(favorite: true)))
    XCTAssertFalse(matches("/fav", clip(favorite: false)))
  }

  func testTodayAndYesterday() {
    let today = clip(date: now)
    let earlierToday = clip(date: now.addingTimeInterval(-3 * 3600))
    let yesterday = clip(date: now.addingTimeInterval(-24 * 3600))
    let lastWeek = clip(date: now.addingTimeInterval(-7 * 24 * 3600))

    XCTAssertTrue(matches("/today", today))
    XCTAssertTrue(matches("/today", earlierToday))
    XCTAssertFalse(matches("/today", yesterday))
    XCTAssertTrue(matches("/yesterday", yesterday))
    XCTAssertFalse(matches("/yesterday", today))
    XCTAssertFalse(matches("/yesterday", lastWeek))
  }

  func testAppFilterMatchesNameAndBundleCaseInsensitively() {
    let safari = clip(app: "Safari")
    let chrome = clip(app: "Google Chrome")
    XCTAssertTrue(matches("app:safari", safari))
    XCTAssertTrue(matches("app:SAF", safari), "substring")
    XCTAssertTrue(matches("app:com.example.safari", safari), "bundle id")
    XCTAssertFalse(matches("app:safari", chrome))
    XCTAssertTrue(matches("app:\"Google Chrome\"", chrome))
    XCTAssertFalse(matches("app:safari", clip(app: nil)))
  }

  func testSizeFiltersUseLongSide() {
    let big = shot(size: (2880, 1800))
    let small = clip("icon", kind: .image, size: (64, 64))
    XCTAssertTrue(matches(">1000", big))
    XCTAssertFalse(matches(">1000", small))
    XCTAssertTrue(matches("<100", small))
    XCTAssertFalse(matches("<100", big))
    XCTAssertTrue(matches(">=2880", big))
    XCTAssertFalse(matches(">2880", big))
    XCTAssertFalse(matches(">1", clip("no dimensions")), "items without pixels never match a size filter")
  }

  func testWideAndTall() {
    let landscape = shot(size: (2880, 1800))
    let portrait = clip("phone", kind: .image, size: (1170, 2532))
    let square = clip("avatar", kind: .image, size: (512, 512))
    XCTAssertTrue(matches("wide", landscape))
    XCTAssertFalse(matches("wide", portrait))
    XCTAssertTrue(matches("tall", portrait))
    XCTAssertFalse(matches("tall", landscape))
    XCTAssertFalse(matches("wide", square))
    XCTAssertFalse(matches("tall", square))
    XCTAssertFalse(matches("/wide", clip("text only")))
  }

  func testFiltersAlsoMatchFullTextAndOCR() {
    let invoice = shot(text: "Invoice #4821 total 99.00")
    let other = shot(text: "Meeting notes")
    XCTAssertTrue(matches("/shot invoice", invoice))
    XCTAssertFalse(matches("/shot invoice", other))
    XCTAssertTrue(matches("/shot >1000 wide total", invoice))
    XCTAssertFalse(matches("/code invoice", invoice))

    let ocrImage = clip("photo", kind: .image, size: (900, 600), ocr: "Boarding pass gate 12")
    XCTAssertTrue(matches("/img gate", ocrImage))
  }

  func testFoldedTextOverloadIsHonored() {
    let item = clip("plain")
    let query = ClipSmartQuery("/fav secret")
    let favorite = clip("plain", favorite: true)
    XCTAssertFalse(query.matches(favorite, foldedText: "plain", now: now, calendar: calendar))
    XCTAssertTrue(query.matches(favorite, foldedText: "plain secret", now: now, calendar: calendar))
    XCTAssertFalse(query.matches(item, foldedText: "plain secret", now: now, calendar: calendar))
  }

  func testEmptyQueryMatchesEverything() {
    XCTAssertTrue(ClipSmartQuery("").isEmpty)
    XCTAssertTrue(matches("", clip()))
    XCTAssertTrue(matches("   ", clip()))
  }

  // ------------------------------------------------------------
  // 建议条
  // ------------------------------------------------------------

  func testSlashSuggestions() {
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "/"), ClipSmartQueryParser.canonicalSlashTokens)
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "/co"), ["/code", "/color"])
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "invoice /sh"), ["/shot"])
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "/sh "), [], "finished word")
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "plain"), [])
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: "/Users/joe"), [], "paths get no suggestions")
    XCTAssertEqual(ClipSmartQueryParser.slashSuggestions(for: ""), [])
  }

  func testApplyingSuggestionReplacesLastWord() {
    XCTAssertEqual(ClipSmartQueryParser.applying(suggestion: "/shot", to: "/sh"), "/shot ")
    XCTAssertEqual(ClipSmartQueryParser.applying(suggestion: "/code", to: "invoice /co"), "invoice /code ")
    XCTAssertEqual(ClipSmartQueryParser.applying(suggestion: "/fav", to: ""), "/fav ")
  }

  func testEverySuggestedTokenParsesToAFilter() {
    for token in ClipSmartQueryParser.canonicalSlashTokens {
      XCTAssertEqual(ClipSmartQuery(token).filters.count, 1, "\(token) must resolve to a filter")
    }
  }
}
