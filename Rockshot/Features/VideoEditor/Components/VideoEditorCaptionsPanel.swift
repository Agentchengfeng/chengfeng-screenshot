//
//  VideoEditorCaptionsPanel.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 Speech、SwiftUI、AppKit、UniformTypeIdentifiers、VideoEditorState、CaptionStylePreset、CaptionFontCatalog 与 AnnotateTextFont
 * [OUTPUT]: 提供 VideoEditorCaptionsPanel（左侧字幕面板：语音识别、一键无阻塞双语翻译、主副双语顺序、SubCast 风格预设卡片、开源中文字体选择器、上下边距滑杆与字幕列表）
 * [POS]: 视频剪辑器左侧栏的字幕工作台，所有修改均接入单步可撤销历史
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import Speech
import SwiftUI
import UniformTypeIdentifiers

struct VideoEditorCaptionsPanel: View {
  @ObservedObject var state: VideoEditorState
  @AppStorage(PreferencesKeys.videoEditorCaptionRecognizer)
  private var recognizerSelection = CaptionRecognizerSelection.automatic.persistedValue
  @ObservedObject private var localASR = LocalASRModelManager.shared
  @ObservedObject private var cloudASR = CloudASRConfigurationStore.shared
  @ObservedObject private var endpointStore = CustomOCRModelStore.shared
  @State private var dragStart: VideoEditorCaptions?
  @State private var isTranslatingCaptions = false

  /// Languages SFSpeech knows, sorted by name in the current language.
  private static let languages: [(id: String, name: String)] = SFSpeechRecognizer.supportedLocales()
    .map { ($0.identifier, Locale.current.localizedString(forIdentifier: $0.identifier) ?? $0.identifier) }
    .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }

  private static let presetColumns = [
    GridItem(.flexible(minimum: 72), spacing: Spacing.xs),
    GridItem(.flexible(minimum: 72), spacing: Spacing.xs),
  ]

  var body: some View {
    ScrollView(.vertical, showsIndicators: true) {
      VStack(alignment: .leading, spacing: Spacing.md) {
        VideoSidebarSectionHeader(title: L10n.VideoEditor.captionsSection)
        if state.canGenerateCaptions {
          generateSection
          if !state.captions.isEmpty {
            Divider()
            translationSection
            Divider()
            styleSection
            Divider()
            exportSection
            Divider()
            VideoEditorCaptionSegmentList(state: state)
          }
        } else {
          note(L10n.VideoEditor.captionsUnavailableNotice)
        }
        Spacer(minLength: Spacing.lg)
      }
      .padding(Spacing.md)
    }
    .frame(maxHeight: .infinity)
  }

  // MARK: - Sections

  @ViewBuilder
  private var generateSection: some View {
    if state.captions.isEmpty { note(L10n.VideoEditor.captionsHint) }

    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack {
        label(L10n.VideoEditor.captionRecognizerTitle)
        Spacer()
        Button(L10n.VideoEditor.captionOpenModelSettings) {
          PreferencesWindowController.shared.show(tab: .ai)
        }
        .buttonStyle(.link)
        .font(.system(size: 11))
      }
      CaptionRecognizerMenuPicker(
        selection: $recognizerSelection,
        localModels: localASR.models,
        cloudStore: cloudASR,
        endpoints: endpointStore.models
      )
      .controlSize(.small)
    }
    .onAppear { localASR.refreshIfNeeded() }

    VStack(alignment: .leading, spacing: Spacing.xs) {
      label(L10n.VideoEditor.captionsLanguage)
      Picker("", selection: languageBinding) {
        Text(L10n.VideoEditor.captionsLanguageAutomatic(languageName(VideoEditorState.defaultCaptionLocale())))
          .tag("")
        Divider()
        ForEach(Self.languages, id: \.id) { Text($0.name).tag($0.id) }
      }
      .labelsHidden()
      .controlSize(.small)
    }

    if let progress = state.backgroundCaptionProgress {
      HStack(spacing: Spacing.xs) {
        ProgressView(value: max(0.02, progress))
          .controlSize(.small)
        Text("\(Int((progress * 100).rounded()))%")
          .font(Typography.labelSmall.monospacedDigit())
          .foregroundColor(SidebarColors.labelSecondary)
        Button(L10n.Common.cancel) {
          state.cancelCaptionGeneration()
        }
        .controlSize(.mini)
      }
    } else {
      Button(state.captions.isEmpty ? L10n.VideoEditor.captionsGenerate : L10n.VideoEditor.captionsRegenerate) {
        state.generateCaptions(inBackground: true)
      }
      .controlSize(.small)
      .disabled(state.isGeneratingCaptions || state.isExporting)
    }

    if let notice = state.captionNotice { note(notice) }
  }

  @ViewBuilder
  private var translationSection: some View {
    let hasTranslation = state.captions.segments.contains {
      !($0.translatedText?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }
    VStack(alignment: .leading, spacing: Spacing.xs) {
      label(L10n.VideoEditor.captionTranslationSection)

      if hasTranslation {
        Picker("", selection: binding(\.displayMode)) {
          ForEach(CaptionDisplayMode.allCases, id: \.self) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .labelsHidden()
        .pickerStyle(.segmented)
        .controlSize(.small)

        if state.captions.settings.displayMode == .bilingual {
          VStack(alignment: .leading, spacing: 4) {
            label(L10n.VideoEditor.captionBilingualOrderLabel)
            Picker("", selection: binding(\.bilingualOrder)) {
              ForEach(CaptionBilingualOrder.allCases, id: \.self) { order in
                Text(order.title).tag(order)
              }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .controlSize(.small)
          }
        }
      }

      HStack(spacing: Spacing.xs) {
        Picker("", selection: translationTargetBinding) {
          ForEach(TranslationLanguage.all) { lang in
            Text(lang.displayName).tag(lang.identifier)
          }
        }
        .labelsHidden()
        .controlSize(.small)

        Button(
          isTranslatingCaptions
            ? L10n.VideoEditor.captionTranslating
            : (hasTranslation ? L10n.VideoEditor.captionRetranslateButton : L10n.VideoEditor.captionTranslateButton)
        ) {
          isTranslatingCaptions = true
          Task {
            await state.translateAllCaptions()
            isTranslatingCaptions = false
          }
        }
        .controlSize(.small)
        .disabled(isTranslatingCaptions || state.isGeneratingCaptions)
      }
    }
  }

  private var translationTargetBinding: Binding<String> {
    Binding(
      get: { state.resolvedCaptionTranslationLanguage().identifier },
      set: { newID in
        var settings = state.captions.settings
        settings.translationLanguageIdentifier = newID
        state.setCaptionSettings(settings)
      }
    )
  }

  @ViewBuilder
  private var styleSection: some View {
    toggle(L10n.VideoEditor.captionsShow, \.isEnabled)
    Group {
      stylePresetGrid
      fontFamilyPicker
      positionAndMarginSection
      slider(
        L10n.VideoEditor.captionsTextSize,
        \.fontSize,
        range: VideoEditorCaptionSettings.fontSizeRange,
        valueText: "\(Int((state.captions.settings.fontSize * 1000).rounded() / 10))%"
      )
      customizableSlider(
        L10n.VideoEditor.captionsBackground,
        \.backgroundOpacity,
        range: 0 ... 1,
        valueText: "\(Int((state.captions.settings.backgroundOpacity * 100).rounded()))%"
      )
      customizableToggle(L10n.VideoEditor.captionsBold, \.isBold)
      ColorPicker(L10n.VideoEditor.captionsTextColor, selection: primaryColorBinding, supportsOpacity: false)
        .font(Typography.labelSmall)
      if state.captions.settings.displayMode == .bilingual || state.captions.settings.stylePreset == .custom {
        ColorPicker(
          L10n.VideoEditor.captionsSecondaryTextColor,
          selection: secondaryColorBinding,
          supportsOpacity: false
        )
        .font(Typography.labelSmall)
      }
      toggle(L10n.VideoEditor.captionsHideFastSpeed, \.hideDuringFastSpeed)
    }
    .disabled(!state.captions.settings.isEnabled)
  }

  @ViewBuilder
  private var stylePresetGrid: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      HStack {
        label(L10n.VideoEditor.captionStylePresetLabel)
        Spacer()
        if state.captions.settings.stylePreset == .custom {
          Text(L10n.VideoEditor.captionStyleCustom)
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(SidebarColors.labelSecondary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
              Capsule(style: .continuous)
                .fill(Color.primary.opacity(0.08))
            )
        }
      }

      LazyVGrid(columns: Self.presetColumns, spacing: Spacing.xs) {
        ForEach(CaptionStylePreset.presetChips, id: \.self) { preset in
          SubCastStylePresetChip(
            preset: preset,
            isSelected: state.captions.settings.stylePreset == preset
          ) {
            var settings = state.captions.settings
            settings.applyPreset(preset)
            state.setCaptionSettings(settings)
          }
        }
      }
    }
  }

  @ViewBuilder
  private var fontFamilyPicker: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      label(L10n.VideoEditor.captionFontFamilyLabel)
      CaptionFontMenuButton(selectedPostScriptName: state.captions.settings.fontPostScriptName) { chosen in
        var settings = state.captions.settings
        settings.fontPostScriptName = chosen
        state.setCaptionSettings(settings)
      }
    }
  }

  @ViewBuilder
  private var positionAndMarginSection: some View {
    VStack(alignment: .leading, spacing: Spacing.xs) {
      label(L10n.VideoEditor.captionsPosition)
      Picker("", selection: binding(\.position)) {
        Text(L10n.VideoEditor.captionsPositionBottom).tag(VideoEditorCaptionSettings.Position.bottom)
        Text(L10n.VideoEditor.captionsPositionTop).tag(VideoEditorCaptionSettings.Position.top)
      }
      .labelsHidden()
      .pickerStyle(.segmented)

      slider(
        L10n.VideoEditor.captionsVerticalOffset,
        \.margin,
        range: VideoEditorCaptionSettings.marginRange,
        valueText: "\(Int((state.captions.settings.margin * 100).rounded()))%"
      )
      Text(L10n.VideoEditor.captionsDragPreviewHint)
        .font(.system(size: 10.5))
        .foregroundColor(SidebarColors.labelSecondary.opacity(0.85))
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  @ViewBuilder
  private var exportSection: some View {
    HStack(spacing: Spacing.xs) {
      Button(L10n.VideoEditor.captionsExportSRT) { exportSubtitles(vtt: false) }
      Button(L10n.VideoEditor.captionsExportVTT) { exportSubtitles(vtt: true) }
    }
    .controlSize(.small)
  }

  // MARK: - Export

  private func exportSubtitles(vtt: Bool) {
    let ext = vtt ? "vtt" : "srt"
    let panel = NSSavePanel()
    panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
    panel.nameFieldStringValue = state.sourceURL.deletingPathExtension().lastPathComponent + "." + ext
    panel.canCreateDirectories = true
    let text = state.subtitleText(vtt: vtt)
    panel.begin { response in
      guard response == .OK, let url = panel.url else { return }
      do {
        try text.write(to: url, atomically: true, encoding: .utf8)
      } catch {
        DiagnosticLogger.shared.logError(.export, error, "Caption export failed")
        state.captionNotice = L10n.VideoEditor.captionsExportFailed
      }
    }
  }

  // MARK: - Controls

  private var languageBinding: Binding<String> {
    Binding(
      get: { state.captions.settings.languageIdentifier ?? "" },
      set: { value in
        var settings = state.captions.settings
        settings.languageIdentifier = value.isEmpty ? nil : value
        state.setCaptionSettings(settings)
        VideoEditorState.rememberCaptionLanguage(settings.languageIdentifier)
      }
    )
  }

  private var primaryColorBinding: Binding<Color> {
    Binding(
      get: {
        let c = state.captions.settings.textColor
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
      },
      set: { color in
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        var settings = state.captions.settings
        settings.stylePreset = .custom
        settings.textColor = VideoEditorRGBAColor(
          red: ns.redComponent, green: ns.greenComponent, blue: ns.blueComponent, alpha: 1
        )
        state.setCaptionSettings(settings)
      }
    )
  }

  private var secondaryColorBinding: Binding<Color> {
    Binding(
      get: {
        let c = state.captions.settings.secondaryTextColor
        return Color(.sRGB, red: c.red, green: c.green, blue: c.blue, opacity: c.alpha)
      },
      set: { color in
        guard let ns = NSColor(color).usingColorSpace(.sRGB) else { return }
        var settings = state.captions.settings
        settings.stylePreset = .custom
        settings.secondaryTextColor = VideoEditorRGBAColor(
          red: ns.redComponent, green: ns.greenComponent, blue: ns.blueComponent, alpha: 1
        )
        state.setCaptionSettings(settings)
      }
    )
  }

  private func binding<Value>(_ keyPath: WritableKeyPath<VideoEditorCaptionSettings, Value>) -> Binding<Value> {
    Binding(
      get: { state.captions.settings[keyPath: keyPath] },
      set: { newValue in
        var settings = state.captions.settings
        settings[keyPath: keyPath] = newValue
        state.setCaptionSettings(settings, recordUndo: dragStart == nil)
      }
    )
  }

  private func customizableBinding<Value>(
    _ keyPath: WritableKeyPath<VideoEditorCaptionSettings, Value>
  ) -> Binding<Value> {
    Binding(
      get: { state.captions.settings[keyPath: keyPath] },
      set: { newValue in
        var settings = state.captions.settings
        settings.stylePreset = .custom
        settings[keyPath: keyPath] = newValue
        state.setCaptionSettings(settings, recordUndo: dragStart == nil)
      }
    )
  }

  private func toggle(_ title: String, _ keyPath: WritableKeyPath<VideoEditorCaptionSettings, Bool>) -> some View {
    Toggle(title, isOn: binding(keyPath))
      .font(Typography.labelSmall)
      .toggleStyle(.switch)
      .controlSize(.small)
  }

  private func customizableToggle(
    _ title: String,
    _ keyPath: WritableKeyPath<VideoEditorCaptionSettings, Bool>
  ) -> some View {
    Toggle(title, isOn: customizableBinding(keyPath))
      .font(Typography.labelSmall)
      .toggleStyle(.switch)
      .controlSize(.small)
  }

  private func slider(
    _ title: String,
    _ keyPath: WritableKeyPath<VideoEditorCaptionSettings, CGFloat>,
    range: ClosedRange<CGFloat>,
    valueText: String? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        label(title)
        Spacer()
        if let valueText {
          Text(valueText)
            .font(Typography.labelSmall.monospacedDigit())
            .foregroundColor(SidebarColors.labelSecondary)
        }
      }
      Slider(value: binding(keyPath), in: range) { editing in
        handleSliderEditing(editing)
      }
      .controlSize(.small)
    }
  }

  private func customizableSlider(
    _ title: String,
    _ keyPath: WritableKeyPath<VideoEditorCaptionSettings, CGFloat>,
    range: ClosedRange<CGFloat>,
    valueText: String? = nil
  ) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        label(title)
        Spacer()
        if let valueText {
          Text(valueText)
            .font(Typography.labelSmall.monospacedDigit())
            .foregroundColor(SidebarColors.labelSecondary)
        }
      }
      Slider(value: customizableBinding(keyPath), in: range) { editing in
        handleSliderEditing(editing)
      }
      .controlSize(.small)
    }
  }

  private func handleSliderEditing(_ editing: Bool) {
    if editing {
      dragStart = state.captions
    } else if let start = dragStart {
      dragStart = nil
      state.commitCaptions(from: start)
    }
  }

  private func label(_ text: String) -> some View {
    Text(text)
      .font(Typography.labelSmall)
      .foregroundColor(SidebarColors.labelSecondary)
  }

  private func note(_ text: String) -> some View {
    label(text).fixedSize(horizontal: false, vertical: true)
  }

  private func languageName(_ locale: Locale) -> String {
    Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
  }
}

// MARK: - SubCast Visual Preset Chip

private struct SubCastStylePresetChip: View {
  let preset: CaptionStylePreset
  let isSelected: Bool
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      VStack(spacing: 5) {
        swatchPreview
          .frame(maxWidth: .infinity)
          .frame(height: 30)
          .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .fill(
                LinearGradient(
                  colors: [
                    Color(.sRGB, red: 0.16, green: 0.18, blue: 0.24, opacity: 1),
                    Color(.sRGB, red: 0.09, green: 0.10, blue: 0.14, opacity: 1),
                  ],
                  startPoint: .topLeading,
                  endPoint: .bottomTrailing
                )
              )
          )

        Text(preset.title)
          .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
          .foregroundColor(isSelected ? .primary : SidebarColors.labelSecondary)
          .lineLimit(1)
      }
      .padding(5)
      .background(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 8, style: .continuous)
          .strokeBorder(
            isSelected ? Color.accentColor : Color.primary.opacity(0.10),
            lineWidth: isSelected ? 1.5 : 1
          )
      )
    }
    .buttonStyle(.plain)
  }

  @ViewBuilder
  private var swatchPreview: some View {
    switch preset {
    case .cinema:
      VStack(spacing: 0) {
        Text("字幕 Aa")
          .font(.system(size: 10.5, weight: .bold))
          .foregroundColor(.white)
          .shadow(color: .black.opacity(0.95), radius: 1, x: 0, y: 0.8)
        Text("SubCast")
          .font(.system(size: 7.5, weight: .medium))
          .foregroundColor(Color(.sRGB, red: 0.925, green: 0.925, blue: 0.937, opacity: 1))
          .shadow(color: .black.opacity(0.95), radius: 1, x: 0, y: 0.6)
      }
    case .amber:
      VStack(spacing: 0) {
        Text("字幕 Aa")
          .font(.system(size: 10.5, weight: .bold))
          .foregroundColor(Color(.sRGB, red: 1.0, green: 0.847, blue: 0.302, opacity: 1))
          .shadow(color: .black.opacity(0.95), radius: 1, x: 0, y: 0.8)
        Text("SubCast")
          .font(.system(size: 7.5, weight: .medium))
          .foregroundColor(.white)
          .shadow(color: .black.opacity(0.95), radius: 1, x: 0, y: 0.6)
      }
    case .pill:
      VStack(spacing: 0) {
        Text("字幕 Aa")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundColor(.white)
        Text("SubCast")
          .font(.system(size: 7, weight: .medium))
          .foregroundColor(Color(.sRGB, red: 0.925, green: 0.925, blue: 0.937, opacity: 1))
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(Color(.sRGB, red: 14 / 255.0, green: 14 / 255.0, blue: 18 / 255.0, opacity: 0.82))
      )
    case .paper:
      VStack(spacing: 0) {
        Text("字幕 Aa")
          .font(.system(size: 9.5, weight: .bold))
          .foregroundColor(Color(.sRGB, red: 0x14 / 255.0, green: 0x14 / 255.0, blue: 0x16 / 255.0, opacity: 1))
        Text("SubCast")
          .font(.system(size: 7, weight: .medium))
          .foregroundColor(Color(.sRGB, red: 0x52 / 255.0, green: 0x52 / 255.0, blue: 0x5B / 255.0, opacity: 1))
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 2)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(Color.white.opacity(0.95))
      )
    case .custom:
      EmptyView()
    }
  }
}

// MARK: - Font Family Selector Menu

private struct CaptionFontMenuButton: View {
  let selectedPostScriptName: String
  let onSelect: (String) -> Void

  private var canonicalSelection: String {
    CaptionFontCatalog.sanitizedPostScriptName(selectedPostScriptName)
  }

  private var selectedTitle: String {
    CaptionFontCatalog.displayName(forStoredName: canonicalSelection)
  }

  private var previewFont: Font {
    AnnotateTextFont.registerBundledFonts()
    guard canonicalSelection != AnnotateTextFont.systemFontName,
          NSFont(name: canonicalSelection, size: 12) != nil else {
      return .system(size: 12, weight: .medium)
    }
    return .custom(canonicalSelection, size: 12)
  }

  @ViewBuilder
  private func menuItem(_ title: String, postScriptName: String) -> some View {
    Button {
      onSelect(postScriptName)
    } label: {
      if postScriptName == canonicalSelection {
        Label(title, systemImage: "checkmark")
      } else {
        Text(title)
      }
    }
  }

  var body: some View {
    Menu {
      ForEach(CaptionFontCatalog.priorityOptions) { option in
        menuItem(option.displayName(), postScriptName: option.postScriptName)
      }
      Divider()
      Menu(L10n.VideoEditor.captionFontMoreSystem) {
        ForEach(CaptionFontCatalog.installedSystemFamilies()) { family in
          menuItem(family.displayName, postScriptName: family.postScriptName)
        }
      }
    } label: {
      HStack(spacing: 6) {
        Text(selectedTitle)
          .font(previewFont)
          .lineLimit(1)
        Spacer(minLength: 4)
        Image(systemName: "chevron.up.chevron.down")
          .font(.system(size: 9, weight: .semibold))
          .foregroundColor(SidebarColors.labelSecondary)
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(Color.primary.opacity(0.05))
      )
      .overlay(
        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
      )
    }
    .menuStyle(.borderlessButton)
    .menuIndicator(.hidden)
  }
}
