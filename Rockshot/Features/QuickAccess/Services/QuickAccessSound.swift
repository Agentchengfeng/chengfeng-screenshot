//
//  QuickAccessSound.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AppKit、PreferencesKeys（playSounds / quickAccessPlaySounds）与 SoundManager（makeCopySound / makeSaveSound）。
 * [OUTPUT]: 提供 QuickAccessSound 枚举（dismiss / copy / save / delete / complete / failed）及异步非阻塞播放与偏好判定。
 * [POS]: QuickAccess 悬浮卡片与钉图窗口的操作音效出口；复制与保存复用 SoundManager 合成确认音，避免触发系统警告音。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit

/// Sound effects for QuickAccess interactions
enum QuickAccessSound {
  case dismiss
  case copy
  case save
  case delete
  case complete
  case failed

  // MARK: - Pre-cached sounds for instant playback (avoid disk loading on each play)
  private static let cachedSystemSounds: [String: NSSound] = {
    var sounds: [String: NSSound] = [:]
    let soundNames = ["Blow", "Funk", "Glass", "Basso"]
    for name in soundNames {
      if let sound = NSSound(named: name) {
        sounds[name] = sound
      }
    }
    return sounds
  }()

  /// Play the sound effect asynchronously (non-blocking)
  /// - Parameter reduceMotion: When true, sounds are disabled for accessibility
  func play(reduceMotion: Bool = false) {
    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
    guard shouldPlay(reduceMotion: reduceMotion) else { return }
    let vol = self.volume
    let kind = self
    // Fire-and-forget async playback - never blocks UI
    DispatchQueue.global(qos: .userInteractive).async {
      guard let sound = kind.makeSoundInstance() else { return }
      sound.volume = vol
      sound.play()
    }
  }

  func shouldPlay(
    reduceMotion: Bool,
    defaults: UserDefaults = .standard
  ) -> Bool {
    guard !reduceMotion else { return false }
    let soundsEnabled = defaults.object(forKey: PreferencesKeys.playSounds) as? Bool ?? true
    guard soundsEnabled else { return false }

    switch self {
    case .complete, .failed:
      return true
    case .dismiss, .copy, .save, .delete:
      return defaults.object(forKey: PreferencesKeys.quickAccessPlaySounds) as? Bool ?? true
    }
  }

  func makeSoundInstance() -> NSSound? {
    switch self {
    case .copy:
      return SoundManager.makeCopySound()
    case .save:
      return SoundManager.makeSaveSound()
    case .dismiss:
      return Self.cachedSystemSounds["Blow"]?.copy() as? NSSound
    case .delete:
      return Self.cachedSystemSounds["Funk"]?.copy() as? NSSound
    case .complete:
      return Self.cachedSystemSounds["Glass"]?.copy() as? NSSound
    case .failed:
      return Self.cachedSystemSounds["Basso"]?.copy() as? NSSound
    }
  }

  /// Volume level for this sound (0.0 - 1.0)
  private var volume: Float {
    switch self {
    case .dismiss:
      return 0.4
    case .copy:
      return 0.55
    case .save:
      return 0.50
    case .delete:
      return 0.3
    case .complete:
      return 0.3
    case .failed:
      return 0.4
    }
  }
}
