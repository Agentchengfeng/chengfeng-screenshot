//
//  CombineImagesCoordinator.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 NSOpenPanel 选图；依赖 CombineImagesLayout.composerSuggestion 按尺寸推荐去向；
 *          依赖 AnnotateManager.openCombineImages（画布拼接）与 ComposerWindowController（切片 / 拼图工作室）。
 * [OUTPUT]: 提供 CombineImagesCoordinator.shared：presentPicker()（选 1 张进切片，选 2 张以上弹出去向菜单）、
 *           presentSlicerPicker()、presentBentoPicker()（菜单栏与 QuickAccess 直达入口）。
 * [POS]: 「合并图片」入口的调度者。只负责选图与分流，不做排版也不画图。
 *        去向菜单是 NSMenu，推荐项排第一，不使用 NSAlert。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import UniformTypeIdentifiers

@MainActor
final class CombineImagesCoordinator {
  static let shared = CombineImagesCoordinator()

  /// NSMenuItem 不持有 target。这里保活到下一次弹菜单。
  private var menuActions: [MenuAction] = []

  private init() {}

  // ============================================================
  // MARK: - 入口
  // ============================================================

  /// 选 1 张直接进切片；选 2 张以上弹出去向菜单（画布拼接 / 拼图 / 切片）。
  func presentPicker() {
    let urls = chooseImages(
      title: L10n.Combine.pickerTitle,
      message: L10n.Composer.pickerMessage,
      prompt: L10n.Combine.pickerConfirm,
      allowsMultiple: true
    )
    guard !urls.isEmpty else { return }
    if urls.count == 1 {
      ComposerWindowController.shared.openSlicer(imageURL: urls[0])
      return
    }
    presentDestinationMenu(for: urls)
  }

  /// 菜单栏 / QuickAccess 直达：选一张长图进切片。
  func presentSlicerPicker() {
    let urls = chooseImages(
      title: L10n.Composer.pickerSlicerTitle,
      message: nil,
      prompt: L10n.Combine.pickerConfirm,
      allowsMultiple: false
    )
    guard let url = urls.first else { return }
    ComposerWindowController.shared.openSlicer(imageURL: url)
  }

  /// 菜单栏 / QuickAccess 直达：选 2 到 5 张进拼图。
  func presentBentoPicker() {
    let urls = chooseImages(
      title: L10n.Composer.pickerBentoTitle,
      message: nil,
      prompt: L10n.Combine.pickerConfirm,
      allowsMultiple: true
    )
    guard !urls.isEmpty else { return }
    ComposerWindowController.shared.openBento(imageURLs: urls)
  }

  // ============================================================
  // MARK: - 内部
  // ============================================================

  private func chooseImages(title: String, message: String?, prompt: String, allowsMultiple: Bool) -> [URL] {
    let panel = NSOpenPanel()
    panel.title = title
    if let message { panel.message = message }
    panel.prompt = prompt
    panel.allowedContentTypes = [.png, .jpeg, .webP, .gif, .tiff, .heic, .rockshotAVIF]
    panel.allowsMultipleSelection = allowsMultiple
    panel.canChooseDirectories = false
    return panel.runModal() == .OK ? panel.urls : []
  }

  private struct Destination {
    let isSuggested: Bool
    let title: String
    let symbol: String
    let run: () -> Void
  }

  private func presentDestinationMenu(for urls: [URL]) {
    let sizes = urls.compactMap { ComposerImageIO.pixelSize(of: $0) }
    let suggestion = CombineImagesLayout.composerSuggestion(for: sizes)
    let canCompose = CombineImagesLayout.composerImageCountRange.contains(urls.count)

    var destinations = [
      Destination(
        isSuggested: suggestion == .stitch, title: L10n.Composer.pickerChoiceStitch, symbol: "rectangle.split.2x1",
        run: { AnnotateManager.shared.openCombineImages(urls: urls) }
      ),
    ]
    if canCompose {
      destinations.append(Destination(
        isSuggested: suggestion == .beforeAfter || suggestion == .bento,
        title: L10n.Composer.openBento, symbol: "square.grid.2x2",
        run: { ComposerWindowController.shared.openBento(imageURLs: urls) }
      ))
    }
    destinations.append(Destination(
      isSuggested: false, title: L10n.Composer.openSlicer, symbol: "scissors",
      run: { ComposerWindowController.shared.openSlicer(imageURL: urls[0]) }
    ))
    // 推荐项排第一，其余保持原顺序。
    if let index = destinations.firstIndex(where: \.isSuggested), index > 0 {
      destinations.insert(destinations.remove(at: index), at: 0)
    }

    let menu = NSMenu(title: L10n.Composer.pickerChoiceTitle)
    let header = NSMenuItem(title: L10n.Composer.pickerChoiceMulti(urls.count), action: nil, keyEquivalent: "")
    header.isEnabled = false
    menu.addItem(header)
    menu.addItem(.separator())
    menuActions = destinations.map { MenuAction($0.run) }
    for (destination, action) in zip(destinations, menuActions) {
      let item = NSMenuItem(title: destination.title, action: #selector(MenuAction.triggerAction), keyEquivalent: "")
      item.target = action
      item.image = NSImage(systemSymbolName: destination.symbol, accessibilityDescription: nil)
      menu.addItem(item)
    }
    menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
  }
}

private final class MenuAction: NSObject {
  private let run: () -> Void

  init(_ run: @escaping () -> Void) {
    self.run = run
  }

  @objc func triggerAction() {
    run()
  }
}
