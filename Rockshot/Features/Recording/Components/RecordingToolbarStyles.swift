//
//  RecordingToolbarStyles.swift
//  Rockshot
//
//  Design constants, stable hover/active chrome, and iconic controls for the recording toolbar.
//

import AppKit
import SwiftUI

// MARK: - Toolbar Constants

enum ToolbarConstants {
  static let iconButtonSize: CGFloat = 32
  static let iconSize: CGFloat = 15
  static let buttonCornerRadius = Radius.control(forHeight: iconButtonSize)
  static let toolbarCornerRadius = Radius.card
  static let dividerHeight: CGFloat = 20
  static let itemSpacing: CGFloat = 4
  static let groupSpacing: CGFloat = 2
  static let horizontalPadding: CGFloat = 10
  static let verticalPadding: CGFloat = 6
  static let hoverAnimation: Animation = .easeInOut(duration: 0.14)
  static let pressAnimation: Animation = .easeInOut(duration: 0.1)

  static var buttonShape: RoundedRectangle {
    Radius.rect(buttonCornerRadius)
  }

  static var textButtonShape: Capsule {
    Capsule(style: .continuous)
  }
}

// MARK: - Recording Toolbar Divider

struct RecordingToolbarDivider: View {
  var body: some View {
    Rectangle()
      .fill(Color.primary.opacity(0.14))
      .frame(width: 1, height: ToolbarConstants.dividerHeight)
      .padding(.horizontal, 4)
  }
}

// MARK: - Icon Button Chrome (no hover glass churn)

struct ToolbarIconButtonLabel: View {
  let systemName: String
  var iconSize: CGFloat = ToolbarConstants.iconSize
  let isHovered: Bool
  var isActive: Bool = false
  var isMutedOrDimmed: Bool = false
  var activeTint: Color = .accentColor

  private var glyphColor: Color {
    if isActive { return activeTint }
    if isMutedOrDimmed { return Color.primary.opacity(isHovered ? 0.62 : 0.42) }
    return Color.primary.opacity(isHovered ? 1.0 : 0.86)
  }

  var body: some View {
    Image(systemName: systemName)
      .font(.system(size: iconSize, weight: .medium))
      .foregroundColor(glyphColor)
      .frame(
        width: ToolbarConstants.iconButtonSize,
        height: ToolbarConstants.iconButtonSize
      )
      .background {
        if isActive {
          ToolbarConstants.buttonShape
            .fill(activeTint.opacity(isHovered ? 0.24 : 0.16))
        }
      }
      .controlHoverFill(ToolbarConstants.buttonShape, isVisible: isHovered && !isActive)
      .contentShape(ToolbarConstants.buttonShape)
      .animation(ToolbarConstants.hoverAnimation, value: isHovered)
      .animation(ToolbarConstants.hoverAnimation, value: isActive)
  }
}

// MARK: - Iconic Stop Button (live recording termination CTA)

struct RecordingStopIconButton: View {
  let action: () -> Void

  @State private var isHovered = false
  @State private var isPressed = false

  var body: some View {
    Button {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
      action()
    } label: {
      ZStack {
        Circle()
          .fill(Color(nsColor: .systemRed).opacity(isHovered ? 0.92 : 1.0))
          .shadow(color: Color.red.opacity(isHovered ? 0.35 : 0.2), radius: 6, y: 1)

        Image(systemName: "stop.fill")
          .font(.system(size: 11, weight: .bold))
          .foregroundStyle(.white)
      }
      .frame(width: 30, height: 30)
      .scaleEffect(isPressed ? 0.92 : 1.0)
      .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .onHover { hovering in
      withAnimation(ToolbarConstants.hoverAnimation) { isHovered = hovering }
    }
    .simultaneousGesture(
      DragGesture(minimumDistance: 0)
        .onChanged { _ in
          if !isPressed {
            withAnimation(ToolbarConstants.pressAnimation) { isPressed = true }
          }
        }
        .onEnded { _ in
          withAnimation(ToolbarConstants.pressAnimation) { isPressed = false }
        }
    )
  }
}

// MARK: - Legacy Button Styles kept for callers/previews

struct NativeToolbarButtonStyle: ButtonStyle {
  var isActive: Bool = false

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .opacity(configuration.isPressed ? 0.6 : 1.0)
      .animation(ToolbarConstants.pressAnimation, value: configuration.isPressed)
  }
}

struct RecordButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 13, weight: .regular))
      .foregroundColor(.primary)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .controlHoverFill(ToolbarConstants.textButtonShape, isVisible: configuration.isPressed)
      .animation(ToolbarConstants.pressAnimation, value: configuration.isPressed)
  }
}

struct OptionsButtonStyle: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.system(size: 13, weight: .regular))
      .foregroundColor(.primary)
      .padding(.horizontal, 12)
      .padding(.vertical, 6)
      .controlHoverFill(ToolbarConstants.textButtonShape, isVisible: configuration.isPressed)
      .animation(ToolbarConstants.pressAnimation, value: configuration.isPressed)
  }
}
