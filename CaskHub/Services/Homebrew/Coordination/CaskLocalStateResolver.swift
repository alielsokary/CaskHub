//
//  CaskLocalStateResolver.swift
//  CaskHub
//
//  Created by Ali Elsokary on 25/07/2026.
//

import Foundation

nonisolated struct CaskLocalStateResolver: Sendable {
    let snapshot: InstallationSnapshot
    let hasRegisteredApplicationCatalog: Bool
    let greedyUpdates: Bool
    let homebrewOutdated: HomebrewOutdatedReport?
    let platform: CaskPlatform?
    let applicationDirectories: [URL]
    /// Only launch-URL lookups touch it; FileManager is documented thread-safe for those reads.
    nonisolated(unsafe) let fileManager: FileManager

    private let applicationDiscovery = ApplicationDiscovery()

    func isInstalled(token reference: String) -> Bool {
        snapshot.installation(for: reference) != nil
    }

    func isAdoptable(_ cask: Cask) -> Bool {
        isAdoptableApplication(cask) || isExternalPackageInstalled(cask)
    }

    func isAdoptableApplication(_ cask: Cask) -> Bool {
        guard detectsExternalInstalls(cask), !isInstalled(token: cask.reference) else { return false }
        if hasRegisteredApplicationCatalog || snapshot.externalApplicationOwners[cask.token] != nil {
            return snapshot.externalApplicationOwners[cask.token] != nil
        }
        return cask.appArtifactNames.lazy
            .flatMap { snapshot.detectedApplicationsByBundleName[$0] ?? [] }
            .contains { application in
                guard !application.isMacAppStore,
                      application.isDirectlyInApplicationDirectory,
                      let identifier = application.bundleIdentifier else { return false }
                return ApplicationIdentityMatcher.applicationBundleIdentifier(
                    identifier, matchesAny: cask.applicationBundleIdentifiers
                )
            }
    }

    func isExternalPackageInstalled(_ cask: Cask) -> Bool {
        detectsExternalInstalls(cask) && !isInstalled(token: cask.reference)
            && snapshot.externalPackageInstallations[cask.token] != nil
    }

    func isMacAppStoreInstalled(_ cask: Cask) -> Bool {
        guard detectsExternalInstalls(cask), !isInstalled(token: cask.reference) else { return false }
        if snapshot.installationIndex.catalogTokens.contains(cask.token) {
            return snapshot.installationIndex.macAppStoreApplications[cask.token] != nil
        }
        if macAppStoreApplication(for: cask) != nil { return true }

        let matchingNames = Set(cask.storeAppNames)
        .intersection(snapshot.macAppStoreAppNames)
        guard !matchingNames.isEmpty else { return false }

        return matchingNames.contains { appName in
            snapshot.macAppStoreBundleIdentifiers[appName]?.contains {
                storeBundleIdentifier($0, isIPhoneIPadApp: false, matches: cask)
            } == true
        }
    }

    func externalCLIPath(_ cask: Cask) -> URL? {
        guard detectsExternalInstalls(cask), !isInstalled(token: cask.reference) else { return nil }
        if snapshot.installationIndex.catalogTokens.contains(cask.token) {
            return snapshot.installationIndex.externalCLIPaths[cask.token]
        }
        return cask.binaryArtifactNames.lazy.compactMap {
            snapshot.externalBinaryPaths[$0]
        }
        .first
    }

    func installationSource(for cask: Cask) -> CaskInstallationSource? {
        if isInstalled(token: cask.reference) { return .homebrew }
        if isMacAppStoreInstalled(cask) { return .macAppStore }
        if isAdoptableApplication(cask) { return .externalApplication }
        if isExternalPackageInstalled(cask) { return .packageInstaller }
        if externalCLIPath(cask) != nil { return .externalExecutable }
        return nil
    }

    func uninstallAvailability(for cask: Cask) -> CaskUninstallAvailability {
        if isInstalled(token: cask.reference) {
            return .available
        }
        if isAdoptable(cask) {
            return .unavailable(
                reason: String(
                    localized: "Adopt this app first so CaskHub can manage/uninstall it."
                )
            )
        }
        if isMacAppStoreInstalled(cask) {
            return .unavailable(
                reason: String(localized: .stateUninstallMasInstalled)
            )
        }
        if let externalPath = externalCLIPath(cask) {
            return .unavailable(
                reason: String(localized: .stateUninstallExternalCLI(externalPath.path))
            )
        }
        return .notApplicable
    }

    func localState(for cask: Cask) -> CaskLocalState {
        let source = installationSource(for: cask)
        let externalVersion = externalApplication(for: cask)?.version
        let target = cask.updateTarget(for: platform)
        let outdated = isOutdated(cask, target: target)
        let ownsInstallation = source == .homebrew
        return CaskLocalState(
            installationSource: source,
            externalVersion: externalVersion,
            homebrewAppVersion: ownsInstallation && CaskReference.isOfficial(tap: cask.tap)
                ? snapshot.installationIndex.homebrewApplications[cask.token]?.shortVersion.flatMap { $0.isEmpty ? nil : $0 }
                : nil,
            adoptionPlan: CaskAdoptionPlan.make(
                installationSource: source,
                installedVersion: externalVersion,
                homebrewVersion: cask.displayVersion,
                // Dictionary keys answer contains in O(1); a Set here was rebuilt for every catalog cask.
                installedCaskTokens: snapshot.installedCasks.keys,
                conflictingCaskTokens: cask.conflictsWith?.caskTokens ?? []
            ),
            externalCLIPath: source == .externalExecutable ? externalCLIPath(cask) : nil,
            uninstallAvailability: uninstallAvailability(for: cask),
            hasAvailableUpdate: outdated && offersUpdate(cask, target: target),
            isOutdated: outdated,
            isZombie: isZombie(cask),
            canOpen: canOpen(cask),
            packageApplications: packageApplications(for: cask, source: source),
            isIPhoneIPadApp: source == .macAppStore && macAppStoreApplication(for: cask)?.isIPhoneIPadApp == true,
            retirement: cask.retirement(for: platform),
            foreignInstallationSource: snapshot.foreignInstallationSource(for: cask.reference)
        )
    }

    func isOutdated(token reference: String, remoteVersion: String, autoUpdates: Bool?) -> Bool {
        let token = CaskReference.bareToken(reference)
        guard let installation = snapshot.installation(for: reference),
              // brew upgrade does nothing once the receipt matches the tap.
              installation.installedVersion != remoteVersion
        else { return false }
        // Self-updaters can advance the app without updating Homebrew's receipt or its last answer.
        if autoUpdates == true,
           let application = snapshot.installationIndex.homebrewApplications[token],
           let outdated = Self.isBundleOutdated(application, tapVersion: remoteVersion) {
            return outdated
        }
        if isListedByHomebrew(reference),
           !snapshot.installationIndex.verifiedZombieTokens.contains(token) {
            return true
        }
        guard !installation.isZombie else { return false }
        return Self.comparableVersion(installation.installedVersion)
            != Self.comparableVersion(remoteVersion)
    }

    func isZombie(_ cask: Cask) -> Bool {
        guard let installation = snapshot.installation(for: cask.reference), installation.isZombie else { return false }
        if CaskReference.isOfficial(tap: cask.tap) {
            guard !cask.appArtifactNames.isEmpty, snapshot.installationIndex.catalogTokens.contains(cask.token) else { return false }
            return snapshot.installationIndex.verifiedZombieTokens.contains(cask.token)
        }
        let expectedAppNames = Set(cask.appArtifactNames).union(installation.appBundleNames)
        guard !expectedAppNames.isEmpty,
              expectedAppNames.allSatisfy({ snapshot.detectedApplicationsByBundleName[$0] == nil }) else { return false }
        return cask.applicationBundleIdentifiers.isEmpty || !snapshot.detectedApplications.contains {
            $0.bundleIdentifier.map {
                ApplicationIdentityMatcher.applicationBundleIdentifier($0, matchesAny: cask.applicationBundleIdentifiers)
            } == true
        }
    }

    func canOpen(_ cask: Cask) -> Bool {
        if isInstalled(token: cask.reference) {
            if CaskReference.isOfficial(tap: cask.tap), snapshot.installationIndex.catalogTokens.contains(cask.token) {
                return snapshot.installationIndex.launchableHomebrewTokens.contains(cask.token)
            }
            return launchableBundleNames(for: cask).contains {
                snapshot.detectedApplicationsByBundleName[$0] != nil
            }
        }
        let hasStoreApp = snapshot.installationIndex.catalogTokens.contains(cask.token)
            ? snapshot.installationIndex.macAppStoreApplications[cask.token] != nil
            : macAppStoreApplication(for: cask) != nil
        return hasStoreApp
            || snapshot.externalApplicationOwners[cask.token] != nil
            || snapshot.externalPackageInstallations[cask.token] != nil
    }
}

nonisolated extension CaskLocalStateResolver {
    func launchURL(for cask: Cask) -> URL? {
        guard isInstalled(token: cask.reference) else { return externalLaunchURL(for: cask) }
        if let preferred = packageApplications(for: cask, source: .homebrew).first {
            return validatedLaunchURL(for: preferred)
        }
        return existingBundleURL(named: launchableBundleNames(for: cask))
    }

    func externalLaunchURL(for cask: Cask) -> URL? {
        if let preferred = packageApplications(for: cask, source: installationSource(for: cask)).first {
            return validatedLaunchURL(for: preferred)
        }
        return externalApplication(for: cask)?.url
    }

    /// A menu selection identifies one installation, even when another copy shares its filename.
    func validatedLaunchURL(for application: DetectedApplication) -> URL? {
        guard let metadata = applicationDiscovery.metadata(at: application.url, fileManager: fileManager),
              metadata.bundleIdentifier == application.bundleIdentifier else { return nil }
        return application.url
    }

    func externalAppVersion(for cask: Cask) -> String? {
        guard !isInstalled(token: cask.reference) else { return nil }
        return externalApplication(for: cask)?.version
    }

    func existingBundleURL(named names: [String]) -> URL? {
        if let detected = names.lazy
            .flatMap({ snapshot.detectedApplicationsByBundleName[$0] ?? [] })
            .first(where: {
                applicationDiscovery.metadata(at: $0.url, fileManager: fileManager) != nil
            }) {
            return detected.url
        }

        return names.flatMap { name in
            applicationDirectories.map { $0.appendingPathComponent(name) }
        }
        .first {
            applicationDiscovery.metadata(at: $0, fileManager: fileManager) != nil
        }
    }

    func launchableBundleNames(for cask: Cask) -> [String] {
        let receiptNames = snapshot.installation(for: cask.reference)?.appBundleNames ?? []
        return receiptNames + externalBundleNameCandidates(for: cask)
    }

    private func externalBundleNameCandidates(for cask: Cask) -> [String] {
        let packageNames =
            snapshot.externalPackageInstallations[cask.token]?.appBundleNames
            ?? []
        return packageNames
            + cask.appArtifactNames
            + cask.packageAppNameCandidates
    }

    private func externalApplication(for cask: Cask) -> DetectedApplication? {
        guard detectsExternalInstalls(cask) else { return nil }
        return snapshot.externalApplicationOwners[cask.token]
            ?? snapshot.externalPackageApplicationOwners[cask.token]
            ?? macAppStoreApplication(for: cask)
    }

    private func macAppStoreApplication(for cask: Cask) -> DetectedApplication? {
        if snapshot.installationIndex.catalogTokens.contains(cask.token) {
            return snapshot.installationIndex.macAppStoreApplications[cask.token]
        }
        return cask.storeAppNames.lazy
            .flatMap { snapshot.detectedApplicationsByBundleName[$0] ?? [] }
            .first { application in
                guard application.isMacAppStore else { return false }
                guard let bundleIdentifier = application.bundleIdentifier else {
                    return false
                }
                return storeBundleIdentifier(bundleIdentifier, isIPhoneIPadApp: application.isIPhoneIPadApp, matches: cask)
            }
    }

    private func storeBundleIdentifier(
        _ identifier: String,
        isIPhoneIPadApp: Bool,
        matches cask: Cask
    ) -> Bool {
        let hinted = cask.catalogPackageProducts == nil
            && ApplicationIdentityMatcher.applicationBundleIdentifier(identifier, matchesAny: cask.bundleIdentifierHints)
        if !cask.storeBundleIdentifiers.isEmpty {
            return hinted || ApplicationIdentityMatcher.storeApplication(
                identifier,
                isIPhoneIPadApp: isIPhoneIPadApp,
                matchesAny: cask.storeBundleIdentifiers
            )
        }
        return hinted || cask.hasPackageArtifact && cask.catalogPackageProducts == nil && ApplicationIdentityMatcher.bundleIdentifier(
            identifier,
            matchesPackageIdentifiers: cask.packageIdentifiers
        )
    }
}

nonisolated extension CaskLocalStateResolver {
    /// Homebrew lists a package's apps alphabetically, helpers included, so the first one is rarely the one to open.
    func packageApplications(for cask: Cask, source: CaskInstallationSource?) -> [DetectedApplication] {
        let names: [String]
        switch source {
        case .homebrew: names = launchableBundleNames(for: cask)
        case .packageInstaller: names = snapshot.externalPackageInstallations[cask.token]?.appBundleNames ?? []
        default: return []
        }
        guard cask.hasPackageArtifact, cask.appArtifactNames.isEmpty else { return [] }
        return snapshot.applications.packageApplications(named: names, displayName: cask.displayName)
    }

    func installationDates(for cask: Cask) -> CaskInstallationDates? {
        guard snapshot.foreignInstallationSource(for: cask.reference) == nil else { return nil }
        return snapshot.installationDatesByToken[cask.token]
    }
}

nonisolated extension CaskLocalStateResolver {
    /// Total file size, as in Finder's list, or 0 when there is nothing to measure.
    @concurrent
    func installedSize(
        for cask: Cask, caskroomURL: URL?, receipts: PackageReceiptResolver, probe: any MaintenanceProbing
    ) async -> Int64 {
        var total: Int64 = 0
        for url in installedItemURLs(for: cask, caskroomURL: caskroomURL, receipts: receipts) {
            total += await probe.totalFileSize(at: url)
        }
        return total
    }

    /// Empty when the only size available would mislead, such as a leftover installer or a launcher script.
    func installedItemURLs(for cask: Cask, caskroomURL: URL?, receipts: PackageReceiptResolver) -> [URL] {
        switch installationSource(for: cask) {
        case .homebrew:
            let apps = homebrewApplicationURLs(for: cask)
            guard apps.isEmpty else { return apps }
            let packageFiles = receipts.installedFiles(matching: cask.packageIdentifiers)
            return packageFiles.isEmpty ? commandLineToolURLs(for: cask, caskroomURL: caskroomURL) : packageFiles
        case .packageInstaller:
            return existingBundleURLs(named: snapshot.externalPackageInstallations[cask.token]?.appBundleNames ?? [])
        case .macAppStore, .externalApplication:
            return [externalLaunchURL(for: cask)].compactMap { $0 }
        case .externalExecutable:
            return [externalCLIPath(cask)].compactMap { $0 }.filter(applicationDiscovery.isCompiledExecutable)
        case nil:
            return []
        }
    }
}

nonisolated private extension CaskLocalStateResolver {
    /// The receipt records what was installed; the catalog may have renamed the app since.
    func homebrewApplicationURLs(for cask: Cask) -> [URL] {
        let receiptNames = snapshot.installation(for: cask.reference)?.appBundleNames ?? []
        return existingBundleURLs(named: receiptNames.isEmpty ? launchableBundleNames(for: cask) : receiptNames)
    }

    func existingBundleURLs(named names: [String]) -> [URL] {
        // Guessed package names can differ only by case, which is one app on a case-insensitive disk.
        var seen: Set<String> = []
        return names.compactMap { existingBundleURL(named: [$0]) }.filter { seen.insert($0.path.lowercased()).inserted }
    }

    /// An installer that declares no binary puts its tool elsewhere and leaves only itself in the Caskroom.
    func commandLineToolURLs(for cask: Cask, caskroomURL: URL?) -> [URL] {
        let hasInstaller = cask.artifacts?.contains { $0.keys.contains("installer") } == true
        guard cask.isCLI, cask.appArtifactNames.isEmpty, !cask.hasPackageArtifact,
              !hasInstaller || !cask.binaryArtifactNames.isEmpty,
              let installation = snapshot.installation(for: cask.reference),
              let entry = caskroomURL?.appendingPathComponent(installation.token)
        else { return [] }
        // Miniconda declares its binary in `base`, beside the version folder that holds only the installer.
        let marker = "/Caskroom/\(installation.token)/"
        let declared = cask.adoptionSourcePaths
            .compactMap { path in path.range(of: marker).flatMap { path[$0.upperBound...].split(separator: "/").first } }
            .map { entry.appendingPathComponent(String($0)) }
            .first { fileManager.fileExists(atPath: $0.path) }
        let folder = declared ?? entry.appendingPathComponent(installation.installedVersion)
        return [folder] + linkedItems(in: folder)
    }

    /// Google Cloud CLI keeps its files in `share` and leaves only a link in the Caskroom.
    func linkedItems(in folder: URL) -> [URL] {
        let root = folder.resolvingSymlinksInPath().path + "/"
        let items = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Set(items.map { $0.resolvingSymlinksInPath() }.filter { !$0.path.hasPrefix(root) })
            .sorted { $0.path < $1.path }
    }

    /// Tap casks never claim apps installed outside Homebrew.
    func detectsExternalInstalls(_ cask: Cask) -> Bool {
        CaskReference.isOfficial(tap: cask.tap)
    }

    func isOutdated(_ cask: Cask, target: CaskUpdateTarget?) -> Bool {
        guard CaskReference.isOfficial(tap: cask.tap) else {
            // Tap versions read as text are unreliable; brew outdated is the authority.
            return !isZombie(cask) && isListedByHomebrew(cask.reference)
        }
        return target.map { isOutdated(token: cask.reference, remoteVersion: $0.version, autoUpdates: $0.autoUpdates) } ?? false
    }

    func offersUpdate(_ cask: Cask, target: CaskUpdateTarget?) -> Bool {
        snapshot.pinnedVersions[cask.token] == nil
            && homebrewOutdated?.pinned.contains(cask.token) != true
            && (greedyUpdates || target?.autoUpdates != true || isListedByHomebrew(cask.reference))
    }

    /// The list is cached, so an entry counts only while the version Homebrew judged is still installed.
    func isListedByHomebrew(_ reference: String) -> Bool {
        guard let versions = homebrewOutdated?.upgradable[CaskReference.bareToken(reference)],
              let installation = snapshot.installation(for: reference)
        else { return false }
        return versions.isEmpty || versions.contains(installation.installedVersion)
    }

    static func comparableVersion(_ version: String) -> Substring {
        version.prefix { $0 != "," && $0 != "_" }
    }

    static func isBundleOutdated(_ application: DetectedApplication, tapVersion: String) -> Bool? {
        let parts = tapVersion.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard let short = application.shortVersion,
              let release = numericComparison(short, parts[0])
        else { return nil }
        // The second part is only a build number when it is shaped like the bundle's.
        guard release == .orderedSame, parts.count == 2,
              let build = application.buildVersion,
              build.split(separator: ".").count == parts[1].split(separator: ".").count,
              let buildOrder = numericComparison(build, parts[1])
        else { return release == .orderedAscending }
        return buildOrder == .orderedAscending
    }

    static func numericComparison(_ lhs: String, _ rhs: String) -> ComparisonResult? {
        guard lhs.allSatisfy({ $0.isNumber || $0 == "." }),
              rhs.allSatisfy({ $0.isNumber || $0 == "." }) else { return nil }
        return NumericVersionComparison.compare(lhs, rhs)
    }
}
