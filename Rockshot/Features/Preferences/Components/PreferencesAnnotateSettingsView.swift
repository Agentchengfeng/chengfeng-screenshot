//
//  PreferencesAnnotateSettingsView.swift
//  Rockshot
//
//  Annotate preferences tab for editor behavior settings.
//

import SwiftUI

struct AnnotateSettingsView: View {
  @AppStorage(PreferencesKeys.annotateClipboardImageOpenBehavior)
  private var annotateClipboardImageOpenBehavior = AnnotateClipboardImageBehavior.ask.rawValue
  @AppStorage(PreferencesKeys.annotateDefaultTool)
  private var annotateDefaultTool = AnnotationToolType.rectangle.rawValue
  @AppStorage(PreferencesKeys.annotateRememberLastTool)
  private var annotateRememberLastTool = true
  @AppStorage(PreferencesKeys.annotateCloseAfterDrag) private var annotateCloseAfterDrag = true
  @AppStorage(PreferencesKeys.annotateBringForwardAfterDrag)
  private var annotateBringForwardAfterDrag = false
  @AppStorage(PreferencesKeys.annotateQuickPropertiesSyncEnabled)
  private var annotateQuickPropertiesSyncEnabled = true
  @AppStorage(PreferencesKeys.annotateCombineSaveAsEdit)
  private var annotateCombineSaveAsEdit = true
  @AppStorage(PreferencesKeys.annotateCropSnapToEdgesEnabled)
  private var annotateCropSnapToEdgesEnabled = true
  @AppStorage(PreferencesKeys.annotateAutoExpandCanvasEnabled)
  private var annotateAutoExpandCanvasEnabled = true
  @AppStorage(PreferencesKeys.annotateHighlighterTextSnappingEnabled)
  private var annotateHighlighterTextSnappingEnabled = true
  @AppStorage(PreferencesKeys.annotateShowsAIDock) private var annotateShowsAIDock = false
  @AppStorage(PreferencesKeys.annotateShowsModeSwitcher) private var annotateShowsModeSwitcher = false
  @AppStorage(PreferencesKeys.annotateShowsSidebarOnOpen) private var annotateShowsSidebarOnOpen = true

  var body: some View {
    PrefForm {
      PrefSection(L10n.PreferencesAnnotate.toolsSection) {
        SettingRow(
          title: L10n.PreferencesAnnotate.rememberLastToolTitle,
          description: L10n.PreferencesAnnotate.rememberLastToolDescription
        ) {
          Toggle("", isOn: $annotateRememberLastTool)
            .labelsHidden()
        }

        SettingRow(
          title: L10n.PreferencesAnnotate.defaultToolTitle,
          description: L10n.PreferencesAnnotate.defaultToolDescription
        ) {
          Picker("", selection: $annotateDefaultTool) {
            ForEach(AnnotationToolType.inlineAnnotateTools) { tool in
              Label { Text(tool.displayName) } icon: { Image.glyph(tool.icon) }.tag(tool.rawValue)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .fixedSize()
          .frame(width: 180, alignment: .trailing)
        }

        SettingRow(
          title: L10n.PreferencesAnnotate.quickPropertiesSyncTitle,
          description: L10n.PreferencesAnnotate.quickPropertiesSyncDescription
        ) {
          Toggle("", isOn: $annotateQuickPropertiesSyncEnabled)
            .labelsHidden()
        }
      }

      PrefSection(L10n.PreferencesAnnotate.drawingSection) {
        SettingRow(
          title: L10n.AnnotateUI.autoExpandCanvas,
          description: L10n.AnnotateUI.autoExpandCanvasDescription
        ) {
          Toggle("", isOn: $annotateAutoExpandCanvasEnabled)
            .labelsHidden()
        }

        SettingRow(
          title: L10n.AnnotateUI.cropSnapToEdges,
          description: L10n.AnnotateUI.cropSnapToEdgesDescription
        ) {
          Toggle("", isOn: $annotateCropSnapToEdgesEnabled)
            .labelsHidden()
        }

        SettingRow(
          title: L10n.AnnotateUI.highlighterTextSnapping,
          description: L10n.AnnotateUI.highlighterTextSnappingDescription
        ) {
          Toggle("", isOn: $annotateHighlighterTextSnappingEnabled)
            .labelsHidden()
        }
      }

      PrefSection(L10n.PreferencesAnnotate.openSaveSection) {
        SettingRow(
          title: L10n.PreferencesAnnotate.clipboardTitle,
          description: L10n.PreferencesAnnotate.clipboardDescription
        ) {
          Picker("", selection: $annotateClipboardImageOpenBehavior) {
            ForEach(AnnotateClipboardImageBehavior.allCases) { behavior in
              Text(behavior.displayName).tag(behavior.rawValue)
            }
          }
          .labelsHidden()
          .pickerStyle(.menu)
          .fixedSize()
          .frame(width: 180, alignment: .trailing)
        }

        SettingRow(
          title: L10n.PreferencesAnnotate.combineSaveAsEditTitle,
          description: L10n.PreferencesAnnotate.combineSaveAsEditDescription
        ) {
          Toggle("", isOn: $annotateCombineSaveAsEdit)
            .labelsHidden()
        }
      }

      PrefAdvancedDisclosure(title: L10n.PreferencesAnnotate.moreAnnotateOptions) {
        PrefSection(L10n.PreferencesAnnotate.interfaceSection) {
          SettingRow(
            title: L10n.PreferencesAnnotate.showSidebarOnOpenTitle,
            description: L10n.PreferencesAnnotate.showSidebarOnOpenDescription
          ) {
            Toggle("", isOn: $annotateShowsSidebarOnOpen)
              .labelsHidden()
          }

          SettingRow(
            title: L10n.PreferencesAnnotate.showAIDockTitle,
            description: L10n.PreferencesAnnotate.showAIDockDescription
          ) {
            Toggle("", isOn: $annotateShowsAIDock)
              .labelsHidden()
          }

          SettingRow(
            title: L10n.PreferencesAnnotate.showModeSwitcherTitle,
            description: L10n.PreferencesAnnotate.showModeSwitcherDescription
          ) {
            Toggle("", isOn: $annotateShowsModeSwitcher)
              .labelsHidden()
          }
        }

        PrefSection(L10n.PreferencesAnnotate.dragSection) {
          SettingRow(
            title: L10n.PreferencesAnnotate.closeAfterDragTitle,
            description: L10n.PreferencesAnnotate.closeAfterDragDescription
          ) {
            Toggle("", isOn: $annotateCloseAfterDrag)
              .labelsHidden()
          }

          SettingRow(
            title: L10n.PreferencesAnnotate.bringForwardAfterDragTitle,
            description: L10n.PreferencesAnnotate.bringForwardAfterDragDescription
          ) {
            Toggle("", isOn: $annotateBringForwardAfterDrag)
              .labelsHidden()
          }
          .disabled(annotateCloseAfterDrag)
        }
      }
    }
  }
}

#Preview {
  AnnotateSettingsView()
    .frame(width: 600, height: 550)
}
