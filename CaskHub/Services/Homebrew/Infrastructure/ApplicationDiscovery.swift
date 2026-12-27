//
//  ApplicationDiscovery.swift
//  CaskHub
//
//  Created by Ali Elsokary on 25/07/2026.
//

import Foundation

nonisolated struct ApplicationDiscovery: Sendable {
    static func defaultDirectories(fileManager: FileManager) -> [URL] {
        [
            URL(fileURLWithPath: "/Applications"),
            fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
    }

    func scan(
        fileManager: FileManager,
        directories: [URL]
    ) -> ExternalApplicationScan {
        var applications: [DetectedApplication] = []
        for folder in directories {
            guard let enumerator = fileManager.enumerator(
                at: folder,
                includingPropertiesForKeys: [
                    .isDirectoryKey,
                    .isPackageKey,
                    .creationDateKey,
                    .contentModificationDateKey
                ],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }

            for case let entry as URL in enumerator {
                guard entry.pathExtension.caseInsensitiveCompare("app") == .orderedSame else {
                    continue
                }
                // Helper apps embedded inside a top-level app are not independently
                // installed software, even when package metadata is ambiguous.
                enumerator.skipDescendants()
                guard let metadata = metadata(at: entry, fileManager: fileManager) else {
                    continue
                }

                let masReceipt = entry.appendingPathComponent("Contents/_MASReceipt/receipt")
                let dates = try? entry.resourceValues(forKeys: [
                    .creationDateKey,
                    .contentModificationDateKey
                ])
                applications.append(DetectedApplication(
                    url: entry.standardizedFileURL,
                    bundleName: entry.lastPathComponent,
                    bundleIdentifier: metadata.bundleIdentifier,
                    version: metadata.version,
                    shortVersion: metadata.shortVersion,
                    buildVersion: metadata.buildVersion,
                    // Only the App Store installs iPhone/iPad apps on a Mac, and they carry no receipt.
                    isMacAppStore: metadata.isIPhoneIPadApp || fileManager.fileExists(atPath: masReceipt.path),
                    isIPhoneIPadApp: metadata.isIPhoneIPadApp,
                    isDirectlyInApplicationDirectory:
                        entry.deletingLastPathComponent().standardizedFileURL
                        == folder.standardizedFileURL,
                    installedAt: dates?.creationDate,
                    lastUpdatedAt: dates?.contentModificationDate
                ))
            }
        }
        return ExternalApplicationScan(applications: applications)
    }

    /// A directory ending in `.app` is not necessarily launchable. Partial
    /// installer leftovers can retain that shape after their executable and
    /// Info.plist are removed, so validate both.
    func metadata(
        at appURL: URL,
        fileManager: FileManager
    ) -> ApplicationBundleMetadata? {
        let contents = appURL.appendingPathComponent("Contents")
        let wrapped = appURL.appendingPathComponent("WrappedBundle")
        return metadata(info: contents.appendingPathComponent("Info.plist"), executables: contents.appendingPathComponent("MacOS"),
                        isIPhoneIPadApp: false, fileManager: fileManager)
            // An App Store iPhone/iPad app keeps its flat iOS bundle behind `WrappedBundle`.
            ?? metadata(info: wrapped.appendingPathComponent("Info.plist"), executables: wrapped,
                        isIPhoneIPadApp: true, fileManager: fileManager)
    }

    private func metadata(
        info infoURL: URL,
        executables: URL,
        isIPhoneIPadApp: Bool,
        fileManager: FileManager
    ) -> ApplicationBundleMetadata? {
        guard let data = try? Data(contentsOf: infoURL),
              let info = try? PropertyListSerialization.propertyList(
                  from: data,
                  options: [],
                  format: nil
              ) as? [String: Any],
              let executable = info["CFBundleExecutable"] as? String,
              !executable.isEmpty
        else { return nil }

        let executableURL = executables.appendingPathComponent(executable)
        guard fileManager.isExecutableFile(atPath: executableURL.path) else { return nil }
        return ApplicationBundleMetadata(
            bundleIdentifier: info["CFBundleIdentifier"] as? String,
            version: info["CFBundleShortVersionString"] as? String
                ?? info["CFBundleVersion"] as? String,
            shortVersion: info["CFBundleShortVersionString"] as? String,
            buildVersion: info["CFBundleVersion"] as? String,
            isIPhoneIPadApp: isIPhoneIPadApp
        )
    }

    func hasOtherBundle(
        named names: [String], than verifiedURL: URL?,
        directories: [URL], fileManager: FileManager
    ) -> Bool {
        names.contains { name in
            directories.contains { directory in
                let candidate = directory.appendingPathComponent(name).standardizedFileURL
                return candidate.path != verifiedURL?.standardizedFileURL.path
                    && fileManager.fileExists(atPath: candidate.path)
            }
        }
    }
}

extension ApplicationDiscovery {
    /// Mach-O, thin or universal. Scripts only launch a tool stored somewhere else.
    func isCompiledExecutable(at url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        let magic = try? file.read(upToCount: 4)
        return [[0xCF, 0xFA, 0xED, 0xFE], [0xCA, 0xFE, 0xBA, 0xBE], [0xCA, 0xFE, 0xBA, 0xBF]].contains(magic.map(Array.init) ?? [])
    }

    /// App Store iPhone/iPad apps on a Mac keep their bundle behind `WrappedBundle` instead of `Contents`.
    func conflictOccupant(at path: URL, caskIdentifiers: Set<String>, fileManager: FileManager) -> AppConflictOccupant {
        if fileManager.fileExists(atPath: path.appendingPathComponent("WrappedBundle").path) { return .iPhoneIPadApp }
        guard let identifier = metadata(at: path, fileManager: fileManager)?.bundleIdentifier else { return .unreadable }
        if fileManager.fileExists(atPath: path.appendingPathComponent("Contents/_MASReceipt/receipt").path) { return .macAppStore }
        if caskIdentifiers.isEmpty { return .unknownCaskIdentifiers }
        return ApplicationIdentityMatcher.applicationBundleIdentifier(identifier, matchesAny: Array(caskIdentifiers))
            ? .sameIdentifier : .otherIdentifier
    }
}

nonisolated struct ApplicationOwnershipResolver: Sendable {
    /// Assigns each directly installed application to at most one cask.
    /// Installed Homebrew casks claim their bundles before external
    /// applications are considered.
    func resolve(
        signatures: [ApplicationCaskSignature],
        applications: [DetectedApplication],
        installedCasks: [String: LocalCaskInstallation]
    ) -> [String: DetectedApplication] {
        guard !signatures.isEmpty else { return [:] }

        let signaturesByToken = Dictionary(
            signatures.map { ($0.token, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let installedBundleNames = Set(installedCasks.values.flatMap { installation in
            let catalogNames = signaturesByToken[installation.token]?.appBundleNames ?? []
            return installation.appBundleNames + Array(catalogNames)
        }.map(Self.normalizedApplicationName))
        let installedTokens = Set(installedCasks.keys)
        var signaturesByBundleName: [String: [ApplicationCaskSignature]] = [:]
        for signature in signatures where !installedTokens.contains(signature.token) {
            for bundleName in signature.appBundleNames {
                signaturesByBundleName[
                    Self.normalizedApplicationName(bundleName),
                    default: []
                ].append(signature)
            }
        }

        var owners: [String: DetectedApplication] = [:]
        for application in applications where
            !application.isMacAppStore && application.isDirectlyInApplicationDirectory {
            let normalizedName = Self.normalizedApplicationName(application.bundleName)
            guard !installedBundleNames.contains(normalizedName) else { continue }

            let candidates = signaturesByBundleName[normalizedName] ?? []
            guard let owner = Self.owner(for: application, candidates: candidates) else {
                continue
            }
            owners[owner.token] = application
        }
        return owners
    }

    private static func owner(
        for application: DetectedApplication,
        candidates: [ApplicationCaskSignature]
    ) -> ApplicationCaskSignature? {
        guard let identifier = application.bundleIdentifier else { return nil }

        for identifiers in [\ApplicationCaskSignature.bundleIdentifiers, \.hintedBundleIdentifiers] {
            let exactMatches = candidates.filter {
                ApplicationIdentityMatcher.applicationBundleIdentifier(identifier, matchesAny: Array($0[keyPath: identifiers]))
            }
            if !exactMatches.isEmpty { return exactMatches.count == 1 ? exactMatches[0] : nil }
        }
        return nil
    }

    private static func normalizedApplicationName(_ name: String) -> String {
        // A Turkish locale folds "I" to "ı", so bundle names fold without one.
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

nonisolated enum ApplicationIdentityMatcher {
    /// The App Store's iPhone/iPad build of a Mac app has its own identifier from the same vendor.
    static func storeApplication(
        _ identifier: String,
        isIPhoneIPadApp: Bool,
        matchesAny candidates: [String]
    ) -> Bool {
        applicationBundleIdentifier(identifier, matchesAny: candidates)
            || isIPhoneIPadApp && bundleIdentifier(identifier, matchesPackageIdentifiers: candidates)
    }

    static func applicationBundleIdentifier(
        _ identifier: String,
        matchesAny candidates: [String]
    ) -> Bool {
        !identifier.isEmpty && candidates.contains {
            $0.caseInsensitiveCompare(identifier) == .orderedSame
        }
    }

    static func bundleIdentifier(
        _ bundleIdentifier: String,
        matchesPackageIdentifiers packageIdentifiers: [String]
    ) -> Bool {
        guard let bundleVendor = reverseDNSVendorPrefix(bundleIdentifier) else { return false }
        return packageIdentifiers.contains {
            reverseDNSVendorPrefix($0) == bundleVendor
        }
    }

    private static func reverseDNSVendorPrefix(_ identifier: String) -> String? {
        let components = identifier.lowercased().split(separator: ".")
        guard components.count >= 2 else { return nil }
        return components.prefix(2).joined(separator: ".")
    }
}
