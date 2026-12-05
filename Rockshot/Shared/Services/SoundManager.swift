//
//  SoundManager.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 PreferencesKeys.playSounds 总开关；依赖 ScreenshotSound 提供快门声。
 * [OUTPUT]: 提供 SoundManager.play(_:)（系统音效名）、playScreenshotCapture()、preview(_:)。
 * [POS]: 全 app 唯一的出声入口。截图、录屏、标注都经它播放，统一受总开关约束。
 *        preview 是偏好设置的试听，不看总开关，且会先停掉上一次试听。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit

/// Gates all sound playback on the `playSounds` user preference.
enum SoundManager {
  private static var soundsEnabled: Bool {
    UserDefaults.standard.object(forKey: PreferencesKeys.playSounds) as? Bool ?? true
  }

  /// Play a named system sound only if the user hasn't disabled sounds.
  /// - Parameter name: System sound name (e.g. "Glass", "Pop", "Funk")
  static func play(_ name: String) {
    guard soundsEnabled else { return }
    NSSound(named: name)?.play()
  }

  /// 播放用户在偏好设置 ▸ 通用里选的截图音效（ScreenshotSound）。
  static func playScreenshotCapture() {
    guard soundsEnabled else { return }
    ScreenshotSound.current().makeSound()?.play()
  }

  /// 正在试听的声音。连续切换选项时先停掉上一个，免得叠在一起听不清。
  private static var previewSound: NSSound?

  /// 试听：选项变化或点试听按钮时调用，不看总开关。
  static func preview(_ sound: ScreenshotSound) {
    previewSound?.stop()
    previewSound = sound.makeSound()
    previewSound?.play()
  }
}
