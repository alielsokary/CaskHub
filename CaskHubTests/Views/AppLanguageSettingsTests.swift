//
//  AppLanguageSettingsTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 19/12/2026.
//

@testable import CaskHub
import XCTest

final class AppLanguageSettingsTests: XCTestCase {
    private let localizations = ["zh-Hant", "Base", "en", "es", "ru", "tr", "uk", "zh-Hans"]
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "AppLanguageSettingsTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    @MainActor
    private func makeModel(system: [String], running: String) -> AppLanguageSettingsModel {
        AppLanguageSettingsModel(
            defaults: defaults,
            domain: suiteName,
            localizations: localizations,
            systemLanguages: system,
            runningLanguage: running
        )
    }

    private var storedLanguages: [String]? {
        defaults.persistentDomain(forName: suiteName)?[AppLanguageSettingsModel.preferenceKey] as? [String]
    }

    @MainActor
    func test_languages_use_native_names_sorted_without_base() {
        let model = makeModel(system: ["en-US"], running: "en")

        XCTAssertEqual(
            model.languages.map(\.name),
            ["English", "Español", "Türkçe", "Русский", "Українська", "简体中文", "繁體中文"]
        )
        XCTAssertEqual(model.languages.map(\.code), ["en", "es", "tr", "ru", "uk", "zh-Hans", "zh-Hant"])
    }

    @MainActor
    func test_selection_reads_only_the_app_domain() {
        XCTAssertNil(makeModel(system: ["es-ES"], running: "es").selection)

        defaults.set(["ru"], forKey: AppLanguageSettingsModel.preferenceKey)

        XCTAssertEqual(makeModel(system: ["es-ES"], running: "es").selection, "ru")
    }

    @MainActor
    func test_selecting_a_language_stores_it_and_system_default_removes_it() {
        let model = makeModel(system: ["en-US"], running: "en")

        model.select("tr")
        XCTAssertEqual(storedLanguages, ["tr"])
        XCTAssertEqual(model.selection, "tr")

        model.select(nil)
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?[AppLanguageSettingsModel.preferenceKey])
        XCTAssertNil(model.selection)
    }

    @MainActor
    func test_restart_is_pending_only_when_the_effective_language_changes() {
        let model = makeModel(system: ["en-EG", "ar-EG"], running: "en")
        XCTAssertNil(model.pendingLanguageName)

        model.select("es")
        XCTAssertEqual(model.pendingLanguageName, "Español")
        model.select("en")
        XCTAssertNil(model.pendingLanguageName)
        model.select(nil)
        XCTAssertNil(model.pendingLanguageName)

        defaults.set(["es"], forKey: AppLanguageSettingsModel.preferenceKey)
        let spanish = makeModel(system: ["en-US"], running: "es")
        XCTAssertNil(spanish.pendingLanguageName)
        spanish.select(nil)
        XCTAssertEqual(spanish.pendingLanguageName, "English")
    }

    @MainActor
    func test_unshipped_system_language_resolves_to_english() {
        defaults.set(["en"], forKey: AppLanguageSettingsModel.preferenceKey)
        let model = makeModel(system: ["de-DE"], running: "en")

        model.select(nil)

        XCTAssertNil(model.pendingLanguageName)
    }

    @MainActor
    func test_region_qualified_stored_languages_resolve_to_a_shipped_language() {
        defaults.set(["es-EG"], forKey: AppLanguageSettingsModel.preferenceKey)
        let spanish = makeModel(system: ["en-US"], running: "es")
        XCTAssertEqual(spanish.selection, "es")
        XCTAssertNil(spanish.pendingLanguageName)

        defaults.set(["en_us", "en-EG", "ar-EG"], forKey: AppLanguageSettingsModel.preferenceKey)
        XCTAssertEqual(makeModel(system: ["es-ES"], running: "en").selection, "en")
    }

    func test_general_settings_composes_the_language_section() {
        XCTAssertTrue(String(describing: GeneralSettingsView.Body.self).contains("LanguageSettingsSection"))
    }

    @MainActor
    func test_shipped_bundle_offers_every_language() {
        XCTAssertEqual(
            AppLanguageSettingsModel().languages.map(\.name),
            ["English", "Español", "Português (Brasil)", "Türkçe", "Русский", "Українська", "简体中文", "繁體中文"]
        )
    }
}
