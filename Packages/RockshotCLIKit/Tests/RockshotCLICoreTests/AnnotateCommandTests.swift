//
//  AnnotateCommandTests.swift
//  RockshotCLICoreTests
//

@testable import RockshotCLICore
import RockshotCLIProtocol
import XCTest

final class AnnotateCommandTests: XCTestCase {
  func testAnnotateCommand_parsesBeautifyChromeStepsAndCallouts() throws {
    let command = try RockshotCommand.parseAsRoot([
      "annotate",
      "raw.png",
      "--beautify", "auto",
      "--chrome", "macos",
      "--step", "1@立即更新",
      "--step", "2@420,160",
      "--box", "立即更新",
      "--callout", "点击这里升级@立即更新",
      "--arrow", "120,80->320,160",
      "-o", "tutorial-step1.png",
    ])
    guard let annotate = command as? AnnotateCommand else {
      return XCTFail("Expected AnnotateCommand, got \(type(of: command))")
    }
    XCTAssertEqual(annotate.input, "raw.png")
    XCTAssertEqual(annotate.beautify, "auto")
    XCTAssertEqual(annotate.chrome, "macos")
    XCTAssertEqual(annotate.steps, ["1@立即更新", "2@420,160"])
    XCTAssertEqual(annotate.boxes, ["立即更新"])
    XCTAssertEqual(annotate.callouts, ["点击这里升级@立即更新"])
    XCTAssertEqual(annotate.arrows, ["120,80->320,160"])
    XCTAssertEqual(annotate.output, "tutorial-step1.png")
  }

  func testAnnotateCommand_requiresAtLeastOneEditOption() {
    XCTAssertThrowsError(try RockshotCommand.parseAsRoot(["annotate", "raw.png", "-o", "out.png"]))
  }

  func testAnnotateCommand_rejectsInvalidCalloutFormat() {
    XCTAssertThrowsError(
      try RockshotCommand.parseAsRoot([
        "annotate", "raw.png",
        "--callout", "没有目标分隔符",
      ])
    )
  }

  func testCaptureWindow_parsesBeautifyAndChrome() throws {
    let command = try RockshotCommand.parseAsRoot([
      "capture", "window",
      "--app", "Safari",
      "--beautify", "auto",
      "--chrome", "arc",
      "-o", "safari.png",
    ])
    guard let windowCommand = command as? WindowCommand else {
      return XCTFail("Expected WindowCommand, got \(type(of: command))")
    }
    let options = try windowCommand.output.captureOptions()
    XCTAssertEqual(options.beautify, "auto")
    XCTAssertEqual(options.windowChrome, "arc")
  }
}
