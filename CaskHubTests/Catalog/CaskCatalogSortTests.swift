//
//  CaskCatalogSortTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 24/07/2026.
//

@testable import CaskHub
import XCTest

final class CaskCatalogSortTests: XCTestCase {
    func test_every_bundled_category_has_localized_name_entry() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "categories", withExtension: "json"))
        let catalog = try JSONDecoder().decode(CaskCategoryData.self, from: Data(contentsOf: url))
        let sentinel = "⟪missing⟫"
        for id in catalog.categories.keys {
            let value = Bundle.main.localizedString(forKey: "category.\(id)", value: sentinel, table: nil)
            XCTAssertNotEqual(value, sentinel, "Localizable.xcstrings has no category.\(id) entry")
        }
    }

    private func localState(
        source: CaskInstallationSource,
        cask: Cask,
        hasAvailableUpdate: Bool
    ) -> CaskLocalState {
        CaskLocalState(
            installationSource: source,
            externalVersion: nil,
            homebrewAppVersion: nil,
            adoptionPlan: CaskAdoptionPlan.make(
                installationSource: source,
                installedVersion: nil,
                homebrewVersion: cask.displayVersion,
                installedCaskTokens: [],
                conflictingCaskTokens: []
            ),
            externalCLIPath: nil,
            uninstallAvailability: source == .homebrew
                ? .available
                : .unavailable(reason: "Adopt first"),
            hasAvailableUpdate: hasAvailableUpdate,
            isOutdated: hasAvailableUpdate,
            isZombie: false,
            canOpen: true,
            packageApplications: [],
            isIPhoneIPadApp: false,
            retirement: nil,
            foreignInstallationSource: nil
        )
    }

    @MainActor
    func test_projector_builds_library_and_route_from_explicit_values() {
        let installed = makeCask("installed")
        let adoptable = makeCask("adoptable")
        let input = CatalogLibraryProjectionInput(
            casks: [installed, adoptable],
            installedOnlyCasks: [],
            retiredCasks: [],
            localStates: [
                installed.token: localState(
                    source: .homebrew,
                    cask: installed,
                    hasAvailableUpdate: true
                ),
                adoptable.token: localState(
                    source: .externalApplication,
                    cask: adoptable,
                    hasAvailableUpdate: false
                )
            ],
            categoryMappings: [
                installed.token: TokenCategoryMapping(
                    primary: "utilities",
                    secondary: []
                )
            ],
            officialTwins: [],
            adoptIgnoredTokens: []
        )

        let library = CatalogProjector.makeLibrary(from: input)
        let filtered = CatalogProjector.makeFiltered(from: CatalogFilteredProjectionInput(
            casks: input.casks,
            tapCasks: [],
            retiredCasks: [],
            library: library,
            selectedSidebar: .library(.updates),
            searchText: "",
            sortOption: .nameAZ,
            downloadCounts: [:],
            recentTokens: [],
            addedDates: [:],
            installedDates: [:],
            searchKeys: [:],
            nameRanks: [:],
            savedCasks: [],
            savedDates: [:]
        ))

        XCTAssertEqual(library.installedCasks.map(\.token), ["installed", "adoptable"])
        XCTAssertEqual(library.adoptableCasks.map(\.token), ["adoptable"])
        XCTAssertEqual(library.categoryCounts, ["utilities": 1])
        XCTAssertEqual(filtered.map(\.token), ["installed"])
    }

    @MainActor
    private func alternatingCategories(for casks: [Cask]) -> CategoryService {
        let categories = CategoryService()
        categories.applyData(CaskCategoryData(
            version: 1,
            generatedDate: "2026-07-25",
            releaseTag: nil,
            categories: [
                "even": CategoryDefinition(displayName: "Even", icon: "2.circle"),
                "odd": CategoryDefinition(displayName: "Odd", icon: "1.circle")
            ],
            tokenToCategory: Dictionary(
                uniqueKeysWithValues: casks.enumerated().map { index, cask in
                    let category = index.isMultiple(of: 2) ? "even" : "odd"
                    return (cask.token, TokenCategoryMapping(primary: category, secondary: []))
                }
            ),
            iconTokens: nil
        ))
        return categories
    }

    @MainActor
    func test_sort_options_order_by_downloads_name_and_added_date() async {
        let recent = RecentlyAddedService()
        recent.addedDates = [
            "bravo": dateString(daysAgo: 1),
            "alpha": dateString(daysAgo: 50)
        ]
        let (vm, _) = await makeSUT(
            casks: [makeCask("alpha"), makeCask("charlie"), makeCask("bravo")],
            analytics: [("bravo", "300"), ("alpha", "200"), ("charlie", "100")],
            recentlyAdded: recent
        )

        vm.sortOption = .mostPopular
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["bravo", "alpha", "charlie"])

        vm.sortOption = .nameAZ
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "bravo", "charlie"])

        vm.sortOption = .nameZA
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["charlie", "bravo", "alpha"])

        vm.sortOption = .newest
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["charlie", "bravo", "alpha"])

        vm.sortOption = .oldest
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "bravo", "charlie"])
    }

    @MainActor
    func test_library_pages_apply_their_default_sorts() async {
        XCTAssertEqual(
            SortOption.installed,
            [.recentlyInstalled, .mostPopular, .nameAZ, .nameZA]
        )

        let local = await makePlatformResolvedHomebrew(defaults: makeScratchDefaults("library-sort-defaults"))
        seedAlphaInstalledBeforeZulu(in: local)
        let (vm, _) = await makeSUT(
            casks: [
                makeCask("alpha", version: "2.0"),
                makeCask("zulu", version: "2.0"),
                makeCask("able", appNames: ["Able.app"]),
                makeCask("bravo", appNames: ["Bravo.app"])
            ],
            localHomebrew: local
        )
        updateInstallationSnapshot(of: local) {
            $0.externalApplicationOwners = [
                "able": makeDetectedApplication("Able.app"),
                "bravo": makeDetectedApplication("Bravo.app")
            ]
        }

        vm.selectedSidebar = .library(.installed)
        XCTAssertEqual(vm.sortOption, .recentlyInstalled)
        await vm.projectionsSettled()
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["zulu", "alpha"])
        XCTAssertEqual(vm.filteredExternallyManagedCasks.map(\.token), ["able", "bravo"])

        vm.selectedSidebar = .library(.updates)
        XCTAssertEqual(vm.sortOption, .nameAZ)
        await vm.projectionsSettled()
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "zulu"])

        vm.selectedSidebar = .library(.adopt)
        XCTAssertEqual(vm.sortOption, .nameAZ)
        await vm.projectionsSettled()
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["able", "bravo"])
    }

    @MainActor
    private func seedAlphaInstalledBeforeZulu(in local: LocalHomebrewService) {
        let now = Date()
        updateInstallationSnapshot(of: local) {
            $0.installedCasks = [
                "alpha": LocalCaskInstallation(
                    token: "alpha",
                    installedVersion: "1.0",
                    installedAt: now.addingTimeInterval(-86_400),
                    appBundleNames: [], tap: "homebrew/cask"
                ),
                "zulu": LocalCaskInstallation(
                    token: "zulu",
                    installedVersion: "1.0",
                    installedAt: now,
                    appBundleNames: [], tap: "homebrew/cask"
                )
            ]
        }
    }

    @MainActor
    func test_repeated_catalog_projection_performance() async {
        let itemCount = 1_500
        let casks = (0..<itemCount).map { makeCask("app-\($0)") }
        let analytics = (0..<itemCount).map { ("app-\($0)", "\($0 + 1)") }
        let (vm, _) = await makeSUT(casks: casks, analytics: analytics)
        var checksum = 0

        measure(metrics: [XCTClockMetric()]) {
            var iterationChecksum = 0
            for _ in 0..<20 {
                iterationChecksum += vm.filteredCasks.count
                iterationChecksum += vm.installedCount
                iterationChecksum += vm.updatesCount
                iterationChecksum += vm.adoptableCasks.count
                iterationChecksum += vm.categoryCounts.count
            }
            checksum = iterationChecksum
        }

        XCTAssertEqual(checksum, itemCount * 20)
    }

    @MainActor
    func test_repeated_sidebar_projection_performance() async {
        let itemCount = 1_500
        let casks = (0 ..< itemCount).map { makeCask("app-\($0)") }
        let analytics = (0 ..< itemCount).map { ("app-\($0)", "\($0 + 1)") }
        let categories = alternatingCategories(for: casks)
        let (vm, _) = await makeSUT(
            casks: casks,
            analytics: analytics,
            categories: categories
        )
        let routes: [SidebarSelection] = [
            .discover(.browse),
            .category("even"),
            .library(.installed),
            .library(.adopt),
            .category("odd"),
            .discover(.recentlyAdded)
        ]
        for route in routes {
            vm.selectedSidebar = route
            _ = vm.filteredCasks.count
        }
        var checksum = 0

        measure(metrics: [XCTClockMetric()]) {
            var iterationChecksum = 0
            for _ in 0 ..< 20 {
                for route in routes {
                    vm.selectedSidebar = route
                    iterationChecksum += vm.filteredCasks.count
                }
            }
            checksum = iterationChecksum
        }

        XCTAssertEqual(checksum, itemCount * 40)
    }

    func test_bounded_memoization_reuses_multiple_keys_and_evicts_lru() {
        let cache = BoundedMemoizedValues<Int, String>(capacity: 2)
        var buildCount = 0
        func value(for key: Int) -> String {
            cache.value(for: key) {
                buildCount += 1
                return "value-\(key)"
            }
        }

        XCTAssertEqual(value(for: 1), "value-1")
        XCTAssertEqual(value(for: 2), "value-2")
        XCTAssertEqual(value(for: 1), "value-1")
        XCTAssertEqual(buildCount, 2)

        XCTAssertEqual(value(for: 3), "value-3")
        XCTAssertEqual(value(for: 2), "value-2")
        XCTAssertEqual(buildCount, 4)
    }

    @MainActor
    func test_cached_projections_invalidate_for_each_catalog_dependency() async {
        let local = await makePlatformResolvedHomebrew(
            defaults: makeScratchDefaults("projection-invalidation")
        )
        let categories = CategoryService()
        let recentlyAdded = RecentlyAddedService()
        let cask = makeCask("example", version: "2.0")
        let (vm, _) = await makeSUT(
            casks: [cask],
            categories: categories,
            recentlyAdded: recentlyAdded,
            localHomebrew: local
        )

        await vm.projectionsSettled()
        XCTAssertEqual(vm.installedCount, 0)
        updateInstalledCask(installation(cask.token, version: "1.0"), in: local)
        await vm.projectionsSettled()
        XCTAssertEqual(vm.installedCount, 1)
        XCTAssertEqual(vm.updatesCount, 1)

        vm.selectedSidebar = .discover(.recentlyAdded)
        XCTAssertTrue(vm.filteredCasks.isEmpty)
        recentlyAdded.addedDates[cask.token] = dateString(daysAgo: 1)
        await vm.projectionsSettled()
        XCTAssertEqual(vm.filteredCasks.map(\.token), [cask.token])

        vm.selectedSidebar = .category("utilities")
        XCTAssertTrue(vm.filteredCasks.isEmpty)
        categories.applyData(CaskCategoryData(
            version: 1,
            generatedDate: "2026-07-25",
            releaseTag: nil,
            categories: [
                "utilities": CategoryDefinition(displayName: "Utilities", icon: "wrench")
            ],
            tokenToCategory: [
                cask.token: TokenCategoryMapping(primary: "utilities", secondary: [])
            ],
            iconTokens: nil
        ))
        await vm.projectionsSettled()
        XCTAssertEqual(vm.filteredCasks.map(\.token), [cask.token])
        XCTAssertEqual(vm.categoryCounts["utilities"], 1)
    }
}

extension CaskCatalogSortTests {
    @MainActor
    func test_identity_only_metadata_update_and_revocation_do_not_require_new_category_date() throws {
        let service = CategoryService()
        let legacy = Data(#"{"version":2,"generatedDate":"2026-09-05","categories":{},"tokenToCategory":{}}"#.utf8)
        var catalog = try JSONDecoder().decode(CaskCategoryData.self, from: legacy)
        service.applyData(catalog)
        catalog.appIdentities = ["mail": [CaskAppIdentity(bundleName: "Mail.app", bundleIdentifier: "org.example.mail")]]
        catalog.metadataUpdatedAt = "2026-09-06T10:00:00.000000+00:00"
        service.applyRemoteData(catalog)
        XCTAssertEqual(service.appIdentities["mail"]?.first?.bundleIdentifier, "org.example.mail")
        let cask = makeCask("mail", appNames: ["Mail.app"])
        let enriched = service.addingAppIdentities(to: [cask])[0]
        XCTAssertEqual(enriched.applicationBundleIdentifiers, ["org.example.mail"])
        XCTAssertTrue(service.addingAppIdentities(to: [makeCask("mail", appNames: ["Different.app"])])[0]
            .applicationBundleIdentifiers.isEmpty)
        catalog.appIdentities = [:]
        catalog.metadataUpdatedAt = "2026-09-06T11:00:00.000000+00:00"
        service.applyRemoteData(catalog)
        XCTAssertTrue(service.addingAppIdentities(to: [enriched])[0].applicationBundleIdentifiers.isEmpty)
        catalog.appIdentities = ["mail": [CaskAppIdentity(bundleName: "Mail.app", bundleIdentifier: "org.example.stale")]]
        catalog.metadataUpdatedAt = "2026-09-06T09:00:00.000000+00:00"
        service.applyRemoteData(catalog)
        XCTAssertTrue(service.appIdentities.isEmpty)
    }

    @MainActor
    func test_catalog_identities_reject_malformed_identifiers_and_unrelated_bundle_names() throws {
        let categories = CategoryService()
        let data = Data(#"{"version":2,"generatedDate":"2026-09-05","categories":{},"tokenToCategory":{}}"#.utf8)
        var catalog = try JSONDecoder().decode(CaskCategoryData.self, from: data)
        let invalid = ["", " padded", "two  spaces", "path/app", "trailing\n", ".leading", "double..dot"]
        catalog.appIdentities = ["blockbench": invalid.map {
            CaskAppIdentity(bundleName: "Blockbench.app", bundleIdentifier: $0)
        } + [CaskAppIdentity(bundleName: "Unrelated.app", bundleIdentifier: "blockbench")]]
        categories.applyData(catalog)
        let cask = makeCask("blockbench", appNames: ["Blockbench.app"])
        XCTAssertTrue(categories.addingAppIdentities(to: [cask])[0].applicationBundleIdentifiers.isEmpty)
    }

    @MainActor
    func test_catalog_identity_applies_when_caskflow_cases_the_app_name_differently() throws {
        let categories = CategoryService()
        let data = Data(#"{"version":2,"generatedDate":"2026-09-05","categories":{},"tokenToCategory":{}}"#.utf8)
        var catalog = try JSONDecoder().decode(CaskCategoryData.self, from: data)
        catalog.appIdentities = ["apipost": [CaskAppIdentity(bundleName: "ApiPost.app", bundleIdentifier: "com.apipost.desktop")]]
        categories.applyData(catalog)

        let cask = categories.addingAppIdentities(to: [makeCask("apipost", appNames: ["Apipost.app"])])[0]

        XCTAssertEqual(cask.applicationBundleIdentifiers, ["com.apipost.desktop"])
    }

    @MainActor
    func test_catalog_fetch_registers_manifest_identity_with_the_real_app_scanner() async throws {
        for (token, name, identifier, store) in [
            ("example", "Example.app", "org.example.mail", true),
            ("blockbench", "Blockbench.app", "blockbench", false),
            ("bria", "Bria.app", "com.CounterPath_Corporation.Bria", false),
            ("youtube-to-mp3", "YouTube to MP3.app", "com.mediahuman.YouTube to MP3", false),
            ("aigcpanel", "AigcPanel.app", "AigcPanel", false)
        ] {
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("manifest-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: root) }
            try makeApplicationBundle(in: root, named: name, bundleIdentifier: identifier, macAppStoreReceipt: store)
            let local = LocalHomebrewService(defaults: makeScratchDefaults("manifest-scanner")) {
                $0.applicationDirectories = [root]
            }
            let categories = CategoryService()
            let data = Data("""
            {"version":2,"generatedDate":"2026-09-05","categories":{},"tokenToCategory":{},
             "appIdentities":{"\(token)":[{"bundleName":"\(name)","bundleIdentifier":"\(identifier)"}]}}
            """.utf8)
            categories.applyData(try JSONDecoder().decode(CaskCategoryData.self, from: data))
            let api = MockBrewAPIClient()
            api.casks = [makeCask(token, appNames: [name])]
            let vm = makeViewModel(api: api, categories: categories, localHomebrew: local)

            await vm.fetchCasks()

            XCTAssertEqual(vm.casks.first?.applicationBundleIdentifiers, [identifier])
            let state = local.localState(for: vm.casks[0])
            XCTAssertEqual(state.installationSource, store ? .macAppStore : .externalApplication)
            XCTAssertEqual(state.isAdoptable, !store)
        }
    }
}
