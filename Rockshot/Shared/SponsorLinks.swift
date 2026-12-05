//
//  SponsorLinks.swift
//  Rockshot
//
//  Shared sponsor destinations used across onboarding and preferences.
//

import Foundation
import SwiftUI

struct SponsorLink: Identifiable, Hashable {
  let id: String
  let title: String
  let subtitle: String
  let systemImage: String
  let color: Color
  let url: URL

  init(
    id: String,
    title: String,
    subtitle: String,
    systemImage: String,
    color: Color,
    url: URL
  ) {
    self.id = id
    self.title = title
    self.subtitle = subtitle
    self.systemImage = systemImage
    self.color = color
    self.url = url
  }

  func hash(into hasher: inout Hasher) { hasher.combine(id) }
  static func == (lhs: SponsorLink, rhs: SponsorLink) -> Bool { lhs.id == rhs.id }
}

/// 乔木的公开渠道：GitHub、X、博客。不放付款链接。
enum SponsorLinks {
  static var all: [SponsorLink] {
    [
      SponsorLink(
        id: "github",
        title: "GitHub",
        subtitle: "github.com/joeseesun",
        systemImage: "star.fill",
        color: .pink,
        url: URL(string: "https://github.com/joeseesun/rockshot")!
      ),
      SponsorLink(
        id: "x",
        title: "X",
        subtitle: "@vista8",
        systemImage: "at",
        color: .orange,
        url: URL(string: "https://x.com/vista8")!
      ),
      SponsorLink(
        id: "blog",
        title: "Blog",
        subtitle: "blog.qiaomu.ai",
        systemImage: "book.fill",
        color: .blue,
        url: URL(string: "https://blog.qiaomu.ai")!
      ),
    ]
  }
}
