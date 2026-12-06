//
//  RockshotDefaultOnFeaturesTests.swift
//  RockshotTests
//
//  [INPUT]: RockshotDefaultOnFeatures.isFreshInstall / cliDecision / noteFreshInstall
//  [OUTPUT]: 开机启动与 rockshot 命令“默认开启”的决策测试
//  [POS]: 守住两条底线：新装才自动开机启动；用户关过的（cliEnabled=false、卸载过）不覆盖。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

@testable import Rockshot
import XCTest

@MainActor
final class RockshotDefaultOnFeaturesTests: XCTestCase {
  private var defaults: UserDefaults!
  private var suiteName: String!

  override func setUp() {
    suiteName = "RockshotDefaultOnFeaturesTests.\(UUID().uuidString)"
    defaults = UserDefaults(suiteName: suiteName)
  }

  override func tearDown() {
    defaults.removePersistentDomain(forName: suiteName)
  }

  func testFreshInstallOnlyWhenNothingWasEverSet() {
    XCTAssertTrue(RockshotDefaultOnFeatures.isFreshInstall(defaults))

    defaults.set(false, forKey: PreferencesKeys.onboardingCompleted)
    XCTAssertFalse(RockshotDefaultOnFeatures.isFreshInstall(defaults), "引导开始过就是老用户")

    defaults.removeObject(forKey: PreferencesKeys.onboardingCompleted)
    defaults.set(1, forKey: PreferencesKeys.recommendedDefaultsProfileVersion)
    XCTAssertFalse(RockshotDefaultOnFeatures.isFreshInstall(defaults))
  }

  func testNoteFreshInstallMarksLoginItemPending() {
    RockshotDefaultOnFeatures.noteFreshInstall(hasUserConfigFile: false, defaults: defaults)
    XCTAssertTrue(defaults.bool(forKey: RockshotDefaultOnFeatures.Keys.loginItemPending))
  }

  func testExistingConfigFileOrOldUserSkipsLoginItem() {
    RockshotDefaultOnFeatures.noteFreshInstall(hasUserConfigFile: true, defaults: defaults)
    XCTAssertFalse(defaults.bool(forKey: RockshotDefaultOnFeatures.Keys.loginItemPending))

    defaults.set(true, forKey: PreferencesKeys.onboardingCompleted)
    RockshotDefaultOnFeatures.noteFreshInstall(hasUserConfigFile: false, defaults: defaults)
    XCTAssertFalse(defaults.bool(forKey: RockshotDefaultOnFeatures.Keys.loginItemPending))
  }

  func testCLIDecision() {
    func decide(
      applied: Bool = false, off: Bool = false, optedOut: Bool = false,
      temporary: Bool = false, state: CLIToolInstaller.State = .notInstalled
    ) -> RockshotDefaultOnFeatures.CLIDecision {
      RockshotDefaultOnFeatures.cliDecision(
        alreadyApplied: applied, cliExplicitlyOff: off, optedOut: optedOut,
        isTemporaryLocation: temporary, state: state
      )
    }
    XCTAssertEqual(decide(), .install)
    XCTAssertEqual(decide(applied: true), .skip, "只装一次，用户删掉链接不补")
    XCTAssertEqual(decide(off: true), .skip, "命令行开关被关掉的不覆盖")
    XCTAssertEqual(decide(optedOut: true), .skip, "设置里卸载过的不覆盖")
    XCTAssertEqual(decide(temporary: true), .later, "安装盘里先不装，移入应用程序后再说")
    XCTAssertEqual(decide(state: .installed), .skip)
    XCTAssertEqual(decide(state: .homebrewLinkMissing), .skip)
    XCTAssertEqual(decide(state: .pointsElsewhere("/x")), .skip)
  }
}
