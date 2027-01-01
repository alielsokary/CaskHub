//
//  Controls.swift
//  CaskHub
//
//  Created by Ali Elsokary on 07/07/2026.
//

import SwiftUI

enum CaskActionStyle {
    case install, adopt, update, open, installed, cleanup

    var title: String {
        switch self {
        case .install: return String(localized: "Install")
        case .adopt: return String(localized: "Adopt")
        case .update: return String(localized: "Update")
        case .open: return String(localized: "Open")
        case .installed: return String(localized: .caskActionInstalled)
        case .cleanup: return String(localized: "Clean Up")
        }
    }

    var icon: String {
        switch self {
        case .install: return "arrow.down"
        case .adopt: return "tray.and.arrow.down"
        case .update: return "arrow.clockwise"
        case .open: return "play.fill"
        case .installed: return "circle.fill"
        case .cleanup: return "trash"
        }
    }

    var iconSize: CGFloat {
        switch self {
        case .installed: return 6.5
        case .open: return 9
        case .install, .adopt, .update, .cleanup: return 10.5
        }
    }

    var background: Color {
        switch self {
        case .install, .adopt:
            return .chActionInstallBg
        case .update, .cleanup: return .chActionUpdateBg
        case .open, .installed: return .chActionDoneBg
        }
    }

    var border: Color {
        switch self {
        case .install, .adopt:
            return .chActionInstallBorder
        case .update, .cleanup: return .chActionUpdateBorder
        case .open, .installed: return .chActionDoneBorder
        }
    }

    var foreground: Color {
        switch self {
        case .install, .adopt:
            return .chActionInstallFg
        case .update, .cleanup: return .chActionUpdateFg
        case .open, .installed: return .chActionDoneFg
        }
    }
}

/// Shared geometry and appearance for card, Health, and Shelf controls.
struct ActionCapsule<Content: View>: View {
    let background: Color
    let border: Color
    let foreground: Color
    var fullWidth = false
    @ViewBuilder let content: Content

    var body: some View {
        content
            .font(CHType.button)
            .foregroundStyle(foreground)
            .lineLimit(1)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .frame(height: CHSize.actionCapsuleHeight)
            .padding(.horizontal, fullWidth ? 4 : 22)
            .background(Capsule().fill(background))
            .overlay(Capsule().strokeBorder(border, lineWidth: 1))
    }
}

struct PillButton: View {
    let title: String
    let background: Color
    let border: Color
    let foreground: Color
    var isLoading = false
    let action: () -> Void

    var body: some View {
        // Not .disabled while loading: the system dims disabled content and the spinner fades with it.
        Button { if !isLoading { action() } } label: {
            ActionCapsule(background: background, border: border, foreground: foreground) {
                ZStack {
                    Text(title).opacity(isLoading ? 0 : 1)
                    if isLoading {
                        ProgressView().controlSize(.small)
                    }
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ActionCapsuleLabel: View {
    let action: CaskActionStyle
    var fullWidth = true
    var opensMenu = false

    var body: some View {
        ActionCapsule(
            background: action.background, border: action.border, foreground: action.foreground, fullWidth: fullWidth
        ) {
            HStack(spacing: 5) {
                Image(systemName: action.icon)
                    .font(.system(size: action.iconSize, weight: .bold))
                Text(action.title)
                if opensMenu {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
            }
        }
    }
}

struct ActionCapsuleButton: View {
    let action: CaskActionStyle
    var fullWidth = true
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ActionCapsuleLabel(action: action, fullWidth: fullWidth)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct ActionCapsuleIconLabel: View {
    let action: CaskActionStyle

    var body: some View {
        Image(systemName: action.icon)
            .font(.system(size: action.iconSize, weight: .bold))
            .foregroundStyle(action.foreground)
            .frame(minWidth: 44, maxWidth: .infinity)
            .frame(height: CHSize.actionCapsuleHeight)
            .background(Capsule().fill(action.background))
            .overlay(Capsule().strokeBorder(action.border, lineWidth: 1))
            .contentShape(Capsule())
    }
}

struct ActionCapsuleIconButton: View {
    let action: CaskActionStyle
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            ActionCapsuleIconLabel(action: action)
        }
        .buttonStyle(.plain)
        .help(action.title)
        .accessibilityLabel(action.title)
    }
}

struct CountBadge: View {
    @Environment(\.catalogTextScale) private var textScale
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(CHType.Catalog(scale: textScale).status.bold())
            .foregroundStyle(Color.chBadgeFg)
    }
}

struct Keycap: View {
    @Environment(\.catalogTextScale) private var textScale
    let symbol: String

    var body: some View {
        HStack(spacing: 1) {
            Image(systemName: "command")
                .font(.system(size: 8.5 * textScale, weight: .bold))
            Text(symbol.dropFirst())
                .font(CHType.Catalog(scale: textScale).keycap)
        }
        .foregroundStyle(Color.chTextTitle)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(RoundedRectangle(cornerRadius: CHRadius.keycap).fill(Color.chSurfaceKeycap))
        .overlay(RoundedRectangle(cornerRadius: CHRadius.keycap).strokeBorder(Color.chHairlineStrong, lineWidth: 1))
        .shadow(color: Color.chShadowCard, radius: 2, y: 1)
    }
}

#Preview {
    ZStack {
        WindowBackdrop()
        VStack(spacing: 14) {
            ActionCapsuleButton(action: .install, fullWidth: false) {}
            ActionCapsuleButton(action: .update, fullWidth: false) {}
            ActionCapsuleButton(action: .open, fullWidth: false) {}
            ActionCapsuleLabel(action: .installed, fullWidth: false)
            HStack { CountBadge(count: 3); Keycap(symbol: "⌘K") }
        }
        .padding(40)
    }
    .frame(width: 320, height: 340)
}
