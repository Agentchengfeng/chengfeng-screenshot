//
//  AnnotateBackdropPalette.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Models/AnnotateBackdrop.swift 的 BackdropSpec/BackdropColor；依赖 CoreGraphics 与 AppKit 的 NSColor（只做 HSB 换算）。
 * [OUTPUT]: 提供 AnnotateBackdropPalette.adaptiveSpec(for:)。
 * [POS]: 「自动」背景的配色师。以截图最鲜明的色相为锚，只取与它和谐的辅色，生成同色系丝绸背景。
 *        AnnotateState 按图缓存结果，导出与自动套用预设走同一入口。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics

nonisolated enum AnnotateBackdropPalette {
  /// 采样边长。64×64 足够判断主色，耗时不到 1ms。
  private static let sampleSide = 64
  /// 色相分桶数。12 桶即每桶 30°。
  private static let hueBins = 12

  private struct Bin {
    var weight: Double = 0
    var red: Double = 0
    var green: Double = 0
    var blue: Double = 0

    var color: BackdropColor {
      guard weight > 0 else { return .black }
      return BackdropColor(red: red / weight, green: green / weight, blue: blue / weight)
    }
  }

  /// 为截图生成同色系背景。截图几乎无彩色时，按明暗给出中性背景加一抹冷色。
  static func adaptiveSpec(for image: CGImage) -> BackdropSpec {
    let side = sampleSide
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    let drewSample: Bool = pixels.withUnsafeMutableBytes { buffer in
      guard let context = CGContext(
        data: buffer.baseAddress,
        width: side,
        height: side,
        bitsPerComponent: 8,
        bytesPerRow: side * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      context.interpolationQuality = .medium
      context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
      return true
    }
    guard drewSample else { return GradientPreset.auto.spec }

    var bins = [Bin](repeating: Bin(), count: hueBins)
    var luminanceSum = 0.0
    var opaqueCount = 0.0

    for index in stride(from: 0, to: pixels.count, by: 4) {
      let alpha = Double(pixels[index + 3]) / 255
      guard alpha > 0.5 else { continue }
      let red = Double(pixels[index]) / 255 / alpha
      let green = Double(pixels[index + 1]) / 255 / alpha
      let blue = Double(pixels[index + 2]) / 255 / alpha
      let color = BackdropColor(red: red, green: green, blue: blue)
      luminanceSum += color.luminance
      opaqueCount += 1

      let ns = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
      let saturation = Double(ns.saturationComponent)
      let brightness = Double(ns.brightnessComponent)
      // 灰色与近黑像素不参与选色。鲜艳度越高权重越大。
      guard saturation > 0.22, brightness > 0.25 else { continue }
      let weight = saturation * saturation * brightness
      let bin = min(Int(Double(ns.hueComponent) * Double(hueBins)), hueBins - 1)
      bins[bin].weight += weight
      bins[bin].red += color.red * weight
      bins[bin].green += color.green * weight
      bins[bin].blue += color.blue * weight
    }

    let averageLuminance = opaqueCount > 0 ? luminanceSum / opaqueCount : 0.5
    let ranked = bins.enumerated()
      .filter { $0.element.weight > 0 }
      .sorted { $0.element.weight > $1.element.weight }

    // 鲜艳像素总权重太低，说明是黑白界面。
    let vividWeight = ranked.reduce(0) { $0 + $1.element.weight }
    guard vividWeight > Double(side * side) * 0.004, let lead = ranked.first else {
      return neutralSpec(screenshotIsLight: averageLuminance > 0.5)
    }

    // 以主色为锚取三色。辅色须与主色相距 2～3 个桶（60°～90°）：
    // 够远才有层次，够近才不脏。蓝配黄这类冲突色在暗底上会混成橄榄色，所以换成主色的邻近色。
    var picked: [(bin: Int, color: BackdropColor)] = [(lead.offset, lead.element.color)]
    for candidate in ranked.dropFirst() where picked.count < 3 {
      let isHarmonious = picked.allSatisfy { chosen in
        let distance = abs(chosen.bin - candidate.offset)
        return (2...3).contains(min(distance, hueBins - distance))
      }
      if isHarmonious {
        picked.append((candidate.offset, candidate.element.color))
      }
    }
    // 辅色不足时，用主色两侧各转 40° 补齐，得到同色系的极光。
    let fallbackShifts = [40.0 / 360, -40.0 / 360]
    for shift in fallbackShifts where picked.count < 3 {
      let rotated = rotateHue(picked[0].color, by: shift)
      picked.append((picked[0].bin, rotated))
    }

    return vividSpec(
      lead: picked[0].color,
      second: picked[1].color,
      third: picked[2].color,
      screenshotIsLight: averageLuminance > 0.5
    )
  }

  /// 浅色截图配深色丝绸，深色截图配浅色丝绸：保证截图边缘和背景有对比。
  /// 种子取自主色色相，不同截图得到不同的褶皱形状，同一张截图永远相同。
  private static func vividSpec(
    lead: BackdropColor,
    second: BackdropColor,
    third: BackdropColor,
    screenshotIsLight: Bool
  ) -> BackdropSpec {
    let seed = UInt32(hue(of: lead) * 360) &+ 101
    if screenshotIsLight {
      // 暗端只从主色派生。辅色的暗调（尤其黄、橙）会发灰发绿。
      let palette = [
        tuned(lead, saturation: 0.8, brightness: 0.3),
        tuned(lead, saturation: 0.78, brightness: 0.78),
        tuned(second, saturation: 0.6, brightness: 0.92),
        tuned(third, saturation: 0.28, brightness: 0.99),
      ]
      return BackdropSpec(
        base: [palette[0], palette[1]],
        angle: 120,
        flow: BackdropFlow(palette, seed: seed, angle: 120, sheen: 1, depth: 1.5),
        vignette: 0.12,
        grain: 0.03
      )
    }
    let palette = [
      tuned(lead, saturation: 0.38, brightness: 0.94),
      tuned(second, saturation: 0.22, brightness: 0.98),
      tuned(third, saturation: 0.3, brightness: 0.96),
      tuned(lead, saturation: 0.06, brightness: 1),
    ]
    return BackdropSpec(
      base: [palette[1], palette[3]],
      angle: 120,
      flow: BackdropFlow(palette, seed: seed, angle: 120, warp: 0.85, sheen: 0.6),
      grain: 0.022
    )
  }

  private static func hue(of color: BackdropColor) -> Double {
    Double(NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1).hueComponent)
  }

  private static func neutralSpec(screenshotIsLight: Bool) -> BackdropSpec {
    screenshotIsLight ? GradientPreset.midnight.spec : GradientPreset.glacier.spec
  }

  /// 保留色相，把饱和度与明度拉到给定值。
  private static func tuned(_ color: BackdropColor, saturation: Double, brightness: Double) -> BackdropColor {
    let ns = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    let result = NSColor(
      hue: ns.hueComponent,
      saturation: CGFloat(saturation),
      brightness: CGFloat(brightness),
      alpha: 1
    ).usingColorSpace(.sRGB) ?? ns
    return BackdropColor(
      red: Double(result.redComponent),
      green: Double(result.greenComponent),
      blue: Double(result.blueComponent)
    )
  }

  private static func rotateHue(_ color: BackdropColor, by amount: Double) -> BackdropColor {
    let ns = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
    var hue = Double(ns.hueComponent) + amount
    hue -= floor(hue)
    let result = NSColor(
      hue: CGFloat(hue),
      saturation: ns.saturationComponent,
      brightness: ns.brightnessComponent,
      alpha: 1
    ).usingColorSpace(.sRGB) ?? ns
    return BackdropColor(
      red: Double(result.redComponent),
      green: Double(result.greenComponent),
      blue: Double(result.blueComponent)
    )
  }
}
