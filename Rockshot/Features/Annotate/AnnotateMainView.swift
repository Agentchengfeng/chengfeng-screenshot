//
//  AnnotateMainView.swift
//  Rockshot
//
//  [INPUT]: 依赖 AnnotateState 的编辑模式与 showsFloatingInspector；依赖工具栏、侧栏、画布、底栏组件
//  [OUTPUT]: 提供 AnnotateMainView，标注窗口的根布局
//  [POS]: 标注编辑器外壳。工具栏 → 画布（浮动检查器叠在顶部）→ 底栏；侧栏从左侧滑入
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import SwiftUI

/// Main container for annotation window layout
struct AnnotateMainView: View {
  @StateObject var state: AnnotateState
  let eventRouter: AnnotateWindowEventRouter
  @ObservedObject private var themeManager = ThemeManager.shared

  var body: some View {
    VStack(spacing: 0) {
      // Hide toolbar in preview mode
      if state.editorMode != .preview {
        AnnotateToolbarView(state: state)

        Divider()
          .background(Color(nsColor: .separatorColor))
      }

      HStack(spacing: 0) {
        // Hide sidebar in preview mode
        if state.showSidebar && state.editorMode != .preview {
          AnnotateSidebarView(state: state)
            .equatable()
            .frame(width: 240)
            .transition(.move(edge: .leading))

          Divider()
            .background(Color.white.opacity(0.1))
        }

        AnnotateCanvasView(state: state, eventRouter: eventRouter)
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .contentShape(Rectangle()) // Constrain hit-test area to frame bounds
          .clipped() // Prevent canvas content from overlapping toolbar/bottombar
          .overlay(alignment: .top) { floatingInspector }
      }

      Divider()
        .background(Color(nsColor: .separatorColor))

      AnnotateBottomBarView(state: state, eventRouter: eventRouter)
    }
    .preferredColorScheme(themeManager.systemAppearance)
    .ignoresSafeArea(.all, edges: .top) // Extend background behind title bar
    .modifier(AnnotateAppleTranslationHost(state: state))
  }

  // ============================================================
  // MARK: 浮动检查器
  // 检查器浮在画布上，不占布局：出现与消失时截图不会跳动、不会重新缩放。
  // ============================================================

  private var floatingInspector: some View {
    ZStack(alignment: .top) {
      if state.showsFloatingInspector {
        AnnotateQuickPropertiesBar(state: state)
          .padding(.top, AnnotateInspectorMotion.topInset)
          .padding(.horizontal, AnnotateInspectorMotion.sideInset)
          // 画的时候让位：按下鼠标即淡出，松开再回来。
          .opacity(state.isCanvasPointerActive ? 0 : 1)
          .allowsHitTesting(!state.isCanvasPointerActive)
          .animation(AnnotateInspectorMotion.yield, value: state.isCanvasPointerActive)
          .transition(AnnotateInspectorMotion.transition)
      }
    }
    .animation(AnnotateInspectorMotion.presence, value: state.showsFloatingInspector)
  }
}

/// 浮动检查器的位置与动效常量。
enum AnnotateInspectorMotion {
  static let topInset: CGFloat = 10
  static let sideInset: CGFloat = 16
  static let presence = Animation.spring(response: 0.26, dampingFraction: 0.88)
  static let yield = Animation.easeOut(duration: 0.12)
  static let transition = AnyTransition
    .opacity
    .combined(with: .scale(scale: 0.96, anchor: .top))
    .combined(with: .offset(y: -6))
}
