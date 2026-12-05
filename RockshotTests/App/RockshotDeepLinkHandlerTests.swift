//
//  RockshotDeepLinkHandlerTests.swift
//  RockshotTests
//
//  Unit tests for rockshot:// automation URL parsing.
//

import XCTest
@testable import Rockshot

final class RockshotDeepLinkHandlerTests: XCTestCase {

  func testCanonicalRoutesParseExpectedActions() throws {
    let cases: [(String, RockshotDeepLinkAction)] = [
      ("rockshot://capture/fullscreen", .captureFullscreen),
      ("rockshot://capture/area", .captureArea),
      ("rockshot://capture/repeat-area", .captureRepeatArea),
      ("rockshot://capture/delayed", .captureDelayed),
      ("rockshot://capture/delayed-fullscreen", .captureDelayedFullscreen),
      ("rockshot://capture/application", .captureApplication),
      ("rockshot://capture/area-annotate", .captureAreaAnnotate),
      ("rockshot://capture/scrolling", .captureScrolling),
      ("rockshot://capture/ocr", .captureOCR),
      ("rockshot://capture/translate", .captureTranslate),
      ("rockshot://capture/smart-element", .captureSmartElement),
      ("rockshot://capture/object-cutout", .captureObjectCutout),
      ("rockshot://record/screen", .recordScreen),
      ("rockshot://record/application", .recordApplication),
      ("rockshot://open/annotate", .openAnnotate),
      ("rockshot://open/combine", .openCombine([])),
      ("rockshot://open/video-editor", .openVideoEditor),
      ("rockshot://open/cloud-uploads", .openCloudUploads),
      ("rockshot://open/history", .openHistory),
      ("rockshot://tools/pick-color", .pickColor),
      ("rockshot://pick-color", .pickColor),
      ("rockshot://color-picker", .pickColor),
      ("rockshot://tools/measure", .measureScreen),
      ("rockshot://tools/ruler", .measureScreen),
      ("rockshot://screen-ruler", .measureScreen),
      ("rockshot://show/shortcuts", .showShortcuts),
      ("rockshot://settings", .openSettings(nil)),
    ]

    for (urlString, expectedAction) in cases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), expectedAction, urlString)
    }
  }

  func testDelayedFullscreenAliasesParseExpectedAction() throws {
    let aliases = [
      "rockshot://delayed-fullscreen",
      "rockshot://capture-delayed-fullscreen",
      "rockshot://screenshot/delayed-fullscreen",
    ]

    for urlString in aliases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), .captureDelayedFullscreen, urlString)
    }
  }

  func testDelayedCaptureModeQuerySelectsFullscreen() throws {
    let fullscreen = try XCTUnwrap(URL(string: "rockshot://capture/delayed?mode=fullscreen"))
    XCTAssertEqual(RockshotDeepLinkAction(url: fullscreen), .captureDelayedFullscreen)

    let area = try XCTUnwrap(URL(string: "rockshot://capture/delayed?mode=area"))
    XCTAssertEqual(RockshotDeepLinkAction(url: area), .captureDelayed)

    let uppercase = try XCTUnwrap(URL(string: "rockshot://screenshot/delayed?mode=FULLSCREEN"))
    XCTAssertEqual(RockshotDeepLinkAction(url: uppercase), .captureDelayedFullscreen)
  }

  func testRepeatAreaAliasesParseExpectedAction() throws {
    let aliases = [
      "rockshot://repeat-area",
      "rockshot://capture-repeat-area",
      "rockshot://screenshot/repeat-area",
    ]

    for urlString in aliases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), .captureRepeatArea, urlString)
    }
  }

  func testCombineAliasesParseExpectedAction() throws {
    let aliases = [
      "rockshot://combine",
      "rockshot://combine-images",
      "rockshot://open-combine",
    ]

    for urlString in aliases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), .openCombine([]), urlString)
    }
  }

  func testCombineRouteParsesRepeatedFileParameters() throws {
    var components = try XCTUnwrap(URLComponents(string: "rockshot://open/combine"))
    components.queryItems = [
      URLQueryItem(name: "file", value: "/tmp/first image.png"),
      URLQueryItem(name: "file", value: "file:///tmp/second.jpg"),
      URLQueryItem(name: "ignored", value: "/tmp/not-used.png"),
    ]

    let url = try XCTUnwrap(components.url)
    XCTAssertEqual(
      RockshotDeepLinkAction(url: url),
      .openCombine([
        URL(fileURLWithPath: "/tmp/first image.png"),
        URL(fileURLWithPath: "/tmp/second.jpg"),
      ])
    )
  }

  func testApplicationCaptureAliasesParseExpectedAction() throws {
    let aliases = [
      "rockshot://capture/window",
      "rockshot://application-capture",
      "rockshot://window-capture",
      "rockshot://screenshot/window",
    ]

    for urlString in aliases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), .captureApplication, urlString)
    }
  }

  func testApplicationRecordingAliasesParseExpectedAction() throws {
    let aliases = [
      "rockshot://record/window",
      "rockshot://application-recording",
      "rockshot://window-recording",
      "rockshot://recording/window",
    ]

    for urlString in aliases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), .recordApplication, urlString)
    }
  }

  func testSettingsTabRoutesParseExpectedTabs() throws {
    let cases: [(String, PreferencesTab)] = [
      ("general", .general),
      ("menubar", .menuBar),
      ("menu-bar", .menuBar),
      ("capture", .capture),
      ("annotate", .annotate),
      ("quick-access", .quickAccess),
      ("history", .history),
      ("shortcuts", .shortcuts),
      ("permissions", .permissions),
      ("cloud", .cloud),
      ("command-line", .commandLine),
      ("cli", .commandLine),
      ("advanced", .advanced),
      ("about", .about),
    ]

    for (tabName, expectedTab) in cases {
      let queryURL = try XCTUnwrap(URL(string: "rockshot://settings?tab=\(tabName)"))
      XCTAssertEqual(RockshotDeepLinkAction(url: queryURL), .openSettings(expectedTab), tabName)

      let pathURL = try XCTUnwrap(URL(string: "rockshot://settings/\(tabName)"))
      XCTAssertEqual(RockshotDeepLinkAction(url: pathURL), .openSettings(expectedTab), tabName)
    }
  }

  func testAutomationRunRoutesParseReference() throws {
    let id = UUID()
    let cases: [(String, RockshotDeepLinkAction)] = [
      ("rockshot://automation/run?id=\(id.uuidString)", .runAutomation(.id(id))),
      ("rockshot://automations/run?id=\(id.uuidString.lowercased())", .runAutomation(.id(id))),
      ("rockshot://workflow/run?name=Cloud%20Share", .runAutomation(.name("Cloud Share"))),
      ("rockshot://automation/run?id=\(id.uuidString)&name=Other", .runAutomation(.id(id))),
      ("rockshot://automation/run?name=Quick%20Copy&file=/etc/hosts", .runAutomation(.name("Quick Copy"))),
      ("rockshot://automations", .openSettings(.automations)),
    ]
    for (urlString, expected) in cases {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertEqual(RockshotDeepLinkAction(url: url), expected, urlString)
    }

    let withFile = try XCTUnwrap(URL(string: "rockshot://automation/run?name=Quick&file=/etc/hosts"))
    XCTAssertTrue(RockshotDeepLinkAction.hasFileParameter(withFile), "file= is detected so it can be logged and ignored")
    XCTAssertNil(RockshotDeepLinkAction(url: try XCTUnwrap(URL(string: "rockshot://automation/run"))), "A reference is required")
  }

  func testUnsupportedRoutesReturnNil() throws {
    let urls = [
      "https://capture/area",
      "rockshot://",
      "rockshot://capture/unknown",
      "rockshot://record/stop",
      "rockshot://open/unknown",
    ]

    for urlString in urls {
      let url = try XCTUnwrap(URL(string: urlString))
      XCTAssertNil(RockshotDeepLinkAction(url: url), urlString)
    }
  }

  func testDeepLinkHandlerChecksUrlSchemeEnabled() throws {
    let defaults = UserDefaults.standard
    let originalValue = defaults.object(forKey: PreferencesKeys.urlSchemeEnabled)
    defer {
      if let originalValue {
        defaults.set(originalValue, forKey: PreferencesKeys.urlSchemeEnabled)
      } else {
        defaults.removeObject(forKey: PreferencesKeys.urlSchemeEnabled)
      }
    }

    defaults.set(false, forKey: PreferencesKeys.urlSchemeEnabled)
    let viewModel = ScreenCaptureViewModel()
    let handler = RockshotDeepLinkHandler(screenCaptureViewModel: viewModel)
    let url = try XCTUnwrap(URL(string: "rockshot://capture/fullscreen"))
    handler.handle(url)
  }
}
