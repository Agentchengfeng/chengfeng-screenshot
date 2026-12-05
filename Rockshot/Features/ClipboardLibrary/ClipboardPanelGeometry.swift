//
//  ClipboardPanelGeometry.swift
//  Rockshot
//
//  [INPUT]: 只依赖 CoreGraphics 几何类型
//  [OUTPUT]: ClipboardPanelGeometry（默认/最小尺寸、唤出时的窗口位置、网格列数）
//  [POS]: 剪贴板面板的纯几何规则。ClipboardPanelController 用它摆窗口，
//         ClipboardPanelView 用它按宽度定列数，视图模型用同一列数做上下键跳行。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import CoreGraphics

nonisolated enum ClipboardPanelGeometry {
  static let defaultSize = CGSize(width: 880, height: 600)
  /// 侧栏 184 + 两列卡片仍可读的最小尺寸。
  static let minimumSize = CGSize(width: 600, height: 400)
  /// 一张卡片的理想最小宽度。内容区宽度按它切分列数。
  static let minimumCardWidth: CGFloat = 210
  static let maximumColumns = 6
  static let minimumColumns = 1

  /// 唤出时的窗口位置。
  /// 记住的窗口仍完整落在鼠标所在屏幕上：原样恢复（用户拖过、缩放过的结果都保留）。
  /// 否则：用记住的大小（夹到屏幕内），放在该屏幕上三分之一处、水平居中。
  static func frame(saved: CGRect?, visible: CGRect) -> CGRect {
    if let saved, visible.contains(saved) { return saved }
    let base = saved?.size ?? defaultSize
    let size = CGSize(
      width: min(max(base.width, minimumSize.width), visible.width),
      height: min(max(base.height, minimumSize.height), visible.height)
    )
    let top = min(120, visible.height * 0.12)
    let y = max(visible.minY, visible.maxY - size.height - top)
    return CGRect(x: visible.midX - size.width / 2, y: y, width: size.width, height: size.height)
  }

  /// 内容区宽度对应的网格列数。
  static func columns(forContentWidth width: CGFloat) -> Int {
    guard width > 0 else { return 3 }
    let fitted = Int(width / minimumCardWidth)
    return min(max(fitted, minimumColumns), maximumColumns)
  }
}
