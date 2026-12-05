//
//  ScreenshotSound.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 PreferencesKeys.screenshotSound；依赖 Resources/Sounds/shutter-*.wav；依赖 macOS 自带音效文件；依赖 L10n.PreferencesGeneral。
 * [OUTPUT]: 提供 ScreenshotSound（截图音效选项、名称、取当前选择、生成 NSSound、warmUp 预载）。
 * [POS]: 截图快门声的唯一来源。SoundManager.playScreenshotCapture 读它，偏好设置 ▸ 通用列出它。
 *        音效有三种来源：代码合成（清脆一声）、app 内置文件（旁轴、相机快门）、macOS 系统音效。默认相机快门 1。
 *        内置文件已预处理：单声道 48 kHz 16-bit，开头无静音，峰值统一 -6 dBFS。新增文件须先过同一流程。
 *        Xcode 同步组把子目录资源平铺进 Contents/Resources，所以文件名必须带 shutter- 前缀防重名。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit

enum ScreenshotSound: String, CaseIterable, Identifiable {
  // 声明顺序即菜单顺序：默认项排第一。
  case cameraA
  case cameraB
  case cameraC
  case rangefinder
  case rangefinderFull
  case rangefinderChime
  case tick
  case system
  case classic
  case silent

  static let defaultValue: ScreenshotSound = .cameraA

  var id: String { rawValue }

  var title: String {
    switch self {
    case .tick: return L10n.PreferencesGeneral.screenshotSoundTick
    case .rangefinder: return L10n.PreferencesGeneral.screenshotSoundRangefinder
    case .rangefinderFull: return L10n.PreferencesGeneral.screenshotSoundRangefinderFull
    case .rangefinderChime: return L10n.PreferencesGeneral.screenshotSoundRangefinderChime
    case .cameraA: return L10n.PreferencesGeneral.screenshotSoundCamera(1)
    case .cameraB: return L10n.PreferencesGeneral.screenshotSoundCamera(2)
    case .cameraC: return L10n.PreferencesGeneral.screenshotSoundCamera(3)
    case .system: return L10n.PreferencesGeneral.screenshotSoundSystem
    case .classic: return L10n.PreferencesGeneral.screenshotSoundClassic
    case .silent: return L10n.PreferencesGeneral.screenshotSoundSilent
    }
  }

  static func current(defaults: UserDefaults = .standard) -> ScreenshotSound {
    defaults.string(forKey: PreferencesKeys.screenshotSound).flatMap(ScreenshotSound.init(rawValue:)) ?? defaultValue
  }

  /// app 内置音效的资源名（不含扩展名）。非内置选项返回 nil。
  var bundledResourceName: String? {
    switch self {
    case .rangefinder: return "shutter-rangefinder"
    case .rangefinderFull: return "shutter-rangefinder-full"
    case .rangefinderChime: return "shutter-rangefinder-ding"
    case .cameraA: return "shutter-camera-a"
    case .cameraB: return "shutter-camera-b"
    case .cameraC: return "shutter-camera-c"
    default: return nil
    }
  }

  /// 每次播放都 copy 一份，连拍时互不打断。
  func makeSound() -> NSSound? {
    Self.templates[self]?.copy() as? NSSound
  }

  /// 启动时调用：提前解码全部音效，第一次截图不因读文件而迟到。
  static func warmUp() {
    _ = templates
  }

  // ============================================================
  // MARK: - Templates
  // ============================================================

  private static let systemSoundsDirectory = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/system/"

  private static let templates: [ScreenshotSound: NSSound] = {
    var result: [ScreenshotSound: NSSound] = [:]
    result[.tick] = NSSound(data: ScreenshotSoundSynth.wav(ScreenshotSoundSynth.tick()))
    for sound in allCases {
      guard let name = sound.bundledResourceName,
            let url = Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
      // byReference: false 把音频读进内存，播放时不碰磁盘。
      result[sound] = NSSound(contentsOf: url, byReference: false)
    }
    result[.system] = fileSound(["Screen Capture.aif", "Shutter.aif"])
    result[.classic] = fileSound(["Grab.aif", "Shutter.aif"])
    return result
  }()

  private static func fileSound(_ names: [String]) -> NSSound? {
    for name in names {
      if let sound = NSSound(contentsOf: URL(fileURLWithPath: systemSoundsDirectory + name), byReference: true) {
        return sound
      }
    }
    return nil
  }
}

// ============================================================
// MARK: - Synth
// ============================================================

/// 合成音效。全部是确定性的纯函数，便于测试。
nonisolated enum ScreenshotSoundSynth {
  static let sampleRate = 44_100

  /// 清脆一声：2.6 kHz 正弦加一点二次谐波，30 毫秒衰减。
  static func tick() -> [Float] {
    let count = Int(Double(sampleRate) * 0.08)
    return (0..<count).map { i in
      let t = Double(i) / Double(sampleRate)
      let envelope = exp(-t / 0.018) * min(1, t / 0.001)
      let wave = sin(2 * .pi * 2_600 * t) + 0.25 * sin(2 * .pi * 5_200 * t)
      return Float(0.4 * envelope * wave)
    }
  }

  /// 单声道 16-bit PCM WAV。
  static func wav(_ samples: [Float]) -> Data {
    var data = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
      var little = value.littleEndian
      withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
    let byteCount = UInt32(samples.count * 2)
    data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + byteCount)
    data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16))
    append(UInt16(1)); append(UInt16(1)); append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))
    append(UInt16(2)); append(UInt16(16))
    data.append(contentsOf: Array("data".utf8)); append(byteCount)
    for sample in samples {
      append(Int16(max(-1, min(1, sample)) * Float(Int16.max)))
    }
    return data
  }
}
