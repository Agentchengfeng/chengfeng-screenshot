//
//  ClipboardPanelGeometryTests.swift
//  RockshotTests
//
//  [INPUT]: ClipboardPanelGeometry
//  [OUTPUT]: 面板恢复位置、夹到屏幕内、网格列数的回归测试
//  [POS]: 剪贴板面板窗口几何的纯函数测试。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import XCTest
@testable import Rockshot

final class ClipboardPanelGeometryTests: XCTestCase {
  private let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)

  func testSavedFrameOnScreenIsRestoredAsIs() {
    let saved = CGRect(x: 40, y: 60, width: 1000, height: 700)
    XCTAssertEqual(ClipboardPanelGeometry.frame(saved: saved, visible: screen), saved)
  }

  func testNoSavedFrameCentersDefaultSizeNearTop() {
    let frame = ClipboardPanelGeometry.frame(saved: nil, visible: screen)
    XCTAssertEqual(frame.size, ClipboardPanelGeometry.defaultSize)
    XCTAssertEqual(frame.midX, screen.midX)
    XCTAssertTrue(screen.contains(frame))
  }

  func testOffscreenSavedFrameKeepsSizeButMovesOnScreen() {
    let saved = CGRect(x: 3000, y: 100, width: 900, height: 600)
    let frame = ClipboardPanelGeometry.frame(saved: saved, visible: screen)
    XCTAssertEqual(frame.size, saved.size)
    XCTAssertTrue(screen.contains(frame))
  }

  func testOversizedFrameIsClampedToScreen() {
    let saved = CGRect(x: 5000, y: 0, width: 4000, height: 3000)
    let frame = ClipboardPanelGeometry.frame(saved: saved, visible: screen)
    XCTAssertEqual(frame.size, screen.size)
  }

  func testColumnsFollowWidth() {
    XCTAssertEqual(ClipboardPanelGeometry.columns(forContentWidth: 450), 2)
    // 默认 880 宽：880 - 侧栏 185 - 内边距 24 = 671，三列。
    XCTAssertEqual(ClipboardPanelGeometry.columns(forContentWidth: 671), 3)
    XCTAssertEqual(ClipboardPanelGeometry.columns(forContentWidth: 1300), 6)
    XCTAssertEqual(ClipboardPanelGeometry.columns(forContentWidth: 5000), ClipboardPanelGeometry.maximumColumns)
    XCTAssertEqual(ClipboardPanelGeometry.columns(forContentWidth: 100), 1)
  }
}
