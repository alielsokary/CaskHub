//
//  CaskCardView.swift
//  CaskHub
//
//  Created by Ali Elsokary on 21/02/2026.
//

import SwiftUI

struct CaskCardView: View {
    let cask: Cask
    var downloads: String?
    var category: CaskCategoryPresentation?
    var onSelectCategory: ((String) -> Void)?
    var localState: CaskLocalState?

    @Environment(LocalHomebrewService.self) private var localHomebrew
    @State private var showingInfo = false
    @State private var showDeleteConfirmation = false

    @Environment(\.catalogTextScale) private var textScale
    @Environment(\.showsTapBadges) private var showsTapBadges

    private var typography: CHType.Catalog { CHType.Catalog(scale: textScale) }
    private static let iconColumnWidth: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow
            descriptionText
            metadataLine
            Spacer(minLength: 2)
            CaskActionsView(
                cask: cask,
                localState: localState,
                onUninstall: canUninstall ? { showDeleteConfirmation = true } : nil
            )
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 15)
        .frame(maxWidth: .infinity)
        .frame(height: CHSize.cardHeight * textScale, alignment: .topLeading)
        .glassPanel(radius: CHRadius.card)
        .caskActionAlerts(for: cask, showUninstallConfirmation: $showDeleteConfirmation)
    }

    private var cardState: CaskLocalState {
        localState ?? localHomebrew.localState(for: cask)
    }

    private var canUninstall: Bool {
        localState?.isHomebrewInstalled
            ?? localHomebrew.isInstalled(token: cask.reference)
    }

    // MARK: - Header (icon well + name + info)

    private var headerRow: some View {
        HStack(alignment: .top, spacing: 10) {
            CaskIconView(cask: cask, size: 38)

            VStack(alignment: .leading, spacing: 1) {
                Text(cask.displayName)
                    .font(typography.title)
                    .foregroundStyle(Color.chTextTitle)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let category {
                    Button {
                        onSelectCategory?(category.mainID)
                    } label: {
                        Text(category.mainName)
                            .font(typography.tag)
                            .foregroundStyle(Color.chTextBrand)
                    }
                    .buttonStyle(.plain)
                    .pointerStyle(.link)
                }
            }
            .padding(.top, CHSize.titleInsetBelowIcon * textScale)

            Spacer(minLength: 4)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if showsTapBadges, let tap = cask.thirdPartyTap {
                    TapBadge(tap: tap)
                }
                VStack(spacing: 8) {
                    infoButton
                    SaveCaskButton(cask: cask)
                }
                .frame(width: Self.iconColumnWidth)
            }
        }
        .frame(height: 48 * textScale, alignment: .top)
    }

    private var infoButton: some View {
        Button {
            showingInfo.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.body)
                .foregroundStyle(Color.chTextMuted)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingInfo) {
            CaskInfoPopover(cask: cask, category: category)
        }
    }

    // MARK: - Description + metadata

    private var descriptionText: some View {
        Text(cask.desc ?? " ")
            .font(typography.description)
            .foregroundStyle(Color.chTextBody)
            .lineLimit(2)
            .frame(minHeight: 30 * textScale, alignment: .top)
    }

    private var metadataLine: some View {
        HStack(spacing: 8) {
            Text(cask.metaLine(downloads: downloads))
                .font(typography.meta)
                .foregroundStyle(Color.chTextMuted)
                .lineLimit(1)
                .help(cask.metaLine(downloads: downloads))
            if let retirement = cardState.retirement {
                Spacer(minLength: 0)
                RetirementBadge(retirement: retirement, isInstalled: cardState.isHomebrewInstalled)
                    .frame(width: Self.iconColumnWidth, height: 12)
            }
        }
    }
}

#if DEBUG
#Preview {
    ZStack {
        WindowBackdrop()
        HStack {
            CaskCardView(
                cask: .preview(
                    token: "firefox",
                    name: "Firefox",
                    desc: "Web browser developed by Mozilla Foundation",
                    version: "125.0",
                    autoUpdates: true
                ),
                downloads: "1.2M"
            )
            .frame(width: 250)

            CaskCardView(
                cask: .preview(
                    token: "ledger-live",
                    name: "Ledger Live",
                    desc: "Manage your crypto assets and hardware wallet securely.",
                    version: "2.80.0"
                ),
                downloads: "45K"
            )
            .frame(width: 250)
        }
        .padding()
    }
    .environment(LocalHomebrewService())
    .environment(ImageCacheService())
}
#endif
