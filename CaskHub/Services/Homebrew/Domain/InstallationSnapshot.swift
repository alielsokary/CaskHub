//
//  InstallationSnapshot.swift
//  CaskHub
//
//  Created by Ali Elsokary on 25/07/2026.
//

import Foundation

nonisolated struct ApplicationInstallationSnapshot: Sendable {
    let externalAppNames: Set<String>
    let externalApplicationOwners: [String: DetectedApplication]
    let externalPackageApplicationOwners: [String: DetectedApplication]
    let macAppStoreAppNames: Set<String>
    let macAppStoreBundleIdentifiers: [String: Set<String>]
    let detectedApplications: [DetectedApplication]
    /// Built once per scan so per-cask resolver lookups stay O(1).
    let detectedApplicationsByBundleName: [String: [DetectedApplication]]
    private let packageApplicationByBundleName: [String: DetectedApplication]

    /// Use the same non-store copy for package ownership and Open, preferring a top-level installation.
    static func packageApplication(in copies: [DetectedApplication]) -> DetectedApplication? {
        copies.first { !$0.isMacAppStore && $0.isDirectlyInApplicationDirectory }
            ?? copies.first { !$0.isMacAppStore }
    }

    init(
        externalAppNames: Set<String> = [],
        externalApplicationOwners: [String: DetectedApplication] = [:],
        externalPackageApplicationOwners: [String: DetectedApplication],
        macAppStoreAppNames: Set<String> = [],
        macAppStoreBundleIdentifiers: [String: Set<String>] = [:],
        detectedApplications: [DetectedApplication] = []
    ) {
        self.externalAppNames = externalAppNames
        self.externalApplicationOwners = externalApplicationOwners
        self.externalPackageApplicationOwners = externalPackageApplicationOwners
        self.macAppStoreAppNames = macAppStoreAppNames
        self.macAppStoreBundleIdentifiers = macAppStoreBundleIdentifiers
        self.detectedApplications = detectedApplications
        detectedApplicationsByBundleName = Dictionary(
            grouping: detectedApplications, by: \.bundleName
        )
        packageApplicationByBundleName = detectedApplicationsByBundleName.compactMapValues(Self.packageApplication)
    }

    func packageApplications(named names: [String], displayName: String) -> [DetectedApplication] {
        var seen: Set<String> = []
        let applications = names
            .filter { seen.insert($0).inserted }
            .compactMap { packageApplicationByBundleName[$0] }
        if let namesake = applications.first(where: { $0.displayName.lowercased() == displayName.lowercased() }) {
            return [namesake]
        }
        return applications.filter { application in
            ![" Shim", " Uninstaller"].contains { application.displayName.hasSuffix($0) }
        }
    }

    static let empty = ApplicationInstallationSnapshot(
        externalPackageApplicationOwners: [:]
    )
}

nonisolated struct InstallationSnapshot: Sendable {
    let installedCasks: [String: LocalCaskInstallation]
    let applications: ApplicationInstallationSnapshot
    let externalBinaryPaths: [String: URL]
    let externalPackageInstallations: [String: ExternalPackageInstallation]
    let installationIndex: CaskInstallationIndex
    let installationDatesByToken: [String: CaskInstallationDates]
    let pinnedVersions: [String: String]
    let scannedAt: Date?

    var externalAppNames: Set<String> {
        applications.externalAppNames
    }

    var externalApplicationOwners: [String: DetectedApplication] {
        applications.externalApplicationOwners
    }

    var externalPackageApplicationOwners: [String: DetectedApplication] {
        applications.externalPackageApplicationOwners
    }

    var macAppStoreAppNames: Set<String> {
        applications.macAppStoreAppNames
    }

    var macAppStoreBundleIdentifiers: [String: Set<String>] {
        applications.macAppStoreBundleIdentifiers
    }

    var detectedApplications: [DetectedApplication] {
        applications.detectedApplications
    }

    var detectedApplicationsByBundleName: [String: [DetectedApplication]] {
        applications.detectedApplicationsByBundleName
    }

    init(
        installedCasks: [String: LocalCaskInstallation] = [:],
        applications: ApplicationInstallationSnapshot = .empty,
        externalBinaryPaths: [String: URL] = [:],
        externalPackageInstallations: [String: ExternalPackageInstallation] = [:],
        installationIndex: CaskInstallationIndex = .empty,
        installationDatesByToken: [String: CaskInstallationDates] = [:],
        pinnedVersions: [String: String] = [:],
        scannedAt: Date? = nil
    ) {
        self.installedCasks = installedCasks
        self.applications = applications
        self.externalBinaryPaths = externalBinaryPaths
        self.externalPackageInstallations = externalPackageInstallations
        self.installationIndex = installationIndex
        self.installationDatesByToken = installationDatesByToken
        self.pinnedVersions = pinnedVersions
        self.scannedAt = scannedAt
    }

    static let empty = InstallationSnapshot()
}
