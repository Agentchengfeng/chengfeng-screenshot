/**
 * [INPUT]: 依赖 QuickAccessPinWindowState 的存储属性；依赖 QuickAccessSuperPinModels 的
 *          QuickAccessPinOpacity、QuickAccessPinGhostSession、QuickAccessPinHUD 与 QuickAccessPinLoupe。
 * [OUTPUT]: 为 QuickAccessPinWindowState 扩展超级钉图行为：toggleGhost、setGhost、adjustOpacity、
 *           flashHUD、flashZoomHUD 与 effectiveImageOpacity。
 * [POS]: 超级钉图的状态迁移层。键盘、滚轮、按钮三条入口都汇到这里，保证穿透与透明度只有一套账。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import Foundation

extension QuickAccessPinWindowState {
  // ==========================================================================
  // MARK: - 穿透临摹
  // ==========================================================================

  func toggleGhost() {
    setGhost(!isGhost)
  }

  /// 进入穿透时解除锁定（两种放行方式互斥），并把满不透明的钉图降到 50%；
  /// 退出时归还进入前的透明度。
  func setGhost(_ enabled: Bool) {
    guard enabled != isGhost else { return }
    if enabled {
      isLocked = false
      opacity = ghostSession.enter(currentOpacity: opacity)
      isGhost = true
    } else {
      opacity = ghostSession.exit(currentOpacity: opacity)
      isGhost = false
      isGhostRevealed = false
    }
    flashHUD(.opacity(percent: QuickAccessPinOpacity.percent(opacity), isGhost: isGhost))
  }

  // ==========================================================================
  // MARK: - 透明度
  // ==========================================================================

  func adjustOpacity(by delta: Double) {
    guard delta != 0 else { return }
    let next = QuickAccessPinOpacity.adjusted(opacity, by: delta)
    if next != opacity { opacity = next }
    // 到边界时也亮一下 HUD，让用户知道已到 15% 或 100%。
    flashHUD(.opacity(percent: QuickAccessPinOpacity.percent(opacity), isGhost: isGhost))
  }

  /// 图像实际透明度。锁定模式悬停时沿用原有的 18% 淡出，穿透模式不再额外淡出。
  var effectiveImageOpacity: Double {
    let base = QuickAccessPinOpacity.clamped(opacity)
    if isLocked && isMouseInside { return min(base, 0.18) }
    return base
  }

  var isPixelMode: Bool {
    QuickAccessPinLoupe.isPixelMode(zoomFactor: zoomFactor)
  }

  // ==========================================================================
  // MARK: - HUD
  // ==========================================================================

  func flashZoomHUD() {
    flashHUD(.zoom(percent: zoomPercent, isPixelMode: isPixelMode))
  }

  /// 显示一个胶囊。新胶囊顶替旧胶囊，旧胶囊的定时收起因 token 失效而作废。
  func flashHUD(_ message: QuickAccessPinHUD) {
    hudToken &+= 1
    let token = hudToken
    hud = message
    guard let duration = message.duration else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
      MainActor.assumeIsolated {
        guard let self, self.hudToken == token else { return }
        self.hud = nil
      }
    }
  }
}
