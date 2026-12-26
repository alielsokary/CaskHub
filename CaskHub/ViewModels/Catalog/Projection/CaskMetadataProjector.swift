//
//  CaskMetadataProjector.swift
//  CaskHub
//
//  Created by Ali Elsokary on 29/07/2026.
//

import Foundation

nonisolated struct CaskCategoryPresentation: Equatable {
    let mainID: CategoryID
    let mainName: String
    let subcategoryNames: [String]
}

nonisolated enum CaskCategoryProjector {
    static func make(
        token: String,
        mappings: [String: TokenCategoryMapping],
        definitions: [CategoryID: CategoryDefinition]
    ) -> CaskCategoryPresentation? {
        guard let mapping = mappings[token] else { return nil }
        return CaskCategoryPresentation(
            mainID: mapping.primary,
            mainName: displayName(for: mapping.primary, definitions: definitions),
            subcategoryNames: mapping.secondary.map {
                displayName(for: $0, definitions: definitions)
            }
        )
    }

    private static func displayName(
        for categoryID: CategoryID,
        definitions: [CategoryID: CategoryDefinition]
    ) -> String {
        guard let definition = definitions[categoryID] else { return categoryID }
        return localizedCategoryName(categoryID, fallback: definition.displayName)
    }
}

nonisolated struct CaskInfoRow: Equatable {
    let property: String
    let value: String
    var link: URL?
}

nonisolated struct CaskInfoProjectionInput {
    let cask: Cask
    let category: CaskCategoryPresentation?
    let downloadSize: DownloadSizeResult?
    /// Bytes on disk: nil while measuring, 0 when there is nothing to show.
    let installedSize: Int64?
    let actionPresentation: CaskActionPresentation
    let externalVersion: String?
    let installationDates: CaskInstallationDates?
}

nonisolated enum CaskInfoProjector {
    static func makeRows(from input: CaskInfoProjectionInput) -> [CaskInfoRow] {
        identityRows(for: input.cask)
            + downloadRows(for: input.cask, size: input.downloadSize)
            + installationRows(
                presentation: input.actionPresentation,
                externalVersion: input.externalVersion,
                installedSize: input.installedSize,
                dates: input.installationDates
            )
            + metadataRows(for: input.cask, category: input.category)
            + statusRows(for: input)
    }

    /// Text-read tap casks have no reliable auto-update or retirement data.
    private static func statusRows(for input: CaskInfoProjectionInput) -> [CaskInfoRow] {
        let state = input.actionPresentation.localState
        let rows = statusRows(isOutdated: state.isOutdated, retirement: state.retirement)
        guard input.cask.provenance == .tapSource else { return rows }
        return state.isHomebrewInstalled ? Array(rows.prefix(1)) : []
    }

    private static func identityRows(for cask: Cask) -> [CaskInfoRow] {
        var rows = [CaskInfoRow(property: "Token", value: cask.token)]
        if let fullToken = cask.fullToken {
            rows.append(CaskInfoRow(property: "Full Token", value: fullToken))
        }
        if let tap = cask.tap {
            rows.append(CaskInfoRow(property: "Tap", value: tap))
        }
        if !cask.homepage.isEmpty {
            rows.append(CaskInfoRow(
                property: String(localized: "Homepage"),
                value: cask.homepage,
                link: URL.web(cask.homepage)
            ))
        }
        return rows
    }

    private static func downloadRows(
        for cask: Cask,
        size: DownloadSizeResult?
    ) -> [CaskInfoRow] {
        guard let url = cask.url else { return [] }
        var rows = [CaskInfoRow(property: "URL", value: url, link: URL.web(url))]
        if let sha256 = cask.sha256 {
            rows.append(CaskInfoRow(
                property: "SHA",
                value: sha256 == "no_check"
                    ? String(localized: "sha256 :no_check (rolling download URL)")
                    : sha256
            ))
        }
        rows.append(CaskInfoRow(
            property: String(localized: "Download Size"),
            value: sizeValue(size)
        ))
        return rows
    }

    private static func installationRows(
        presentation: CaskActionPresentation,
        externalVersion: String?,
        installedSize: Int64?,
        dates: CaskInstallationDates?
    ) -> [CaskInfoRow] {
        var rows = [
            CaskInfoRow(
                property: String(localized: "Installed Version"),
                value: installedVersion(
                    presentation: presentation,
                    externalVersion: externalVersion
                )
            )
        ]
        if let source = presentation.localState.installationSource {
            rows.append(CaskInfoRow(
                property: String(localized: "Installed Via"),
                value: presentation.localState.isIPhoneIPadApp ? String(localized: "Mac App Store (iPhone/iPad app)") : source.title
            ))
            if installedSize != 0 {
                rows.append(CaskInfoRow(
                    property: String(localized: "Installed Size"),
                    value: sizeValue(installedSize.map(DownloadSizeResult.known))
                ))
            }
        }
        guard let dates else { return rows }

        let labels = dateLabels(for: dates.basis)
        if let installedAt = dates.installedAt {
            rows.append(CaskInfoRow(
                property: labels.installed,
                value: formatted(installedAt)
            ))
        }
        if let lastUpdatedAt = dates.lastUpdatedAt {
            rows.append(CaskInfoRow(
                property: labels.updated,
                value: formatted(lastUpdatedAt)
            ))
        }
        return rows
    }

    private static func metadataRows(
        for cask: Cask,
        category: CaskCategoryPresentation?
    ) -> [CaskInfoRow] {
        var rows: [CaskInfoRow] = []
        if let bundleVersion = cask.bundleVersion {
            rows.append(CaskInfoRow(
                property: String(localized: "Bundle Version"),
                value: bundleVersion
            ))
        }
        if let shortVersion = cask.bundleShortVersion {
            rows.append(CaskInfoRow(
                property: String(localized: "Bundle Short Version"),
                value: shortVersion
            ))
        }
        rows.append(CaskInfoRow(
            property: String(localized: "Main Category"),
            value: category?.mainName ?? String(localized: "Uncategorized")
        ))
        rows.append(CaskInfoRow(
            property: String(localized: "Subcategories"),
            value: category?.subcategoryNames.joined(separator: ", ").nilIfEmpty
                ?? String(localized: "None")
        ))
        if cask.provenance != .tapSource {
            rows.append(CaskInfoRow(
                property: String(localized: "Auto Updates"),
                value: cask.autoUpdates.map(yesNo) ?? String(localized: "Unknown")
            ))
        }
        return rows
    }

    private static func statusRows(isOutdated: Bool, retirement: CaskRetirement?) -> [CaskInfoRow] {
        var deprecated = yesNo(false)
        var disabled = yesNo(false)
        switch retirement {
        case nil:
            break
        case let .deprecated(reason, deprecatedOn, plannedDisableDate, replacement):
            deprecated = statusDetail(reason: reason.map(CaskRetirement.reasonText), details: [
                deprecatedOn.map { String(localized: .caskInfoStatusDeprecatedDate(CaskRetirement.dayText($0))) },
                plannedDisableDate.map { String(localized: .caskInfoStatusPlannedDisableDate(CaskRetirement.dayText($0))) },
                replacement.map { String(localized: .caskInfoStatusReplacement(replacementToken($0))) }
            ])
        case let .disabled(reason, disabledOn, replacement):
            disabled = statusDetail(reason: reason.map(CaskRetirement.reasonText), details: [
                disabledOn.map { String(localized: .caskInfoStatusDisabledDate(CaskRetirement.dayText($0))) },
                replacement.map { String(localized: .caskInfoStatusReplacement(replacementToken($0))) }
            ])
        case .removedFromHomebrew:
            disabled = statusDetail(reason: String(localized: .caskRetirementRemovedHeadline), details: [])
        }
        return [
            CaskInfoRow(property: String(localized: "Outdated"), value: yesNo(isOutdated)),
            CaskInfoRow(property: String(localized: "Deprecated"), value: deprecated),
            CaskInfoRow(property: String(localized: "Disabled"), value: disabled)
        ]
    }

    /// One value such as "Yes, reason: It fails the macOS Gatekeeper check. Disabled date: 1 Sep 2026".
    private static func statusDetail(reason: String?, details: [String?]) -> String {
        let head = reason.map { reason in
            let clause = String(reason.reversed().drop { ".。".contains($0) }.reversed())
            return String(localized: .caskInfoStatusYesReason(clause))
        } ?? yesNo(true)
        return ([head] + details.compactMap { $0 }).joined(separator: String(localized: .caskInfoStatusSeparator))
    }

    private static func replacementToken(_ replacement: CaskReplacement) -> String {
        switch replacement {
        case let .cask(token), let .formula(token): token
        }
    }

    private static func yesNo(_ value: Bool) -> String {
        value ? String(localized: "Yes") : String(localized: "No")
    }

    private static func installedVersion(
        presentation: CaskActionPresentation,
        externalVersion: String?
    ) -> String {
        if let version = presentation.localState.homebrewAppVersion
            ?? presentation.homebrewInstallation?.installedVersion
            ?? externalVersion {
            return version
        }
        return presentation.localState.installationSource == nil
            ? String(localized: "Not installed")
            : String(localized: .caskStateInstalled)
    }

    private static func sizeValue(_ size: DownloadSizeResult?) -> String {
        switch size {
        case let .known(bytes): bytes.formatted(.byteCount(style: .file))
        case .unknown: String(localized: "Unknown")
        case nil: String(localized: "Loading…")
        }
    }

    private static func dateLabels(
        for basis: CaskInstallationDateBasis
    ) -> (installed: String, updated: String) {
        switch basis {
        case .homebrewMetadata:
            return (
                String(localized: .caskDateLabelInstalled),
                String(localized: "Last Updated")
            )
        case .applicationBundleAttributes:
            return (
                String(localized: "Bundle Created"),
                String(localized: "Bundle Modified")
            )
        }
    }

    private static func formatted(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}

nonisolated private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
