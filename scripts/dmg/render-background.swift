// ============================================================
// render-background.swift — Rockshot DMG 窗口背景
// ============================================================
// 用法: swift scripts/dmg/render-background.swift
// 产出: assets/dmg-background.png（1x）、assets/dmg-background@2x.png、assets/dmg-background.tiff（1x+2x，发布用）
// 画布 660×380 点 = create-dmg --window-size 660 440 减去 Finder 标题栏（32）与路径栏（28）后的可见区。
// 图标中心固定在 (180,150) 与 (480,150)，与 --icon / --app-drop-link 一致；改动须同步四处调用点。
// 文字用系统字体（苹方），中文在上、英文在下；底部三步教会完整安装路径。

import AppKit

let size = CGSize(width: 660, height: 380)
let appCenter = CGPoint(x: 180, y: 150)
let dropCenter = CGPoint(x: 480, y: 150)

let ink = NSColor(srgbRed: 0.07, green: 0.07, blue: 0.08, alpha: 1)
let muted = NSColor(srgbRed: 0.45, green: 0.45, blue: 0.47, alpha: 1)
let accent = NSColor(srgbRed: 36 / 255, green: 130 / 255, blue: 252 / 255, alpha: 1)  // 图标里的亮蓝

func render(scale: CGFloat) -> NSBitmapImageRep {
  let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  rep.size = size
  NSGraphicsContext.saveGraphicsState()
  let ctx = NSGraphicsContext(bitmapImageRep: rep)!
  NSGraphicsContext.current = ctx
  // 翻转成左上角原点，坐标与 Finder 图标位置一致
  let cg = ctx.cgContext
  cg.translateBy(x: 0, y: size.height)
  cg.scaleBy(x: 1, y: -1)
  let flipped = NSGraphicsContext(cgContext: cg, flipped: true)
  NSGraphicsContext.current = flipped

  // 底色 + 极淡点阵
  NSColor(srgbRed: 0.985, green: 0.985, blue: 0.98, alpha: 1).setFill()
  NSRect(origin: .zero, size: size).fill()
  NSColor(white: 0, alpha: 0.055).setFill()
  stride(from: 10.0, to: size.width, by: 20).forEach { x in
    stride(from: 10.0, to: size.height, by: 20).forEach { y in
      NSBezierPath(ovalIn: NSRect(x: x - 0.75, y: y - 0.75, width: 1.5, height: 1.5)).fill()
    }
  }

  // 两个图标的落点光晕，提示“这里放东西”
  for c in [appCenter, dropCenter] {
    // 上沿留 76，下沿留 92，把 Finder 画在图标下方的文件名一起框进去
    let halo = NSBezierPath(roundedRect: NSRect(x: c.x - 82, y: c.y - 76, width: 164, height: 168), xRadius: 30, yRadius: 30)
    NSColor.white.setFill(); halo.fill()
    NSColor(white: 0, alpha: 0.06).setStroke(); halo.lineWidth = 1; halo.stroke()
  }

  // 箭头：虚线点 + 箭头
  let arrow = NSBezierPath()
  arrow.move(to: CGPoint(x: 272, y: appCenter.y)); arrow.line(to: CGPoint(x: 382, y: appCenter.y))
  arrow.lineWidth = 3.5; arrow.lineCapStyle = .round
  arrow.setLineDash([0.1, 11], count: 2, phase: 0)
  accent.setStroke(); arrow.stroke()
  let head = NSBezierPath()
  head.move(to: CGPoint(x: 376, y: appCenter.y - 11)); head.line(to: CGPoint(x: 390, y: appCenter.y)); head.line(to: CGPoint(x: 376, y: appCenter.y + 11))
  head.lineWidth = 3.5; head.lineCapStyle = .round; head.lineJoinStyle = .round
  head.stroke()

  func center(_ text: String, y: CGFloat, font: NSFont, color: NSColor) {
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
    let s = NSAttributedString(string: text, attributes: attrs)
    let w = s.size().width
    s.draw(at: CGPoint(x: (size.width - w) / 2, y: y))
  }

  center("把 Rockshot 拖到「应用程序」文件夹，就装好了", y: 258,
         font: .systemFont(ofSize: 17, weight: .semibold), color: ink)
  center("Drag Rockshot onto Applications to install", y: 283,
         font: .systemFont(ofSize: 12.5, weight: .regular), color: muted)

  // 三步胶囊
  let steps = ["① 拖进「应用程序」", "② 从启动台打开 Rockshot", "③ 跟着引导一键授权"]
  let font = NSFont.systemFont(ofSize: 12, weight: .medium)
  let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink.withAlphaComponent(0.78)]
  let pads: CGFloat = 12, gap: CGFloat = 8, h: CGFloat = 24
  let widths = steps.map { NSAttributedString(string: $0, attributes: attrs).size().width + pads * 2 }
  var x = (size.width - widths.reduce(0, +) - gap * CGFloat(steps.count - 1)) / 2
  let y: CGFloat = 314
  for (i, step) in steps.enumerated() {
    let pill = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: widths[i], height: h), xRadius: h / 2, yRadius: h / 2)
    NSColor.white.setFill(); pill.fill()
    NSColor(white: 0, alpha: 0.08).setStroke(); pill.lineWidth = 1; pill.stroke()
    let s = NSAttributedString(string: step, attributes: attrs)
    s.draw(at: CGPoint(x: x + pads, y: y + (h - s.size().height) / 2))
    x += widths[i] + gap
  }

  NSGraphicsContext.restoreGraphicsState()
  return rep
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("assets")
for (scale, name) in [(1.0, "dmg-background.png"), (2.0, "dmg-background@2x.png")] {
  let data = render(scale: scale).representation(using: .png, properties: [:])!
  try! data.write(to: root.appendingPathComponent(name))
  print("wrote assets/\(name)")
}
