//
//  PreferencesAIModelHubSections.swift
//  Rockshot
//
/**
 * [INPUT]: depends on LocalASRModelManager, CloudASRConfigurationStore, AIProviderPresetCatalog, CustomOCRModelStore, AnnotateAgentCLIDetector, TranslationEngineSelection, AgentProviderSelection, and PreferencesKeys
 * [OUTPUT]: provides AITaskRoutingMatrixSection, AISpeechModelsSection, and AIProviderPresetSheet
 * [POS]: Subcast/Capwise-inspired unified AI model routing, local Qwen3-ASR / Whisper discovery & download, cloud ASR configuration, and mainstream LLM preset gallery inside Features/Preferences/Components
 * [PROTOCOL]: Update this header on change, then check CLAUDE.md
 */

import AppKit
import SwiftUI

// ============================================================
// MARK: - Feature-by-Feature Model Routing Matrix
// ============================================================

struct AITaskRoutingMatrixSection: View {
  @AppStorage(PreferencesKeys.aiGlobalDefaultProvider)
  private var globalProvider = AgentProviderSelection.automatic.persistedValue
  @AppStorage(PreferencesKeys.annotateAgentProvider)
  private var assistantProvider = AgentProviderSelection.automatic.persistedValue
  @AppStorage(PreferencesKeys.videoEditorCaptionRecognizer)
  private var captionRecognizer = CaptionRecognizerSelection.automatic.persistedValue
  @AppStorage(PreferencesKeys.translateSelectedEngine)
  private var translateEngine = TranslationEngineSelection.builtIn.persistedValue
  @AppStorage(PreferencesKeys.ocrSelectedModel)
  private var ocrModel = OCRModelSelection.builtIn.persistedValue

  @ObservedObject private var endpointStore = CustomOCRModelStore.shared
  @ObservedObject private var localASR = LocalASRModelManager.shared
  @ObservedObject private var cloudASR = CloudASRConfigurationStore.shared

  var body: some View {
    PrefSection {
      SettingRow(
        title: L10n.AnnotateAI.hubGlobalDefaultTitle,
        description: L10n.AnnotateAI.hubGlobalDefaultDescription
      ) {
        Picker("", selection: $globalProvider) {
          Text(L10n.AnnotateAI.automatic).tag(AgentProviderSelection.automatic.persistedValue)
          Text(verbatim: "Apple Intelligence").tag(AgentProviderSelection.appleIntelligence.persistedValue)
          if !endpointStore.models.isEmpty {
            Divider()
            ForEach(endpointStore.models) { model in
              Text(verbatim: model.name).tag(AgentProviderSelection.endpoint(model.id).persistedValue)
            }
          }
          Divider()
          ForEach(AnnotateAgentCLIKind.allCases) { kind in
            Text(verbatim: kind.displayName).tag(AgentProviderSelection.cli(kind).persistedValue)
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(maxWidth: 230)
      }

      SettingRow(title: L10n.AnnotateAI.hubTaskAssistantTitle, description: nil) {
        Picker("", selection: $assistantProvider) {
          Text(L10n.AnnotateAI.hubFollowGlobalDefault).tag(AgentProviderSelection.followGlobalDefault.persistedValue)
          Text(L10n.AnnotateAI.automatic).tag(AgentProviderSelection.automatic.persistedValue)
          Text(verbatim: "Apple Intelligence").tag(AgentProviderSelection.appleIntelligence.persistedValue)
          if !endpointStore.models.isEmpty {
            Divider()
            ForEach(endpointStore.models) { model in
              Text(verbatim: model.name).tag(AgentProviderSelection.endpoint(model.id).persistedValue)
            }
          }
          Divider()
          ForEach(AnnotateAgentCLIKind.allCases) { kind in
            Text(verbatim: kind.displayName).tag(AgentProviderSelection.cli(kind).persistedValue)
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(maxWidth: 230)
      }

      SettingRow(title: L10n.AnnotateAI.hubTaskCaptionsTitle, description: nil) {
        CaptionRecognizerMenuPicker(
          selection: $captionRecognizer,
          localModels: localASR.models,
          cloudStore: cloudASR,
          endpoints: endpointStore.models
        )
        .frame(maxWidth: 230)
      }

      SettingRow(title: L10n.AnnotateAI.hubTaskTranslateTitle, description: nil) {
        Picker("", selection: $translateEngine) {
          Text(L10n.AnnotateAI.hubFollowGlobalDefault).tag(TranslationEngineSelection.followGlobalDefault.persistedValue)
          Text(L10n.Translate.settingsAppleTileTitle).tag(TranslationEngineSelection.builtIn.persistedValue)
          Text(L10n.Translate.settingsFreeGoogleTitle).tag(TranslationEngineSelection.freeGoogle.persistedValue)
          Text(L10n.Translate.settingsFreeBilibiliTitle).tag(TranslationEngineSelection.freeBilibili.persistedValue)
          if !endpointStore.models.isEmpty {
            Divider()
            ForEach(endpointStore.models) { model in
              Text(verbatim: model.name).tag(TranslationEngineSelection.custom(model.id).persistedValue)
            }
          }
          Divider()
          ForEach(AnnotateAgentCLIKind.allCases) { kind in
            Text(verbatim: kind.displayName).tag(TranslationEngineSelection.agentCLI(kind).persistedValue)
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(maxWidth: 230)
      }

      SettingRow(title: L10n.AnnotateAI.hubTaskOCRTitle, description: nil) {
        Picker("", selection: $ocrModel) {
          Text(L10n.PreferencesCapture.ocrModelBuiltinTitle).tag(OCRModelSelection.builtIn.persistedValue)
          if !endpointStore.models.isEmpty {
            Divider()
            ForEach(endpointStore.models) { model in
              Text(verbatim: model.name).tag(OCRModelSelection.custom(model.id).persistedValue)
            }
          }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .frame(maxWidth: 230)
      }
    } header: {
      Text(L10n.AnnotateAI.hubRoutingSection)
    } footer: {
      AISettingsFooter(text: L10n.AnnotateAI.hubRoutingFooter)
    }
  }
}

struct CaptionRecognizerMenuPicker: View {
  @Binding var selection: String
  let localModels: [LocalASRModelStatus]
  @ObservedObject var cloudStore: CloudASRConfigurationStore
  let endpoints: [CustomOCRModel]

  var body: some View {
    Picker("", selection: $selection) {
      Text(L10n.VideoEditor.captionRecognizerAuto)
        .tag(CaptionRecognizerSelection.automatic.persistedValue)
      Text(verbatim: "Apple Speech (On-Device)")
        .tag(CaptionRecognizerSelection.appleSpeech.persistedValue)

      let speechModels = localModels.filter { $0.engine != .aligner }
      if !speechModels.isEmpty {
        Divider()
        ForEach(speechModels) { item in
          let suffix = item.isInstalled ? "" : " (Download in Settings)"
          Text(verbatim: "\(item.name)\(suffix)")
            .tag(CaptionRecognizerSelection.localModel(item.id).persistedValue)
        }
      }

      Divider()
      ForEach(CloudASRProviderPreset.presets) { preset in
        let ready = cloudStore.isReady(preset)
        let suffix = ready ? "" : " (Needs Key)"
        Text(verbatim: "\(preset.name)\(suffix)")
          .tag(CaptionRecognizerSelection.cloudProvider(preset.id).persistedValue)
      }

      if !endpoints.isEmpty {
        Divider()
        ForEach(endpoints) { endpoint in
          Text(verbatim: endpoint.name)
            .tag(CaptionRecognizerSelection.customEndpoint(endpoint.id).persistedValue)
        }
      }
    }
    .labelsHidden()
    .pickerStyle(.menu)
  }
}

// ============================================================
// MARK: - Local Qwen3-ASR / Whisper & Cloud ASR Hub
// ============================================================

struct AISpeechModelsSection: View {
  @AppStorage(PreferencesKeys.videoEditorCaptionRecognizer)
  private var captionRecognizer = CaptionRecognizerSelection.automatic.persistedValue
  @AppStorage(PreferencesKeys.asrAlignWordsEnabled)
  private var alignWordsEnabled = true
  @AppStorage(PreferencesKeys.asrMirrorFirstEnabled)
  private var mirrorFirstEnabled = true

  @ObservedObject private var localASR = LocalASRModelManager.shared
  @ObservedObject private var cloudASR = CloudASRConfigurationStore.shared

  var body: some View {
    PrefSection {
      ForEach(localASR.models) { model in
        LocalASRModelRow(
          model: model,
          download: localASR.downloads[model.id],
          errorMessage: localASR.errors[model.id],
          isActiveRecognizer: isModelActive(model),
          onSelect: {
            captionRecognizer = CaptionRecognizerSelection.localModel(model.id).persistedValue
          },
          onDownload: { localASR.startDownload(modelID: model.id) },
          onCancel: { localASR.cancelDownload(modelID: model.id) },
          onRemove: { localASR.removeModel(id: model.id) }
        )
      }

      SettingRow(
        title: L10n.AnnotateAI.hubWordAlignerTitle,
        description: L10n.AnnotateAI.hubWordAlignerDescription
      ) {
        Toggle("", isOn: $alignWordsEnabled)
          .labelsHidden()
          .toggleStyle(.switch)
          .controlSize(.small)
      }

      SettingRow(
        title: L10n.AnnotateAI.hubMirrorFirstTitle,
        description: L10n.AnnotateAI.hubMirrorFirstDescription
      ) {
        Toggle("", isOn: $mirrorFirstEnabled)
          .labelsHidden()
          .toggleStyle(.switch)
          .controlSize(.small)
      }

      Divider()
        .padding(.vertical, 4)

      Text(L10n.AnnotateAI.hubCloudASRSubheader)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.top, 2)

      ForEach(CloudASRProviderPreset.presets) { preset in
        CloudASRProviderRow(
          preset: preset,
          store: cloudASR,
          isActive: captionRecognizer == CaptionRecognizerSelection.cloudProvider(preset.id).persistedValue,
          onSelect: {
            captionRecognizer = CaptionRecognizerSelection.cloudProvider(preset.id).persistedValue
          }
        )
      }
    } header: {
      AISettingsSectionHeader(title: L10n.AnnotateAI.hubSpeechSection) {
        if localASR.isScanning {
          ProgressView().controlSize(.small)
        }
        Button(L10n.AnnotateAI.hubRescanModels) {
          localASR.rescan(force: true)
        }
        .buttonStyle(.borderless)
        .font(.caption)
        .disabled(localASR.isScanning)
      }
    } footer: {
      AISettingsFooter(text: L10n.AnnotateAI.hubSpeechFooter)
    }
    .task {
      localASR.refreshIfNeeded()
    }
  }

  private func isModelActive(_ model: LocalASRModelStatus) -> Bool {
    guard model.engine != .aligner else { return false }
    let sel = CaptionRecognizerSelection(persistedValue: captionRecognizer)
    switch sel {
    case .automatic:
      return model.id == "qwen3-asr" && model.isInstalled
    case .localModel(let id):
      return id == model.id
    default:
      return false
    }
  }
}

private struct LocalASRModelRow: View {
  let model: LocalASRModelStatus
  let download: LocalASRDownloadState?
  let errorMessage: String?
  let isActiveRecognizer: Bool
  let onSelect: () -> Void
  let onDownload: () -> Void
  let onCancel: () -> Void
  let onRemove: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .center, spacing: 10) {
        Image(systemName: model.engine == .aligner ? "waveform.badge.magnifyingglass" : "waveform")
          .foregroundStyle(model.isInstalled ? Color.accentColor : Color.secondary)
          .frame(width: 20)

        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(verbatim: model.name)
              .fontWeight(.medium)
            Text(verbatim: "\(model.sizeMB) MB")
              .font(.system(size: 10, weight: .medium))
              .foregroundStyle(.secondary)
              .padding(.horizontal, 6)
              .frame(height: 17)
              .background(Capsule(style: .continuous).fill(Color.secondary.opacity(0.12)))

            if let source = model.linkedFromApp {
              Text(L10n.AnnotateAI.hubReusedFrom(source))
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.green)
                .padding(.horizontal, 6)
                .frame(height: 17)
                .background(Capsule(style: .continuous).fill(Color.green.opacity(0.12)))
            }

            if isActiveRecognizer {
              Text(L10n.AnnotateAI.hubActiveBadge)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .frame(height: 17)
                .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
            }
          }

          if !model.note.isEmpty {
            Text(verbatim: model.note)
              .font(.caption)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }

          if let errorMessage {
            Text(verbatim: errorMessage)
              .font(.caption)
              .foregroundStyle(.red)
          }
        }

        Spacer(minLength: 8)

        if let download {
          HStack(spacing: 8) {
            ProgressView(value: download.fraction)
              .frame(width: 80)
            Text(verbatim: "\(Int((download.fraction * 100).rounded()))%")
              .font(.caption.monospacedDigit())
              .foregroundStyle(.secondary)
            Button(L10n.AnnotateAI.hubCancelButton, action: onCancel)
              .controlSize(.small)
          }
        } else if model.isInstalled {
          HStack(spacing: 6) {
            if model.engine != .aligner && !isActiveRecognizer {
              Button(L10n.AnnotateAI.hubUseForCaptions, action: onSelect)
                .controlSize(.small)
            }
            Button(L10n.AnnotateAI.hubRemoveButton, action: onRemove)
              .controlSize(.small)
          }
        } else {
          Button(L10n.AnnotateAI.hubDownloadButton, action: onDownload)
            .controlSize(.small)
        }
      }
    }
    .padding(.vertical, 2)
  }
}

private struct CloudASRProviderRow: View {
  let preset: CloudASRProviderPreset
  @ObservedObject var store: CloudASRConfigurationStore
  let isActive: Bool
  let onSelect: () -> Void

  @State private var isExpanded = false
  @State private var baseURL = ""
  @State private var selectedModel = ""
  @State private var apiKey = ""
  @State private var isTesting = false
  @State private var testFeedback: (text: String, isError: Bool)?

  var body: some View {
    let config = store.effectiveConfig(for: preset)
    let ready = store.isReady(preset)

    DisclosureGroup(isExpanded: $isExpanded) {
      VStack(alignment: .leading, spacing: 8) {
        HStack(spacing: 8) {
          Text(verbatim: "Model")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: 64, alignment: .leading)
          Picker("", selection: $selectedModel) {
            ForEach(preset.models, id: \.self) { m in
              Text(verbatim: m).tag(m)
            }
            if !selectedModel.isEmpty && !preset.models.contains(selectedModel) {
              Text(verbatim: selectedModel).tag(selectedModel)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          TextField("Model ID", text: $selectedModel)
            .textFieldStyle(.roundedBorder)
        }

        HStack(spacing: 8) {
          Text(verbatim: "Base URL")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(width: 64, alignment: .leading)
          TextField(preset.defaultBaseURL, text: $baseURL)
            .textFieldStyle(.roundedBorder)
        }

        if preset.requiresKey {
          HStack(spacing: 8) {
            Text(verbatim: "API Key")
              .font(.caption)
              .foregroundStyle(.secondary)
              .frame(width: 64, alignment: .leading)
            SecureField(L10n.AnnotateAI.hubAPIKeyPlaceholder, text: $apiKey)
              .textFieldStyle(.roundedBorder)
            if let keyURL = preset.apiKeyURL, let url = URL(string: keyURL) {
              Link("Get Key", destination: url)
                .font(.caption)
            }
          }
        }

        HStack(spacing: 8) {
          if let testFeedback {
            Text(verbatim: testFeedback.text)
              .font(.caption)
              .foregroundStyle(testFeedback.isError ? Color.red : Color.green)
          }
          Spacer()
          Button(isTesting ? L10n.AnnotateAI.settingsTesting : L10n.AnnotateAI.settingsTest) {
            saveConfig()
            runTest()
          }
          .controlSize(.small)
          .disabled(isTesting)

          Button(L10n.AnnotateAI.hubSaveKeyButton) {
            saveConfig()
          }
          .controlSize(.small)

          if ready && !isActive {
            Button(L10n.AnnotateAI.hubUseForCaptions, action: onSelect)
              .controlSize(.small)
          }
        }
      }
      .padding(.top, 6)
      .onAppear {
        baseURL = config.baseURL
        selectedModel = config.model
        apiKey = store.readAPIKey(for: preset.id)
      }
    } label: {
      HStack(spacing: 10) {
        Image(systemName: preset.requiresKey ? "cloud" : "server.rack")
          .foregroundStyle(.secondary)
          .frame(width: 20)
        VStack(alignment: .leading, spacing: 2) {
          HStack(spacing: 6) {
            Text(verbatim: preset.name)
              .fontWeight(.medium)
            if isActive {
              Text(L10n.AnnotateAI.hubActiveBadge)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .frame(height: 17)
                .background(Capsule(style: .continuous).fill(Color.accentColor.opacity(0.14)))
            }
          }
          Text(verbatim: preset.note)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        Spacer(minLength: 8)
        AISettingsStatusDot(isOn: ready)
      }
      .contentShape(Rectangle())
      .onTapGesture { withAnimation(.easeOut(duration: 0.15)) { isExpanded.toggle() } }
    }
  }

  private func saveConfig() {
    try? store.update(providerID: preset.id, baseURL: baseURL, model: selectedModel, apiKey: apiKey)
  }

  private func runTest() {
    isTesting = true
    testFeedback = nil
    let endpoint = CloudASRResolvedEndpoint(
      preset: preset,
      baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? preset.defaultBaseURL : baseURL,
      model: selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? preset.defaultModel : selectedModel,
      apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    )
    Task {
      do {
        let ms = try await CloudASREngine.testConnection(endpoint: endpoint)
        testFeedback = ("OK · \(ms) ms", false)
      } catch {
        testFeedback = (error.localizedDescription, true)
      }
      isTesting = false
    }
  }
}

// ============================================================
// MARK: - Mainstream Provider Preset Sheet
// ============================================================

struct AIProviderPresetSheet: View {
  @Environment(\.dismiss) private var dismiss
  @ObservedObject private var endpointStore = CustomOCRModelStore.shared

  @State private var selectedPreset: AIProviderPreset = AIProviderPresetCatalog.presets[0]
  @State private var displayName: String = AIProviderPresetCatalog.presets[0].name
  @State private var baseURL: String = AIProviderPresetCatalog.presets[0].baseURL
  @State private var modelID: String = AIProviderPresetCatalog.presets[0].defaultModel
  @State private var apiKey: String = ""
  @State private var fetchedModels: [String] = []
  @State private var isFetchingModels = false
  @State private var statusMessage: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Image(systemName: "cpu")
          .foregroundStyle(Color.accentColor)
        Text(L10n.AnnotateAI.hubPresetsButton)
          .font(.headline)
        Spacer()
      }

      HStack(alignment: .top, spacing: 16) {
        ScrollView {
          VStack(alignment: .leading, spacing: 10) {
            ForEach(AIProviderPresetGroup.allCases) { group in
              Text(verbatim: group.rawValue)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 4)

              ForEach(AIProviderPresetCatalog.presets.filter { $0.group == group }) { preset in
                Button {
                  selectPreset(preset)
                } label: {
                  HStack {
                    Text(verbatim: preset.name)
                      .font(.system(size: 12, weight: selectedPreset.id == preset.id ? .semibold : .regular))
                      .lineLimit(1)
                    Spacer()
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 5)
                  .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                      .fill(selectedPreset.id == preset.id ? Color.accentColor.opacity(0.16) : Color.clear)
                  )
                }
                .buttonStyle(.plain)
              }
            }
          }
          .padding(4)
        }
        .frame(width: 205)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))

        VStack(alignment: .leading, spacing: 10) {
          Text(verbatim: selectedPreset.note)
            .font(.caption)
            .foregroundStyle(.secondary)

          LabeledContent("Name") {
            TextField("", text: $displayName)
              .textFieldStyle(.roundedBorder)
          }

          LabeledContent("Base URL") {
            TextField("", text: $baseURL)
              .textFieldStyle(.roundedBorder)
          }

          LabeledContent("Model") {
            VStack(alignment: .leading, spacing: 6) {
              HStack(spacing: 6) {
                Picker("", selection: $modelID) {
                  ForEach(availableModelChoices, id: \.self) { m in
                    Text(verbatim: m).tag(m)
                  }
                }
                .labelsHidden()
                .pickerStyle(.menu)

                Button(isFetchingModels ? "…" : L10n.AnnotateAI.hubFetchModelsButton) {
                  fetchRemoteModels()
                }
                .controlSize(.small)
                .disabled(isFetchingModels)
              }
              TextField("Model ID", text: $modelID)
                .textFieldStyle(.roundedBorder)
            }
          }

          if selectedPreset.requiresKey {
            LabeledContent("API Key") {
              HStack(spacing: 6) {
                SecureField(L10n.AnnotateAI.hubAPIKeyPlaceholder, text: $apiKey)
                  .textFieldStyle(.roundedBorder)
                if let urlStr = selectedPreset.apiKeyURL, let url = URL(string: urlStr) {
                  Link("Get Key", destination: url)
                    .font(.caption)
                }
              }
            }
          }

          if let statusMessage {
            Text(verbatim: statusMessage)
              .font(.caption)
              .foregroundStyle(.secondary)
          }

          Spacer()

          HStack {
            Button(L10n.Common.cancel) { dismiss() }
            Spacer()
            Button("Add Endpoint") {
              _ = saveEndpoint(applyEverywhere: false)
              dismiss()
            }
            .disabled(modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            Button(L10n.AnnotateAI.hubApplyEverywhereButton) {
              _ = saveEndpoint(applyEverywhere: true)
              dismiss()
            }
            .buttonStyle(.borderedProminent)
            .disabled(modelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }
    }
    .padding(18)
    .frame(width: 640, height: 420)
  }

  private var availableModelChoices: [String] {
    var seen = Set<String>()
    let merged = fetchedModels + selectedPreset.recommendedModels + [modelID]
    return merged.filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  private func selectPreset(_ preset: AIProviderPreset) {
    selectedPreset = preset
    displayName = preset.name
    baseURL = preset.baseURL
    modelID = preset.defaultModel
    fetchedModels = []
    statusMessage = nil
  }

  private func fetchRemoteModels() {
    isFetchingModels = true
    statusMessage = nil
    let url = baseURL
    let key = apiKey
    Task {
      do {
        let list = try await AIProviderPresetCatalog.discoverModels(baseURL: url, apiKey: key)
        fetchedModels = list
        if let first = list.first, modelID.isEmpty { modelID = first }
        statusMessage = "Loaded \(list.count) models from server."
      } catch {
        statusMessage = error.localizedDescription
      }
      isFetchingModels = false
    }
  }

  private func saveEndpoint(applyEverywhere: Bool) -> CustomOCRModel {
    let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    let model = CustomOCRModel(
      name: displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? selectedPreset.name : displayName,
      baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
      modelIdentifier: modelID.trimmingCharacters(in: .whitespacesAndNewlines),
      hasAPIKey: !trimmedKey.isEmpty
    )
    endpointStore.add(model)
    if !trimmedKey.isEmpty {
      try? endpointStore.setAPIKey(trimmedKey, for: model.id)
    }
    let stored = endpointStore.model(for: model.id) ?? model
    if applyEverywhere {
      AIProviderPresetCatalog.applyModelAcrossTasks(
        model: stored,
        preset: selectedPreset,
        rawAPIKey: trimmedKey
      )
    }
    return stored
  }
}
