//
//  OCREntityAndBraceRecoveryTests.swift
//  RockshotTests
//

import XCTest
@testable import Rockshot

final class OCREntityAndBraceRecoveryTests: XCTestCase {
  func testDetectEntitiesExtractsLinksEmailsPhonesAndQRCodesWithDeduplication() {
    let text = """
    Docs: https://rockshot.app/docs
    Email: hello@rockshot.app
    Phone: 138 0013 8000
    """
    let qrPayloads = ["https://rockshot.app/docs", "WIFI:S:OfficeNet;T:WPA;P:secret;;"]
    let entities = OCRLinkDetector.detectEntities(
      in: text,
      qrPayloads: qrPayloads,
      options: OCREntityDetectionOptions(includeLinks: true, includeQRCodes: true, includeEmails: true, includePhones: true)
    )

    XCTAssertEqual(entities.filter { $0.kind == .qrCode }.count, 2)
    // https://rockshot.app/docs 已由 QR 命中，不再作为重复 link 出现
    XCTAssertEqual(entities.filter { $0.kind == .link }.count, 0)
    XCTAssertEqual(entities.filter { $0.kind == .email }.map(\.rawValue), ["hello@rockshot.app"])
    XCTAssertEqual(entities.filter { $0.kind == .phone }.count, 1)
  }

  func testDetectEntitiesRespectsOptionToggles() {
    let text = "https://rockshot.app hello@rockshot.app 13800138000"
    let entities = OCRLinkDetector.detectEntities(
      in: text,
      options: OCREntityDetectionOptions(includeLinks: true, includeQRCodes: false, includeEmails: false, includePhones: false)
    )
    XCTAssertEqual(entities.map(\.kind), [.link])
  }

  func testRecoverSwallowedClosingBracesRestoresBlankGapAndTrailingBraces() {
    let visionDroppedLines = [
      "func greet() {",
      "  if ready {",
      "    print(\"hi\")",
      "",
      "  nextStep()",
    ]

    let recovered = OCRCodeExtractor.recoverSwallowedClosingBraces(visionDroppedLines, kind: .sourceCode)
    XCTAssertEqual(recovered, [
      "func greet() {",
      "  if ready {",
      "    print(\"hi\")",
      "  }",
      "  nextStep()",
      "}",
    ])
  }

  func testRecoverSwallowedClosingBracesFixesMisreadPipeLine() {
    let lines = [
      "struct Demo {",
      "  let id: Int",
      "|",
    ]
    let recovered = OCRCodeExtractor.recoverSwallowedClosingBraces(lines, kind: .sourceCode)
    XCTAssertEqual(recovered.last, "}")
  }

  func testRecoverSwallowedClosingBracesDoesNotMutateBalancedCode() {
    let balanced = [
      "func add(_ a: Int, _ b: Int) -> Int {",
      "  return a + b",
      "}",
    ]
    let recovered = OCRCodeExtractor.recoverSwallowedClosingBraces(balanced, kind: .sourceCode)
    XCTAssertEqual(recovered, balanced)
  }
}
