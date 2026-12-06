//
//  CLIToolInstallerTests.swift
//  RockshotTests
//
//  [INPUT]: CLIToolInstaller（状态判定、~/.local/bin 与旧 /usr/local/bin 路径兼容、shell 转义）
//  [OUTPUT]: CLIToolInstallerTests（CLI 符号链接状态检测回归测试）
//  [POS]: Services/CommandLine 的纯文件沙盒单测，不触碰宿主真实 /usr/local/bin 或 ~/.local/bin
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

@testable import Rockshot
import XCTest

final class CLIToolInstallerTests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("CLIToolInstallerTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: directory)
  }

  private var link: String {
    directory.appendingPathComponent("rockshot").path
  }

  private func makeHelper(in app: String) throws -> String {
    let helper = directory.appendingPathComponent("\(app)/Contents/Helpers/rockshot")
    try FileManager.default.createDirectory(at: helper.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: helper.path, contents: Data())
    return helper.path
  }

  func testStates() throws {
    let helper = try makeHelper(in: "Rockshot Debug.app")
    let other = try makeHelper(in: "Other.app")

    XCTAssertEqual(CLIToolInstaller.state(linkPath: link, helperPath: helper), .notInstalled)

    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: helper)
    XCTAssertEqual(CLIToolInstaller.state(linkPath: link, helperPath: helper), .installed)
    XCTAssertEqual(CLIToolInstaller.state(linkPath: link, helperPath: other), .pointsElsewhere(helper))

    try FileManager.default.removeItem(atPath: link)
    try Data("#!/bin/sh".utf8).write(to: URL(fileURLWithPath: link))
    XCTAssertEqual(CLIToolInstaller.state(linkPath: link, helperPath: helper), .blockedByFile)
  }

  func testCaskInstallLeavesTheLinkToHomebrew() throws {
    let helper = try makeHelper(in: "Rockshot.app")
    let brewLink = directory.appendingPathComponent("brew-rockshot").path

    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: true, linkPath: link, homebrewLinkPaths: [brewLink]),
      .homebrewLinkMissing
    )
    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: false, linkPath: link, homebrewLinkPaths: [brewLink]),
      .notInstalled
    )

    try FileManager.default.createSymbolicLink(atPath: brewLink, withDestinationPath: helper)
    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: true, linkPath: link, homebrewLinkPaths: [brewLink]),
      .managedByHomebrew(brewLink)
    )
    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: false, linkPath: link, homebrewLinkPaths: [brewLink]),
      .notInstalled,
      "a link at Homebrew's path is not Homebrew's without the cask"
    )
  }

  func testCaskInstallKeepsAWorkingLink() throws {
    let helper = try makeHelper(in: "Rockshot.app")
    let brewLink = directory.appendingPathComponent("brew-rockshot").path
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: helper)

    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: true, linkPath: link, homebrewLinkPaths: [brewLink]),
      .installed
    )
  }

  func testCaskInstallDetection() throws {
    let caskroom = directory.appendingPathComponent("Caskroom/rockshot")
    let app = URL(fileURLWithPath: "/Applications/Rockshot.app")

    XCTAssertFalse(CLIToolInstaller.isCaskInstalled(appBundleURL: app, caskroomPaths: [caskroom.path]))

    try FileManager.default.createDirectory(at: caskroom, withIntermediateDirectories: true)
    XCTAssertTrue(CLIToolInstaller.isCaskInstalled(appBundleURL: app, caskroomPaths: [caskroom.path]))
    XCTAssertFalse(CLIToolInstaller.isCaskInstalled(
      appBundleURL: URL(fileURLWithPath: "/tmp/Rockshot Debug.app"),
      caskroomPaths: [caskroom.path]
    ))
  }

  func testDanglingLinkIsPointsElsewhere() throws {
    let helper = try makeHelper(in: "Rockshot.app")
    try FileManager.default.createSymbolicLink(
      atPath: link,
      withDestinationPath: "/Applications/Gone.app/Contents/Helpers/rockshot"
    )

    XCTAssertEqual(
      CLIToolInstaller.state(linkPath: link, helperPath: helper),
      .pointsElsewhere("/Applications/Gone.app/Contents/Helpers/rockshot")
    )
  }

  func testRelativeLinkResolvesAgainstLinkDirectory() throws {
    let helper = try makeHelper(in: "Rockshot.app")
    try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: "Rockshot.app/Contents/Helpers/rockshot")

    XCTAssertEqual(CLIToolInstaller.state(linkPath: link, helperPath: helper), .installed)
  }

  func testLegacyUsrLocalLinkCountsAsInstalled() throws {
    let helper = try makeHelper(in: "Rockshot.app")
    let legacy = directory.appendingPathComponent("legacy-rockshot").path
    try FileManager.default.createSymbolicLink(atPath: legacy, withDestinationPath: helper)

    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: false, linkPath: link, legacyLinkPath: legacy, homebrewLinkPaths: []),
      .installed
    )
    // 新位置被别的东西占着时，照实报告，不被旧链接掩盖。
    FileManager.default.createFile(atPath: link, contents: Data())
    XCTAssertEqual(
      CLIToolInstaller.state(helperPath: helper, caskInstalled: false, linkPath: link, legacyLinkPath: legacy, homebrewLinkPaths: []),
      .blockedByFile
    )
  }

  func testLinkLivesInUserLocalBin() {
    XCTAssertTrue(CLIToolInstaller.linkPath.hasSuffix("/.local/bin/" + CLIToolInstaller.commandName))
    XCTAssertFalse(CLIToolInstaller.linkPath.hasPrefix("/usr/local/"))
  }

  func testReplaceableLinks() throws {
    let otherTool = try makeHelper(in: "Other.app")
    let release = try makeHelper(in: "Rockshot.app")
    let debug = try makeHelper(in: "Rockshot Debug.app")

    XCTAssertTrue(CLIToolInstaller.isReplaceable(release, isDebugBuild: false))
    XCTAssertTrue(
      CLIToolInstaller.isReplaceable(debug, isDebugBuild: false),
      "release reclaims a rockshot link an older Debug build made"
    )
    XCTAssertTrue(CLIToolInstaller.isReplaceable(debug, isDebugBuild: true))
    XCTAssertFalse(CLIToolInstaller.isReplaceable(release, isDebugBuild: true), "Debug never takes a release link")

    for isDebugBuild in [false, true] {
      XCTAssertTrue(
        CLIToolInstaller.isReplaceable("/Applications/Gone.app/bin/rockshot", isDebugBuild: isDebugBuild),
        "dangling links are replaceable"
      )
      XCTAssertFalse(
        CLIToolInstaller.isReplaceable(otherTool, isDebugBuild: isDebugBuild),
        "another tool's existing binary"
      )
    }
  }

  func testDebugBuildLinksItsOwnName() {
    // Tests run inside the Debug app.
    XCTAssertTrue(CLIToolInstaller.isDebugBuild)
    XCTAssertTrue(CLIToolInstaller.linkPath.hasSuffix("/.local/bin/rockshot-debug"))
    XCTAssertEqual(CLIToolInstaller.legacyLinkPath, "/usr/local/bin/rockshot-debug")
  }

  func testTemporaryLocations() {
    XCTAssertTrue(CLIToolInstaller.isTemporaryLocation(URL(fileURLWithPath: "/Volumes/Rockshot/Rockshot.app")))
    XCTAssertTrue(CLIToolInstaller.isTemporaryLocation(
      URL(fileURLWithPath: "/private/var/folders/xy/T/AppTranslocation/ABC/d/Rockshot.app")
    ))
    XCTAssertFalse(CLIToolInstaller.isTemporaryLocation(URL(fileURLWithPath: "/Applications/Rockshot.app")))
  }

  func testAppleScriptQuoting() {
    XCTAssertEqual(
      CLIToolInstaller.appleScriptQuoted(#"ln -sfn '/a "b"\c' x"#),
      #""ln -sfn '/a \"b\"\\c' x""#
    )
  }

  func testShellQuoting() {
    XCTAssertEqual(CLIToolInstaller.shellQuoted("/Applications/Rockshot Debug.app"), "'/Applications/Rockshot Debug.app'")
    XCTAssertEqual(CLIToolInstaller.shellQuoted("it's"), "'it'\\''s'")
  }

  func testHelperURLIsInsideAppBundle() {
    XCTAssertEqual(
      CLIToolInstaller.helperURL(appBundleURL: URL(fileURLWithPath: "/Applications/Rockshot.app")).path,
      "/Applications/Rockshot.app/Contents/Helpers/rockshot"
    )
  }
}
