//
//  DoctorTests.swift
//  RockshotCLICoreTests
//

import Foundation
@testable import RockshotCLICore
@testable import RockshotCLIProtocol
import XCTest

final class DoctorTests: XCTestCase {
  private var directory: URL!

  override func setUpWithError() throws {
    directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("DoctorTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: directory)
  }

  private func makeExecutable(_ relativePath: String) throws -> URL {
    let url = directory.appendingPathComponent(relativePath)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: url.path, contents: Data(), attributes: [.posixPermissions: 0o755])
    return url.resolvingSymlinksInPath()
  }

  // MARK: - PATH

  func testPathPassesWhenLinkResolvesToThisBinary() throws {
    let helper = try makeExecutable("Rockshot.app/Contents/Helpers/rockshot")
    let bin = directory.appendingPathComponent("bin", isDirectory: true)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: bin.appendingPathComponent("rockshot"), withDestinationURL: helper)

    let check = Doctor.pathCheck(path: "/nonexistent:\(bin.path)", executable: helper)

    XCTAssertTrue(check.ok, check.detail)
  }

  func testPathFlagsAnotherCopyWithoutFailingTheRun() throws {
    let helper = try makeExecutable("Rockshot.app/Contents/Helpers/rockshot")
    let other = try makeExecutable("bin/rockshot")

    let check = Doctor.pathCheck(path: other.deletingLastPathComponent().path, executable: helper)

    XCTAssertFalse(check.ok)
    XCTAssertNil(check.failureCode, "PATH is advisory")
  }

  func testPathMissing() {
    let check = Doctor.pathCheck(path: directory.path, executable: nil)

    XCTAssertFalse(check.ok)
    XCTAssertNotNil(check.hint)
  }

  func testPathMissingForCaskInstallPointsAtHomebrew() {
    let check = Doctor.pathCheck(path: directory.path, executable: nil, caskInstalled: true)

    XCTAssertFalse(check.ok)
    XCTAssertEqual(check.hint, Doctor.homebrewHint)
  }

  func testCaskInstallDetection() throws {
    let caskroom = directory.appendingPathComponent("Caskroom/rockshot")
    let helper = URL(fileURLWithPath: "/Applications/Rockshot.app/Contents/Helpers/rockshot")
    let debugHelper = URL(fileURLWithPath: "/tmp/Rockshot Debug.app/Contents/Helpers/rockshot")

    XCTAssertFalse(Doctor.isCaskInstall(executable: helper, caskroomPaths: [caskroom.path]))

    try FileManager.default.createDirectory(at: caskroom, withIntermediateDirectories: true)
    XCTAssertTrue(Doctor.isCaskInstall(executable: helper, caskroomPaths: [caskroom.path]))
    XCTAssertFalse(Doctor.isCaskInstall(executable: debugHelper, caskroomPaths: [caskroom.path]))
    XCTAssertFalse(Doctor.isCaskInstall(executable: nil, caskroomPaths: [caskroom.path]))
  }

  func testInstallHintQuotesThisBinary() {
    XCTAssertEqual(
      Doctor.installHint(for: URL(fileURLWithPath: "/tmp/Rockshot's.app/Contents/Helpers/rockshot")),
      "sudo mkdir -p /usr/local/bin && sudo ln -sfn '/tmp/Rockshot'\\''s.app/Contents/Helpers/rockshot' /usr/local/bin/rockshot"
    )
    XCTAssertEqual(
      Doctor.installHint(
        for: URL(fileURLWithPath: "/tmp/Rockshot Debug.app/Contents/Helpers/rockshot"),
        commandName: CommandName.debug
      ),
      "sudo mkdir -p /usr/local/bin && sudo ln -sfn '/tmp/Rockshot Debug.app/Contents/Helpers/rockshot' "
        + "/usr/local/bin/rockshot-debug"
    )
  }

  // MARK: - Command name

  private func makeApp(_ name: String, bundleID: String) throws -> URL {
    let helper = try makeExecutable("\(name)/Contents/Helpers/rockshot")
    let plist = try PropertyListSerialization.data(
      fromPropertyList: ["CFBundleIdentifier": bundleID],
      format: .xml,
      options: 0
    )
    try plist.write(to: directory.appendingPathComponent("\(name)/Contents/Info.plist"))
    return helper
  }

  func testCommandNameFollowsTheEnclosingApp() throws {
    let release = try makeApp("Rockshot.app", bundleID: "ai.qiaomu.rockshot")
    let debug = try makeApp("Rockshot Debug.app", bundleID: "ai.qiaomu.rockshot.debug")

    XCTAssertEqual(Doctor.commandName(for: release), "rockshot")
    XCTAssertEqual(Doctor.commandName(for: debug), "rockshot-debug")
    XCTAssertEqual(Doctor.commandName(for: nil), "rockshot", "swift run rockshot-dev")
  }

  func testDebugPathCheckIgnoresTheReleaseLink() throws {
    let debug = try makeApp("Rockshot Debug.app", bundleID: "ai.qiaomu.rockshot.debug")
    let release = try makeExecutable("Rockshot.app/Contents/Helpers/rockshot")
    let bin = directory.appendingPathComponent("bin", isDirectory: true)
    try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: bin.appendingPathComponent("rockshot"), withDestinationURL: release)

    let missing = Doctor.pathCheck(path: bin.path, executable: debug, commandName: CommandName.debug)
    XCTAssertFalse(missing.ok)
    XCTAssertEqual(missing.detail, "rockshot-debug is not on PATH")

    try FileManager.default.createSymbolicLink(
      at: bin.appendingPathComponent("rockshot-debug"),
      withDestinationURL: debug
    )
    XCTAssertTrue(Doctor.pathCheck(path: bin.path, executable: debug, commandName: CommandName.debug).ok)
  }

  // MARK: - Status and exit code

  func testStatusChecksAndExitCode() {
    let checks = Doctor.statusChecks(CLIStatus(
      appVersion: "2.1.0",
      cliEnabled: true,
      onboardingCompleted: true,
      screenRecordingPermission: .denied,
      authorization: .undetermined
    ))

    XCTAssertEqual(checks.map(\.name), ["command line access", "onboarding", "screen recording", "authorization"])
    XCTAssertEqual(checks.map(\.ok), [true, true, false, true])
    XCTAssertEqual(DoctorReport(checks: checks).failureCode, .permissionDenied)
  }

  func testFirstCodedFailureWins() {
    let report = DoctorReport(checks: [
      .pass("cli", "ok"),
      .fail("path", "missing", hint: nil, code: nil),
      .fail("command line access", "disabled", hint: nil, code: .disabled),
      .fail("onboarding", "not completed", hint: nil, code: .onboardingIncomplete),
    ])

    XCTAssertEqual(report.failureCode, .disabled)
    XCTAssertNil(DoctorReport(checks: [.pass("cli", "ok"), .fail("path", "x", hint: nil, code: nil)]).failureCode)
  }

  func testHumanOutput() {
    let report = DoctorReport(checks: [
      .pass("app", "/Applications/Rockshot.app (ai.qiaomu.rockshot)"),
      .fail("screen recording", "not granted", hint: "Enable it", code: .permissionDenied),
    ])

    XCTAssertEqual(
      report.humanDescription,
      "✓ app: /Applications/Rockshot.app (ai.qiaomu.rockshot)\n✗ screen recording: not granted\n    hint: Enable it"
    )
  }
}
