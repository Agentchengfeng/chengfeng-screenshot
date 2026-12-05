//
//  ClipSearchQuery.swift
//  Rockshot
//
//  [INPUT]: 用户在面板搜索框输入的原始字符串；ClipFeedItem
//  [OUTPUT]: ClipSearchQuery（解析结果 + matches）与 ClipSearchToken
//  [POS]: 面板搜索语法的唯一实现。纯函数，可单测。
//         界面不再提示语法：收藏、标签、来源由侧栏与筛选菜单完成；语法只留给熟手。
//         语法：`#标签`、`type:link`、`from:Safari`、`is:fav`，其余为全文关键词（全部命中才算）。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

enum ClipSearchToken: Equatable {
  case tag(String)
  case type(String)
  case from(String)
  case favorite
  case word(String)
}

struct ClipSearchQuery: Equatable {
  var tokens: [ClipSearchToken]

  var isEmpty: Bool { tokens.isEmpty }

  init(tokens: [ClipSearchToken]) {
    self.tokens = tokens
  }

  init(_ raw: String) {
    tokens = raw
      .split(whereSeparator: \.isWhitespace)
      .compactMap { Self.parseToken(String($0)) }
  }

  static func parseToken(_ raw: String) -> ClipSearchToken? {
    let lower = raw.lowercased()
    if lower.hasPrefix("#") {
      let tag = ClipTagNormalizer.normalize(raw)
      return tag.isEmpty ? nil : .tag(tag)
    }
    if lower.hasPrefix("type:") {
      let value = String(lower.dropFirst(5))
      return value.isEmpty ? nil : .type(value)
    }
    if lower.hasPrefix("from:") {
      let value = String(lower.dropFirst(5))
      return value.isEmpty ? nil : .from(value)
    }
    if lower == "is:fav" || lower == "is:favorite" || lower == "is:starred" {
      return .favorite
    }
    return .word(lower)
  }

  /// 搜索用的折叠：大小写与变音不敏感。面板为每个条目预先折叠一次全文。
  static func fold(_ text: String) -> String {
    text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
  }

  /// `foldedText` 为预先折叠好的全文；不给时现算。
  func matches(_ item: ClipFeedItem, foldedText: String? = nil) -> Bool {
    // 全文只在需要时计算一次，避免大文本反复拼接。
    lazy var haystack = foldedText ?? Self.fold(item.searchableText)

    for token in tokens {
      switch token {
      case .tag(let tag):
        guard item.tags.contains(tag) else { return false }
      case .type(let type):
        guard item.typeNames.contains(type) else { return false }
      case .from(let app):
        let name = (item.sourceAppName ?? "").lowercased()
        let bundle = (item.sourceAppBundleID ?? "").lowercased()
        guard name.contains(app) || bundle.contains(app) else { return false }
      case .favorite:
        guard item.isFavorite else { return false }
      case .word(let word):
        guard haystack.contains(Self.fold(word)) else { return false }
      }
    }
    return true
  }
}
