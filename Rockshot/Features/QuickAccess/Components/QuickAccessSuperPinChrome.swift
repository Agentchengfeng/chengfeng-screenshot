/**
 * [INPUT]: 依赖 LiquidGlass 设计系统的 liquidGlassControl / liquidGlassChrome 与 LiquidGlassTokens；
 *          依赖 QuickAccessSuperPinModels 的 QuickAccessPinHUD 与 QuickAccessPinGhostMetrics；依赖 L10n.SuperPin 文案。
 * [OUTPUT]: 提供 QuickAccessPinChromeButton（钉图圆形玻璃按钮）、QuickAccessPinToolColumn（穿透 / OCR / 折叠竖排工具）、
 *           QuickAccessPinGhostPill（穿透解锁药丸）与 QuickAccessPinHUDCapsule（透明度 / 缩放 / OCR 玻璃胶囊）。
 * [POS]: 钉图浮层控件库。QuickAccessPinWindowView 负责摆放与显隐，这里只负责长相与点击。
 *        隐藏时用缩放而非透明度，玻璃背板不脱落（Rule 2）。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import SwiftUI

// ============================================================================
// MARK: - 圆形玻璃按钮
// ============================================================================

/// 浮在截图上的圆形按钮。显示时表面常亮，悬停只加深；隐藏时收缩并交出表面。
struct QuickAccessPinChromeButton: View {
  let systemName: String
  let help: String
  let isRevealed: Bool
  var isActive = false
  let action: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// 隐藏态缩放比例，与钉图其他控件一致。
  static let hiddenScale: CGFloat = 0.86

  var body: some View {
    Button(action: action) {
      Image(systemName: systemName)
        .font(.system(size: 12, weight: .bold))
        .foregroundStyle(LiquidGlassTokens.inkOverlay.opacity(isRevealed ? 1 : 0))
        .frame(width: 28, height: 28)
        .liquidGlassControl(
          isActive: isActive && isRevealed,
          in: Circle(),
          emphasis: .overlay,
          showsRestingSurface: isRevealed
        )
        .shadow(color: Color.black.opacity(isRevealed ? 0.12 : 0), radius: 6, x: 0, y: 2)
    }
    .buttonStyle(.plain)
    .scaleEffect(isRevealed ? 1 : Self.hiddenScale)
    .animation(reduceMotion ? nil : LiquidGlassTokens.hoverSpring, value: isRevealed)
    .accessibilityLabel(help)
    .tip(help)
  }
}

// ============================================================================
// MARK: - 超级钉图工具列
// ============================================================================

/// 锁定按钮下方的竖排工具：穿透临摹、识别文字、折叠到边缘。
/// 竖排贴右边，最窄 240pt 的钉图上也不会与底部拖拽把手相撞。
struct QuickAccessPinToolColumn: View {
  let isRevealed: Bool
  let isGhost: Bool
  var isLiveTextActive = false
  var isQuickAnnotating = false
  let onCommand: (QuickAccessPinKeyCommand) -> Void

  var body: some View {
    VStack(spacing: 6) {
      QuickAccessPinChromeButton(
        systemName: "cursorarrow.rays",
        help: isGhost ? L10n.SuperPin.ghostExit : L10n.SuperPin.ghostEnter,
        isRevealed: isRevealed,
        isActive: isGhost
      ) { onCommand(.toggleGhost) }

      QuickAccessPinChromeButton(
        systemName: "text.viewfinder",
        help: L10n.SuperPin.liveTextToggle,
        isRevealed: isRevealed,
        isActive: isLiveTextActive
      ) { onCommand(.toggleLiveText) }
      .contextMenu {
        Button(L10n.SuperPin.recognizeText) {
          onCommand(.recognizeText)
        }
      }

      QuickAccessPinChromeButton(
        systemName: "pencil.line",
        help: L10n.SuperPin.quickAnnotateToggle,
        isRevealed: isRevealed,
        isActive: isQuickAnnotating
      ) { onCommand(.toggleQuickAnnotate) }

      QuickAccessPinChromeButton(
        systemName: "rectangle.righthalf.inset.filled.arrow.right",
        help: L10n.SuperPin.collapse,
        isRevealed: isRevealed
      ) { onCommand(.collapse) }
    }
  }
}

// ============================================================================
// MARK: - 穿透解锁药丸
// ============================================================================

/// 穿透模式下右上角常驻的小药丸。它所在的热区不放行鼠标，点一下就退出穿透。
struct QuickAccessPinGhostPill: View {
  let opacityPercent: Int
  var isVisible = true
  let action: () -> Void

  @State private var isHovering = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    Button(action: action) {
      HStack(spacing: 4) {
        Image(systemName: "cursorarrow.rays")
          .font(.system(size: 10, weight: .bold))
        Text("\(opacityPercent)%")
          .font(.system(size: 10, weight: .semibold))
          .monospacedDigit()
      }
      .foregroundStyle(LiquidGlassTokens.inkOverlay.opacity(isVisible ? (isHovering ? 1 : 0.86) : 0))
      .padding(.horizontal, 8)
      .frame(height: 24)
      .liquidGlassChrome(
        shape: Capsule(style: .continuous),
        isVisible: isVisible,
        isActive: isHovering,
        emphasis: .overlay
      )
      .shadow(color: Color.black.opacity(isVisible ? 0.18 : 0), radius: 5, x: 0, y: 2)
    }
    .buttonStyle(.plain)
    .fixedSize()
    .scaleEffect(isVisible ? (isHovering ? 1.04 : 1) : QuickAccessPinChromeButton.hiddenScale)
    .allowsHitTesting(isVisible)
    .animation(reduceMotion ? nil : LiquidGlassTokens.hoverSpring, value: isVisible)
    .alwaysHover { hovering in
      withAnimation(reduceMotion ? nil : LiquidGlassTokens.hoverSpring) { isHovering = hovering }
    }
    .accessibilityLabel(L10n.SuperPin.ghostExit)
    .tip(L10n.SuperPin.ghostExit)
  }
}

// ============================================================================
// MARK: - HUD 胶囊
// ============================================================================

extension QuickAccessPinHUD {
  /// 胶囊文案，例如「65% · 穿透」「300% · 像素」「已复制文字」。
  var title: String {
    switch self {
    case let .opacity(percent, isGhost):
      return isGhost ? "\(percent)% · \(L10n.SuperPin.ghostShort)" : "\(percent)%"
    case let .zoom(percent, isPixelMode):
      return isPixelMode ? "\(percent)% · \(L10n.SuperPin.pixelShort)" : "\(percent)%"
    case .recognizing:
      return L10n.SuperPin.recognizing
    case .copiedText:
      return L10n.SuperPin.copiedText
    case .noText:
      return L10n.SuperPin.noText
    case .liveTextActive:
      return L10n.SuperPin.liveTextActiveHUD
    case .annotated:
      return L10n.SuperPin.annotatedHUD
    }
  }

  var systemImage: String {
    switch self {
    case .opacity: return "circle.lefthalf.filled"
    case .zoom(_, let isPixelMode): return isPixelMode ? "square.grid.3x3" : "plus.magnifyingglass"
    case .recognizing: return "text.viewfinder"
    case .copiedText: return "checkmark"
    case .noText: return "text.badge.xmark"
    case .liveTextActive: return "text.cursor"
    case .annotated: return "checkmark.circle.fill"
    }
  }
}

/// 短暂浮现的玻璃胶囊。一直挂在视图树里，用缩放与玻璃 identity 隐藏，不做插入/移除。
struct QuickAccessPinHUDCapsule: View {
  let hud: QuickAccessPinHUD?

  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  /// 收起动画期间仍显示最后一条文案，避免胶囊空着缩回去。
  @State private var lastHUD: QuickAccessPinHUD?

  var body: some View {
    let shown = hud ?? lastHUD
    let isVisible = hud != nil
    HStack(spacing: 6) {
      if let shown {
        Image(systemName: shown.systemImage)
          .font(.system(size: 11, weight: .bold))
        Text(shown.title)
          .font(.system(size: 12, weight: .semibold))
          .monospacedDigit()
          .lineLimit(1)
      }
    }
    .foregroundStyle(LiquidGlassTokens.inkOverlay.opacity(isVisible ? 1 : 0))
    .padding(.horizontal, 12)
    .frame(height: 30)
    .liquidGlassChrome(
      shape: Capsule(style: .continuous),
      isVisible: isVisible,
      emphasis: .overlay
    )
    .shadow(color: Color.black.opacity(isVisible ? 0.22 : 0), radius: 8, x: 0, y: 3)
    .fixedSize()
    .scaleEffect(isVisible ? 1 : 0.82)
    .allowsHitTesting(false)
    .animation(reduceMotion ? nil : LiquidGlassTokens.hoverSpring, value: isVisible)
    .onChange(of: hud) { newValue in
      if let newValue { lastHUD = newValue }
    }
    .accessibilityHidden(!isVisible)
  }
}
