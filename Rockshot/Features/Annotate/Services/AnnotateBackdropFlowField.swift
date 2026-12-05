//
//  AnnotateBackdropFlowField.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Models/AnnotateBackdrop.swift 的 BackdropFlow 与 BackdropColor；依赖 CoreGraphics。
 * [OUTPUT]: 提供 AnnotateBackdropFlowField.image(_:aspectRatio:)，返回低分辨率的流体色场位图。
 * [POS]: 背景「丝绸褶皱」层的算法。AnnotateBackdropRenderer 把它放大铺满画布，
 *        观感接近重度模糊的照片：大尺度弯曲色带、深浅反差、沿褶皱的一道柔光。
 *        纯函数加缓存：同一流体与宽高比只算一次，导出与预览像素一致。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import CoreGraphics
import Foundation

nonisolated enum AnnotateBackdropFlowField {
  /// 色场长边像素数。色带本身是低频的，放大后再经颗粒层打散，看不出分辨率。
  static let longSide = 192

  // ============================================================
  // MARK: - 入口
  // ============================================================

  /// 色场按宽高比取整到 0.05 缓存：拖动边距时比例连续变化，不必每帧重算。
  static func image(_ flow: BackdropFlow, aspectRatio: CGFloat) -> CGImage? {
    let bucket = (max(0.2, min(5, aspectRatio)) * 20).rounded() / 20
    let key = CacheKey(flow: flow, aspectBucket: Int(bucket * 100))

    cache.lock.lock()
    if let cached = cache.images[key] {
      cache.lock.unlock()
      return cached
    }
    cache.lock.unlock()

    let width = bucket >= 1 ? longSide : max(8, Int((CGFloat(longSide) * bucket).rounded()))
    let height = bucket >= 1 ? max(8, Int((CGFloat(longSide) / bucket).rounded())) : longSide
    guard let image = render(flow, width: width, height: height) else { return nil }

    cache.lock.lock()
    cache.images[key] = image
    cache.order.append(key)
    if cache.order.count > cacheLimit {
      cache.images[cache.order.removeFirst()] = nil
    }
    cache.lock.unlock()
    return image
  }

  // ============================================================
  // MARK: - 色场
  // ============================================================

  static func render(_ flow: BackdropFlow, width: Int, height: Int) -> CGImage? {
    let palette = flow.palette.count >= 2 ? flow.palette : [flow.palette.first ?? .black, .white]
    let count = width * height
    let radians = flow.angle * .pi / 180
    let direction = (x: cos(radians), y: sin(radians))
    let longest = Double(max(width, height))
    let scaleX = Double(width) / longest * 1.1
    let scaleY = Double(height) / longest * 1.1
    let seed = flow.seed

    // 第一遍：二次域扭曲后，沿主方向投影得到「色带坐标」t。
    var positions = [Double](repeating: 0, count: count)
    var folds = [Double](repeating: 0, count: count)
    var minimum = Double.infinity
    var maximum = -Double.infinity
    for y in 0 ..< height {
      for x in 0 ..< width {
        let u = (Double(x) + 0.5) / Double(width) * scaleX
        let v = (Double(y) + 0.5) / Double(height) * scaleY
        let qx = fbm(u, v, seed)
        let qy = fbm(u + 5.2, v + 1.3, seed)
        let rx = fbm(u + 1.8 * qx + 1.7, v + 1.8 * qy + 9.2, seed &+ 11)
        let ry = fbm(u + 1.8 * qx + 8.3, v + 1.8 * qy + 2.8, seed &+ 11)
        let wu = u + flow.warp * (rx - 0.5) * 1.4
        let wv = v + flow.warp * (ry - 0.5) * 1.4
        let t = wu * direction.x + wv * direction.y
        positions[y * width + x] = t
        folds[y * width + x] = qx
        minimum = min(minimum, t)
        maximum = max(maximum, t)
      }
    }

    // 第二遍：归一化后映射到色板。归一化保证每张背景都用满整条色板。
    let span = max(maximum - minimum, 1e-6)
    var rgb = [Double](repeating: 0, count: count * 3)
    for index in 0 ..< count {
      var r = (positions[index] - minimum) / span
      // 褶皱：沿色带再折一次，色带因此弯曲、回卷。
      r += flow.folds * 0.16 * sin(2 * .pi * (r * 1.6 + folds[index] * 1.3))
      // 越界时镜像折回，不截断：截断会留下一块平坦的死色。
      if r < 0 { r = -r }
      if r > 1 { r = 2 - r }
      r = pow(min(max(r, 0), 1), flow.depth)

      var color = sample(palette, r)
      // 柔光取色板最亮色，且只落在本身够亮的地方：暗色上叠亮色会发灰。
      let crest = pow(0.5 + 0.5 * sin(2 * .pi * (r * 0.9 + folds[index] * 0.6)), 8)
      let brightEnough = smoothstep(0.18, 0.6, color.luminance)
      color = color.mixed(with: palette[palette.count - 1], flow.sheen * crest * 0.3 * brightEnough)
      rgb[index * 3] = color.red
      rgb[index * 3 + 1] = color.green
      rgb[index * 3 + 2] = color.blue
    }

    // 三遍盒式模糊约等于高斯模糊：抹去噪声的细碎边缘，只留大块色带。
    blur(&rgb, width: width, height: height, radius: max(1, max(width, height) / 32), passes: 3)

    var pixels = [UInt8](repeating: 255, count: count * 4)
    for index in 0 ..< count {
      pixels[index * 4] = UInt8(min(max(rgb[index * 3], 0), 1) * 255)
      pixels[index * 4 + 1] = UInt8(min(max(rgb[index * 3 + 1], 0), 1) * 255)
      pixels[index * 4 + 2] = UInt8(min(max(rgb[index * 3 + 2], 0), 1) * 255)
    }
    return pixels.withUnsafeMutableBytes { buffer in
      CGContext(
        data: buffer.baseAddress,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
      )?.makeImage()
    }
  }

  private static func sample(_ palette: [BackdropColor], _ t: Double) -> BackdropColor {
    let position = min(max(t, 0), 1) * Double(palette.count - 1)
    let index = min(Int(position), palette.count - 2)
    return palette[index].mixed(with: palette[index + 1], position - Double(index))
  }

  // ============================================================
  // MARK: - 噪声
  // ============================================================

  @inline(__always)
  private static func hash(_ x: Int, _ y: Int, _ seed: UInt32) -> Double {
    var h = UInt32(truncatingIfNeeded: x &* 374_761_393 &+ y &* 668_265_263) &+ seed &* 2_246_822_519
    h = (h ^ (h >> 13)) &* 1_274_126_177
    h ^= h >> 16
    return Double(h & 0xFF_FFFF) / Double(0xFF_FFFF)
  }

  @inline(__always)
  private static func fade(_ t: Double) -> Double {
    t * t * t * (t * (t * 6 - 15) + 10)
  }

  private static func smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
    let t = min(max((x - edge0) / (edge1 - edge0), 0), 1)
    return t * t * (3 - 2 * t)
  }

  @inline(__always)
  private static func gradient(_ ix: Int, _ iy: Int, _ seed: UInt32, _ x: Double, _ y: Double) -> Double {
    let angle = hash(ix, iy, seed) * 2 * .pi
    return cos(angle) * x + sin(angle) * y
  }

  /// 梯度噪声，输出约在 0...1。值噪声会贴着整数网格出现阶梯，梯度噪声没有。
  private static func noise(_ x: Double, _ y: Double, _ seed: UInt32) -> Double {
    let xi = Int(floor(x))
    let yi = Int(floor(y))
    let xf = x - floor(x)
    let yf = y - floor(y)
    let u = fade(xf)
    let v = fade(yf)
    let n00 = gradient(xi, yi, seed, xf, yf)
    let n10 = gradient(xi + 1, yi, seed, xf - 1, yf)
    let n01 = gradient(xi, yi + 1, seed, xf, yf - 1)
    let n11 = gradient(xi + 1, yi + 1, seed, xf - 1, yf - 1)
    let nx0 = n00 + (n10 - n00) * u
    let nx1 = n01 + (n11 - n01) * u
    return 0.5 + 0.7 * (nx0 + (nx1 - nx0) * v)
  }

  /// 三个倍频，每层旋转 37°，打散残余的轴向纹理。
  private static func fbm(_ x: Double, _ y: Double, _ seed: UInt32) -> Double {
    let cosine = cos(0.6458)
    let sine = sin(0.6458)
    var sum = 0.0
    var amplitude = 0.5
    var norm = 0.0
    var fx = x
    var fy = y
    for octave in 0 ..< 3 {
      sum += amplitude * noise(fx, fy, seed &+ UInt32(octave))
      norm += amplitude
      let nx = (fx * cosine - fy * sine) * 2.03 + 1.7
      let ny = (fx * sine + fy * cosine) * 2.03 + 9.2
      fx = nx
      fy = ny
      amplitude *= 0.42
    }
    return sum / norm
  }

  private static func blur(_ rgb: inout [Double], width: Int, height: Int, radius: Int, passes: Int) {
    var scratch = rgb
    let window = Double(radius * 2 + 1)
    for _ in 0 ..< passes {
      for y in 0 ..< height {
        for x in 0 ..< width {
          for channel in 0 ..< 3 {
            var sum = 0.0
            for k in -radius ... radius {
              let xx = min(max(x + k, 0), width - 1)
              sum += rgb[(y * width + xx) * 3 + channel]
            }
            scratch[(y * width + x) * 3 + channel] = sum / window
          }
        }
      }
      for y in 0 ..< height {
        for x in 0 ..< width {
          for channel in 0 ..< 3 {
            var sum = 0.0
            for k in -radius ... radius {
              let yy = min(max(y + k, 0), height - 1)
              sum += scratch[(yy * width + x) * 3 + channel]
            }
            rgb[(y * width + x) * 3 + channel] = sum / window
          }
        }
      }
    }
  }

  // ============================================================
  // MARK: - 缓存
  // ============================================================

  private struct CacheKey: Hashable {
    var flow: BackdropFlow
    var aspectBucket: Int
  }

  private final class CacheBox: @unchecked Sendable {
    let lock = NSLock()
    var images: [CacheKey: CGImage] = [:]
    var order: [CacheKey] = []
  }

  private static let cacheLimit = 64
  private static let cache = CacheBox()
}
