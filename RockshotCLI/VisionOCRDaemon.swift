//
//  VisionOCRDaemon.swift
//  rockshot
//
//  [INPUT]: 标准输入单行 JSON 请求（临时原始位图路径 + Vision 识别参数）
//  [OUTPUT]: 标准输出单行 JSON 响应（Vision 识别候选行与归一化包围盒）；空闲 10 秒或父进程关闭管道时自动退出
//  [POS]: Contents/Helpers/rockshot 内置的短生命周期 Vision OCR 隔离工作进程，避免 Espresso/ANE 约 135MB 神经网络权重常驻主进程并隔离底层 C++ 异常。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import CoreGraphics
import Darwin
import Foundation
import Vision

enum VisionOCRDaemon {
  struct Request: Codable {
    let rawPath: String
    let width: Int
    let height: Int
    let bytesPerRow: Int
    let usesLanguageCorrection: Bool
    let recognitionLanguages: [String]
    let customWords: [String]
    let minimumTextHeight: Float?
    let automaticallyDetectsLanguage: Bool
  }

  struct Candidate: Codable {
    let string: String
    let confidence: Float
  }

  struct Observation: Codable {
    let candidates: [Candidate]
    let x: Double
    let y: Double
    let w: Double
    let h: Double
  }

  struct Response: Codable {
    let observations: [Observation]?
    let error: String?
  }

  private final class ActivityState: @unchecked Sendable {
    private let lock = NSLock()
    private var inFlight = false
    private var lastActive = CFAbsoluteTimeGetCurrent()

    func begin() {
      lock.lock()
      inFlight = true
      lastActive = CFAbsoluteTimeGetCurrent()
      lock.unlock()
    }

    func end() {
      lock.lock()
      inFlight = false
      lastActive = CFAbsoluteTimeGetCurrent()
      lock.unlock()
    }

    func isIdleExpired(timeout: CFAbsoluteTime) -> Bool {
      lock.lock()
      defer { lock.unlock() }
      return !inFlight && (CFAbsoluteTimeGetCurrent() - lastActive) >= timeout
    }
  }

  static func run() -> Never {
    let state = ActivityState()
    let watchdog = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
    watchdog.schedule(deadline: .now() + 3.0, repeating: 2.5)
    watchdog.setEventHandler {
      if state.isIdleExpired(timeout: 25.0) {
        _exit(0)
      }
    }
    watchdog.resume()

    let decoder = JSONDecoder()
    let encoder = JSONEncoder()
    let stdoutHandle = FileHandle.standardOutput

    while let line = readLine(strippingNewline: true) {
      if line.isEmpty { continue }
      state.begin()
      let response: Response = autoreleasepool {
        guard let lineData = line.data(using: .utf8),
              let req = try? decoder.decode(Request.self, from: lineData)
        else {
          return Response(observations: nil, error: "invalid_request")
        }
        do {
          let obs = try performOCR(req)
          return Response(observations: obs, error: nil)
        } catch {
          return Response(observations: nil, error: error.localizedDescription)
        }
      }
      state.end()

      if var outData = try? encoder.encode(response) {
        outData.append(0x0A)
        try? stdoutHandle.write(contentsOf: outData)
      }
    }

    _exit(0)
  }

  private static func performOCR(_ req: Request) throws -> [Observation] {
    let rawData = try Data(contentsOf: URL(fileURLWithPath: req.rawPath), options: .mappedIfSafe)
    let expectedBytes = req.height * req.bytesPerRow
    guard req.width > 0, req.height > 0, rawData.count >= expectedBytes,
          let provider = CGDataProvider(data: rawData as CFData)
    else {
      throw NSError(domain: "VisionOCRDaemon", code: 1, userInfo: [NSLocalizedDescriptionKey: "bad_bitmap"])
    }

    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    guard let cgImage = CGImage(
      width: req.width,
      height: req.height,
      bitsPerComponent: 8,
      bitsPerPixel: 32,
      bytesPerRow: req.bytesPerRow,
      space: colorSpace,
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider,
      decode: nil,
      shouldInterpolate: false,
      intent: .defaultIntent
    ) else {
      throw NSError(domain: "VisionOCRDaemon", code: 2, userInfo: [NSLocalizedDescriptionKey: "cgimage_failed"])
    }

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = req.usesLanguageCorrection
    if !req.recognitionLanguages.isEmpty {
      request.recognitionLanguages = req.recognitionLanguages
    }
    if !req.customWords.isEmpty {
      request.customWords = req.customWords
    }
    if let minimumTextHeight = req.minimumTextHeight {
      request.minimumTextHeight = minimumTextHeight
    }
    if #available(macOS 13.0, *) {
      request.automaticallyDetectsLanguage = req.automaticallyDetectsLanguage
    }

    let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
    try handler.perform([request])

    return (request.results ?? []).map { item in
      let rect = item.boundingBox
      return Observation(
        candidates: item.topCandidates(5).map { Candidate(string: $0.string, confidence: $0.confidence) },
        x: rect.origin.x,
        y: rect.origin.y,
        w: rect.size.width,
        h: rect.size.height
      )
    }
  }
}
