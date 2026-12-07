//
//  AnnotateRedactionPolicyTests.swift
//  RockshotTests
//

import XCTest
@testable import Rockshot

final class AnnotateRedactionPolicyTests: XCTestCase {
  func testDefaultPolicyDisablesPersonNameAndURLButEnablesCoreSensitiveRules() {
    let suiteName = "AnnotateRedactionPolicyTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defer { defaults.removePersistentDomain(forName: suiteName) }

    let policy = AnnotateRedactionPolicy.load(from: defaults)
    XCTAssertTrue(policy.detectCredentials)
    XCTAssertTrue(policy.detectPhone)
    XCTAssertTrue(policy.detectEmail)
    XCTAssertTrue(policy.detectCardAndID)
    XCTAssertFalse(policy.detectPersonName)
    XCTAssertFalse(policy.detectURLAndIP)
    XCTAssertEqual(policy.defaultBlurType, .skeleton)
    XCTAssertTrue(policy.customTerms.isEmpty)
  }

  func testCustomTermsDetectedCaseInsensitively() {
    let detector = AnnotateSensitiveDataDetector()
    var policy = AnnotateRedactionPolicy()
    policy.customTerms = ["Project Apollo", "internal.corp"]

    let text = "Deploying project apollo to INTERNAL.CORP cluster"
    let matches = detector.detect(in: text, policy: policy)

    XCTAssertEqual(matches.filter { $0.kind == .customTerm }.count, 2)
  }

  func testPersonNameDetectionRespectsPolicyToggleAndFiltersTechStopwords() {
    let detector = AnnotateSensitiveDataDetector()
    let text = "Approved by Tim Cook on GitHub using Swift"

    var offPolicy = AnnotateRedactionPolicy()
    offPolicy.detectPersonName = false
    XCTAssertTrue(detector.detect(in: text, policy: offPolicy).filter { $0.kind == .personName }.isEmpty)

    var onPolicy = AnnotateRedactionPolicy()
    onPolicy.detectPersonName = true
    let matches = detector.detect(in: text, policy: onPolicy)
    let names = matches
      .filter { $0.kind == .personName }
      .map { AnnotateSensitiveDataDetector.nsSubstring(of: text, with: $0.range) }

    XCTAssertTrue(names.contains { $0.contains("Tim Cook") || $0.contains("Cook") })
    XCTAssertFalse(names.contains("GitHub"))
    XCTAssertFalse(names.contains("Swift"))
  }

  func testURLAndIPSkippedWhenPolicyDisabled() {
    let detector = AnnotateSensitiveDataDetector()
    let text = "Visit https://example.com or 192.168.1.25 and contact dev@example.com"

    var policy = AnnotateRedactionPolicy()
    policy.detectURLAndIP = false
    let matches = detector.detect(in: text, policy: policy)

    XCTAssertTrue(matches.contains { $0.kind == .email })
    XCTAssertFalse(matches.contains { $0.kind == .url })
  }

  func testSummaryBreakdownAggregatesCategories() {
    let summary = AnnotateRedactionPolicy.summaryBreakdown(for: [.email, .email, .phoneNumber, .personName])
    XCTAssertNotNil(summary)
    XCTAssertTrue(summary!.contains("2"))
    XCTAssertTrue(summary!.contains("1"))
  }
}
