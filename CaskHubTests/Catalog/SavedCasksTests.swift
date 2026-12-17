//
//  SavedCasksTests.swift
//  CaskHubTests
//
//  Created by therustyrobot on 19/11/2026.
//

@testable import CaskHub
import SwiftUI
import XCTest

@MainActor
final class SavedCasksTests: XCTestCase {
    private func makeSavedSUT(
        _ casks: [Cask]? = nil,
        defaults: UserDefaults = makeScratchDefaults(),
        local: LocalHomebrewService? = nil
    ) async -> (vm: CaskCatalogViewModel, local: LocalHomebrewService) {
        let local = local ?? LocalHomebrewService(defaults: defaults)
        let casks = casks ?? [makeCask("alpha"), makeCask("bravo"), makeCask("charlie")]
        let (vm, _) = await makeSUT(casks: casks, localHomebrew: local)
        vm.selectedSidebar = .library(.saved)
        return (vm, local)
    }

    private func makeHomebrewSavedSUT(
        official: [Cask],
        taps: [String: [String]] = [:]
    ) async -> (vm: CaskCatalogViewModel, local: LocalHomebrewService) {
        let index = makeTapIndex(taps, source: { "cask \"\($0)\" do\n  name \"\($0)\"\nend\n" })
        let local = LocalHomebrewService(defaults: makeScratchDefaults("saved-homebrew-\(UUID().uuidString)")) {
            $0.softwareScanner = MutableInstalledSoftwareScanner()
            $0.brewBinaryProvider = { nil }
            $0.brewVersionProvider = { "test" }
            $0.homebrewOutdatedProvider = { HomebrewOutdatedReport(upgradable: [], pinned: []) }
            $0.tapIndexProvider = { index }
        }
        let api = MockBrewAPIClient()
        api.casks = official
        let vm = makeViewModel(api: api, localHomebrew: local)
        await local.refresh()
        await vm.fetchCasks()
        await vm.refreshTaps()
        vm.selectedSidebar = .library(.saved)
        await vm.projectionsSettled()
        return (vm, local)
    }

    func test_saved_page_follows_saves_and_unsaves_and_survives_relaunch() async {
        let defaults = makeScratchDefaults("saved-persist")
        let (vm, local) = await makeSavedSUT(defaults: defaults)
        XCTAssertTrue(vm.filteredCasks.isEmpty)

        local.savedCasks.setSaved("charlie", true)
        local.savedCasks.setSaved("alpha", true)

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "charlie"])
        XCTAssertEqual(vm.savedCasks.count, 2)
        XCTAssertEqual(
            Set(LocalHomebrewService(defaults: defaults).savedCasks.savedDates.keys), ["alpha", "charlie"],
            "saved list survives relaunch"
        )

        local.savedCasks.setSaved("alpha", false)

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["charlie"])
        XCTAssertEqual(Set(LocalHomebrewService(defaults: defaults).savedCasks.savedDates.keys), ["charlie"])
    }

    func test_saved_page_lists_the_most_recently_saved_first() async {
        let defaults = makeScratchDefaults("saved-recent")
        let now = Date()
        defaults.set(
            [
                "alpha": now.addingTimeInterval(-300),
                "bravo": now.addingTimeInterval(-100),
                "charlie": now.addingTimeInterval(-200)
            ],
            forKey: "savedCaskReferences"
        )
        let (vm, local) = await makeSavedSUT(defaults: defaults)

        XCTAssertEqual(vm.sortOption, .recentlySaved)
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["bravo", "charlie", "alpha"])

        local.savedCasks.setSaved("alpha", false)
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["bravo", "charlie"])
        local.savedCasks.setSaved("alpha", true)

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "bravo", "charlie"], "saving again moves it to the top")
    }

    func test_saves_stored_as_a_plain_list_carry_over_behind_newer_saves() async {
        let defaults = makeScratchDefaults("saved-legacy")
        defaults.set(["charlie", "alpha"], forKey: "savedCaskReferences")
        let (vm, local) = await makeSavedSUT(defaults: defaults)
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha", "charlie"])

        local.savedCasks.setSaved("bravo", true)

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["bravo", "alpha", "charlie"])
        XCTAssertEqual(
            Set(LocalHomebrewService(defaults: defaults).savedCasks.savedDates.keys), ["alpha", "bravo", "charlie"]
        )
    }

    func test_saved_references_missing_from_the_catalog_are_not_listed_or_counted() async {
        let (vm, local) = await makeSavedSUT()

        local.savedCasks.setSaved("ghost-app", true)
        local.savedCasks.setSaved("bravo", true)

        XCTAssertEqual(vm.savedCasks.map(\.token), ["bravo"])
        XCTAssertEqual(vm.filteredCasks.map(\.token), ["bravo"])
        XCTAssertTrue(local.savedCasks.isSaved("ghost-app"), "a cask that returns to the catalog is still saved")
    }

    func test_saved_page_search_only_matches_saved_casks() async {
        let (vm, local) = await makeSavedSUT([makeCask("alpha-one"), makeCask("alpha-two"), makeCask("bravo")])
        local.savedCasks.setSaved("alpha-two", true)
        local.savedCasks.setSaved("bravo", true)

        vm.searchText = "alpha"

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["alpha-two"])
    }

    func test_a_saved_cask_that_is_later_retired_stays_on_the_saved_page() async {
        let retired = Cask.preview(token: "old-tool", disabled: true)
        let (vm, local) = await makeSavedSUT([makeCask("alpha"), retired])

        local.savedCasks.setSaved("old-tool", true)

        XCTAssertEqual(vm.filteredCasks.map(\.token), ["old-tool"])
    }

    func test_a_tap_cask_and_its_official_namesake_are_saved_independently() async {
        let (vm, local) = await makeHomebrewSavedSUT(official: [makeCask("foo")], taps: ["user/tap": ["foo"]])

        local.savedCasks.setSaved("user/tap/foo", true)
        XCTAssertEqual(vm.filteredCasks.map(\.id), ["user/tap/foo"])

        local.savedCasks.setSaved("foo", true)
        XCTAssertEqual(Set(vm.filteredCasks.map(\.id)), ["foo", "user/tap/foo"])

        local.savedCasks.setSaved("user/tap/foo", false)
        XCTAssertEqual(vm.filteredCasks.map(\.id), ["foo"])
        XCTAssertEqual(Set(LocalHomebrewService(defaults: local.defaults).savedCasks.savedDates.keys), ["foo"])
    }

    func test_a_saved_cask_stays_on_the_saved_page_once_installed() async throws {
        let (vm, local) = await makeHomebrewSavedSUT(official: [makeCask("alpha"), makeCask("bravo")])
        local.savedCasks.setSaved("alpha", true)

        updateInstalledCask(installation("alpha", version: "1.0"), in: local)
        await vm.projectionsSettled()

        XCTAssertEqual(vm.filteredCasks.map(\.id), ["alpha"])
        let alpha = try XCTUnwrap(vm.catalogCask(for: "alpha"))
        XCTAssertTrue(vm.localState(for: alpha).isHomebrewInstalled)
        XCTAssertEqual(vm.installedCasks.map(\.id), ["alpha"])
    }

    func test_toggling_a_save_does_not_change_other_pages() async {
        let (vm, local) = await makeSavedSUT()
        vm.selectedSidebar = .library(.updates)
        let before = vm.filteredCasks.map(\.token)

        local.savedCasks.setSaved("alpha", true)

        XCTAssertEqual(vm.filteredCasks.map(\.token), before)
    }

    func test_saved_page_renders_empty_and_populated_in_grid_and_list() async {
        let local = LocalHomebrewService(defaults: makeScratchDefaults("saved-render"))
        let categories = CategoryService()
        let (vm, _) = await makeSavedSUT(local: local)
        renderInWindow(vm, categories: categories, local: local)

        let storedViewMode = UserDefaults.standard.string(forKey: "viewMode")
        addTeardownBlock { @MainActor in
            UserDefaults.standard.set(storedViewMode, forKey: "viewMode")
        }

        local.savedCasks.setSaved("alpha", true)
        for mode in [ViewMode.grid, .list] {
            UserDefaults.standard.set(mode.rawValue, forKey: "viewMode")
            let window = renderInWindow(vm, categories: categories, local: local)
            XCTAssertNotNil(window.contentView)
        }
    }
}
