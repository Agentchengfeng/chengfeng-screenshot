//
//  ClipFileFamily.swift
//  Rockshot
//
//  [INPUT]: 文件 URL 的扩展名；UniformTypeIdentifiers
//  [OUTPUT]: ClipFileFamily（视频、音频、PDF、文档、表格、演示、网页、压缩包、其他）
//  [POS]: 文件类 Clip 的细分规则，纯函数。ClipFeedItem 用它算侧栏分类与 type: 别名，
//         卡片与预览不重复判断。不入库：规则可改，旧记录无需迁移。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation
import UniformTypeIdentifiers

nonisolated enum ClipFileFamily: String, CaseIterable, Sendable {
  case video
  case audio
  case pdf
  case document
  case spreadsheet
  case presentation
  case webpage
  case archive
  case other

  // ------------------------------------------------------------
  // 判定：先查扩展名表（Office 与 iWork 的 UTType 不统一），再查 UTType 继承链
  // ------------------------------------------------------------

  private static let byExtension: [String: ClipFileFamily] = {
    var table: [String: ClipFileFamily] = [:]
    let groups: [(ClipFileFamily, [String])] = [
      (.pdf, ["pdf"]),
      (.document, ["doc", "docx", "pages", "rtf", "rtfd", "odt", "txt", "md", "markdown", "epub", "wps"]),
      (.spreadsheet, ["xls", "xlsx", "xlsm", "numbers", "csv", "tsv", "ods", "et"]),
      (.presentation, ["ppt", "pptx", "key", "odp", "dps"]),
      (.webpage, ["html", "htm", "xhtml", "mhtml", "webarchive"]),
      (.archive, ["zip", "rar", "7z", "tar", "gz", "tgz", "bz2", "xz", "dmg", "pkg"]),
    ]
    for (family, extensions) in groups {
      for ext in extensions { table[ext] = family }
    }
    return table
  }()

  static func of(_ url: URL) -> ClipFileFamily {
    let ext = url.pathExtension.lowercased()
    if let family = byExtension[ext] { return family }
    guard let type = UTType(filenameExtension: ext) else { return .other }
    if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
    if type.conforms(to: .audio) { return .audio }
    if type.conforms(to: .pdf) { return .pdf }
    if type.conforms(to: .html) { return .webpage }
    if type.conforms(to: .archive) || type.conforms(to: .diskImage) { return .archive }
    if type.conforms(to: .presentation) { return .presentation }
    if type.conforms(to: .spreadsheet) { return .spreadsheet }
    if type.conforms(to: .text) || type.conforms(to: .compositeContent) { return .document }
    return .other
  }

  /// 一组文件的族：全部同族取该族，混杂时为 other。
  static func of(_ urls: [URL]) -> ClipFileFamily {
    guard let first = urls.first.map(of) else { return .other }
    return urls.dropFirst().allSatisfy { of($0) == first } ? first : .other
  }

  /// `type:` 搜索接受的别名。
  var searchAliases: [String] {
    switch self {
    case .video: return ["video", "movie"]
    case .audio: return ["audio", "music", "sound"]
    case .pdf: return ["pdf"]
    case .document: return ["document", "doc", "word"]
    case .spreadsheet: return ["spreadsheet", "sheet", "excel"]
    case .presentation: return ["presentation", "slides", "ppt", "keynote"]
    case .webpage: return ["webpage", "html", "web"]
    case .archive: return ["archive", "zip"]
    case .other: return []
    }
  }
}
