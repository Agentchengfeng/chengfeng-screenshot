//
//  AnnotateToolFamilyTests.swift
//  RockshotTests
//
//  [INPUT]: 依赖 Rockshot 的 AnnotateToolFamily、AnnotationToolType、AnnotateToolbarCollapsibleItem
//  [OUTPUT]: 验证工具家族的覆盖、互斥与「上次用过的变体」选择规则
//  [POS]: 工具栏分组模型的单元测试
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import XCTest
@testable import Rockshot

final class AnnotateToolFamilyTests: XCTestCase {
  func testFamiliesCoverPrimaryToolsExactlyOnce() {
    let grouped = AnnotateToolFamily.toolbarFamilies.flatMap(\.tools)
    XCTAssertEqual(Set(grouped), Set(AnnotationToolType.primaryTools))
    XCTAssertEqual(grouped.count, Set(grouped).count, "a tool must not sit in two families")
  }

  func testFamilyLookup() {
    XCTAssertEqual(AnnotateToolFamily.family(of: .oval), .shape)
    XCTAssertEqual(AnnotateToolFamily.family(of: .line), .line)
    XCTAssertEqual(AnnotateToolFamily.family(of: .highlighter), .draw)
    XCTAssertNil(AnnotateToolFamily.family(of: .selection))
    XCTAssertNil(AnnotateToolFamily.family(of: .stamp))
  }

  func testRepresentativePrefersSelectedMember() {
    let tool = AnnotateToolFamily.shape.representative(selected: .oval, remembered: "rectangle")
    XCTAssertEqual(tool, .oval)
  }

  func testRepresentativeFallsBackToRememberedThenDefault() {
    XCTAssertEqual(
      AnnotateToolFamily.shape.representative(selected: .selection, remembered: "filledRectangle"),
      .filledRectangle
    )
    // 记忆值不属于本家族或已失效时，回到默认变体。
    XCTAssertEqual(AnnotateToolFamily.shape.representative(selected: .selection, remembered: "arrow"), .rectangle)
    XCTAssertEqual(AnnotateToolFamily.redact.representative(selected: .text, remembered: "gone"), .blur)
  }

  @MainActor
  func testToolbarSlotsShrink() {
    // 20 个图标 → 13 个：工具区只剩 6 个家族槽位。
    XCTAssertEqual(AnnotateToolbarCollapsibleItem.standardItems.count, 6)
    XCTAssertEqual(
      AnnotateToolbarCollapsibleItem.advancedItems.flatMap(\.tools),
      AnnotationToolType.advancedTools
    )
  }
}
