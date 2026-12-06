//
//  L10n+AnnotateStamp.swift
//  Rockshot
//
//  Strings for the Annotate Stamp tool and its picker.
//

import Foundation

extension L10n.Annotate {
  nonisolated static var stampTool: String {
    L10n.string(
      "annotate.tool.stamp",
      defaultValue: "Stamp",
      comment: "Annotation tool display name: places sticker badges, emoji and image stamps"
    )
  }
}

extension L10n {
  nonisolated enum AnnotateStamp {
    static var stickers: String {
      L10n.string(
        "annotate.stamp.stickers",
        defaultValue: "Stickers",
        comment: "Stamp picker tab: designed sticker badges"
      )
    }
    static var emoji: String {
      L10n.string(
        "annotate.stamp.emoji",
        defaultValue: "Emoji",
        comment: "Stamp picker tab: emoji"
      )
    }
    static var image: String {
      L10n.string(
        "annotate.stamp.image",
        defaultValue: "Image",
        comment: "Stamp picker tab: use an image file as a stamp"
      )
    }
    static var searchEmoji: String {
      L10n.string(
        "annotate.stamp.search-emoji",
        defaultValue: "Search emoji",
        comment: "Placeholder of the emoji search field in the stamp picker"
      )
    }
    static var recent: String {
      L10n.string(
        "annotate.stamp.recent",
        defaultValue: "Recent",
        comment: "Stamp picker section: recently used stamps"
      )
    }
    static var popular: String {
      L10n.string(
        "annotate.stamp.popular",
        defaultValue: "Popular",
        comment: "Stamp picker section: commonly used emoji"
      )
    }
    static var allEmoji: String {
      L10n.string(
        "annotate.stamp.all-emoji",
        defaultValue: "All Emoji",
        comment: "Stamp picker section: every emoji"
      )
    }
    static var noResults: String {
      L10n.string(
        "annotate.stamp.no-results",
        defaultValue: "No matching emoji",
        comment: "Stamp picker: the emoji search found nothing"
      )
    }
    static var chooseImage: String {
      L10n.string(
        "annotate.stamp.choose-image",
        defaultValue: "Choose Image…",
        comment: "Button and open panel title: pick an image file to use as a stamp"
      )
    }
    static var imageHint: String {
      L10n.string(
        "annotate.stamp.image-hint",
        defaultValue: "Use any image file as a stamp. Transparent PNGs make the best stickers.",
        comment: "Stamp picker Image tab explanation"
      )
    }
    static var chooseStamp: String {
      L10n.string(
        "annotate.stamp.choose",
        defaultValue: "Choose Stamp",
        comment: "Tooltip of the quick properties button that opens the stamp picker"
      )
    }
    static var stickerStyle: String {
      L10n.string(
        "annotate.stamp.sticker-style",
        defaultValue: "Sticker",
        comment: "Toggle label: draw the stamp with a white sticker outline and shadow"
      )
    }
    static var stickerStyleHelp: String {
      L10n.string(
        "annotate.stamp.sticker-style-help",
        defaultValue: "White outline and drop shadow",
        comment: "Tooltip for the sticker style toggle"
      )
    }
    static var opacity: String {
      L10n.string(
        "annotate.stamp.opacity",
        defaultValue: "Opacity",
        comment: "Label for the stamp opacity slider"
      )
    }
    static var gestureHint: String {
      L10n.string(
        "annotate.stamp.gesture-hint",
        defaultValue: "Click to place · Drag to size",
        comment: "Hint for the Stamp tool: a click places the stamp, a drag sets its size"
      )
    }
    static var badges: String {
      L10n.string(
        "annotate.stamp.badges",
        defaultValue: "Badges",
        comment: "Stamp picker section: text badges"
      )
    }
    static var chineseBadges: String {
      L10n.string(
        "annotate.stamp.chinese-badges",
        defaultValue: "Chinese Badges",
        comment: "Stamp picker section: Chinese common and annotation badges"
      )
    }
    static var icons: String {
      L10n.string(
        "annotate.stamp.icons",
        defaultValue: "Icons",
        comment: "Stamp picker section: round icon stickers"
      )
    }
    static var stickerApproved: String {
      L10n.string(
        "annotate.stamp.sticker.approved",
        defaultValue: "Approved",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerRejected: String {
      L10n.string(
        "annotate.stamp.sticker.rejected",
        defaultValue: "Rejected",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerLGTM: String {
      L10n.string(
        "annotate.stamp.sticker.lgtm",
        defaultValue: "Looks Good to Me",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerNew: String {
      L10n.string(
        "annotate.stamp.sticker.new",
        defaultValue: "New",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerBeta: String {
      L10n.string(
        "annotate.stamp.sticker.beta",
        defaultValue: "Beta",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerHot: String {
      L10n.string(
        "annotate.stamp.sticker.hot",
        defaultValue: "Hot",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerTodo: String {
      L10n.string(
        "annotate.stamp.sticker.todo",
        defaultValue: "To Do",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerWIP: String {
      L10n.string(
        "annotate.stamp.sticker.wip",
        defaultValue: "Work in Progress",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerBug: String {
      L10n.string(
        "annotate.stamp.sticker.bug",
        defaultValue: "Bug",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerFixed: String {
      L10n.string(
        "annotate.stamp.sticker.fixed",
        defaultValue: "Fixed",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerThumbsUp: String {
      L10n.string(
        "annotate.stamp.sticker.thumbs-up",
        defaultValue: "Thumbs Up",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerHeart: String {
      L10n.string(
        "annotate.stamp.sticker.heart",
        defaultValue: "Heart",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerStar: String {
      L10n.string(
        "annotate.stamp.sticker.star",
        defaultValue: "Star",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerCheck: String {
      L10n.string(
        "annotate.stamp.sticker.check",
        defaultValue: "Check",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerCross: String {
      L10n.string(
        "annotate.stamp.sticker.cross",
        defaultValue: "Cross",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerWarning: String {
      L10n.string(
        "annotate.stamp.sticker.warning",
        defaultValue: "Warning",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerQuestion: String {
      L10n.string(
        "annotate.stamp.sticker.question",
        defaultValue: "Question",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerIdea: String {
      L10n.string(
        "annotate.stamp.sticker.idea",
        defaultValue: "Idea",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerPin: String {
      L10n.string(
        "annotate.stamp.sticker.pin",
        defaultValue: "Pin",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerDone: String {
      L10n.string(
        "annotate.stamp.sticker.done",
        defaultValue: "Done",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerBlocked: String {
      L10n.string(
        "annotate.stamp.sticker.blocked",
        defaultValue: "Blocked",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerNote: String {
      L10n.string(
        "annotate.stamp.sticker.note",
        defaultValue: "Note",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerFYI: String {
      L10n.string(
        "annotate.stamp.sticker.fyi",
        defaultValue: "For Your Information",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerSmile: String {
      L10n.string(
        "annotate.stamp.sticker.smile",
        defaultValue: "Smile",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerEyes: String {
      L10n.string(
        "annotate.stamp.sticker.eyes",
        defaultValue: "Eyes",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerParty: String {
      L10n.string(
        "annotate.stamp.sticker.party",
        defaultValue: "Party",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerFire: String {
      L10n.string(
        "annotate.stamp.sticker.fire",
        defaultValue: "Fire",
        comment: "Stamp picker: name of a sticker, shown as its tooltip"
      )
    }
    static var stickerZhReceived: String {
      L10n.string(
        "annotate.stamp.sticker.zh-received",
        defaultValue: "Received",
        comment: "Stamp picker: name of Chinese sticker 收到"
      )
    }
    static var stickerZhAwesome: String {
      L10n.string(
        "annotate.stamp.sticker.zh-awesome",
        defaultValue: "Awesome",
        comment: "Stamp picker: name of Chinese sticker 牛逼"
      )
    }
    static var stickerZhApproved: String {
      L10n.string(
        "annotate.stamp.sticker.zh-approved",
        defaultValue: "Approved (CN)",
        comment: "Stamp picker: name of Chinese sticker 通过"
      )
    }
    static var stickerZhDone: String {
      L10n.string(
        "annotate.stamp.sticker.zh-done",
        defaultValue: "Resolved",
        comment: "Stamp picker: name of Chinese sticker 已解决"
      )
    }
    static var stickerZhKeyPoint: String {
      L10n.string(
        "annotate.stamp.sticker.zh-key-point",
        defaultValue: "Look Here",
        comment: "Stamp picker: name of Chinese sticker 看这里"
      )
    }
    static var stickerZhHighlight: String {
      L10n.string(
        "annotate.stamp.sticker.zh-highlight",
        defaultValue: "Key Point",
        comment: "Stamp picker: name of Chinese sticker 划重点"
      )
    }
    static var stickerZhNeedsFix: String {
      L10n.string(
        "annotate.stamp.sticker.zh-needs-fix",
        defaultValue: "Needs Fix",
        comment: "Stamp picker: name of Chinese sticker 待修改"
      )
    }
    static var stickerZhQuestion: String {
      L10n.string(
        "annotate.stamp.sticker.zh-question",
        defaultValue: "Question",
        comment: "Stamp picker: name of Chinese sticker 有疑问"
      )
    }
    static var stickerZhUrgent: String {
      L10n.string(
        "annotate.stamp.sticker.zh-urgent",
        defaultValue: "Urgent",
        comment: "Stamp picker: name of Chinese sticker 紧急"
      )
    }
    static var stickerZhRecommend: String {
      L10n.string(
        "annotate.stamp.sticker.zh-recommend",
        defaultValue: "Recommended",
        comment: "Stamp picker: name of Chinese sticker 强烈推荐"
      )
    }
    static var stickerZhPitfall: String {
      L10n.string(
        "annotate.stamp.sticker.zh-pitfall",
        defaultValue: "Avoid Pitfall",
        comment: "Stamp picker: name of Chinese sticker 避坑"
      )
    }
    static var stickerZhPlusOne: String {
      L10n.string(
        "annotate.stamp.sticker.zh-plus-one",
        defaultValue: "Agreed",
        comment: "Stamp picker: name of Chinese sticker 赞同"
      )
    }
  }
}

