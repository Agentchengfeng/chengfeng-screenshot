//
//  AnnotateImageTransformMenu.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、SwiftUI、AnnotateState、ToolbarButton 与 L10n.SuperAnnotate。
 * [OUTPUT]: 提供 AnnotateImageTransformAction、AnnotateImageTransformMenuItems、
 *           AnnotateImageToolbarMenuButton、ClosureMenuItem、MenuAnchor 与 MenuAnchorView。
 * [POS]: 标注工具栏「图像」菜单与画布右键菜单共用的整图动作入口（旋转翻转、原位改字、隐私盾、聊天头像昵称打码、抠图）。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

// MARK: - Actions

/// One whole-image transform action with its shortcut hint.
struct AnnotateImageTransformAction: Identifiable {
  let id: String
  let title: String
  let symbol: String
  /// Lower-case key, matching `AnnotateWindow`'s key-code handling.
  let key: Character
  let modifiers: NSEvent.ModifierFlags
  let perform: (AnnotateState) -> Void
  let startsGroup: Bool

  static let all: [AnnotateImageTransformAction] = [
    AnnotateImageTransformAction(
      id: "rotate-left", title: L10n.AnnotateUI.rotateLeft, symbol: "rotate.left",
      key: "l", modifiers: [.command], perform: { $0.rotateImage(clockwise: false) }, startsGroup: false
    ),
    AnnotateImageTransformAction(
      id: "rotate-right", title: L10n.AnnotateUI.rotateRight, symbol: "rotate.right",
      key: "r", modifiers: [.command], perform: { $0.rotateImage(clockwise: true) }, startsGroup: false
    ),
    AnnotateImageTransformAction(
      id: "flip-horizontal", title: L10n.AnnotateUI.flipHorizontal,
      symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right",
      key: "h", modifiers: [.command, .control], perform: { $0.flipImage(.horizontal) }, startsGroup: true
    ),
    AnnotateImageTransformAction(
      id: "flip-vertical", title: L10n.AnnotateUI.flipVertical,
      symbol: "arrow.up.and.down.righttriangle.up.righttriangle.down",
      key: "v", modifiers: [.command, .control], perform: { $0.flipImage(.vertical) }, startsGroup: false
    ),
  ]

  var swiftUIModifiers: EventModifiers {
    var result: EventModifiers = []
    if modifiers.contains(.command) { result.insert(.command) }
    if modifiers.contains(.control) { result.insert(.control) }
    if modifiers.contains(.option) { result.insert(.option) }
    if modifiers.contains(.shift) { result.insert(.shift) }
    return result
  }
}

// MARK: - Context Menu Items

/// SwiftUI items for the canvas `.contextMenu`.
struct AnnotateImageTransformMenuItems: View {
  @ObservedObject var state: AnnotateState

  var body: some View {
    ForEach(AnnotateImageTransformAction.all) { action in
      if action.startsGroup {
        Divider()
      }
      Button {
        action.perform(state)
      } label: {
        Label(action.title, systemImage: action.symbol)
      }
      .keyboardShortcut(KeyEquivalent(action.key), modifiers: action.swiftUIModifiers)
    }
    .disabled(!state.canRotateImage)
  }
}

// MARK: - Toolbar Button

/// 工具栏「图像」菜单：整图操作收在一处——添加图片、剪切、旋转翻转、移除背景。
/// 原生 NSMenu 而非 SwiftUI `Menu`：后者的标签会被 AppKit 重绘（字形更细、没有悬停玻璃），
/// 也不显示快捷键提示。剪切进行中时，按钮换成剪刀图标并呈选中态。
struct AnnotateImageToolbarMenuButton: View {
  /// 不观察：选中与图标来自工具栏快照，菜单打开时再读实时状态。
  let state: AnnotateState
  let isCutOutSelected: Bool
  @State private var anchor = MenuAnchor()
  @State private var isMenuOpen = false

  var body: some View {
    ToolbarButton(
      icon: isCutOutSelected ? AnnotationToolType.cutOut.icon : "lucide.image",
      isSelected: isCutOutSelected || isMenuOpen,
      activeGlassTint: nil,
      showsMenuIndicator: true
    ) {
      presentMenu()
    }
    .background(MenuAnchorView(anchor: anchor))
  }

  private func presentMenu() {
    guard let view = anchor.view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false

    let addImage = ClosureMenuItem(title: L10n.Combine.pickerTitle, keyEquivalent: "") {
      AnnotateToolbarCollapsibleItem.postAddImage()
    }
    addImage.image = NSImage.glyph("lucide.image-plus")
    menu.addItem(addImage)

    let addFromClipboard = ClosureMenuItem(title: "从剪贴板添加拼接图片", keyEquivalent: "") {
      AnnotateToolbarCollapsibleItem.postAddImageFromClipboard()
    }
    addFromClipboard.image = NSImage(systemSymbolName: "photo.on.rectangle.angled", accessibilityDescription: nil)
    menu.addItem(addFromClipboard)

    menu.addItem(AnnotateToolbarHelp.menuItem(for: .cutOut, state: state, isEnabled: state.canApplyCutOut))

    menu.addItem(.separator())
    for action in AnnotateImageTransformAction.all {
      if action.startsGroup {
        menu.addItem(.separator())
      }
      let item = ClosureMenuItem(title: action.title, keyEquivalent: String(action.key)) { [weak state] in
        guard let state else { return }
        action.perform(state)
      }
      item.keyEquivalentModifierMask = action.modifiers
      item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
      item.isEnabled = state.canRotateImage
      menu.addItem(item)
    }

    menu.addItem(.separator())
    menu.addItem(editImageTextItem())
    menu.addItem(privacyShieldItem())
    menu.addItem(chatRedactItem())
    menu.addItem(.separator())
    menu.addItem(removeBackgroundItem())

    isMenuOpen = true
    // Drop just below the button's leading edge, like a native toolbar pull-down.
    let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4)
    menu.popUp(positioning: nil, at: origin, in: view)
    isMenuOpen = false
  }

  private func editImageTextItem() -> NSMenuItem {
    let item = ClosureMenuItem(title: L10n.SuperAnnotate.editImageText, keyEquivalent: "e") { [weak state] in
      state?.triggerInPlaceTextAction()
    }
    item.keyEquivalentModifierMask = [.command, .shift]
    item.image = NSImage.glyph(state.isInPlaceTextProcessing ? "lucide.hourglass" : "lucide.pencil-line")
    item.state = state.isInPlaceTextSelecting ? .on : .off
    item.isEnabled = state.canEditImageTextInPlace
    return item
  }

  private func privacyShieldItem() -> NSMenuItem {
    let item = ClosureMenuItem(title: L10n.SuperAnnotate.privacyShieldSkeleton, keyEquivalent: "") { [weak state] in
      state?.autoRedactSensitiveData(preferredBlurType: .skeleton)
    }
    item.image = NSImage.glyph(state.isSensitiveRedactionScanning ? "lucide.hourglass" : "shield.lefthalf.filled")
    item.isEnabled = state.hasImage && !state.isAnyAutoRedactionScanning && state.editorMode == .annotate && !state.isCropInteractionActive
    return item
  }

  private func chatRedactItem() -> NSMenuItem {
    let item = ClosureMenuItem(title: L10n.SuperAnnotate.chatRedact, keyEquivalent: "") { [weak state] in
      state?.autoRedactChat()
    }
    item.image = NSImage.glyph(state.isChatRedactionScanning ? "lucide.hourglass" : "bubble.left.and.bubble.right")
    item.isEnabled = state.canAutoRedactChat
    return item
  }

  private func removeBackgroundItem() -> NSMenuItem {
    let item = ClosureMenuItem(title: L10n.PreferencesCapture.removeBackground, keyEquivalent: "") { [weak state] in
      state?.toggleBackgroundCutout()
    }
    item.image = NSImage.glyph(state.isCutoutProcessing ? "lucide.hourglass" : "lucide.scissors-line-dashed")
    item.state = state.isCutoutApplied ? .on : .off
    item.isEnabled = state.canUseBackgroundCutout && state.hasImage && !state.isCutoutProcessing
    if !state.canUseBackgroundCutout {
      item.toolTip = L10n.AnnotateUI.requiresMacOS14OrLater
    }
    return item
  }
}

final class ClosureMenuItem: NSMenuItem {
  private let handler: () -> Void

  init(title: String, keyEquivalent: String, handler: @escaping () -> Void) {
    self.handler = handler
    super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
    target = self
  }

  @available(*, unavailable)
  required init(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  @objc private func fire() {
    handler()
  }
}

final class MenuAnchor {
  weak var view: NSView?
}

struct MenuAnchorView: NSViewRepresentable {
  let anchor: MenuAnchor

  func makeNSView(context: Context) -> NSView {
    let view = NSView()
    anchor.view = view
    return view
  }

  func updateNSView(_ nsView: NSView, context: Context) {
    anchor.view = nsView
  }
}
