//
//  InstantReplayModels.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Foundation、CoreMedia、CoreGraphics 与 PreferencesKeys。
 * [OUTPUT]: 提供 InstantReplayDuration、InstantReplayQuality、InstantReplayConfiguration 与线程安全的 GOP 环形缓冲 InstantReplayRingBuffer。
 * [POS]: Services/Capture/InstantReplay 的纯规则与内存缓冲层，保证导出起点永远对齐关键帧且严格受内存上限约束。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import CoreMedia
import Foundation

nonisolated enum InstantReplayDuration: Int, CaseIterable, Identifiable, Sendable {
  case sec15 = 15
  case sec30 = 30
  case sec60 = 60

  var id: Int { rawValue }
}

nonisolated enum InstantReplayQuality: String, CaseIterable, Identifiable, Sendable {
  case eco
  case balanced

  var id: String { rawValue }

  var fps: Int {
    switch self {
    case .eco: return 24
    case .balanced: return 30
    }
  }

  var maxLongEdge: Int {
    switch self {
    case .eco: return 1920
    case .balanced: return 2560
    }
  }

  var averageBitRate: Int {
    switch self {
    case .eco: return 4_000_000
    case .balanced: return 8_000_000
    }
  }

  var displayName: String {
    switch self {
    case .eco: return L10n.InstantReplay.qualityEco
    case .balanced: return L10n.InstantReplay.qualityBalanced
    }
  }

  func estimatedMemoryMB(for duration: InstantReplayDuration) -> Int {
    let encodedMB = Int((Double(averageBitRate) / 8.0 * Double(duration.rawValue)) / (1024 * 1024))
    let workingOverhead = self == .eco ? 24 : 36
    return max(28, encodedMB + workingOverhead)
  }
}

nonisolated struct InstantReplayConfiguration: Equatable, Sendable {
  var enabled: Bool = false
  var duration: InstantReplayDuration = .sec15
  var quality: InstantReplayQuality = .balanced
  var clearOnExcludedApp: Bool = true
  var pauseOnBattery: Bool = true

  static func load(from defaults: UserDefaults = .standard) -> InstantReplayConfiguration {
    let durationRaw = defaults.object(forKey: PreferencesKeys.replayRecordingDurationSeconds) as? Int ?? 15
    let qualityRaw = defaults.string(forKey: PreferencesKeys.replayRecordingQuality) ?? InstantReplayQuality.balanced.rawValue
    return InstantReplayConfiguration(
      enabled: defaults.object(forKey: PreferencesKeys.replayRecordingEnabled) as? Bool ?? false,
      duration: InstantReplayDuration(rawValue: durationRaw) ?? .sec15,
      quality: InstantReplayQuality(rawValue: qualityRaw) ?? .balanced,
      clearOnExcludedApp: defaults.object(forKey: PreferencesKeys.replayRecordingClearOnExcludedApp) as? Bool ?? true,
      pauseOnBattery: defaults.object(forKey: PreferencesKeys.replayRecordingPauseOnBattery) as? Bool ?? true
    )
  }
}

/// 存储在环形缓冲中的单个已编码视频帧元数据（用于纯逻辑测试与实际 CMSampleBuffer 持有）。
nonisolated struct InstantReplayBufferedPacket: @unchecked Sendable {
  let sampleBuffer: CMSampleBuffer?
  let ptsSeconds: Double
  let byteSize: Int
  let isKeyFrame: Bool
}

/// 线程安全的 GOP 对齐内存环形缓冲。
/// 淘汰时始终按完整 GOP 丢弃，确保快照首帧一定是 IDR 关键帧，导出无需重编码也不会花屏。
nonisolated final class InstantReplayRingBuffer: @unchecked Sendable {
  private let lock = NSLock()
  private var packets: [InstantReplayBufferedPacket] = []
  private var totalBytes: Int = 0
  private var maxDurationSeconds: Double
  private var maxByteBudget: Int

  init(maxDurationSeconds: Double = 15, maxByteBudget: Int = 140 * 1024 * 1024) {
    self.maxDurationSeconds = max(3, maxDurationSeconds)
    self.maxByteBudget = max(4 * 1024 * 1024, maxByteBudget)
  }

  func reconfigure(maxDurationSeconds: Double, maxByteBudget: Int = 140 * 1024 * 1024) {
    lock.lock()
    defer { lock.unlock() }
    self.maxDurationSeconds = max(3, maxDurationSeconds)
    self.maxByteBudget = max(4 * 1024 * 1024, maxByteBudget)
    trimLocked()
  }

  func append(_ packet: InstantReplayBufferedPacket) {
    lock.lock()
    defer { lock.unlock() }
    // 首帧必须等关键帧落地，避免保存出无法解码的残缺头
    if packets.isEmpty && !packet.isKeyFrame {
      return
    }
    packets.append(packet)
    totalBytes += max(0, packet.byteSize)
    trimLocked()
  }

  func snapshot() -> [InstantReplayBufferedPacket] {
    lock.lock()
    defer { lock.unlock() }
    guard let firstKey = packets.firstIndex(where: \.isKeyFrame) else { return [] }
    return Array(packets[firstKey...])
  }

  func clear() {
    lock.lock()
    defer { lock.unlock() }
    packets.removeAll(keepingCapacity: false)
    totalBytes = 0
  }

  var bufferedByteCount: Int {
    lock.lock()
    defer { lock.unlock() }
    return totalBytes
  }

  var bufferedDurationSeconds: Double {
    lock.lock()
    defer { lock.unlock() }
    guard let first = packets.first, let last = packets.last else { return 0 }
    return max(0, last.ptsSeconds - first.ptsSeconds)
  }

  private func trimLocked() {
    guard let latestPTS = packets.last?.ptsSeconds else { return }
    let cutoffPTS = latestPTS - maxDurationSeconds

    while packets.count > 1 {
      let exceedsDuration = packets[0].ptsSeconds < cutoffPTS
      let exceedsBytes = totalBytes > maxByteBudget
      guard exceedsDuration || exceedsBytes else { break }

      // 找到下一个关键帧边界，整组 GOP 淘汰，保证新起点仍为关键帧
      if let nextKeyIndex = packets.dropFirst().firstIndex(where: \.isKeyFrame) {
        // 如果按时间淘汰后剩余时长将远短于目标且未超字节上限，保留当前 GOP 避免窗口被削太短
        if !exceedsBytes && packets[nextKeyIndex].ptsSeconds > cutoffPTS + 0.5 {
          break
        }
        let removedBytes = packets[0..<nextKeyIndex].reduce(0) { $0 + max(0, $1.byteSize) }
        packets.removeFirst(nextKeyIndex)
        totalBytes = max(0, totalBytes - removedBytes)
      } else if exceedsBytes {
        // 极端情况下整个缓冲只有一个超大 GOP，保护性清空重来
        packets.removeAll(keepingCapacity: false)
        totalBytes = 0
        break
      } else {
        break
      }
    }
  }
}
