//
//  L10n+ClipboardLibrary.swift
//  Rockshot
//
//  [INPUT]: L10n.string / L10n.format；Resources/Localization/Features/ClipboardLibrary.xcstrings
//  [OUTPUT]: L10n.ClipboardLibrary（剪贴板面板与偏好页的全部文案）
//  [POS]: ClipboardLibrary 功能的文案入口；由 scratchpad 生成脚本与 xcstrings 同源生成。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import Foundation

extension L10n {
  nonisolated enum ClipboardLibrary {
    static let panelTitle = string("clipboard-library.panel.title", defaultValue: "Clipboard", comment: "Clipboard panel title")
    static let openAction = string("clipboard-library.action.open", defaultValue: "Open Clipboard History", comment: "Action/menu title that opens the clipboard panel")
    static let openActionDescription = string("clipboard-library.action.open-description", defaultValue: "Browse everything you copied and every screenshot in one panel.", comment: "Shortcut description")
    static let searchPlaceholder = string("clipboard-library.search.placeholder", defaultValue: "Search", comment: "Search field placeholder")
    static let categoryAll = string("clipboard-library.category.all", defaultValue: "All", comment: "Category")
    static let categoryFavorites = string("clipboard-library.category.favorites", defaultValue: "Favorites", comment: "Category")
    static let categoryText = string("clipboard-library.category.text", defaultValue: "Text", comment: "Category")
    static let categoryLinks = string("clipboard-library.category.links", defaultValue: "Links", comment: "Category")
    static let categoryCode = string("clipboard-library.category.code", defaultValue: "Code", comment: "Category")
    static let categoryColors = string("clipboard-library.category.colors", defaultValue: "Colors", comment: "Category")
    static let categoryImages = string("clipboard-library.category.images", defaultValue: "Images", comment: "Category")
    static let categoryFiles = string("clipboard-library.category.files", defaultValue: "Files", comment: "Category")
    static let categoryCaptures = string("clipboard-library.category.captures", defaultValue: "Screenshots", comment: "Category for Rockshot captures")
    static let today = string("clipboard-library.section.today", defaultValue: "Today", comment: "Day section header")
    static let yesterday = string("clipboard-library.section.yesterday", defaultValue: "Yesterday", comment: "Day section header")
    static let emptyTitle = string("clipboard-library.empty.title", defaultValue: "Nothing here yet", comment: "Empty state title")
    static let emptyMessage = string("clipboard-library.empty.message", defaultValue: "Copy anything, or take a screenshot. It shows up here.", comment: "Empty state message")
    static let noMatches = string("clipboard-library.empty.no-matches", defaultValue: "No matches", comment: "Empty search result")
    static let paste = string("clipboard-library.action.paste", defaultValue: "Paste", comment: "Context menu")
    static let pastePlain = string("clipboard-library.action.paste-plain", defaultValue: "Paste as Plain Text", comment: "Context menu")
    static let copy = string("clipboard-library.action.copy", defaultValue: "Copy", comment: "Context menu")
    static let copyPlain = string("clipboard-library.action.copy-plain", defaultValue: "Copy as Plain Text", comment: "Context menu")
    static let transform = string("clipboard-library.action.transform", defaultValue: "Transform & Copy", comment: "Context submenu")
    static let favorite = string("clipboard-library.action.favorite", defaultValue: "Add to Favorites", comment: "Context menu")
    static let unfavorite = string("clipboard-library.action.unfavorite", defaultValue: "Remove from Favorites", comment: "Context menu")
    static let editTags = string("clipboard-library.action.edit-tags", defaultValue: "Edit Tags…", comment: "Context menu")
    static let delete = string("clipboard-library.action.delete", defaultValue: "Delete", comment: "Context menu")
    static let revealInFinder = string("clipboard-library.action.reveal", defaultValue: "Show in Finder", comment: "Context menu")
    static let openInEditor = string("clipboard-library.action.open-editor", defaultValue: "Open in Editor", comment: "Context menu for screenshots")
    static let openLink = string("clipboard-library.action.open-link", defaultValue: "Open Link", comment: "Context menu")
    static let clearHistory = string("clipboard-library.action.clear", defaultValue: "Clear History…", comment: "Toolbar menu")
    static let clearConfirmTitle = string("clipboard-library.clear.title", defaultValue: "Clear clipboard history?", comment: "Alert title")
    static let clearConfirmMessage = string("clipboard-library.clear.message", defaultValue: "Favorites are kept. Screenshots are not affected.", comment: "Alert message")
    static let clearConfirm = string("clipboard-library.clear.confirm", defaultValue: "Clear", comment: "Alert button")
    static let pause = string("clipboard-library.toolbar.pause", defaultValue: "Pause Recording", comment: "Toolbar tooltip")
    static let resume = string("clipboard-library.toolbar.resume", defaultValue: "Resume Recording", comment: "Toolbar tooltip")
    static let paused = string("clipboard-library.toolbar.paused", defaultValue: "Paused", comment: "Badge when paused")
    static let pin = string("clipboard-library.toolbar.pin", defaultValue: "Keep Open", comment: "Toolbar tooltip")
    static let layoutGrid = string("clipboard-library.toolbar.grid", defaultValue: "Grid", comment: "Toolbar tooltip")
    static let layoutList = string("clipboard-library.toolbar.list", defaultValue: "List", comment: "Toolbar tooltip")
    static let settings = string("clipboard-library.toolbar.settings", defaultValue: "Clipboard Settings", comment: "Toolbar tooltip")
    static let tagsTitle = string("clipboard-library.tags.title", defaultValue: "Edit Tags", comment: "Tag sheet title")
    static let tagsPrompt = string("clipboard-library.tags.prompt", defaultValue: "Separate tags with spaces, e.g. design invoice", comment: "Tag sheet hint")
    static let save = string("clipboard-library.common.save", defaultValue: "Save", comment: "Button")
    static let cancel = string("clipboard-library.common.cancel", defaultValue: "Cancel", comment: "Button")
    static let copied = string("clipboard-library.toast.copied", defaultValue: "Copied", comment: "Toast")
    static let copiedNeedsAccessibility = string("clipboard-library.toast.needs-accessibility", defaultValue: "Copied. Allow Accessibility access to paste automatically.", comment: "Toast")
    static let recognizedText = string("clipboard-library.preview.recognized-text", defaultValue: "Recognized Text", comment: "Preview section")
    static let hintBar = string("clipboard-library.hint.bar", defaultValue: "↩ Paste  ⌥↩ Plain  Space Preview  ⌘-click Multi-select  ⌘A Select All  ⌘⌫ Delete", comment: "Keyboard hint footer")
    static let hotkeyCyclingHint = string("clipboard-library.hint.hotkey-cycling", defaultValue: "Cycle mode — press shortcut or arrows to pick, release modifiers to copy · Esc to cancel", comment: "Bottom pill hint during hold/repeat hotkey cycling")
    static let categoryVideos = string("clipboard-library.category.videos", defaultValue: "Videos", comment: "Category")
    static let categoryAudio = string("clipboard-library.category.audio", defaultValue: "Audio", comment: "Category")
    static let categoryAllFiles = string("clipboard-library.category.all-files", defaultValue: "All Files", comment: "Category")
    static let categoryPDF = string("clipboard-library.category.pdf", defaultValue: "PDF", comment: "Category")
    static let categoryDocuments = string("clipboard-library.category.documents", defaultValue: "Documents", comment: "Category")
    static let categorySpreadsheets = string("clipboard-library.category.spreadsheets", defaultValue: "Spreadsheets", comment: "Category")
    static let categoryPresentations = string("clipboard-library.category.presentations", defaultValue: "Presentations", comment: "Category")
    static let categoryWebpages = string("clipboard-library.category.webpages", defaultValue: "Web Pages", comment: "Category")
    static let categoryArchives = string("clipboard-library.category.archives", defaultValue: "Archives", comment: "Category")
    static let groupContent = string("clipboard-library.group.content", defaultValue: "Content", comment: "Sidebar group")
    static let groupMedia = string("clipboard-library.group.media", defaultValue: "Media", comment: "Sidebar group")
    static let groupTags = string("clipboard-library.group.tags", defaultValue: "Tags", comment: "Sidebar group")
    static let filterSource = string("clipboard-library.filter.source", defaultValue: "Source", comment: "Source app filter menu")
    static let filterAllApps = string("clipboard-library.filter.all-apps", defaultValue: "All Apps", comment: "Source app filter option")
    static let clearFilters = string("clipboard-library.filter.clear", defaultValue: "Clear Filters", comment: "Button")
    static let selectAll = string("clipboard-library.selection.select-all", defaultValue: "Select All", comment: "Button")
    static let deselect = string("clipboard-library.selection.deselect", defaultValue: "Deselect", comment: "Button")
    static let deselectAll = string("clipboard-library.selection.deselect-all", defaultValue: "Deselect All", comment: "Button")
    static let multiSelect = string("clipboard-library.selection.multi-select", defaultValue: "Multi-select", comment: "Toolbar button tooltip")
    static let exitMultiSelect = string("clipboard-library.selection.exit-multi-select", defaultValue: "Exit Multi-select", comment: "Toolbar button tooltip")
    static let done = string("clipboard-library.selection.done", defaultValue: "Done", comment: "Button")
    static let select = string("clipboard-library.selection.select", defaultValue: "Select", comment: "Context menu")
    static let selectDay = string("clipboard-library.selection.select-day", defaultValue: "Select Day", comment: "Section header button")
    static let deselectDay = string("clipboard-library.selection.deselect-day", defaultValue: "Deselect Day", comment: "Section header button")
    static let selectionHint = string("clipboard-library.selection.hint", defaultValue: "Click cards to select · ⇧-click for range", comment: "Selection bar hint when zero selected")
    static let deleteSelectionMessage = string("clipboard-library.selection.delete-message", defaultValue: "This can’t be undone. Screenshot files stay on disk.", comment: "Alert message")
    static let viewLarge = string("clipboard-library.action.view-large", defaultValue: "View Large", comment: "Button")
    static let zoomFit = string("clipboard-library.lightbox.fit", defaultValue: "Fit", comment: "Button")
    static let zoomActual = string("clipboard-library.lightbox.actual", defaultValue: "Actual Size", comment: "Button")
    static let close = string("clipboard-library.common.close", defaultValue: "Close", comment: "Button")
    static func selectionCount(_ value: Int) -> String {
      format("clipboard-library.selection.count", defaultValue: "%d selected", comment: "Selection count", value)
    }
    static func deleteCount(_ value: Int) -> String {
      format("clipboard-library.selection.delete-count", defaultValue: "Delete (%d)", comment: "Batch delete button title", value)
    }
    static func deleteSelectionTitle(_ value: Int) -> String {
      format("clipboard-library.selection.delete-title", defaultValue: "Delete %d items?", comment: "Alert title", value)
    }
    static func charCount(_ value: Int) -> String {
      format("clipboard-library.count.chars", defaultValue: "%d characters", comment: "Text length", value)
    }
    static func itemCount(_ value: Int) -> String {
      format("clipboard-library.count.items", defaultValue: "%d items", comment: "Item count", value)
    }
    static let prefsTitle = string("clipboard-library.prefs.title", defaultValue: "Clipboard", comment: "Preferences tab")
    static let prefsSubtitle = string("clipboard-library.prefs.subtitle", defaultValue: "Keep everything you copy, next to your screenshots.", comment: "Preferences hero")
    static let prefsEnable = string("clipboard-library.prefs.enable", defaultValue: "Record clipboard history", comment: "Toggle")
    static let prefsEnableHint = string("clipboard-library.prefs.enable-hint", defaultValue: "Rockshot checks only whether the clipboard changed, then reads new content. Nothing leaves this Mac.", comment: "Toggle hint")
    static let prefsMaxCount = string("clipboard-library.prefs.max-count", defaultValue: "Keep up to", comment: "Picker label")
    static let prefsRetention = string("clipboard-library.prefs.retention", defaultValue: "Delete items older than", comment: "Picker label")
    static let prefsForever = string("clipboard-library.prefs.forever", defaultValue: "Never", comment: "Picker option")
    static let prefsUnlimited = string("clipboard-library.prefs.unlimited", defaultValue: "Unlimited", comment: "Picker option")
    static func prefsDays(_ value: Int) -> String {
      format("clipboard-library.prefs.days", defaultValue: "%d days", comment: "Picker option", value)
    }
    static let prefsPasteOnSelect = string("clipboard-library.prefs.paste-on-select", defaultValue: "Paste into the front app when pressing Return", comment: "Toggle")
    static let prefsPasteOnSelectHint = string("clipboard-library.prefs.paste-on-select-hint", defaultValue: "Requires Accessibility access. Without it, Return only copies.", comment: "Toggle hint")
    static let prefsOCR = string("clipboard-library.prefs.ocr", defaultValue: "Recognize text in images and screenshots", comment: "Toggle")
    static let prefsOCRHint = string("clipboard-library.prefs.ocr-hint", defaultValue: "Uses on-device Vision only, so you can search words inside images.", comment: "Toggle hint")
    static let prefsIncludeCaptures = string("clipboard-library.prefs.include-captures", defaultValue: "Show screenshots in the clipboard panel", comment: "Toggle")
    static let prefsExcluded = string("clipboard-library.prefs.excluded", defaultValue: "Never record from these apps", comment: "Section")
    static let prefsExcludedHint = string("clipboard-library.prefs.excluded-hint", defaultValue: "Content marked as concealed (passwords) is always skipped.", comment: "Section hint")
    static let prefsAddApp = string("clipboard-library.prefs.add-app", defaultValue: "Add App…", comment: "Button")
    static let prefsRemove = string("clipboard-library.prefs.remove", defaultValue: "Remove", comment: "Button")
    static let prefsStorage = string("clipboard-library.prefs.storage", defaultValue: "Storage used", comment: "Label")
    static let prefsShortcut = string("clipboard-library.prefs.shortcut", defaultValue: "Open the panel", comment: "Label")
  }
}
