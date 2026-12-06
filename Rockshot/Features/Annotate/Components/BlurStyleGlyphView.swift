//
//  BlurStyleGlyphView.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 SwiftUI、AppKit、CoreGraphics 与 Models/AnnotateAnnotationItem.swift 的 BlurType。
 * [OUTPUT]: 提供 BlurStyleGlyphView（10 款马赛克与脱敏样式的 14×14pt 精准光学矢量图标及 NSMenu 模板图生成）、
 *           ChatPrivacyGlyphView（聊天头像与昵称隐私打码专属双气泡遮罩矢量图标）与 BlurOverflowMenuButton。
 * [POS]: 马赛克与隐私脱敏视觉语义层。替代易混淆的通用系统图标，
 *        让检查器、选区内工具条、侧栏与弹出菜单共用同一套高辨识度矢量图形。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import CoreGraphics
import SwiftUI

struct BlurStyleGlyphView: View {
  let blurType: BlurType
  var size: CGFloat = 14

  var body: some View {
    Canvas { context, canvasSize in
      let side = min(canvasSize.width, canvasSize.height)
      let originX = (canvasSize.width - side) * 0.5
      let originY = (canvasSize.height - side) * 0.5
      let rect = CGRect(x: originX, y: originY, width: side, height: side)
      Self.drawSwiftUIGlyph(blurType, in: rect, context: &context)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }

  // MARK: - Native NSMenu Template Image

  /// Renders a crisp Retina template `NSImage` for `NSMenuItem` using the exact same vector geometry.
  @MainActor
  static func menuTemplateImage(for blurType: BlurType, pointSize: CGFloat = 14) -> NSImage {
    let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { bounds in
      guard let cg = NSGraphicsContext.current?.cgContext else { return false }
      drawCoreGraphicsGlyph(blurType, in: bounds, cg: cg, color: .black)
      return true
    }
    image.isTemplate = true
    return image
  }

  // MARK: - SwiftUI Canvas Vector Paths (Top-Left Origin)

  private static func fillPath(_ path: Path, alpha: Double, in ctx: GraphicsContext) {
    var sub = ctx
    sub.opacity = alpha
    sub.fill(path, with: .foreground)
  }

  private static func strokePath(_ path: Path, alpha: Double, lineWidth: CGFloat, in ctx: GraphicsContext) {
    var sub = ctx
    sub.opacity = alpha
    sub.stroke(path, with: .foreground, lineWidth: lineWidth)
  }

  private static func strokePath(_ path: Path, alpha: Double, style: StrokeStyle, in ctx: GraphicsContext) {
    var sub = ctx
    sub.opacity = alpha
    sub.stroke(path, with: .foreground, style: style)
  }

  private static func drawSwiftUIGlyph(
    _ blurType: BlurType,
    in rect: CGRect,
    context: inout GraphicsContext
  ) {
    let s = rect.width / 14.0
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
      CGRect(x: rect.minX + x * s, y: rect.minY + y * s, width: w * s, height: h * s)
    }

    switch blurType {
    case .pixelated:
      let outer = Path(roundedRect: box(1.4, 1.4, 11.2, 11.2), cornerRadius: 1.8 * s)
      strokePath(outer, alpha: 0.42, lineWidth: 0.9 * s, in: context)
      let cell: CGFloat = 3.2
      let start: CGFloat = 2.2
      for row in 0 ..< 3 {
        for col in 0 ..< 3 {
          let cellRect = box(start + CGFloat(col) * cell, start + CGFloat(row) * cell, cell, cell)
          let isPrimary = (row + col).isMultiple(of: 2)
          fillPath(
            Path(cellRect.insetBy(dx: 0.15 * s, dy: 0.15 * s)),
            alpha: isPrimary ? 0.95 : 0.24,
            in: context
          )
        }
      }

    case .gaussian:
      let outerRing = Path(ellipseIn: box(1.2, 1.2, 11.6, 11.6))
      strokePath(
        outerRing,
        alpha: 0.32,
        style: StrokeStyle(lineWidth: 1.0 * s, lineCap: .round, dash: [1.8 * s, 1.8 * s]),
        in: context
      )
      fillPath(Path(ellipseIn: box(3.0, 3.0, 8.0, 8.0)), alpha: 0.36, in: context)
      fillPath(Path(ellipseIn: box(4.9, 4.9, 4.2, 4.2)), alpha: 0.95, in: context)

    case .skeleton:
      let card = Path(roundedRect: box(1.0, 2.8, 12.0, 8.4), cornerRadius: 4.2 * s)
      strokePath(card, alpha: 0.85, lineWidth: 1.15 * s, in: context)
      fillPath(Path(roundedRect: box(3.1, 5.1, 5.4, 1.7), cornerRadius: 0.85 * s), alpha: 0.95, in: context)
      fillPath(Path(roundedRect: box(3.1, 7.5, 7.8, 1.5), cornerRadius: 0.75 * s), alpha: 0.48, in: context)

    case .secureRedact:
      let block = Path(roundedRect: box(1.0, 3.1, 12.0, 7.8), cornerRadius: 2.4 * s)
      fillPath(block, alpha: 0.96, in: context)
      var accent = Path()
      accent.move(to: pt(2.4, 1.8))
      accent.addLine(to: pt(11.6, 1.8))
      accent.move(to: pt(2.4, 12.2))
      accent.addLine(to: pt(11.6, 12.2))
      strokePath(accent, alpha: 0.35, style: StrokeStyle(lineWidth: 0.9 * s, lineCap: .round), in: context)

    case .tape:
      var copy = context
      copy.translateBy(x: rect.midX, y: rect.midY)
      copy.rotate(by: .degrees(-18))
      copy.translateBy(x: -rect.midX, y: -rect.midY)
      let tapePath = tornTapeStripPath(in: rect, scale: s)
      fillPath(tapePath, alpha: 0.26, in: copy)
      strokePath(tapePath, alpha: 0.92, style: StrokeStyle(lineWidth: 1.05 * s, lineJoin: .round), in: copy)

    case .washi:
      let stripRect = box(1.1, 3.2, 11.8, 7.6)
      let stripPath = Path(roundedRect: stripRect, cornerRadius: 1.4 * s)
      fillPath(stripPath, alpha: 0.16, in: context)
      var clipped = context
      clipped.clip(to: stripPath)
      var lattice = Path()
      for offset in stride(from: -6.0, through: 14.0, by: 3.2) {
        lattice.move(to: pt(offset, 3.0))
        lattice.addLine(to: pt(offset + 7.6, 11.0))
        lattice.move(to: pt(offset + 7.6, 3.0))
        lattice.addLine(to: pt(offset, 11.0))
      }
      strokePath(lattice, alpha: 0.78, lineWidth: 0.85 * s, in: clipped)
      strokePath(stripPath, alpha: 0.92, lineWidth: 1.05 * s, in: context)

    case .hexagonal:
      let outerHex = regularPolygonPath(center: pt(7, 7), radius: 5.7 * s, sides: 6, phaseRadians: -.pi / 2)
      strokePath(outerHex, alpha: 0.92, style: StrokeStyle(lineWidth: 1.15 * s, lineJoin: .round), in: context)
      let innerHex = regularPolygonPath(center: pt(7, 7), radius: 2.6 * s, sides: 6, phaseRadians: -.pi / 2)
      fillPath(innerHex, alpha: 0.55, in: context)

    case .crystallized:
      var outer = Path()
      let verts = [pt(7.0, 1.2), pt(12.3, 4.3), pt(11.3, 11.2), pt(4.6, 12.5), pt(1.6, 6.4)]
      outer.addLines(verts)
      outer.closeSubpath()
      fillPath(outer, alpha: 0.16, in: context)
      strokePath(outer, alpha: 0.92, style: StrokeStyle(lineWidth: 1.1 * s, lineJoin: .round), in: context)
      let hub = pt(6.6, 6.8)
      var ribs = Path()
      for v in [verts[0], verts[1], verts[2], verts[4]] {
        ribs.move(to: hub)
        ribs.addLine(to: v)
      }
      strokePath(ribs, alpha: 0.75, style: StrokeStyle(lineWidth: 0.9 * s, lineCap: .round), in: context)

    case .pointillism:
      let dots: [(CGFloat, CGFloat, CGFloat, Double)] = [
        (4.2, 4.0, 1.45, 0.95),
        (8.8, 3.4, 1.15, 0.78),
        (6.8, 6.8, 1.60, 0.98),
        (3.1, 8.6, 1.10, 0.72),
        (10.6, 7.3, 1.35, 0.90),
        (6.4, 10.7, 1.25, 0.85),
        (10.1, 10.8, 0.95, 0.65),
      ]
      for (dx, dy, r, alpha) in dots {
        fillPath(Path(ellipseIn: box(dx - r, dy - r, r * 2, r * 2)), alpha: alpha, in: context)
      }

    case .halftone:
      let radii: [[CGFloat]] = [
        [1.55, 1.25, 0.90],
        [1.25, 1.00, 0.72],
        [0.90, 0.72, 0.52],
      ]
      let coords: [CGFloat] = [3.3, 7.0, 10.7]
      for rIdx in 0 ..< 3 {
        for cIdx in 0 ..< 3 {
          let rad = radii[rIdx][cIdx]
          fillPath(Path(ellipseIn: box(coords[cIdx] - rad, coords[rIdx] - rad, rad * 2, rad * 2)), alpha: 0.92, in: context)
        }
      }
    }
  }

  // MARK: - CoreGraphics Vector Renderer for NSMenu

  private static func drawCoreGraphicsGlyph(
    _ blurType: BlurType,
    in rect: CGRect,
    cg: CGContext,
    color: NSColor
  ) {
    let s = rect.width / 14.0
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
    }
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
      CGRect(x: rect.minX + x * s, y: rect.minY + y * s, width: w * s, height: h * s)
    }

    cg.saveGState()
    defer { cg.restoreGState() }
    cg.setLineCap(.round)
    cg.setLineJoin(.round)

    switch blurType {
    case .pixelated:
      cg.setStrokeColor(color.withAlphaComponent(0.45).cgColor)
      cg.setLineWidth(0.9 * s)
      cg.addPath(CGPath(roundedRect: box(1.4, 1.4, 11.2, 11.2), cornerWidth: 1.8 * s, cornerHeight: 1.8 * s, transform: nil))
      cg.strokePath()
      let cell: CGFloat = 3.2
      for row in 0 ..< 3 {
        for col in 0 ..< 3 {
          let cellRect = box(2.2 + CGFloat(col) * cell, 2.2 + CGFloat(row) * cell, cell, cell).insetBy(dx: 0.15 * s, dy: 0.15 * s)
          let alpha: CGFloat = (row + col).isMultiple(of: 2) ? 0.95 : 0.25
          cg.setFillColor(color.withAlphaComponent(alpha).cgColor)
          cg.fill(cellRect)
        }
      }

    case .gaussian:
      cg.setStrokeColor(color.withAlphaComponent(0.35).cgColor)
      cg.setLineWidth(1.0 * s)
      cg.setLineDash(phase: 0, lengths: [1.8 * s, 1.8 * s])
      cg.strokeEllipse(in: box(1.2, 1.2, 11.6, 11.6))
      cg.setLineDash(phase: 0, lengths: [])
      cg.setFillColor(color.withAlphaComponent(0.38).cgColor)
      cg.fillEllipse(in: box(3.0, 3.0, 8.0, 8.0))
      cg.setFillColor(color.withAlphaComponent(0.95).cgColor)
      cg.fillEllipse(in: box(4.9, 4.9, 4.2, 4.2))

    case .skeleton:
      cg.setStrokeColor(color.withAlphaComponent(0.88).cgColor)
      cg.setLineWidth(1.15 * s)
      cg.addPath(CGPath(roundedRect: box(1.0, 2.8, 12.0, 8.4), cornerWidth: 4.2 * s, cornerHeight: 4.2 * s, transform: nil))
      cg.strokePath()
      cg.setFillColor(color.withAlphaComponent(0.95).cgColor)
      cg.addPath(CGPath(roundedRect: box(3.1, 5.1, 5.4, 1.7), cornerWidth: 0.85 * s, cornerHeight: 0.85 * s, transform: nil))
      cg.fillPath()
      cg.setFillColor(color.withAlphaComponent(0.50).cgColor)
      cg.addPath(CGPath(roundedRect: box(3.1, 7.5, 7.8, 1.5), cornerWidth: 0.75 * s, cornerHeight: 0.75 * s, transform: nil))
      cg.fillPath()

    case .secureRedact:
      cg.setFillColor(color.withAlphaComponent(0.96).cgColor)
      cg.addPath(CGPath(roundedRect: box(1.0, 3.1, 12.0, 7.8), cornerWidth: 2.4 * s, cornerHeight: 2.4 * s, transform: nil))
      cg.fillPath()

    case .tape:
      cg.translateBy(x: rect.midX, y: rect.midY)
      cg.rotate(by: -18.0 * .pi / 180.0)
      cg.translateBy(x: -rect.midX, y: -rect.midY)
      let path = tornTapeStripPath(in: rect, scale: s).cgPath
      cg.setFillColor(color.withAlphaComponent(0.26).cgColor)
      cg.addPath(path)
      cg.fillPath()
      cg.setStrokeColor(color.withAlphaComponent(0.92).cgColor)
      cg.setLineWidth(1.05 * s)
      cg.addPath(path)
      cg.strokePath()

    case .washi:
      let strip = CGPath(roundedRect: box(1.1, 3.2, 11.8, 7.6), cornerWidth: 1.4 * s, cornerHeight: 1.4 * s, transform: nil)
      cg.saveGState()
      cg.addPath(strip)
      cg.clip()
      cg.setFillColor(color.withAlphaComponent(0.16).cgColor)
      cg.fill(box(1.1, 3.2, 11.8, 7.6))
      cg.setStrokeColor(color.withAlphaComponent(0.78).cgColor)
      cg.setLineWidth(0.85 * s)
      for offset in stride(from: -6.0, through: 14.0, by: 3.2) {
        cg.move(to: pt(offset, 3.0))
        cg.addLine(to: pt(offset + 7.6, 11.0))
        cg.move(to: pt(offset + 7.6, 3.0))
        cg.addLine(to: pt(offset, 11.0))
      }
      cg.strokePath()
      cg.restoreGState()
      cg.setStrokeColor(color.withAlphaComponent(0.92).cgColor)
      cg.setLineWidth(1.05 * s)
      cg.addPath(strip)
      cg.strokePath()

    case .hexagonal:
      let outer = regularPolygonPath(center: pt(7, 7), radius: 5.7 * s, sides: 6, phaseRadians: -.pi / 2).cgPath
      cg.setStrokeColor(color.withAlphaComponent(0.92).cgColor)
      cg.setLineWidth(1.15 * s)
      cg.addPath(outer)
      cg.strokePath()
      let inner = regularPolygonPath(center: pt(7, 7), radius: 2.6 * s, sides: 6, phaseRadians: -.pi / 2).cgPath
      cg.setFillColor(color.withAlphaComponent(0.55).cgColor)
      cg.addPath(inner)
      cg.fillPath()

    case .crystallized:
      let verts = [pt(7.0, 1.2), pt(12.3, 4.3), pt(11.3, 11.2), pt(4.6, 12.5), pt(1.6, 6.4)]
      let outer = CGMutablePath()
      outer.addLines(between: verts)
      outer.closeSubpath()
      cg.setFillColor(color.withAlphaComponent(0.16).cgColor)
      cg.addPath(outer)
      cg.fillPath()
      cg.setStrokeColor(color.withAlphaComponent(0.92).cgColor)
      cg.setLineWidth(1.1 * s)
      cg.addPath(outer)
      cg.strokePath()
      let hub = pt(6.6, 6.8)
      cg.setLineWidth(0.9 * s)
      for v in [verts[0], verts[1], verts[2], verts[4]] {
        cg.move(to: hub)
        cg.addLine(to: v)
      }
      cg.strokePath()

    case .pointillism:
      let dots: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
        (4.2, 4.0, 1.45, 0.95),
        (8.8, 3.4, 1.15, 0.78),
        (6.8, 6.8, 1.60, 0.98),
        (3.1, 8.6, 1.10, 0.72),
        (10.6, 7.3, 1.35, 0.90),
        (6.4, 10.7, 1.25, 0.85),
        (10.1, 10.8, 0.95, 0.65),
      ]
      for (dx, dy, r, alpha) in dots {
        cg.setFillColor(color.withAlphaComponent(alpha).cgColor)
        cg.fillEllipse(in: box(dx - r, dy - r, r * 2, r * 2))
      }

    case .halftone:
      let radii: [[CGFloat]] = [
        [1.55, 1.25, 0.90],
        [1.25, 1.00, 0.72],
        [0.90, 0.72, 0.52],
      ]
      let coords: [CGFloat] = [3.3, 7.0, 10.7]
      cg.setFillColor(color.withAlphaComponent(0.92).cgColor)
      for rIdx in 0 ..< 3 {
        for cIdx in 0 ..< 3 {
          let rad = radii[rIdx][cIdx]
          cg.fillEllipse(in: box(coords[cIdx] - rad, coords[rIdx] - rad, rad * 2, rad * 2))
        }
      }
    }
  }

  // MARK: - Shared Geometry Primitives

  private static func tornTapeStripPath(in rect: CGRect, scale s: CGFloat) -> Path {
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
      CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
    }
    var p = Path()
    // Top edge left-to-right, serrated right edge, bottom edge right-to-left, serrated left edge
    p.move(to: pt(1.5, 4.3))
    p.addLine(to: pt(12.5, 4.3))
    p.addLine(to: pt(11.6, 5.9))
    p.addLine(to: pt(12.6, 7.3))
    p.addLine(to: pt(11.6, 8.6))
    p.addLine(to: pt(12.5, 9.7))
    p.addLine(to: pt(1.5, 9.7))
    p.addLine(to: pt(2.4, 8.3))
    p.addLine(to: pt(1.4, 6.9))
    p.addLine(to: pt(2.4, 5.6))
    p.closeSubpath()
    return p
  }

  private static func regularPolygonPath(
    center: CGPoint,
    radius: CGFloat,
    sides: Int,
    phaseRadians: CGFloat
  ) -> Path {
    var path = Path()
    guard sides >= 3 else { return path }
    for idx in 0 ..< sides {
      let angle = phaseRadians + CGFloat(idx) * (2.0 * .pi / CGFloat(sides))
      let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
      if idx == 0 {
        path.move(to: point)
      } else {
        path.addLine(to: point)
      }
    }
    path.closeSubpath()
    return path
  }
}

// MARK: - Chat Privacy Vector Glyph (Chat Bubbles + Redaction Mask)

struct ChatPrivacyGlyphView: View {
  var size: CGFloat = 14

  var body: some View {
    ZStack(alignment: .bottomTrailing) {
      Image(systemName: "bubble.left.and.bubble.right")
        .font(.system(size: size * 0.84, weight: .semibold))
      Image(systemName: "eye.slash.fill")
        .font(.system(size: size * 0.48, weight: .bold))
        .padding(.trailing, -1)
        .padding(.bottom, -1)
    }
    .frame(width: size, height: size)
    .accessibilityHidden(true)
  }
}

// MARK: - Shared Overflow Menu Button (`⋯` or Active Overflow Swatch + Chevron)

struct BlurOverflowMenuButton: View {
  @Binding var selectedType: BlurType
  let width: CGFloat
  let height: CGFloat
  var glyphSize: CGFloat = 13
  var activeInk: Color = LiquidGlassTokens.inkPrimary
  var inactiveInk: Color = .secondary

  @State private var anchor = MenuAnchor()
  @State private var isMenuOpen = false

  private var isOverflowSelected: Bool {
    selectedType.isOverflowStyle
  }

  private var tooltipText: String {
    isOverflowSelected
      ? "\(selectedType.displayName) · \(L10n.SuperAnnotate.moreBlurStyles)"
      : L10n.SuperAnnotate.moreBlurStyles
  }

  var body: some View {
    Button {
      presentMenu()
    } label: {
      HStack(spacing: 2.5) {
        if isOverflowSelected {
          BlurStyleGlyphView(blurType: selectedType, size: glyphSize)
          Image(systemName: "chevron.down")
            .font(.system(size: 7, weight: .bold))
            .opacity(0.78)
        } else {
          Image(systemName: "ellipsis")
            .font(.system(size: 11, weight: .bold))
        }
      }
      .foregroundColor(isOverflowSelected || isMenuOpen ? activeInk : inactiveInk)
      .frame(width: width, height: height)
      .liquidGlassControl(isActive: isOverflowSelected || isMenuOpen, activeGlassTint: nil)
    }
    .buttonStyle(.plain)
    .background(MenuAnchorView(anchor: anchor))
    .tip(tooltipText)
    .accessibilityLabel(tooltipText)
  }

  private func presentMenu() {
    guard let view = anchor.view else { return }
    let menu = NSMenu()
    menu.autoenablesItems = false

    for style in BlurType.overflowCases {
      let item = ClosureMenuItem(title: style.displayName, keyEquivalent: "") {
        selectedType = style
      }
      item.image = BlurStyleGlyphView.menuTemplateImage(for: style, pointSize: 14)
      item.state = (selectedType == style) ? .on : .off
      menu.addItem(item)
    }

    isMenuOpen = true
    let origin = NSPoint(x: 0, y: view.isFlipped ? view.bounds.height + 4 : -4)
    menu.popUp(positioning: nil, at: origin, in: view)
    isMenuOpen = false
  }
}
