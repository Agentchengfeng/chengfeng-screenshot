/**
 * [INPUT]: 依赖 QuickAccessSuperPinModels 的 QuickAccessPinEdge 与 QuickAccessPinEdgeLayout；
 *          依赖 LiquidGlass 的 liquidGlassChrome 与 LiquidGlassTokens；依赖 L10n.SuperPin 文案。
 * [OUTPUT]: 提供 QuickAccessPinEdgeTabWindow（贴边折叠条面板）与 QuickAccessPinEdgeTabView（缩略图色带 + 玻璃边）。
 * [POS]: 边缘磁吸折叠的「折叠态」外观。QuickAccessSuperPinController 创建、摆放并销毁它；
 *        它只报告点击，不知道钉图窗口的存在。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Combine
import SwiftUI

// ============================================================================
// MARK: - 折叠条面板
// ============================================================================

@MainActor
final class QuickAccessPinEdgeTabWindow: NSPanel {
  private static let tabLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)

  /// 单击折叠条。悬停探出由控制器的指针监听驱动，不依赖应用是否激活。
  var onActivate: (() -> Void)?

  private let model: QuickAccessPinEdgeTabModel

  init(edge: QuickAccessPinEdge, thumbnail: NSImage) {
    model = QuickAccessPinEdgeTabModel(edge: edge, thumbnail: thumbnail)
    super.init(
      contentRect: .zero,
      styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered,
      defer: false
    )
    isFloatingPanel = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = false
    isReleasedWhenClosed = false
    level = Self.tabLevel
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    isMovableByWindowBackground = false
    becomesKeyOnlyIfNeeded = true
    CaptureChromeWindowRegistry.configureAppWindow(self)

    let view = QuickAccessPinEdgeTabView(
      model: model,
      onActivate: { [weak self] in self?.onActivate?() }
    )
    let hosting = QuickAccessEdgePeekHostingView(rootView: view)
    hosting.sizingOptions = []
    contentView = hosting
  }

  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }

  /// 切换静止/探出外观并把面板移到新框。
  func apply(frame newFrame: NSRect, isPeeking: Bool, animated: Bool) {
    model.isPeeking = isPeeking
    guard animated, !RockshotMotionPreferences.shared.reduceMotion else {
      setFrame(newFrame, display: true)
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = isPeeking ? 0.2 : 0.16
      context.timingFunction = CAMediaTimingFunction(name: isPeeking ? .easeOut : .easeIn)
      animator().setFrame(newFrame, display: true)
    }
  }
}

// ============================================================================
// MARK: - 折叠条视图
// ============================================================================

@MainActor
final class QuickAccessPinEdgeTabModel: ObservableObject {
  let edge: QuickAccessPinEdge
  let thumbnail: NSImage
  @Published var isPeeking = false

  init(edge: QuickAccessPinEdge, thumbnail: NSImage) {
    self.edge = edge
    self.thumbnail = thumbnail
  }

  nonisolated deinit {}
}

/// 静止时是一条带缩略图色调的玻璃细条；悬停时探出缩略图预览；单击展开钉图。
struct QuickAccessPinEdgeTabView: View {
  @ObservedObject var model: QuickAccessPinEdgeTabModel
  let onActivate: () -> Void

  private var cornerRadius: CGFloat { model.isPeeking ? 10 : 4 }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    Button(action: onActivate) {
      ZStack {
        // 细条上缩略图被压成一条色带，就是钉图的「色调」；探出后它就是预览。
        Image(nsImage: model.thumbnail)
          .resizable()
          .interpolation(.medium)
          .aspectRatio(contentMode: .fill)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .clipped()
          .saturation(model.isPeeking ? 1 : 1.3)
          .blur(radius: model.isPeeking ? 0 : 2)

        shape
          .fill(Color.black.opacity(model.isPeeking ? 0 : 0.12))
      }
      .clipShape(shape)
      .overlay(shape.strokeBorder(Color.white.opacity(model.isPeeking ? 0.35 : 0.5), lineWidth: 1))
      .liquidGlassChrome(shape: shape, isVisible: !model.isPeeking, emphasis: .overlay)
      .shadow(color: Color.black.opacity(0.25), radius: model.isPeeking ? 10 : 3, x: 0, y: 2)
      .contentShape(shape)
    }
    .buttonStyle(.plain)
    .padding(model.isPeeking ? 6 : 0)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityLabel(L10n.SuperPin.expand)
    .tip(L10n.SuperPin.expand)
  }
}
