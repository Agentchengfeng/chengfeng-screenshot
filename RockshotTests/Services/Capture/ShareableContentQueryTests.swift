//
//  ShareableContentQueryTests.swift
//  RockshotTests
//
//  Own-application lookup for on-screen-only shareable content (issue #838).
//  `SCShareableContent` cannot be constructed in tests, so the lookup rule is
//  covered through its generic core.
//

@testable import Rockshot
import XCTest

final class ShareableContentQueryTests: XCTestCase {
  func testListedMatchDoesNotQueryFallback() async {
    var fallbackQueries = 0

    let result = await ShareableContentQuery.matches(
      in: ["finder", "rockshot"],
      where: { $0 == "rockshot" },
      otherwiseSearching: {
        fallbackQueries += 1
        return []
      }
    )

    XCTAssertEqual(result, ["rockshot"])
    XCTAssertEqual(fallbackQueries, 0)
  }

  func testUnlistedAppIsTakenFromFallback() async {
    let result = await ShareableContentQuery.matches(
      in: ["finder"],
      where: { $0 == "rockshot" },
      otherwiseSearching: { ["dock", "rockshot"] }
    )

    XCTAssertEqual(result, ["rockshot"])
  }

  func testAppMissingEverywhereYieldsNothing() async {
    let result = await ShareableContentQuery.matches(
      in: ["finder"],
      where: { $0 == "rockshot" },
      otherwiseSearching: { ["dock"] }
    )

    XCTAssertEqual(result, [])
  }

  func testFallbackErrorPropagates() async {
    struct QueryFailed: Error {}

    do {
      _ = try await ShareableContentQuery.matches(
        in: [String](),
        where: { _ in true },
        otherwiseSearching: { throw QueryFailed() }
      )
      XCTFail("expected the fallback error")
    } catch {
      XCTAssertTrue(error is QueryFailed)
    }
  }
}
