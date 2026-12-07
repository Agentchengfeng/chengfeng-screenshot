//
//  ReleaseNotesCatalog.swift
//  Rockshot
//
//  [INPUT]: Bundle Info.plist、appcast.xml（本地缓存或远端 SUFeedURL）、UserDefaults（lastSeenAppVersion）
//  [OUTPUT]: ReleaseNoteEntry、SnapzyEvolutionGroup、ReleaseNotesCatalog（解析 appcast、内置日志与升级提示决策）
//  [POS]: Features/Updates 的更新说明与项目演进数据源，供 ReleaseNotesWindowController、UpdaterManager 与关于页读取
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

nonisolated struct ReleaseNoteEntry: Identifiable, Equatable, Sendable {
  let version: String
  let build: String
  let date: String
  let headline: String
  let highlights: [String]

  var id: String { "\(version)-\(build)" }
}

nonisolated struct SnapzyEvolutionGroup: Identifiable, Equatable, Sendable {
  let id: String
  let symbol: String
  let title: String
  let summary: String
  let items: [String]
}

enum ReleaseNotesCatalog {

  // ============================================================
  // MARK: - 升级提示纯决策（可单测）
  // ============================================================

  /// 返回本次启动应当向用户轻提示「已升级至 vX.Y.Z」的版本号；不该提示时返回 nil。
  /// - 新装用户（引导未完成）：不弹升级提示，由启动流程静默记录当前版本。
  /// - 已完成引导的老用户：只要 `lastSeenVersion != currentVersion`（含从旧版首次升上来），提示一次。
  nonisolated static func upgradeVersionToAnnounce(
    currentVersion: String,
    lastSeenVersion: String?,
    onboardingCompleted: Bool
  ) -> String? {
    let trimmed = currentVersion.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, onboardingCompleted else { return nil }
    guard lastSeenVersion != trimmed else { return nil }
    return trimmed
  }

  nonisolated static var currentShortVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.5.0"
  }

  nonisolated static var currentBuildNumber: String {
    Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "255"
  }

  // ============================================================
  // MARK: - 内置版本日志兜底（离线可用，在线时与 appcast.xml 合并）
  // ============================================================

  nonisolated static let bundledEntries: [ReleaseNoteEntry] = [
    ReleaseNoteEntry(
      version: "2.5.0",
      build: "255",
      date: "2026-12-06",
      headline: "剪贴板防膨胀护栏与灵动意图 · 100× 内存与检索优化 · 录前相机预览 · 截图钉桌面与 Snipaste 取色",
      highlights: [
        "剪贴板防膨胀护栏与灵动意图：新增全量/轻量/按需三档采集模式、磁盘配额上限、自动剥离微信/Office 伴随冗余位图、按应用过滤图片及 30 分钟定时暂停；支持即敲即算、追踪链接净化、API Key 脱敏与全色域工作台。",
        "100× 性能与内存隔离：本机 Vision OCR 升级为短生命周期独立守护进程，空闲 10s 自动归还约 135MB 权重内存；剪贴流升级为 O(1) 增量索引与内存压力自动卸荷。",
        "录前摄像头实时预览与钉图增强：录屏选区阶段即可实时预览并磁吸摆放摄像头画中画，开录零重连无缝衔接；新增 `⇧⌘8` 区域截图直钉桌面、选区内 `⌘T` 钉图、剪贴板图像/色卡/文本贴图与双击关闭。",
        "交互细节打磨：Snipaste 式实时像素取色（按 `X` 秒切 HEX/RGB、按 `C` 复制即退）、`100ms` 暗色毛玻璃快捷键 Tooltip、默认四边等宽截图美化留白、引导页实时语言切换，以及 `145ms` 清脆上扬五度复制确认音。"
      ]
    ),
    ReleaseNoteEntry(
      version: "2.4.3",
      build: "254",
      date: "2026-12-06",
      headline: "丝滑无感更新 · 截图一键发 AI · CLI 无头美化与步骤标注",
      highlights: [
        "无感自动更新与更新说明：接入 Sparkle Gentle Reminders 防抢焦点，默认后台预下载并支持 .delta 增量包；升级重启后轻提示查看本次更新内容。",
        "截图一键发送到 AI：快捷访问卡片与剪贴板右键菜单新增「发送到 AI」，自动识别本机已装的 Claude、ChatGPT、Antigravity、Cursor、Cherry Studio 等应用，复制 AI 优化图并唤起粘贴；内置 AI 自动化预设。",
        "CLI 无头画布美化与步骤标注：`rockshot capture` 支持 `--beautify`，新增 `rockshot annotate` 支持丝绸流体背景、macOS 窗口顶栏、OCR 文本定位、`①②③` 步骤徽章、自动吸附高亮框与气泡说明。",
        "开源演进说明：全面焕新仓库主页，清晰致谢上游开源项目 Snapzy（BSD-3-Clause）并完整列出 Rockshot 新增与重写的模块。"
      ]
    ),
    ReleaseNoteEntry(
      version: "2.4.2",
      build: "253",
      date: "2026-12-06",
      headline: "修复放大光标十字准星残留 · 微信剪贴板缩略图自愈 · CLI 免密默认就绪",
      highlights: [
        "修复区域截图混入十字准星：开启系统放大鼠标指针等软件光标时，Core Graphics 快速快照自动剔除 cursorWindow 层级窗口。",
        "修复微信等应用复制图片偶发无预览缩略图：按「可读原文件 → 非 TIFF 剪贴板图像 → TIFF 字节」逐级回退，并为历史无图条目后台自动补齐预览图。",
        "CLI 与新装开机自启默认就绪：`rockshot` 免管理员密码自动软链至 `~/.local/bin/rockshot`；全新安装移入「应用程序」后默认开启开机启动。"
      ]
    ),
    ReleaseNoteEntry(
      version: "2.4.1",
      build: "252",
      date: "2026-12-06",
      headline: "Apple 芯片 + Intel 双架构通用安装包",
      highlights: [
        "安装包升级为 Universal（arm64 + x86_64 合一），Apple Silicon 与 Intel Mac 共用同一 DMG 与同一条 Sparkle 自动更新通道。"
      ]
    ),
    ReleaseNoteEntry(
      version: "2.4.0",
      build: "251",
      date: "2026-12-06",
      headline: "一键丝滑安装 · 长图切片工作室 · 结构化 OCR · 超越级标注与录屏",
      highlights: [
        "零卡点安装引导：中文拖拽提示 DMG、不在「应用程序」一键移入重开、系统 ⌘⇧3/4/5 快捷键一键接管与可逆还原、拖拽式权限开通。",
        "长图切片与 Bento 拼图工作室：小红书 3:4 / 4:5 等比例零断字语义切线，前后对比与步骤流版式。",
        "剪贴板深度融合：连续粘贴栈、实时收集篮、斜杠智能搜索（/shot /img /code /link /color /fav）、图片灯箱与内联视频播放。",
        "超越级标注与视频剪辑：焦点放大卡片、一键聊天头像昵称打码、无损原位改字（本机字体光学匹配）；录前试音、静音提醒、弹簧运镜与双语字幕。"
      ]
    ),
  ]

  // ============================================================
  // MARK: - 相对开源项目 Snapzy 的演进与新增能力清单
  // ============================================================

  nonisolated static let snapzyRepositoryURL = "https://github.com/duongductrong/Snapzy"

  nonisolated static let evolutionGroups: [SnapzyEvolutionGroup] = [
    SnapzyEvolutionGroup(
      id: "clipboard-fusion",
      symbol: "doc.on.clipboard",
      title: "截图管理 + 剪贴板历史深度合一",
      summary: "Snapzy 仅管理截图；Rockshot 内置完整剪贴板数据库与磁盘载荷仓，截图天然就是一条剪贴记录。",
      items: [
        "支持文本、代码、链接、颜色、富文本、图片、音视频与多类办公文档分类筛选及批量管理",
        "连续粘贴栈 / 实时收集篮（FIFO / LIFO 浮动胶囊）与斜杠智能令牌搜索（/shot /img /code /fav >1000）",
        "高帧率图片灯箱、内联音视频播放、微信等跨容器图片缩略图自愈、AI 优化图（≤1568px）与 Markdown 复制"
      ]
    ),
    SnapzyEvolutionGroup(
      id: "composer-annotate",
      symbol: "paintbrush.pointed",
      title: "长图切片工作室与超越级标注引擎",
      summary: "从基础画框打码升级为面向创作者与产品文档的出版级视觉工作室。",
      items: [
        "长图切片与 Bento 工作室：3:4（小红书）/ 4:5 / 1:1 零断行语义切图，前后对比、Bento 网格与步骤流拼图",
        "无损原位改字：Vision OCR 识别 + 边缘插值净版抹除底字 + 全机字体两阶段「以字比字」光学匹配",
        "一键聊天隐私打码（自动遮盖头像、群名与昵称，保留正文与时间戳）、磨砂骨架屏打码、圆角焦点放大卡片",
        "丝绸流体自动取色背景、自动视觉平衡、边缘采样内补边与 macOS / Arc 窗口顶栏"
      ]
    ),
    SnapzyEvolutionGroup(
      id: "ocr-pin",
      symbol: "viewfinder",
      title: "结构化表格/代码 OCR 与超级钉图",
      summary: "不止识别纯文本，直接还原二维表格结构与代码缩进；钉图升级为交互式临摹参考台。",
      items: [
        "结构化 OCR：自动识别二维表格（一键复制为 Excel / 飞书表格 HTML+TSV、Markdown 或 CSV）与去行号代码块",
        "超级钉图：幽灵半透明鼠标穿透临摹（⌥ 键临时显形）、25%–400% 滚轮缩放、≥300% 像素网格、边缘磁吸折叠",
        "滚动长截图升级：毛玻璃吸顶栏结构边缘检测与右下悬浮按钮自动剔除"
      ]
    ),
    SnapzyEvolutionGroup(
      id: "recording-video",
      symbol: "video",
      title: "零翻车录屏、物理弹簧运镜与双语字幕",
      summary: "覆盖录前防呆、录中重来、录后自动运镜与本地语音双语字幕全链路。",
      items: [
        "零翻车录屏：默认开启麦克风与 Studio 轨、录前实时试音电平、5 秒静音提醒、⌘⇧R 一键重录、壁纸遮罩秒隐桌面图标",
        "大片级运镜：解析二阶弹簧运镜、点击锚定丝滑光标轨迹、平移+缩放耦合动态模糊与同款背景美化面板",
        "SubCast 同源字幕系统：四套视觉预设、霞鹜文楷等开源中文字体、主副双语层级、本地 Qwen3-ASR 与无阻塞翻译"
      ]
    ),
    SnapzyEvolutionGroup(
      id: "ai-cli-platform",
      symbol: "terminal",
      title: "AI 直连、无头 CLI 教程引擎与丝滑跨平台体验",
      summary: "让截图与 AI Agent 无缝互通，同时彻底重做小白安装、设置性能与跨平台支持。",
      items: [
        "截图一键发送到 AI：支持一键送入 Claude、ChatGPT、Antigravity、Cursor、Cherry Studio 及本机 Agent CLI",
        "无头 CLI 增强：免密软链 `~/.local/bin/rockshot`，支持抗遮挡抓窗、`measure` 像素测量、`annotate` 无头美化与步骤打标",
        "小白零卡点引导与高性能设置页：一键移入应用程序、一键接管 ⌘⇧3/4/5、拖拽授权、SubCast 风格瞬开设置页、无打扰增量更新，并提供独立 Windows 版"
      ]
    ),
  ]

  // ============================================================
  // MARK: - Appcast XML 解析与在线热同步
  // ============================================================

  /// 解析 Sparkle `appcast.xml` 中的版本说明，并按版本号合并内置兜底条目。
  nonisolated static func mergedEntries(appcastData: Data?) -> [ReleaseNoteEntry] {
    guard let appcastData, !appcastData.isEmpty else { return bundledEntries }
    let parsed = parseAppcastXML(appcastData)
    guard !parsed.isEmpty else { return bundledEntries }

    var seenVersions: Set<String> = []
    var result: [ReleaseNoteEntry] = []
    for entry in parsed {
      if seenVersions.insert(entry.version).inserted {
        // 如果内置条目有更具体的 headline，用内置 headline 补足
        if let bundled = bundledEntries.first(where: { $0.version == entry.version }), entry.headline.isEmpty {
          result.append(ReleaseNoteEntry(
            version: entry.version,
            build: entry.build,
            date: bundled.date,
            headline: bundled.headline,
            highlights: entry.highlights.isEmpty ? bundled.highlights : entry.highlights
          ))
        } else {
          result.append(entry)
        }
      }
    }
    for bundled in bundledEntries where seenVersions.insert(bundled.version).inserted {
      result.append(bundled)
    }
    return result
  }

  nonisolated static func parseAppcastXML(_ data: Data) -> [ReleaseNoteEntry] {
    let parser = AppcastReleaseNotesParser(data: data)
    return parser.parse()
  }
}

// ============================================================
// MARK: - 轻量 XML 解析器（提取 item 版本与 <h3>/<li> 摘要）
// ============================================================

private nonisolated final class AppcastReleaseNotesParser: NSObject, XMLParserDelegate {
  private let data: Data
  private var entries: [ReleaseNoteEntry] = []

  private var inItem = false
  private var currentElement = ""
  private var buffer = ""

  private var shortVersion = ""
  private var buildVersion = ""
  private var pubDate = ""
  private var descriptionHTML = ""

  init(data: Data) {
    self.data = data
  }

  func parse() -> [ReleaseNoteEntry] {
    let xml = XMLParser(data: data)
    xml.delegate = self
    _ = xml.parse()
    return entries
  }

  func parser(
    _ parser: XMLParser,
    didStartElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?,
    attributes attributeDict: [String: String] = [:]
  ) {
    let name = qName ?? elementName
    if name == "item" {
      inItem = true
      shortVersion = ""
      buildVersion = ""
      pubDate = ""
      descriptionHTML = ""
    }
    currentElement = name
    buffer = ""
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard inItem else { return }
    buffer += string
  }

  func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
    guard inItem, let text = String(data: CDATABlock, encoding: .utf8) else { return }
    buffer += text
  }

  func parser(
    _ parser: XMLParser,
    didEndElement elementName: String,
    namespaceURI: String?,
    qualifiedName qName: String?
  ) {
    let name = qName ?? elementName
    guard inItem else { return }

    let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
    switch name {
    case "sparkle:shortVersionString":
      shortVersion = value
    case "sparkle:version":
      buildVersion = value
    case "pubDate":
      pubDate = Self.formatPubDate(value)
    case "description":
      descriptionHTML = value
    case "item":
      inItem = false
      if !shortVersion.isEmpty {
        let (headline, items) = Self.extractHighlights(from: descriptionHTML)
        entries.append(ReleaseNoteEntry(
          version: shortVersion,
          build: buildVersion,
          date: pubDate,
          headline: headline,
          highlights: items
        ))
      }
    default:
      break
    }
    buffer = ""
  }

  private static func formatPubDate(_ raw: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    for format in ["EEE, dd MMM yyyy HH:mm:ss zzz", "EEE, dd MMM yyyy HH:mm:ss Z"] {
      formatter.dateFormat = format
      if let date = formatter.date(from: raw) {
        let out = DateFormatter()
        out.dateFormat = "yyyy-MM-dd"
        return out.string(from: date)
      }
    }
    return raw
  }

  private static func extractHighlights(from html: String) -> (String, [String]) {
    var headline = ""
    if let h3Range = html.range(of: #"<h3[^>]*>(.*?)</h3>"#, options: [.regularExpression, .caseInsensitive]) {
      headline = stripHTML(String(html[h3Range]))
    }
    var items: [String] = []
    let pattern = #"<li[^>]*>([\s\S]*?)</li>"#
    if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
      let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
      for match in regex.matches(in: html, range: nsRange) {
        if let range = Range(match.range(at: 1), in: html) {
          let cleaned = stripHTML(String(html[range]))
          if !cleaned.isEmpty { items.append(cleaned) }
        }
      }
    }
    return (headline, items)
  }

  private static func stripHTML(_ raw: String) -> String {
    raw
      .replacingOccurrences(of: #"<style[\s\S]*?</style>"#, with: "", options: [.regularExpression, .caseInsensitive])
      .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
      .replacingOccurrences(of: "&amp;", with: "&")
      .replacingOccurrences(of: "&lt;", with: "<")
      .replacingOccurrences(of: "&gt;", with: ">")
      .replacingOccurrences(of: "&quot;", with: "\"")
      .replacingOccurrences(of: "&#39;", with: "'")
      .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
      .trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
