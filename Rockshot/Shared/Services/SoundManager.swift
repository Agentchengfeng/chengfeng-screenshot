//
//  SoundManager.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 PreferencesKeys.playSounds 总开关；依赖 ScreenshotSound 与 ScreenshotSoundSynth 提供快门声及微交互确认音效。
 * [OUTPUT]: 提供 SoundManager.play(_:)、playCopy()、playSave()、makeCopySound()、makeSaveSound()、playScreenshotCapture()、preview(_:)、warmUp()。
 * [POS]: 全 app 唯一的出声入口。截图、录屏、标注、复制确认都经它播放，统一受总开关约束；单测环境下静默。
 *        preview 是偏好设置的试听，不看总开关，且会先停掉上一次试听。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit

/// Gates all sound playback on the `playSounds` user preference.
enum SoundManager {
  private static var isRunningTests: Bool {
    ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
  }

  private static var soundsEnabled: Bool {
    guard !isRunningTests else { return false }
    return UserDefaults.standard.object(forKey: PreferencesKeys.playSounds) as? Bool ?? true
  }

  private static let copyTemplate: NSSound? = NSSound(
    data: ScreenshotSoundSynth.wav(ScreenshotSoundSynth.copyChime())
  )

  private static let saveTemplate: NSSound? = NSSound(
    data: ScreenshotSoundSynth.wav(ScreenshotSoundSynth.saveChime())
  )

  /// 启动预热：提前解码快门声与复制/保存微交互模板，首次点击零延迟。
  static func warmUp() {
    ScreenshotSound.warmUp()
    _ = copyTemplate
    _ = saveTemplate
  }

  static func makeCopySound() -> NSSound? {
    copyTemplate?.copy() as? NSSound
  }

  static func makeSaveSound() -> NSSound? {
    saveTemplate?.copy() as? NSSound
  }

  /// Play a named system sound only if the user hasn't disabled sounds.
  /// - Parameter name: System sound name (e.g. "Glass", "Funk", "Basso")
  static func play(_ name: String) {
    guard soundsEnabled else { return }
    NSSound(named: name)?.play()
  }

  /// 播放清脆上扬的复制成功确认音（非阻塞，连按 ⌘C 互不截断）。
  static func playCopy() {
    guard soundsEnabled else { return }
    DispatchQueue.global(qos: .userInteractive).async {
      guard let sound = makeCopySound() else { return }
      sound.volume = 0.55
      sound.play()
    }
  }

  /// 播放温润落定的保存成功确认音。
  static func playSave() {
    guard soundsEnabled else { return }
    DispatchQueue.global(qos: .userInteractive).async {
      guard let sound = makeSaveSound() else { return }
      sound.volume = 0.50
      sound.play()
    }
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
