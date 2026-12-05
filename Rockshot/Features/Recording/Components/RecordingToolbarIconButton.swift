//
//  ToolbarIconButton.swift
//  Rockshot
//
//  Reusable icon button for the recording toolbar with hover state and custom tooltip.
//

import SwiftUI

struct ToolbarIconButton: View {
  let systemName: String
  let action: () -> Void
  let accessibilityLabel: String
  var isActive: Bool = false
  var activeTint: Color = .accentColor
  var hoverTint: Color? = nil

  @State private var isHovered = false

  var body: some View {
    Button(action: action) {
      ToolbarIconButtonLabel(
        systemName: systemName,
        isHovered: isHovered,
        isActive: isActive,
        activeTint: isHovered && hoverTint != nil ? (hoverTint ?? activeTint) : activeTint
      )
      .foregroundColor(isHovered && hoverTint != nil ? hoverTint : nil)
    }
    .buttonStyle(.plain)
    .onHover { isHovered = $0 }
    .tip(accessibilityLabel)
    .accessibilityLabel(accessibilityLabel)
  }
}
