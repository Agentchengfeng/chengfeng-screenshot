//
//  ClipClassifier.swift
//  Rockshot
//
//  [INPUT]: ClipboardSnapshot（来自 ClipboardSnapshotReader）
//  [OUTPUT]: ClipClassifier.classify / ClipColorParser / ClipTitleBuilder
//  [POS]: ClipboardLibrary 服务的判定层。纯函数，无副作用，可单测。
//         ClipLibraryStore 入库前调用它决定 kind 和标题；UI 用 ClipColorParser 画色块。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import UniformTypeIdentifiers

// ============================================================
// MARK: - Classifier
// ============================================================

enum ClipClassifier {
  /// 来自这些 App 的多行文本更可能是代码。
  static let codeSourceBundlePrefixes = [
    "com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92",
    "com.exafunction.windsurf", "com.jetbrains.", "com.sublimetext.", "dev.zed.Zed",
    "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp",
    "net.kovidgoyal.kitty", "com.github.wez.wezterm", "io.alacritty",
  ]

  static func classify(_ snapshot: ClipboardSnapshot) -> ClipKind {
    if !snapshot.fileURLs.isEmpty {
      let allImages = snapshot.fileURLs.allSatisfy { url in
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true
      }
      return allImages ? .image : .file
    }

    let text = snapshot.plainText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if text.isEmpty {
      return snapshot.hasImageData ? .image : .text
    }

    if ClipColorParser.parse(text) != nil { return .color }
    if isLink(text) { return .link }
    if isCode(text, sourceBundleID: snapshot.sourceAppBundleID) { return .code }
    if snapshot.hasRichText { return .richText }
    return .text
  }

  // ------------------------------------------------------------
  // 链接：单个 token，带可识别的 scheme 或 www. 前缀
  // ------------------------------------------------------------

  static func isLink(_ text: String) -> Bool {
    guard !text.contains(where: \.isWhitespace), text.count <= 4096 else { return false }
    if text.lowercased().hasPrefix("www."), text.contains(".") { return true }
    guard let components = URLComponents(string: text), let scheme = components.scheme?.lowercased() else {
      return false
    }
    switch scheme {
    case "http", "https", "ftp", "sftp":
      return components.host?.isEmpty == false
    case "mailto", "tel", "file":
      return true
    default:
      // 自定义 scheme（如 raycast://、obsidian://）也算链接
      return text.contains("://") && scheme.count >= 2
    }
  }

  // ------------------------------------------------------------
  // 代码：打分制。关键字、符号密度、缩进与来源 App 共同决定。
  // ------------------------------------------------------------

  private static let codeKeywords = [
    "func ", "def ", "class ", "struct ", "enum ", "import ", "return ", "const ", "let ", "var ",
    "fn ", "pub ", "async ", "await ", "=> ", "->", "#include", "package ", "interface ",
    "public ", "private ", "SELECT ", "FROM ", "WHERE ", "#!/", "elif ", "lambda ", "println",
    "console.", "print(", "if (", "for (", "while (", "brew ", "npm ", "git ", "sudo ", "cd ",
  ]

  static func isCode(_ text: String, sourceBundleID: String?) -> Bool {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    var score = 0

    let keywordHits = codeKeywords.reduce(0) { $0 + (text.contains($1) ? 1 : 0) }
    score += min(keywordHits, 3) * 2

    let symbols = text.filter { "{}();=<>[]$|&".contains($0) }.count
    let density = Double(symbols) / Double(max(text.count, 1))
    if density > 0.04 { score += 2 }
    if density > 0.08 { score += 1 }

    let indented = lines.filter { $0.hasPrefix("  ") || $0.hasPrefix("\t") }.count
    if lines.count > 1, indented * 3 >= lines.count { score += 2 }
    if lines.contains(where: { $0.hasSuffix("{") || $0.hasSuffix(";") || $0.hasSuffix(":") }) { score += 1 }

    // 来自 IDE / 终端：一行命令配一个关键字就足以判为代码。
    if let sourceBundleID, codeSourceBundlePrefixes.contains(where: sourceBundleID.hasPrefix) {
      score += 3
    }

    // 自然语言段落（句号结尾、单词多）扣分
    let words = text.split(whereSeparator: \.isWhitespace).count
    if words > 12, text.hasSuffix(".") || text.hasSuffix("。") { score -= 3 }

    return score >= 5
  }
}

// ============================================================
// MARK: - Color
// ============================================================

enum ClipColorParser {
  private static let hexPattern = try? NSRegularExpression(
    pattern: "^#?([0-9a-fA-F]{3}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$"
  )
  private static let functionPattern = try? NSRegularExpression(
    pattern: "^(rgba?|hsla?)\\(\\s*([0-9.]+)%?\\s*[, ]\\s*([0-9.]+)%?\\s*[, ]\\s*([0-9.]+)%?\\s*(?:[,/]\\s*([0-9.]+%?))?\\s*\\)$",
    options: [.caseInsensitive]
  )

  /// 把 `#7B5CFF`、`7B5CFF`、`#fff`、`rgb(1,2,3)`、`hsl(…)` 解析为颜色。
  /// 不带 `#` 的 3 位值不认（太容易和数字冲突）。
  static func parse(_ raw: String) -> NSColor? {
    let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.count <= 40 else { return nil }
    let range = NSRange(text.startIndex..., in: text)

    if let match = hexPattern?.firstMatch(in: text, range: range),
       let hexRange = Range(match.range(at: 1), in: text) {
      let hex = String(text[hexRange])
      if hex.count == 3, !text.hasPrefix("#") { return nil }
      if hex.count == 6, !text.hasPrefix("#"), hex.allSatisfy(\.isNumber) { return nil }
      return colorFromHex(hex)
    }

    if let match = functionPattern?.firstMatch(in: text, range: range) {
      func component(_ index: Int) -> Double? {
        guard let r = Range(match.range(at: index), in: text) else { return nil }
        return Double(text[r].replacingOccurrences(of: "%", with: ""))
      }
      guard let fnRange = Range(match.range(at: 1), in: text),
            let a = component(2), let b = component(3), let c = component(4) else { return nil }
      var alpha = component(5) ?? 1
      if alpha > 1 { alpha /= 100 }
      if text[fnRange].lowercased().hasPrefix("rgb") {
        return NSColor(srgbRed: a / 255, green: b / 255, blue: c / 255, alpha: alpha)
      }
      let hsb = hslToHSB(s: b / 100, l: c / 100)
      return NSColor(hue: a / 360, saturation: hsb.saturation, brightness: hsb.brightness, alpha: alpha)
    }
    return nil
  }

  private static func colorFromHex(_ hex: String) -> NSColor? {
    let expanded = hex.count == 3 ? hex.map { "\($0)\($0)" }.joined() : hex
    guard let value = UInt64(expanded, radix: 16) else { return nil }
    let hasAlpha = expanded.count == 8
    let r = Double((value >> (hasAlpha ? 24 : 16)) & 0xFF) / 255
    let g = Double((value >> (hasAlpha ? 16 : 8)) & 0xFF) / 255
    let b = Double((value >> (hasAlpha ? 8 : 0)) & 0xFF) / 255
    let a = hasAlpha ? Double(value & 0xFF) / 255 : 1
    return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
  }

  /// HSL → HSB 换算；色相不变。
  private static func hslToHSB(s: Double, l: Double) -> (saturation: Double, brightness: Double) {
    let brightness = l + s * min(l, 1 - l)
    let saturation = brightness == 0 ? 0 : 2 * (1 - l / brightness)
    return (saturation, brightness)
  }
}

// ============================================================
// MARK: - Title
// ============================================================

enum ClipTitleBuilder {
  static let maxLength = 280

  static func title(for snapshot: ClipboardSnapshot, kind: ClipKind) -> String {
    switch kind {
    case .file:
      return fileTitle(snapshot.fileURLs)
    case .image where !snapshot.fileURLs.isEmpty:
      return fileTitle(snapshot.fileURLs)
    case .image:
      if let w = snapshot.imageSize?.width, let h = snapshot.imageSize?.height {
        return "\(Int(w)) × \(Int(h))"
      }
      return "Image"
    default:
      let text = snapshot.plainText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      return String(text.prefix(maxLength))
    }
  }

  private static func fileTitle(_ urls: [URL]) -> String {
    let names = urls.map(\.lastPathComponent)
    guard let first = names.first else { return "" }
    return names.count == 1 ? first : "\(first) +\(names.count - 1)"
  }
}
