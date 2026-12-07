//
//  ExternalApplicationOwnershipTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 24/07/2026.
//

@testable import CaskHub
import XCTest

final class ExternalApplicationOwnershipTests: XCTestCase {
    private let glaze = makeDetectedApplication("Glaze.app", id: "app.glaze.macos.main")

    private let glazeSignatures = [
        ApplicationCaskSignature(
            token: "glaze-app",
            appBundleNames: ["Glaze.app"],
            bundleIdentifiers: [],
            hintedBundleIdentifiers: []
        ),
        ApplicationCaskSignature(
            token: "raycast-glaze",
            appBundleNames: ["Glaze.app"],
            bundleIdentifiers: ["app.glaze.macos.main"],
            hintedBundleIdentifiers: []
        )
    ]

    private func storeSignature(
        token: String,
        bundleName: String,
        hasPackage: Bool,
        applicationIdentifiers: [String] = [],
        packageIdentifiers: [String] = []
    ) -> MacAppStoreCaskSignature {
        MacAppStoreCaskSignature(
            token: token,
            bundleNames: [bundleName],
            hasPackageArtifact: hasPackage,
            isReviewedProduct: false,
            applicationBundleIdentifiers: applicationIdentifiers,
            hintedApplicationBundleIdentifiers: [],
            packageIdentifiers: packageIdentifiers
        )
    }

    func test_shared_app_name_resolves_to_exact_bundle_identifier_match() {
        let owners = ApplicationOwnershipResolver().resolve(
            signatures: glazeSignatures,
            applications: [glaze],
            installedCasks: [:]
        )

        XCTAssertNil(owners["glaze-app"])
        XCTAssertEqual(owners["raycast-glaze"], glaze)
    }

    func test_app_name_match_ignores_dotted_i_case_in_every_locale() {
        let application = makeDetectedApplication("Iina.app", id: "com.colliderli.iina")
        let signature = ApplicationCaskSignature(
            token: "iina",
            appBundleNames: ["IINA.app"],
            bundleIdentifiers: ["com.colliderli.iina"],
            hintedBundleIdentifiers: []
        )

        let owners = ApplicationOwnershipResolver().resolve(
            signatures: [signature],
            applications: [application],
            installedCasks: [:]
        )

        XCTAssertEqual(owners["iina"], application)
    }

    func test_installed_cask_claims_shared_app_before_external_resolution() {
        let installed = LocalCaskInstallation(
            token: "raycast-glaze",
            installedVersion: "0.11.1",
            installedAt: nil,
            appBundleNames: ["Glaze.app"],
            tap: "homebrew/cask"
        )

        let owners = ApplicationOwnershipResolver().resolve(
            signatures: glazeSignatures,
            applications: [glaze],
            installedCasks: ["raycast-glaze": installed]
        )

        XCTAssertTrue(owners.isEmpty)
    }

    func test_shared_app_name_without_one_exact_identifier_match_is_not_adoptable() {
        let application = makeDetectedApplication("Shared.app", id: "com.example.shared")
        let signatures = [
            ApplicationCaskSignature(
                token: "shared-one",
                appBundleNames: ["Shared.app"],
                bundleIdentifiers: [],
                hintedBundleIdentifiers: []
            ),
            ApplicationCaskSignature(
                token: "shared-two",
                appBundleNames: ["Shared.app"],
                bundleIdentifiers: [],
                hintedBundleIdentifiers: []
            )
        ]

        let owners = ApplicationOwnershipResolver().resolve(
            signatures: signatures,
            applications: [application],
            installedCasks: [:]
        )

        XCTAssertTrue(owners.isEmpty)
    }

    func test_unique_app_name_without_bundle_identifier_metadata_is_not_adoptable() {
        let application = makeDetectedApplication("Unique.app", id: "com.example.unique")
        let signature = ApplicationCaskSignature(
            token: "unique",
            appBundleNames: ["Unique.app"],
            bundleIdentifiers: [],
            hintedBundleIdentifiers: []
        )

        let owners = ApplicationOwnershipResolver().resolve(
            signatures: [signature],
            applications: [application],
            installedCasks: [:]
        )

        XCTAssertTrue(owners.isEmpty)
    }

    func test_cleanup_path_identifier_claims_an_app_only_when_no_verified_identifier_matches() {
        let application = makeDetectedApplication("Shared.app", id: "com.example.shared")
        func signature(_ token: String, verified: Set<String> = [], hinted: Set<String> = []) -> ApplicationCaskSignature {
            ApplicationCaskSignature(
                token: token, appBundleNames: ["Shared.app"], bundleIdentifiers: verified, hintedBundleIdentifiers: hinted
            )
        }
        func owners(_ signatures: [ApplicationCaskSignature]) -> [String: DetectedApplication] {
            ApplicationOwnershipResolver().resolve(signatures: signatures, applications: [application], installedCasks: [:])
        }
        let identifier: Set<String> = ["com.example.shared"]

        XCTAssertEqual(owners([signature("hinted", hinted: identifier)]), ["hinted": application])
        XCTAssertEqual(
            owners([signature("verified", verified: identifier), signature("hinted", hinted: identifier)]),
            ["verified": application]
        )
        XCTAssertTrue(owners([signature("one", hinted: identifier), signature("two", hinted: identifier)]).isEmpty)
    }

    func test_store_resolution_indexes_direct_and_bundle_family_matches() {
        let applications = [
            makeDetectedApplication(
                "Canva.app",
                id: "com.canva.CanvaDesktop",
                isMacAppStore: true
            ),
            makeDetectedApplication(
                "Tailscale.app",
                id: "io.tailscale.ipn.macos",
                isMacAppStore: true
            ),
            makeDetectedApplication(
                "Shade.app",
                id: "com.limit-point.Shade",
                isMacAppStore: true
            )
        ]
        let signatures = [
            storeSignature(
                token: "canva",
                bundleName: "Canva.app",
                hasPackage: false,
                applicationIdentifiers: ["com.canva.CanvaDesktop"]
            ),
            storeSignature(
                token: "tailscale-app",
                bundleName: "Tailscale.app",
                hasPackage: true,
                applicationIdentifiers: ["io.tailscale.ipn.macsys", "io.tailscale.ipn.macos"],
                packageIdentifiers: ["com.tailscale.ipn.macsys"]
            ),
            storeSignature(
                token: "shade",
                bundleName: "Shade.app",
                hasPackage: true,
                packageIdentifiers: ["com.shade.shade"]
            )
        ]

        let result = InstallationIndexBuilder().resolveMacAppStoreApplications(
            signatures: signatures,
            applications: applications,
            installedCasks: [:]
        )

        XCTAssertEqual(Set(result.keys), ["canva", "tailscale-app"])
        XCTAssertEqual(result["canva"], applications[0])
        XCTAssertEqual(result["tailscale-app"], applications[1])
    }

    func test_only_an_iphone_ipad_app_matches_a_store_cask_by_vendor() {
        let signature = storeSignature(
            token: "crosspaste", bundleName: "CrossPaste.app", hasPackage: false,
            applicationIdentifiers: ["com.crosspaste.mac"]
        )
        func resolve(_ application: DetectedApplication) -> [String: DetectedApplication] {
            InstallationIndexBuilder().resolveMacAppStoreApplications(
                signatures: [signature], applications: [application], installedCasks: [:]
            )
        }
        let mobile = makeDetectedApplication(
            "CrossPaste.app", id: "com.crosspaste.ios", isMacAppStore: true, isIPhoneIPadApp: true
        )

        XCTAssertEqual(resolve(mobile), ["crosspaste": mobile])
        XCTAssertTrue(resolve(makeDetectedApplication("CrossPaste.app", id: "com.crosspaste.lite", isMacAppStore: true)).isEmpty)
        XCTAssertTrue(resolve(makeDetectedApplication(
            "CrossPaste.app", id: "org.other.paste", isMacAppStore: true, isIPhoneIPadApp: true
        )).isEmpty)
    }

    func test_installation_index_excludes_brew_owned_tokens_and_indexes_cli_paths() {
        let installed = LocalCaskInstallation(
            token: "store-app",
            installedVersion: "1.0",
            installedAt: nil,
            appBundleNames: ["Store.app"],
            tap: "homebrew/cask"
        )
        let storeApplication = makeDetectedApplication(
            "Store.app",
            id: "com.example.store",
            isMacAppStore: true
        )
        let cliURL = URL(fileURLWithPath: "/usr/local/bin/tool")

        let index = InstallationIndexBuilder().build(
            catalog: CaskInstallationCatalog(
                tokens: ["store-app", "tool"],
                macAppStoreSignatures: [
                    storeSignature(
                        token: "store-app",
                        bundleName: "Store.app",
                        hasPackage: false
                    )
                ],
                binarySignatures: [
                    BinaryCaskSignature(token: "tool", binaryNames: ["missing", "tool"])
                ]
            ),
            applications: [storeApplication],
            binaryPaths: ["tool": cliURL],
            installedCasks: ["store-app": installed]
        )

        XCTAssertEqual(index.catalogTokens, ["store-app", "tool"])
        XCTAssertTrue(index.macAppStoreApplications.isEmpty)
        XCTAssertEqual(index.externalCLIPaths, ["tool": cliURL])
    }

    func test_homebrew_application_state_is_resolved_during_the_scan() {
        let signatures = [
            CaskApplicationSignature(
                token: "live",
                currentBundleNames: ["Live.app"],
                launchableBundleNames: ["Live.app"],
                bundleIdentifiers: ["com.example.live"]
            ),
            CaskApplicationSignature(
                token: "gone",
                currentBundleNames: ["Gone.app"],
                launchableBundleNames: ["Gone.app"],
                bundleIdentifiers: ["com.example.gone"]
            )
        ]
        let liveApplication = makeDetectedApplication("Live.app", id: "com.example.live")
        let installed = [
            "live": LocalCaskInstallation(
                token: "live", installedVersion: "1.0", installedAt: nil,
                appBundleNames: ["Live.app"], isZombie: false,
                tap: "homebrew/cask"
            ),
            "gone": LocalCaskInstallation(
                token: "gone", installedVersion: "1.0", installedAt: nil,
                appBundleNames: ["Gone.app"], isZombie: true,
                tap: "homebrew/cask"
            )
        ]

        let result = InstallationIndexBuilder().resolveHomebrewApplicationState(
            signatures: signatures,
            applications: [liveApplication],
            installedCasks: installed
        )

        XCTAssertEqual(result.launchableTokens, ["live"])
        XCTAssertEqual(result.zombieTokens, ["gone"])
    }

    @MainActor
    func test_local_state_uses_precomputed_launchability_and_zombie_verdicts() {
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("precomputed-local-state")
        )
        let cask = makeCask("gone", version: "2.0", appNames: ["Gone.app"])
        updateInstallationSnapshot(of: service) {
            $0.installedCasks = [
                cask.token: LocalCaskInstallation(
                    token: cask.token,
                    installedVersion: "1.0",
                    installedAt: nil,
                    appBundleNames: ["Gone.app"],
                    isZombie: true,
                    tap: "homebrew/cask"
                )
            ]
            $0.installationIndex = CaskInstallationIndex(
                catalogTokens: [cask.token],
                macAppStoreApplications: [:],
                externalCLIPaths: [:],
                homebrewApplications: [:],
                launchableHomebrewTokens: [],
                verifiedZombieTokens: [cask.token]
            )
        }

        let state = service.localState(for: cask)

        XCTAssertEqual(state.installationSource, .homebrew)
        XCTAssertEqual(state.uninstallAvailability, .available)
        XCTAssertTrue(state.isZombie)
        XCTAssertFalse(state.canOpen)
        XCTAssertFalse(state.hasAvailableUpdate)
    }

    @MainActor
    func test_catalog_resolution_exposes_only_raycast_glaze_for_adoption() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glaze-ownership-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try makeApplicationBundle(
            in: root,
            named: "Glaze.app",
            bundleIdentifier: "app.glaze.macos.main"
        )
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("glaze-ownership")
        ) {
            $0.applicationDirectories = [root]
        }
        let glazeApp = makeCask("glaze-app", appNames: ["Glaze.app"])
        let raycastGlaze = makeCask(
            "raycast-glaze",
            appNames: ["Glaze.app"],
            applicationBundleIdentifiers: ["app.glaze.macos.main"]
        )

        await service.updatePackageCatalog([glazeApp, raycastGlaze])

        XCTAssertFalse(service.localState(for: glazeApp).isAdoptable)
        XCTAssertTrue(service.localState(for: raycastGlaze).isAdoptable)
        XCTAssertEqual(
            service.localState(for: raycastGlaze).installationSource,
            .externalApplication
        )
    }

    @MainActor
    func test_catalog_resolution_adopts_an_app_known_only_from_its_cleanup_paths() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("cleanup-identity-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try makeApplicationBundle(in: root, named: "cardPresso.app", bundleIdentifier: "com.cardpresso.cardpresso")
        let service = LocalHomebrewService(defaults: makeScratchDefaults("cleanup-identity")) {
            $0.applicationDirectories = [root]
        }
        var cask = makeCask("cardpresso", appNames: ["cardPresso.app"])
        let zap = #"{"zap":[{"trash":"~/Library/Preferences/com.cardpresso.cardpresso.plist"}]}"#
        cask.artifacts?.append(try JSONDecoder().decode(ArtifactStanza.self, from: Data(zap.utf8)))

        await service.updatePackageCatalog([cask])

        XCTAssertEqual(service.localState(for: cask).installationSource, .externalApplication)
        XCTAssertTrue(service.localState(for: cask).isAdoptable)
    }

    @MainActor
    func test_catalog_presence_lookup_performance() {
        let itemCount = 500
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("catalog-presence-performance")
        )
        let casks = (0..<itemCount).map { index in
            makeCask("store-\(index)", appNames: ["Store \(index).app"])
        }
        let applications = (0..<itemCount).map { index in
            makeDetectedApplication(
                "Store \(index).app",
                id: "com.example.store\(index)",
                isMacAppStore: true
            )
        }
        let storeSignatures = casks.map { cask in
            storeSignature(
                token: cask.token,
                bundleName: cask.appArtifactNames[0],
                hasPackage: false,
                applicationIdentifiers: ["com.example.store\(cask.token.dropFirst(6))"]
            )
        }
        updateInstallationSnapshot(of: service) {
            $0.installationIndex = InstallationIndexBuilder().build(
                catalog: CaskInstallationCatalog(
                    tokens: Set(casks.map(\.token)),
                    macAppStoreSignatures: storeSignatures,
                    binarySignatures: []
                ),
                applications: applications,
                binaryPaths: [:],
                installedCasks: [:]
            )
        }

        XCTAssertTrue(service.localState(for: casks[0]).isPresent)
        XCTAssertTrue(service.localState(for: casks[itemCount - 1]).isPresent)

        measure(metrics: [XCTClockMetric()]) {
            for _ in 0..<20 {
                for cask in casks {
                    _ = service.localState(for: cask).isPresent
                }
            }
        }
    }

    @MainActor
    func test_app_store_copy_known_only_from_zap_paths_is_an_app_store_install() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("store-hint-state-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try makeApplicationBundle(
            in: root, named: "The Unarchiver.app", bundleIdentifier: "cx.c3.theunarchiver", macAppStoreReceipt: true
        )
        let service = LocalHomebrewService(defaults: makeScratchDefaults("store-hint-state")) {
            $0.applicationDirectories = [root]
        }
        let zap = #"{"zap":[{"trash":"~/Library/Containers/cx.c3.theunarchiver"}]}"#
        func unarchiver(_ token: String, verified: String) throws -> Cask {
            var cask = makeCask(token, appNames: ["The Unarchiver.app"], applicationBundleIdentifiers: [verified])
            cask.artifacts?.append(try JSONDecoder().decode(ArtifactStanza.self, from: Data(zap.utf8)))
            return cask
        }
        let hinted = try unarchiver("the-unarchiver", verified: "com.macpaw.site.theunarchiver")
        let uncatalogued = try unarchiver("the-unarchiver-uncatalogued", verified: "com.macpaw.site.theunarchiver")

        await service.updatePackageCatalog([hinted])
        XCTAssertEqual(service.localState(for: hinted).installationSource, .macAppStore)
        XCTAssertEqual(service.localState(for: uncatalogued).installationSource, .macAppStore)

        let verified = makeCask("unarchiver-store", appNames: ["The Unarchiver.app"], applicationBundleIdentifiers: ["cx.c3.theunarchiver"])
        await service.updatePackageCatalog([hinted, verified])
        XCTAssertEqual(service.localState(for: verified).installationSource, .macAppStore)
        XCTAssertNil(service.localState(for: hinted).installationSource, "a verified identifier outranks a zap-path hint")
    }
}
