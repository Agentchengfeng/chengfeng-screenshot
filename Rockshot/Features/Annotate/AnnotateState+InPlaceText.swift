//
//  AnnotateState+InPlaceText.swift
//  Rockshot
//
/**
 * [INPUT]: 依赖 AnnotateState、Services/AnnotateInPlaceTextService.swift、AppToastManager 与 SwiftUI。
 * [OUTPUT]: 为 AnnotateState 提供「原位改字」动作（applyInPlaceTextCandidate、editImageTextInPlace、
 *           框选/点选拾取模式）及 AnnotateInPlaceTextSelectionOverlay 画布选区浮层。
 * [POS]: 连接原位改字核心算法与 Annotate 交互/撤销栈。一次 saveState() 同时写入 .embeddedImage 净版补丁与
 *        可编辑 .text 标注，保证 100% 无损且单步 ⌘Z 完整回退。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */

import AppKit
import SwiftUI

@MainActor
final class AnnotateInPlaceTextRuntime {
  var operationID: UUID?
  var task: Task<Void, Never>?
  var toast: AppToastHandle?
  var dragStart: CGPoint?
}

extension AnnotateState {
  var canEditImageTextInPlace: Bool {
    hasImage
      && editorMode == .annotate
      && !isCombineMode
      && !isCropInteractionActive
      && !isCutOutInteractionActive
      && !isInPlaceTextProcessing
  }

  /// Synchronously commits a synthesized In-Place Text Surgery candidate as ONE undo step
  /// (`.embeddedImage` clean-plate patch + editable `.text` annotation) and optionally opens
  /// inline text editing without pushing an extra undo entry.
  @discardableResult
  func applyInPlaceTextCandidate(
    _ candidate: AnnotateInPlaceTextCandidate,
    beginsInlineEditing: Bool = true
  ) -> UUID {
    if editingTextAnnotationId != nil {
      commitTextEditing()
    }

    saveState()

    let cleanPlateID = insertEmbeddedImageLayer(
      candidate.cleanPlateImage,
      sourceData: candidate.cleanPlatePNGData,
      bounds: candidate.patchBounds
    )
    // Ensure clean-plate asset cache is warmed for immediate frame-zero rendering.
    if let index = annotations.firstIndex(where: { $0.id == cleanPlateID }),
       case .embeddedImage(let assetID) = annotations[index].type {
      _ = embeddedCGImage(for: assetID)
    }

    var textProps = annotationCreationProperties(for: .text)
    textProps.strokeColor = Color(nsColor: candidate.foregroundColor.nsColor)
    textProps.fillColor = .clear
    textProps.textPresentation = .plain
    textProps.fontName = candidate.matchedFontName
    textProps.fontSize = candidate.matchedFontSize
    textProps.opacity = 1
    textProps.rotationDegrees = 0

    let textItem = AnnotationItem(
      type: .text(candidate.text),
      bounds: candidate.textAnnotationBounds,
      properties: textProps
    )
    annotations.append(textItem)
    useAutomaticTextWidth(for: textItem.id)
    selectedTool = .selection
    setSelectedAnnotationIds([textItem.id])
    hasUnsavedChanges = true

    if beginsInlineEditing {
      beginTextEditing(id: textItem.id, recordsUndo: false)
    }

    return textItem.id
  }

  /// Smart entry point for Toolbar / Menu / Shortcut (`⇧⌘E`):
  /// 1. If a region annotation (`.rectangle` / `.spotlight`) is currently selected, runs surgery inside its bounds
  ///    (removing the temporary guide rectangle in the same undo transaction if desired, or keeping annotations untouched).
  /// 2. Otherwise toggles interactive click-or-drag text pick mode on the canvas!
  func triggerInPlaceTextAction() {
    if isInPlaceTextSelecting {
      endInPlaceTextSelection()
      return
    }
    guard canEditImageTextInPlace else { return }

    if let selectedID = selectedAnnotationId,
       let selected = annotations.first(where: { $0.id == selectedID }) {
      switch selected.type {
      case .rectangle, .spotlight:
        editImageTextInPlace(in: selected.bounds.standardized, at: nil)
        return
      case .text:
        beginTextEditing(id: selected.id)
        return
      default:
        break
      }
    }

    beginInPlaceTextSelection()
  }

  /// Context-menu entry point: acts directly on the clicked canvas point (or selected region).
  func triggerInPlaceTextFromContextMenu() {
    guard canEditImageTextInPlace else { return }
    let point = lastContextMenuImagePoint
    lastContextMenuImagePoint = nil
    if let point, sourceImageBounds.contains(point) {
      editImageTextInPlace(in: nil, at: point)
    } else {
      triggerInPlaceTextAction()
    }
  }

  func beginInPlaceTextSelection() {
    guard canEditImageTextInPlace else { return }
    if isTranslateAreaSelecting {
      endTranslateAreaSelection()
    }
    if editingTextAnnotationId != nil {
      commitTextEditing()
    }
    setSelectedAnnotationIds([])
    inPlaceTextDraftRect = nil
    inPlaceTextRuntime.dragStart = nil
    isInPlaceTextSelecting = true
    _ = AppToastManager.shared.show(
      message: L10n.SuperAnnotate.editImageTextHint,
      style: .info,
      duration: 2.6,
      variant: .compact
    )
  }

  func endInPlaceTextSelection() {
    isInPlaceTextSelecting = false
    inPlaceTextDraftRect = nil
    inPlaceTextRuntime.dragStart = nil
  }

  @discardableResult
  func updateInPlaceTextDrag(from start: CGPoint?, to point: CGPoint) -> Bool {
    guard isInPlaceTextSelecting else { return false }
    if let start {
      inPlaceTextRuntime.dragStart = start
    }
    guard let origin = inPlaceTextRuntime.dragStart else { return true }
    inPlaceTextDraftRect = CGRect(
      x: min(origin.x, point.x),
      y: min(origin.y, point.y),
      width: abs(point.x - origin.x),
      height: abs(point.y - origin.y)
    ).intersection(sourceImageBounds)
    return true
  }

  @discardableResult
  func finishInPlaceTextDrag(at point: CGPoint) -> Bool {
    guard isInPlaceTextSelecting else { return false }
    updateInPlaceTextDrag(from: nil, to: point)
    let rect = inPlaceTextDraftRect ?? .null
    let start = inPlaceTextRuntime.dragStart ?? point
    endInPlaceTextSelection()

    if !rect.isNull, rect.width >= 8, rect.height >= 6 {
      editImageTextInPlace(in: rect, at: nil)
    } else if sourceImageBounds.contains(start) {
      editImageTextInPlace(in: nil, at: start)
    }
    return true
  }

  func cancelInPlaceTextSurgery() {
    endInPlaceTextSelection()
    inPlaceTextRuntime.operationID = nil
    inPlaceTextRuntime.task?.cancel()
    inPlaceTextRuntime.task = nil
    isInPlaceTextProcessing = false
    if let toast = inPlaceTextRuntime.toast {
      AppToastManager.shared.dismiss(toast)
      inPlaceTextRuntime.toast = nil
    }
  }

  /// Runs Apple Vision OCR asynchronously on `region` or `hitPoint`, synthesizes the seamless
  /// clean-plate patch, and places the matched editable `AnnotationItem` in one undo step.
  func editImageTextInPlace(in region: CGRect? = nil, at hitPoint: CGPoint? = nil) {
    guard canEditImageTextInPlace, let image = effectiveSourceImage else { return }
    if editingTextAnnotationId != nil {
      commitTextEditing()
    }

    let operationID = UUID()
    inPlaceTextRuntime.operationID = operationID
    isInPlaceTextProcessing = true
    inPlaceTextRuntime.toast = AppToastManager.shared.show(
      message: L10n.SuperAnnotate.editImageTextScanning,
      style: .info,
      duration: nil,
      variant: .compact,
      iconMode: .spinner
    )

    let preferredLanguage = AppLanguageManager.shared.activeOCRLanguageIdentifier
    inPlaceTextRuntime.task = Task { [weak self] in
      guard let self else { return }
      do {
        let candidate = try await AnnotateInPlaceTextService.performSurgery(
          in: image,
          targetRegion: region,
          hitPoint: hitPoint,
          preferredLanguageIdentifier: preferredLanguage
        )
        guard self.inPlaceTextRuntime.operationID == operationID, !Task.isCancelled else { return }

        self.finishInPlaceTextToast()
        self.inPlaceTextRuntime.operationID = nil
        self.inPlaceTextRuntime.task = nil
        self.isInPlaceTextProcessing = false
        guard self.effectiveSourceImage === image else { return }

        _ = self.applyInPlaceTextCandidate(candidate, beginsInlineEditing: true)
        _ = AppToastManager.shared.show(
          message: L10n.SuperAnnotate.editImageTextReady,
          style: .success,
          duration: 1.8,
          variant: .compact
        )
      } catch {
        guard self.inPlaceTextRuntime.operationID == operationID, !Task.isCancelled else { return }
        self.finishInPlaceTextToast()
        self.inPlaceTextRuntime.operationID = nil
        self.inPlaceTextRuntime.task = nil
        self.isInPlaceTextProcessing = false

        let message = (error as? LocalizedError)?.errorDescription ?? L10n.SuperAnnotate.editImageTextNoText
        _ = AppToastManager.shared.show(
          message: message,
          style: .warning,
          duration: 2.4,
          variant: .compact
        )
      }
    }
  }

  private func finishInPlaceTextToast() {
    if let toast = inPlaceTextRuntime.toast {
      AppToastManager.shared.dismiss(toast)
      inPlaceTextRuntime.toast = nil
    }
  }
}

/// Interactive marquee overlay shown while picking image text for In-Place Text Surgery.
struct AnnotateInPlaceTextSelectionOverlay: View {
  @ObservedObject var state: AnnotateState
  let scale: CGFloat
  let canvasBounds: CGRect

  var body: some View {
    ZStack(alignment: .topLeading) {
      Color.black.opacity(0.08)
        .allowsHitTesting(false)

      if let rect = state.inPlaceTextDraftRect, rect.width > 1, rect.height > 1 {
        let displayX = (rect.minX - canvasBounds.minX) * scale
        let displayY = (canvasBounds.maxY - rect.maxY) * scale
        let displayW = rect.width * scale
        let displayH = rect.height * scale

        RoundedRectangle(cornerRadius: 6, style: .continuous)
          .fill(Color.accentColor.opacity(0.14))
          .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
              .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
          )
          .frame(width: displayW, height: displayH)
          .offset(x: displayX, y: displayY)
          .allowsHitTesting(false)
      }
    }
    .allowsHitTesting(false)
  }
}
