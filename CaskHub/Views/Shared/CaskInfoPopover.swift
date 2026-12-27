//
//  CaskInfoPopover.swift
//  CaskHub
//
//  Created by Ali Elsokary on 10/04/2026.
//

import SwiftUI

struct CaskInfoPopover: View {
    let cask: Cask
    let category: CaskCategoryPresentation?
    let downloadMetadataProvider: DownloadMetadataProvider
    let sizeProbe: any MaintenanceProbing

    @Environment(LocalHomebrewService.self) private var localHomebrew
    @State private var downloadSize: DownloadSizeResult?
    @State private var installedSize: Int64?

    init(
        cask: Cask,
        category: CaskCategoryPresentation?,
        downloadMetadataProvider: DownloadMetadataProvider = .shared,
        sizeProbe: any MaintenanceProbing = SystemMaintenanceProbe()
    ) {
        self.cask = cask
        self.category = category
        self.downloadMetadataProvider = downloadMetadataProvider
        self.sizeProbe = sizeProbe
    }

    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, verticalSpacing: 8) {
            headerRow
            Divider()
            ForEach(rows, id: \.property) { row in
                GridRow {
                    Text(row.property)
                        .font(CHType.body)
                        .foregroundStyle(Color.chTextBody)
                        .gridColumnAlignment(.leading)
                    if let link = row.link {
                        Link(row.value, destination: link)
                            .font(CHType.statusMono)
                            .foregroundStyle(Color.chTextBrand)
                            .gridColumnAlignment(.leading)
                    } else {
                        // Long status details wrap instead of widening the popover.
                        Text(row.value)
                            .font(CHType.statusMono)
                            .foregroundStyle(Color.chTextTitle)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: 440, alignment: .leading)
                            .gridColumnAlignment(.leading)
                    }
                }
                Divider()
            }
        }
        .padding()
        .frame(minWidth: 400)
        .task(id: cask.reference) {
            downloadSize = await downloadMetadataProvider.downloadSize(for: cask.url)
        }
        .task(id: installedVersions) {
            installedSize = await localHomebrew.installedSize(for: cask, probe: sizeProbe)
        }
    }

    private var headerRow: some View {
        GridRow {
            Text("Property")
                .font(CHType.cardTitle)
                .foregroundStyle(Color.chTextTitle)
            Text("Value")
                .font(CHType.cardTitle)
                .foregroundStyle(Color.chTextTitle)
        }
    }

    /// Changes on install, update, and removal, when the size must be measured again.
    private var installedVersions: [String?] {
        let presentation = localHomebrew.actionPresentation(for: cask)
        return [
            presentation.localState.homebrewAppVersion,
            presentation.homebrewInstallation?.installedVersion,
            localHomebrew.externalAppVersion(for: cask)
        ]
    }

    private var rows: [CaskInfoRow] {
        let presentation = localHomebrew.actionPresentation(for: cask)
        return CaskInfoProjector.makeRows(from: CaskInfoProjectionInput(
            cask: cask,
            category: category,
            downloadSize: downloadSize,
            installedSize: installedSize,
            actionPresentation: presentation,
            externalVersion: localHomebrew.externalAppVersion(for: cask),
            installationDates: localHomebrew.installationDates(for: cask)
        ))
    }
}

#Preview {
    CaskInfoPopover(
        cask: Cask(
            token: "1password",
            fullToken: "1password",
            tap: "homebrew/cask",
            name: ["1Password"],
            desc: "Password manager",
            homepage: "https://1password.com/",
            url: "https://downloads.1password.com/mac/1Password-8.12.10-aarch64.zip",
            sha256: "no_check",
            version: "8.12.10",
            bundleVersion: nil,
            bundleShortVersion: nil,
            outdated: false,
            deprecated: false,
            disabled: false,
            autoUpdates: true,
            variations: nil,
            supportedPlatforms: nil,
            conflictsWith: nil,
            deprecationDate: nil,
            deprecationReason: nil,
            deprecationReplacementCask: nil,
            deprecationReplacementFormula: nil,
            disableDate: nil,
            disableReason: nil,
            disableReplacementCask: nil,
            disableReplacementFormula: nil
        ),
        category: CaskCategoryPresentation(
            mainID: "securityPrivacy",
            mainName: "Security & Privacy",
            subcategoryNames: ["Productivity"]
        ),
        downloadMetadataProvider: DownloadMetadataProvider { _ in nil }
    )
    .environment(LocalHomebrewService())
}
