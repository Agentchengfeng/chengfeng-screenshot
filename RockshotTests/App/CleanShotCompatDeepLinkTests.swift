//
//  CleanShotCompatDeepLinkTests.swift
//  RockshotTests
//

import XCTest
@testable import Rockshot

final class CleanShotCompatDeepLinkTests: XCTestCase {
  func testCleanShotAliasesResolveWhenEnabled() {
    let cases: [(String, RockshotDeepLinkAction)] = [
      ("rockshot://all-in-one", .captureArea),
      ("rockshot://capture-previous-area", .captureRepeatArea),
      ("rockshot://capture-window", .captureApplication),
      ("rockshot://self-timer", .captureDelayed),
      ("rockshot://open-from-clipboard", .openAnnotateFromClipboard),
      ("rockshot://open-history", .openHistory),
      ("rockshot://toggle-desktop-icons", .setDesktopIconsHidden(nil)),
      ("rockshot://hide-desktop-icons", .setDesktopIconsHidden(true)),
      ("rockshot://show-desktop-icons", .setDesktopIconsHidden(false)),
      ("rockshot://restore-recently-closed", .restoreRecentlyClosed),
      ("rockshot://pin", .pinFile(nil)),
      ("rockshot://replay/save", .saveInstantReplay),
    ]

    for (raw, expected) in cases {
      let url = URL(string: raw)!
      XCTAssertEqual(RockshotDeepLinkAction(url: url, allowCleanShotCompat: true), expected, "Failed for \(raw)")
    }
  }

  func testCleanShotAliasesRejectedWhenCompatDisabled() {
    let compatOnlyURLs = [
      "rockshot://all-in-one",
      "rockshot://capture-previous-area",
      "rockshot://open-from-clipboard",
      "rockshot://toggle-desktop-icons",
      "rockshot://restore-recently-closed",
    ]
    for raw in compatOnlyURLs {
      let url = URL(string: raw)!
      XCTAssertNil(RockshotDeepLinkAction(url: url, allowCleanShotCompat: false), "Should be nil when compat disabled: \(raw)")
    }
  }

  func testFilePathQueryParameterParsedForPinAndAnnotate() {
    let pinURL = URL(string: "rockshot://pin?filepath=/tmp/demo.png")!
    XCTAssertEqual(
      RockshotDeepLinkAction(url: pinURL, allowCleanShotCompat: true),
      .pinFile(URL(fileURLWithPath: "/tmp/demo.png").standardizedFileURL)
    )

    let annotateURL = URL(string: "rockshot://open-annotate?filepath=/tmp/demo.png")!
    XCTAssertEqual(
      RockshotDeepLinkAction(url: annotateURL, allowCleanShotCompat: true),
      .openAnnotateFile(URL(fileURLWithPath: "/tmp/demo.png").standardizedFileURL)
    )
  }
}
