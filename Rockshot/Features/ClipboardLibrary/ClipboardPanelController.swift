//
//  ClipboardPanelController.swift
//  Rockshot
//
//  [INPUT]: ClipboardPanelViewModel；ClipboardPanelView；ClipboardPanelGeometry；AppKit 的 NSPanel / NSHostingView
//  [OUTPUT]: ClipboardPanelController（show / hide / toggle）、ClipboardPanel（键盘路由）、
//           Notification.Name.clipboardPanelDidShow
//  [POS]: 剪贴板面板的窗口层。键盘路由分三态：确认框（全放行）、灯箱（左右换图）、主视图。全局快捷键、菜单栏、深链都只调用 controller.toggle()。
//         面板是 non-activating：打开它不会抢走前台 App，所以回车后 ⌘V 会落回原 App。
//         面板可拖边缩放（ClipboardPanelResizeHandles）、拖顶栏移动；位置与大小在移动、缩放后写入偏好，下次唤出原样恢复。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

extension Notification.Name {
  /// 面板每次显示后发出：SwiftUI 视图据此把焦点放回搜索框。
  static let clipboardPanelDidShow = Notification.Name("clipboardPanelDidShow")
}

// ============================================================
// MARK: - Controller
// ============================================================

@MainActor
final class ClipboardPanelController {
  static let shared = ClipboardPanelController()

  nonisolated deinit {}

  private(set) lazy var viewModel = ClipboardPanelViewModel()
  private var panel: ClipboardPanel?
  private var cancellables: Set<AnyCancellable> = []


  private init() {}

  var isVisible: Bool { panel?.isVisible == true }

  func toggle() {
    isVisible ? hide() : show()
  }

  func show() {
    let panel = panel ?? makePanel()
    // 每次唤出都从“全部”和空搜索开始，避免上次的筛选让人以为没采集到。
    viewModel.category = .all
    viewModel.clearFilters()
    viewModel.clearSelection()
    panel.setFrame(ClipboardPanelGeometry.frame(saved: savedFrame, visible: mouseScreenVisibleFrame), display: true)
    panel.makeKeyAndOrderFront(nil)
    NotificationCenter.default.post(name: .clipboardPanelDidShow, object: panel)
    DiagnosticLogger.shared.log(.debug, .clipboard, "Clipboard panel shown")
  }

  func hide(reason: String = "request") {
    if isVisible { DiagnosticLogger.shared.log(.debug, .clipboard, "Clipboard panel hidden", context: ["reason": reason]) }
    viewModel.previewItem = nil
    viewModel.lightboxItem = nil
    viewModel.tagEditorItem = nil
    viewModel.pendingDeletion = nil
    panel?.orderOut(nil)
  }

  private func makePanel() -> ClipboardPanel {
    let panel = ClipboardPanel(
      contentRect: NSRect(origin: .zero, size: ClipboardPanelGeometry.defaultSize),
      viewModel: viewModel
    )
    let host = NSHostingView(rootView: ClipboardPanelView(viewModel: viewModel))
    host.frame = NSRect(origin: .zero, size: ClipboardPanelGeometry.defaultSize)
    // 窗口尺寸由用户拖边决定，SwiftUI 只跟随，不反向约束窗口。
    host.sizingOptions = []
    panel.contentView = ClipboardPanelResizeHandles.container(wrapping: host)
    panel.onFrameChangedByUser = { [weak self] frame in self?.savedFrame = frame }
    panel.onDidResignKey = { [weak self] in
      // 确认框是独立窗口，弹出时面板会失去 key，不能借此关面板。
      guard let self, !self.viewModel.isPinned, self.viewModel.tagEditorItem == nil,
            self.viewModel.pendingDeletion == nil else { return }
      if self.isActivationSideEffect() {
        self.panel?.makeKeyAndOrderFront(nil)
        return
      }
      self.hide(reason: "resignKey")
    }

    viewModel.closeRequests
      .sink { [weak self] in self?.hide(reason: "viewModel") }
      .store(in: &cancellables)
    viewModel.$isPinned
      .sink { [weak panel] pinned in panel?.updateWindowLevel(isPinned: pinned) }
      .store(in: &cancellables)

    self.panel = panel
    return panel
  }

  /// deep link 与菜单会激活整个 app，引导页等自家窗口随之抢走 key。
  /// 没有点击、且 key 落在自家窗口上：这是激活的副作用，不是用户离开。
  private func isActivationSideEffect() -> Bool {
    guard let key = NSApp.keyWindow, key !== panel else { return false }
    let mouseTypes: Set<NSEvent.EventType> = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    return !mouseTypes.contains(NSApp.currentEvent?.type ?? .applicationDefined)
  }

  /// 双击顶栏：回到默认大小与默认位置，并忘掉记住的窗口。
  func resetFrame() {
    savedFrame = nil
    panel?.setFrame(ClipboardPanelGeometry.frame(saved: nil, visible: mouseScreenVisibleFrame), display: true, animate: true)
  }

  private var mouseScreenVisibleFrame: CGRect {
    let mouse = NSEvent.mouseLocation
    let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
    return screen?.visibleFrame ?? CGRect(origin: .zero, size: ClipboardPanelGeometry.defaultSize)
  }

  private var savedFrame: CGRect? {
    get {
      UserDefaults.standard.string(forKey: PreferencesKeys.clipboardLibraryPanelFrame)
        .map(NSRectFromString)
        .flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
    }
    set {
      if let newValue {
        UserDefaults.standard.set(NSStringFromRect(newValue), forKey: PreferencesKeys.clipboardLibraryPanelFrame)
      } else {
        UserDefaults.standard.removeObject(forKey: PreferencesKeys.clipboardLibraryPanelFrame)
      }
    }
  }
}

// ============================================================
// MARK: - Panel
// ============================================================

/// 键盘优先：搜索框始终持有焦点，导航、粘贴、收藏、多选、灯箱等按键在这里拦截后转给视图模型。
final class ClipboardPanel: NSPanel {
  var onDidResignKey: (() -> Void)?
  /// 用户拖动或缩放结束后的窗口位置。程序调用 setFrame 不触发。
  /// ClipboardPanelResizeHandles 松手时也直接调用它。
  var onFrameChangedByUser: ((CGRect) -> Void)?
  private weak var viewModel: ClipboardPanelViewModel?

  private static let defaultLevel: NSWindow.Level = .floating
  private static let pinnedLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)

  init(contentRect: NSRect, viewModel: ClipboardPanelViewModel) {
    self.viewModel = viewModel
    super.init(
      contentRect: contentRect,
      // 无边框：macOS 26 的透明标题栏会盖住顶栏。缩放由 ClipboardPanelResizeHandles 自己做，
      // 系统给无边框窗口的热区只有内侧几个像素，透明圆角处还会点穿。
      styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView, .resizable],
      backing: .buffered,
      defer: false
    )
    level = Self.defaultLevel
    isFloatingPanel = true
    hidesOnDeactivate = false
    isOpaque = false
    backgroundColor = .clear
    hasShadow = true
    // 只有顶栏能拖动窗口（透明标题栏 + ClipboardPanelDragArea）。整窗背景可拖会让卡片拖出、滚动都变成移窗。
    isMovableByWindowBackground = false
    minSize = ClipboardPanelGeometry.minimumSize
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    for name in [NSWindow.didEndLiveResizeNotification, NSWindow.didMoveNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(frameDidSettle), name: name, object: self)
    }
  }

  /// didMove 在 setFrame 时也会发出；只在窗口可见且鼠标正按着（拖动中）或刚结束缩放时记下。
  @objc private func frameDidSettle(_ note: Notification) {
    guard isVisible else { return }
    if note.name == NSWindow.didMoveNotification, NSEvent.pressedMouseButtons == 0 { return }
    onFrameChangedByUser?(frame)
  }

  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }

  func updateWindowLevel(isPinned: Bool) {
    level = isPinned ? Self.pinnedLevel : Self.defaultLevel
  }

  override func resignKey() {
    super.resignKey()
    DispatchQueue.main.async { [weak self] in self?.onDidResignKey?() }
  }

  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, handleKey(event) { return }
    super.sendEvent(event)
  }

  /// ⌘ 组合键先走主菜单的快捷键（⌘A 会变成输入框的「全选」），到不了 sendEvent。
  /// 在这里先过一遍面板路由；没处理的再交给菜单。
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.type == .keyDown, handleKey(event) { return true }
    return super.performKeyEquivalent(with: event)
  }

  // ------------------------------------------------------------
  // 键盘路由
  // ------------------------------------------------------------

  private var fieldEditor: NSTextView? {
    firstResponder as? NSTextView
  }

  private var fieldHasSelection: Bool {
    (fieldEditor?.selectedRange().length ?? 0) > 0
  }

  private static let digitKeyCodes: [UInt16] = [
    UInt16(kVK_ANSI_1), UInt16(kVK_ANSI_2), UInt16(kVK_ANSI_3), UInt16(kVK_ANSI_4), UInt16(kVK_ANSI_5),
    UInt16(kVK_ANSI_6), UInt16(kVK_ANSI_7), UInt16(kVK_ANSI_8), UInt16(kVK_ANSI_9),
  ]

  /// 返回 true 表示按键已被面板消费。
  @MainActor
  private func handleKey(_ event: NSEvent) -> Bool {
    guard let vm = viewModel else { return false }
    // 标签编辑器打开时，按键全部交给它自己的输入框与按钮。
    if vm.tagEditorItem != nil { return false }

    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    let queryEmpty = vm.queryText.isEmpty
    // 确认框打开时按键交给它。
    if vm.pendingDeletion != nil { return false }
    if vm.lightboxItem != nil { return handleLightboxKey(event, flags: flags, vm: vm) }

    switch Int(event.keyCode) {
    case kVK_UpArrow where flags.isEmpty || flags == .shift:
      vm.moveFocus(.up, extend: flags == .shift); return true
    case kVK_DownArrow where flags.isEmpty || flags == .shift:
      vm.moveFocus(.down, extend: flags == .shift); return true
    case kVK_LeftArrow where queryEmpty && (flags.isEmpty || flags == .shift):
      vm.moveFocus(.left, extend: flags == .shift); return true
    case kVK_RightArrow where queryEmpty && (flags.isEmpty || flags == .shift):
      vm.moveFocus(.right, extend: flags == .shift); return true

    case kVK_Return, kVK_ANSI_KeypadEnter:
      vm.activate(vm.previewItem, plainText: flags.contains(.option)); return true

    case kVK_Escape:
      if vm.previewItem != nil {
        vm.previewItem = nil
      } else if !vm.selectedIDs.isEmpty {
        vm.clearSelection()
      } else if vm.hasActiveFilter {
        vm.clearFilters()
      } else {
        vm.closeRequests.send()
      }
      return true

    case kVK_Tab:
      vm.cycleCategory(backward: flags.contains(.shift)); return true

    case kVK_Space where flags.isEmpty && queryEmpty:
      vm.togglePreview(); return true

    case kVK_ANSI_Y where flags == .command:
      vm.togglePreview(); return true

    // 第一次 ⌘A 全选条目；已全选且搜索框有字时，再按一次交给输入框全选文字。
    case kVK_ANSI_A where flags == .command:
      if !queryEmpty, vm.selectedIDs.count == vm.flatItems.count { return false }
      vm.selectAll(); return true

    case kVK_ANSI_C where flags == .command && !fieldHasSelection:
      vm.copy(); return true

    case kVK_ANSI_D where flags == .command:
      vm.toggleFavorite(); return true

    case kVK_ANSI_T where flags == .command:
      if let item = vm.focusedItem, case .clip = item { vm.tagEditorItem = item }
      return true

    case kVK_ANSI_L where flags == .command:
      vm.layout = vm.layout == .grid ? .list : .grid; return true

    case kVK_Delete where flags == .command, kVK_ForwardDelete where flags == .command:
      vm.requestDelete(); return true

    default:
      if flags == .command, let index = Self.digitKeyCodes.firstIndex(of: event.keyCode) {
        vm.activate(index: index)
        return true
      }
      return false
    }
  }

  /// 灯箱打开时：← → 换图，Esc / 空格关闭，回车粘贴，⌘C 复制。其余按键吞掉，避免误改搜索词。
  @MainActor
  private func handleLightboxKey(_ event: NSEvent, flags: NSEvent.ModifierFlags, vm: ClipboardPanelViewModel) -> Bool {
    switch Int(event.keyCode) {
    case kVK_LeftArrow, kVK_UpArrow: vm.stepLightbox(by: -1)
    case kVK_RightArrow, kVK_DownArrow: vm.stepLightbox(by: 1)
    case kVK_Escape, kVK_Space: vm.lightboxItem = nil
    case kVK_Return, kVK_ANSI_KeypadEnter: vm.activate(vm.lightboxItem)
    case kVK_ANSI_C where flags == .command: vm.copy(vm.lightboxItem)
    case kVK_ANSI_W where flags == .command: vm.lightboxItem = nil
    default: return flags.contains(.command) ? false : true
    }
    return true
  }
}
