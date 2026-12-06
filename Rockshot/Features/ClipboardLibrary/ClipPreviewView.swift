//
//  ClipPreviewView.swift
//  Rockshot
//
//  [INPUT]: ClipFeedItem；ClipPayloadStore（原图）；ClipColorParser；ClipboardPanelViewModel（复制/粘贴）
//  [OUTPUT]: ClipPreviewView（⌘Y / 空格打开的大预览）、ClipTagEditorView（标签编辑）
//  [POS]: 剪贴板面板的二级视图，覆盖在内容区上方。只展示与发起动作，不直接写存储。
//  [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
//

import AppKit
import AVFoundation
import AVKit
import SwiftUI

// ============================================================
// MARK: - Preview
// ============================================================

struct ClipPreviewView: View {
  let item: ClipFeedItem
  @ObservedObject var viewModel: ClipboardPanelViewModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      header
      Divider().opacity(0.5)
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          content
          if let text = recognizedText, !text.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
              Text(L10n.ClipboardLibrary.recognizedText.uppercased())
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(.secondary)
              Text(text)
                .font(.system(size: 13.5))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            }
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      footer
    }
    .padding(16)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary.opacity(0.08)))
    .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
  }

  private var header: some View {
    HStack(spacing: 10) {
      ClipKindBadge(item: item, size: 26)
      VStack(alignment: .leading, spacing: 2) {
        Text(item.title)
          .font(.system(size: 14.5, weight: .semibold))
          .lineLimit(1)
        HStack(spacing: 6) {
          ClipAppIcon(bundleID: item.sourceAppBundleID, size: 12)
          Text([item.sourceAppName, item.date.formatted(date: .abbreviated, time: .shortened), sizeLabel]
            .compactMap { $0 }
            .joined(separator: " · "))
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
        }
      }
      Spacer()
      ClipTagChips(tags: item.tags, limit: 4)
      Button {
        viewModel.previewItem = nil
      } label: {
        Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(.secondary)
      }
      .buttonStyle(.plain)
    }
  }

  private var sizeLabel: String? {
    switch item {
    case .clip(let r):
      if let size = ClipVisualStyle.pixelSize(of: item) { return size }
      if let text = r.plainText { return L10n.ClipboardLibrary.charCount(text.count) }
      return ByteCountFormatter.string(fromByteCount: r.byteSize, countStyle: .file)
    case .capture(let r, _, _):
      return ClipVisualStyle.pixelSize(of: item) ?? r.formattedFileSize
    }
  }

  private var recognizedText: String? {
    switch item {
    case .clip(let r): return r.ocrText
    case .capture(_, let text, _): return text
    }
  }

  @ViewBuilder
  private var content: some View {
    if let videoURL = ClipVisualStyle.videoURL(of: item) {
      ClipInlineVideoPreview(url: videoURL)
    } else {
      switch item {
      case .capture(let record, _, _):
        if let image = NSImage(contentsOf: record.fileURL) {
          fittedImage(image)
        }
      case .clip(let record):
        switch record.kind {
        case .image:
          if let image = ClipLibraryStore.shared.payloads.loadImage(id: record.id, fallbackFileURL: record.fileURLs.first) {
            fittedImage(image)
          }
        case .color:
          colorDetail(record.title)
        case .file:
          VStack(alignment: .leading, spacing: 8) {
            ForEach(record.fileURLs, id: \.self) { url in
              HStack(spacing: 10) {
                Image(nsImage: ClipThumbnailCache.shared.fileIcon(for: url)).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 2) {
                  Text(url.lastPathComponent).font(.system(size: 13.5, weight: .medium))
                  Text(url.deletingLastPathComponent().path).font(.system(size: 12.5)).foregroundStyle(.secondary)
                }
              }
            }
          }
        case .code, .text, .richText, .link:
          Text(record.plainText ?? record.title)
            .font(.system(size: 13.5, design: record.kind == .code ? .monospaced : .default))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        }
      }
    }
  }

  private func fittedImage(_ image: NSImage) -> some View {
    Image(nsImage: image)
      .resizable()
      .aspectRatio(contentMode: .fit)
      .frame(maxWidth: .infinity, maxHeight: 320)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }

  private func colorDetail(_ raw: String) -> some View {
    let color = ClipColorParser.parse(raw)?.usingColorSpace(.sRGB)
    return HStack(spacing: 16) {
      RoundedRectangle(cornerRadius: 16, style: .continuous)
        .fill(Color(nsColor: color ?? .clear))
        .frame(width: 120, height: 120)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.primary.opacity(0.12)))
      if let color {
        VStack(alignment: .leading, spacing: 6) {
          colorValue("HEX", String(format: "#%02X%02X%02X", Int(color.redComponent * 255), Int(color.greenComponent * 255), Int(color.blueComponent * 255)))
          colorValue("RGB", "\(Int(color.redComponent * 255)), \(Int(color.greenComponent * 255)), \(Int(color.blueComponent * 255))")
          colorValue("HSB", "\(Int(color.hueComponent * 360))°, \(Int(color.saturationComponent * 100))%, \(Int(color.brightnessComponent * 100))%")
        }
      }
    }
  }

  private func colorValue(_ label: String, _ value: String) -> some View {
    HStack(spacing: 8) {
      Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
      Text(value).font(.system(size: 13.5, design: .monospaced)).textSelection(.enabled)
    }
  }

  private var footer: some View {
    HStack(spacing: 8) {
      Text(L10n.ClipboardLibrary.hintBar)
        .font(.system(size: 11.5))
        .foregroundStyle(.tertiary)
        .lineLimit(1)
      Spacer()
      if viewModel.canOpenInEditor(item) {
        Button(L10n.ClipboardLibrary.openInEditor) { viewModel.openInEditor(item) }
      }
      Button(L10n.ClipboardLibrary.copy) { viewModel.copy(item) }
      Button(L10n.ClipboardLibrary.paste) { viewModel.activate(item) }
        .keyboardShortcut(.defaultAction)
    }
    .controlSize(.small)
  }
}

private struct ClipInlineVideoPreview: View {
  let url: URL
  @State private var player: AVPlayer?

  var body: some View {
    Group {
      if let player {
        VideoPlayer(player: player)
      } else {
        Color.black.opacity(0.18)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 280, maxHeight: 360)
    .clipShape(Radius.rect(Radius.card))
    .onAppear {
      loadAndPlay(url)
    }
    .onChange(of: url) { newURL in
      loadAndPlay(newURL)
    }
    .onDisappear {
      player?.pause()
      player = nil
    }
  }

  private func loadAndPlay(_ targetURL: URL) {
    player?.pause()
    let next = AVPlayer(url: targetURL)
    player = next
    next.play()
  }
}

// ============================================================
// MARK: - Tag editor
// ============================================================

struct ClipTagEditorView: View {
  let item: ClipFeedItem
  @ObservedObject var viewModel: ClipboardPanelViewModel
  @State private var text: String
  @FocusState private var focused: Bool

  init(item: ClipFeedItem, viewModel: ClipboardPanelViewModel) {
    self.item = item
    self.viewModel = viewModel
    _text = State(initialValue: item.tags.map { "#\($0)" }.joined(separator: " "))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(L10n.ClipboardLibrary.tagsTitle).font(.system(size: 14.5, weight: .semibold))
      TextField("#design #invoice", text: $text)
        .textFieldStyle(.roundedBorder)
        .focused($focused)
        .onSubmit(save)
      Text(L10n.ClipboardLibrary.tagsPrompt).font(.system(size: 12.5)).foregroundStyle(.secondary)
      HStack {
        Spacer()
        Button(L10n.ClipboardLibrary.cancel) { viewModel.tagEditorItem = nil }
          .keyboardShortcut(.cancelAction)
        Button(L10n.ClipboardLibrary.save, action: save)
          .keyboardShortcut(.defaultAction)
      }
      .controlSize(.small)
    }
    .padding(16)
    .frame(width: 340)
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.1)))
    .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
    .onAppear { focused = true }
  }

  private func save() {
    let tags = text.split(whereSeparator: { $0.isWhitespace || $0 == "," }).map(String.init)
    viewModel.setTags(tags, for: item)
    viewModel.tagEditorItem = nil
  }
}
