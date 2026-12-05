//
//  PasteQueueKeyMonitor.swift
//  Rockshot
//
//  [INPUT]: NSEvent 全局 keyDown 监视；AXIsProcessTrusted（只读，不弹窗）
//  [OUTPUT]: PasteQueueKeyMonitor（PasteQueueKeyObserving 的系统实现）
//  [POS]: 粘贴栈的 ⌘V 探测器。只在辅助功能已授权时安装全局监视，否则静默不装，
//         由 PasteQueueManager 退回「点一次复制一项」的路径。监视只观察，不拦截按键，
//         前台 App 的粘贴照常发生；消费与上膛由 PasteQueueManager 决定。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import ApplicationServices
import Carbon.HIToolbox

@MainActor
final class PasteQueueKeyMonitor: PasteQueueKeyObserving {
  nonisolated deinit {}

  private var monitor: Any?

  var isRunning: Bool { monitor != nil }

  func start(onPasteKey: @escaping @MainActor () -> Void) {
    guard monitor == nil, AXIsProcessTrusted() else { return }
    monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
      let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
      guard Int(event.keyCode) == kVK_ANSI_V, flags == .command, !event.isARepeat else { return }
      Task { @MainActor in onPasteKey() }
    }
  }

  func stop() {
    guard let monitor else { return }
    NSEvent.removeMonitor(monitor)
    self.monitor = nil
  }
}
