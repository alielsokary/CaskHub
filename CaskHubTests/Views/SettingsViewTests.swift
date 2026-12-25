//
//  SettingsViewTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 16/07/2026.
//

@testable import CaskHub
import SwiftUI
import Synchronization
import XCTest

@MainActor
private final class BackgroundUpdateCheckerSpy: BackgroundUpdateChecking {
    let automaticallyChecksForUpdates: Bool
    private(set) var checkCount = 0

    init(automaticallyChecksForUpdates: Bool) {
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
    }

    func checkForUpdatesInBackground() {
        checkCount += 1
    }
}

final class SettingsViewTests: XCTestCase {
    @MainActor
    func test_general_settings_model_routes_login_and_permission_adapters() async {
        let login = LoginItemManagerSpy(isEnabled: false)
        let permission = AppManagementPermissionProviderSpy(status: .granted)
        let model = GeneralSettingsModel(
            loginItemManager: login,
            permissionProvider: permission
        )

        model.setLaunchAtLogin(true)
        await model.refreshAppManagement()
        model.openAppManagementSettings()

        XCTAssertTrue(model.launchAtLogin)
        XCTAssertEqual(login.requestedValues, [true])
        XCTAssertEqual(model.appManagement, .granted)
        XCTAssertEqual(permission.openCount, 1)
    }

    @MainActor
    func test_homebrew_location_model_rejects_incompatible_and_invalid_paths() async {
        let settings = HomebrewSettingsSpy(customBrewPrefix: "/usr/local")
        let resolver = HomebrewLocationResolverStub(prefixes: [
            "/opt/homebrew": "/opt/homebrew",
            "/opt/homebrew/bin/brew": "/opt/homebrew",
            "/usr/local": "/usr/local",
            "/selected": "/resolved",
            "/resolved/bin/brew": "/resolved"
        ])
        let model = HomebrewLocationSettingsModel(
            settings: settings,
            resolver: resolver,
            machineIsAppleSilicon: true
        )

        XCTAssertEqual(model.selection, .intel)
        XCTAssertTrue(model.invalidSelection)
        XCTAssertEqual(model.customPathField, "/opt/homebrew/bin/brew")

        await model.applyChoice(.intel)
        XCTAssertTrue(model.invalidSelection)
        XCTAssertTrue(settings.appliedPrefixes.isEmpty)

        await model.applyChoice(.appleSilicon)
        XCTAssertFalse(model.invalidSelection)
        XCTAssertEqual(settings.appliedPrefixes, ["/opt/homebrew"])
        XCTAssertEqual(model.customPathField, "/opt/homebrew/bin/brew")

        model.selection = .custom
        model.customPathField = "/invalid"
        model.validateCustomPath()
        XCTAssertTrue(model.invalidSelection)
        await model.applyTypedPath()
        XCTAssertTrue(model.invalidSelection)
        XCTAssertEqual(model.customPathField, "/invalid")
        XCTAssertEqual(settings.appliedPrefixes, ["/opt/homebrew"])

        await model.applySelection(URL(fileURLWithPath: "/selected"))
        XCTAssertFalse(model.invalidSelection)
        XCTAssertEqual(settings.appliedPrefixes, ["/opt/homebrew", "/resolved"])
        XCTAssertEqual(model.customPathField, "/resolved/bin/brew")

        model.customPathField = "  "
        await model.applyTypedPath()
        XCTAssertTrue(model.invalidSelection)
        XCTAssertEqual(settings.appliedPrefixes, ["/opt/homebrew", "/resolved"])
    }

    @MainActor
    func test_custom_homebrew_path_validates_on_each_edit_without_saving() {
        let settings = HomebrewSettingsSpy(customBrewPrefix: nil)
        let resolver = HomebrewLocationResolverStub(prefixes: [
            "/opt/homebrew": "/opt/homebrew",
            "/opt/homebrew/bin/brew": "/opt/homebrew"
        ])
        let model = HomebrewLocationSettingsModel(
            settings: settings,
            resolver: resolver,
            machineIsAppleSilicon: true
        )

        XCTAssertEqual(model.customPathField, "/opt/homebrew/bin/brew")
        model.selection = .custom
        model.validateCustomPath()
        XCTAssertFalse(model.invalidSelection)

        model.customPathField.append("x")
        model.validateCustomPath()

        XCTAssertTrue(model.invalidSelection)
        XCTAssertTrue(settings.appliedPrefixes.isEmpty)
    }

    @MainActor
    func test_application_directory_model_expands_tilde_rejects_missing_and_resets() async throws {
        let settings = HomebrewSettingsSpy(customBrewPrefix: nil)
        let model = ApplicationDirectorySettingsModel(settings: settings)
        XCTAssertEqual(model.field, "/Applications")
        XCTAssertFalse(model.isOverridden)

        model.field = "~/CaskHubTestNoSuchFolder-\(UUID().uuidString)"
        model.validate()
        XCTAssertTrue(model.isInvalid)
        await model.applyTypedPath()
        XCTAssertTrue(settings.appliedDirectories.isEmpty)

        model.field = "Applications"
        model.validate()
        XCTAssertTrue(model.isInvalid, "relative paths are rejected")

        model.field = " ~ "
        await model.applyTypedPath()
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        XCTAssertEqual(settings.appliedDirectories.last??.path, home)
        XCTAssertEqual(model.field, home)
        XCTAssertTrue(model.isOverridden)
        XCTAssertFalse(model.isInvalid)

        await model.applyTypedPath()
        XCTAssertEqual(settings.appliedDirectories.count, 1, "an unchanged path is not reapplied")

        model.field = "~/CaskHubTestNoSuchFolder-\(UUID().uuidString)"
        await model.applyOnFocusLoss()
        XCTAssertEqual(model.field, home, "a bad path reverts to the saved one")
        XCTAssertFalse(model.isInvalid)
        XCTAssertEqual(settings.appliedDirectories.count, 1)

        await model.reset()
        XCTAssertNil(settings.appliedDirectories.last ?? nil)
        XCTAssertEqual(model.field, "/Applications")
        XCTAssertFalse(model.isOverridden)
    }

    func test_homebrew_standard_paths_match_machine_architecture() {
        let appleSiliconBrewURL = URL(fileURLWithPath: "/opt/homebrew/bin/brew")
        let intelBrewURL = URL(fileURLWithPath: "/usr/local/bin/brew")
        let intelRepositoryBrewURL = URL(
            fileURLWithPath: "/usr/local/Homebrew/bin/brew"
        )
        XCTAssertTrue(HomebrewLocator.isCompatible(
            brewURL: appleSiliconBrewURL,
            machineIsAppleSilicon: true
        ))
        XCTAssertFalse(HomebrewLocator.isCompatible(
            brewURL: intelBrewURL,
            machineIsAppleSilicon: true
        ))
        XCTAssertFalse(HomebrewLocator.isCompatible(
            brewURL: intelRepositoryBrewURL,
            machineIsAppleSilicon: true
        ))
        XCTAssertFalse(HomebrewLocator.isCompatible(
            brewURL: appleSiliconBrewURL,
            machineIsAppleSilicon: false
        ))
        XCTAssertTrue(HomebrewLocator.isCompatible(
            brewURL: intelBrewURL,
            machineIsAppleSilicon: false
        ))
    }

    @MainActor
    func test_launch_check_respects_automatic_update_preference() {
        let enabled = BackgroundUpdateCheckerSpy(automaticallyChecksForUpdates: true)
        let disabled = BackgroundUpdateCheckerSpy(automaticallyChecksForUpdates: false)

        UpdaterService.checkForUpdatesOnLaunch(using: enabled)
        UpdaterService.checkForUpdatesOnLaunch(using: disabled)

        XCTAssertEqual(enabled.checkCount, 1)
        XCTAssertEqual(disabled.checkCount, 0)
    }

    @MainActor
    func test_updater_start_gate_runs_start_and_check_once_in_order() {
        var gate = UpdaterStartGate()
        var actions: [String] = []

        gate.run(
            start: { actions.append("start") },
            check: { actions.append("check") }
        )
        gate.run(
            start: { actions.append("start") },
            check: { actions.append("check") }
        )

        XCTAssertEqual(actions, ["start", "check"])
    }

    @MainActor
    func test_staged_update_not_pending_when_automatic_checks_disabled() {
        var gate = StagedUpdateGate()
        gate.updateStaged(automaticChecksEnabled: false)

        XCTAssertFalse(gate.pending)
        XCTAssertFalse(gate.consumeResume(canCheck: true))
    }

    @MainActor
    func test_staged_update_resumes_once_after_session_ends() {
        var gate = StagedUpdateGate()
        gate.updateStaged(automaticChecksEnabled: true)

        XCTAssertTrue(gate.pending)
        // Session still in progress: checkForUpdates() would be a no-op, so hold.
        XCTAssertFalse(gate.consumeResume(canCheck: false))
        // Session ended: resume exactly once.
        XCTAssertTrue(gate.consumeResume(canCheck: true))
        XCTAssertFalse(gate.consumeResume(canCheck: true))
        XCTAssertFalse(gate.pending)
    }

    @MainActor
    func test_no_resume_without_a_staged_update() {
        var gate = StagedUpdateGate()

        XCTAssertFalse(gate.consumeResume(canCheck: true))
    }

    @MainActor
    func test_settings_tabs_render() {
        render(AppearanceSettingsView(), width: 460, height: 480)
        render(PrivacySettingsView(), width: 460, height: 480)
        render(GeneralSettingsView().environment(LocalHomebrewService()), width: 460, height: 480)
        render(
            HomebrewSettingsView()
                .environment(LocalHomebrewService()),
            width: 460, height: 480)
    }

    @MainActor
    func test_clear_cache_recreates_empty_icon_directory() async {
        let directory = temporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let cache = ImageCacheService(diskCache: diskCache)

        await cache.clearCache()

        let contents = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertTrue(contents?.allSatisfy { $0.hasPrefix(".") } == true,
                      "expected no cached icons, found: \(contents ?? [])")
    }

    func test_clear_serializes_with_pending_write_and_removes_result() async throws {
        let directory = temporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let generation = await diskCache.currentGeneration()

        async let stored = diskCache.store(
            Data("icon".utf8),
            token: "pending",
            generation: generation,
            fromCaskFlow: true
        )
        async let cleared: Void = diskCache.clear()
        _ = try await(stored, cleared)

        let data = await diskCache.loadData(token: "pending")
        XCTAssertNil(data)
    }

    func test_write_from_before_clear_is_rejected() async throws {
        let directory = temporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let staleGeneration = await diskCache.currentGeneration()

        try await diskCache.clear()
        let stored = try await diskCache.store(
            Data("stale".utf8),
            token: "stale",
            generation: staleGeneration,
            fromCaskFlow: true
        )

        XCTAssertFalse(stored)
        let data = await diskCache.loadData(token: "stale")
        XCTAssertNil(data)
    }

    func test_store_recreates_externally_removed_directory() async throws {
        let directory = temporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let generation = await diskCache.currentGeneration()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.removeItem(at: directory)

        let stored = try await diskCache.store(
            Data("icon".utf8),
            token: "recreated",
            generation: generation,
            fromCaskFlow: true
        )

        XCTAssertTrue(stored)
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path))
    }

    @MainActor
    func test_style_resolution_keeps_upgraders_classic_and_starts_new_installs_native() throws {
        let defaults = makeScratchDefaults()

        XCTAssertEqual(AppStyle.resolveStored(in: defaults) { true }, .classic)
        XCTAssertEqual(defaults.string(forKey: AppStyle.storageKey), "classic")

        defaults.removeObject(forKey: AppStyle.storageKey)
        XCTAssertEqual(AppStyle.resolveStored(in: defaults) { false }, .native)
        XCTAssertEqual(defaults.string(forKey: AppStyle.storageKey), "native")

        XCTAssertEqual(AppStyle.resolveStored(in: defaults) { XCTFail("stored choice wins"); return true }, .native)
    }

    @MainActor
    func test_picking_a_split_card_half_keeps_following_the_system() {
        XCTAssertEqual(AppearanceSettingsView.theme(afterPicking: .light, current: .system), .system)
        XCTAssertEqual(AppearanceSettingsView.theme(afterPicking: .dark, current: .light), .dark)
        XCTAssertEqual(AppearanceSettingsView.theme(afterPicking: .light, current: .dark), .light)
    }

    @MainActor
    func test_appearance_split_cards_fit_the_settings_window_in_both_styles_at_every_text_size() {
        defer { AppStyle.current = .classic }
        for style in AppStyle.allCases {
            AppStyle.current = style
            for size in CatalogTextSize.allCases {
                let host = NSHostingView(
                    rootView: AppearanceSettingsView().environment(\.catalogTextScale, size.scale)
                )
                host.frame = NSRect(x: 0, y: 0, width: 650, height: 560)
                host.layoutSubtreeIfNeeded()
                XCTAssertLessThanOrEqual(host.fittingSize.width, 650, "\(style) \(size)")
            }
        }
    }

    private func temporaryCacheDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("icon-disk-cache-\(UUID().uuidString)", isDirectory: true)
    }
}

final class RequestRecordingProtocol: URLProtocol {
    private static let requestedHosts = Mutex<[String]>([])
    static func reset() { requestedHosts.withLock { $0.removeAll() } }
    static func snapshot() -> [String] { requestedHosts.withLock { $0 } }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        if let host = request.url?.host() {
            Self.requestedHosts.withLock { $0.append(host) }
        }
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }

    override func stopLoading() {}
}

final class ImageCacheManifestGateTests: XCTestCase {
    @MainActor
    private func makeCache() -> ImageCacheService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RequestRecordingProtocol.self]
        return ImageCacheService(session: URLSession(configuration: config))
    }

    @MainActor
    private func cliCask(_ token: String) -> Cask {
        var cask = Cask.preview(token: token)
        cask.artifacts = [ArtifactStanza(keys: ["binary"], adoptionSourcePaths: [])]
        return cask
    }

    @MainActor
    func test_cli_cask_missing_from_manifest_makes_no_request() async {
        let cache = makeCache()
        cache.knownIconTokens = { [] }
        RequestRecordingProtocol.reset()

        let image = await cache.image(for: cliCask("gate-cli-\(UUID().uuidString)"))

        XCTAssertNil(image)
        XCTAssertEqual(RequestRecordingProtocol.snapshot(), [])
    }

    @MainActor
    func test_app_cask_missing_from_manifest_probes_only_appfair() async {
        let cache = makeCache()
        cache.knownIconTokens = { [] }
        RequestRecordingProtocol.reset()

        _ = await cache.image(for: Cask.preview(token: "gate-app-\(UUID().uuidString)"))

        let hosts = RequestRecordingProtocol.snapshot()
        XCTAssertFalse(hosts.isEmpty)
        XCTAssertEqual(Set(hosts), ["github.com"])
    }

    @MainActor
    func test_unknown_manifest_still_probes_caskflow() async {
        let cache = makeCache()
        RequestRecordingProtocol.reset()

        _ = await cache.image(for: cliCask("gate-probe-\(UUID().uuidString)"))

        XCTAssertEqual(RequestRecordingProtocol.snapshot().first, "cdn.jsdelivr.net")
    }

    @MainActor
    func test_vouched_token_retries_a_stale_miss_sooner_than_a_day() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("icon-miss-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let cache = makeCache(diskCache: diskCache)
        let token = "gate-vouched-\(UUID().uuidString)"
        cache.knownIconTokens = { [token] }

        try await seedMiss(token, in: directory, diskCache: diskCache, age: 16 * 60)
        RequestRecordingProtocol.reset()
        _ = await cache.image(for: Cask.preview(token: token))
        XCTAssertEqual(RequestRecordingProtocol.snapshot().first, "cdn.jsdelivr.net")

        try await seedMiss(token, in: directory, diskCache: diskCache, age: 60)
        RequestRecordingProtocol.reset()
        _ = await cache.image(for: Cask.preview(token: token))
        XCTAssertEqual(RequestRecordingProtocol.snapshot(), [])
    }

    @MainActor
    func test_unvouched_token_keeps_the_daily_miss_retry() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("icon-miss-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let diskCache = IconDiskCache(directory: directory)
        let cache = makeCache(diskCache: diskCache)
        let token = "gate-unvouched-\(UUID().uuidString)"
        cache.knownIconTokens = { [] }

        try await seedMiss(token, in: directory, diskCache: diskCache, age: 16 * 60)
        RequestRecordingProtocol.reset()
        _ = await cache.image(for: Cask.preview(token: token))

        XCTAssertEqual(RequestRecordingProtocol.snapshot(), [])
    }

    @MainActor
    private func makeCache(diskCache: IconDiskCache) -> ImageCacheService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [RequestRecordingProtocol.self]
        return ImageCacheService(
            session: URLSession(configuration: config),
            diskCache: diskCache
        )
    }

    private func seedMiss(
        _ token: String,
        in directory: URL,
        diskCache: IconDiskCache,
        age: TimeInterval
    ) async throws {
        try await diskCache.recordMiss(
            token: token,
            generation: diskCache.currentGeneration()
        )
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-age)],
            ofItemAtPath: directory.appendingPathComponent("\(token).miss").path
        )
    }
}

@MainActor
private final class LoginItemManagerSpy: LoginItemManaging {
    private(set) var isEnabled: Bool
    private(set) var requestedValues: [Bool] = []

    init(isEnabled: Bool) {
        self.isEnabled = isEnabled
    }

    func setEnabled(_ enabled: Bool) throws {
        requestedValues.append(enabled)
        isEnabled = enabled
    }
}

@MainActor
private final class AppManagementPermissionProviderSpy:
    AppManagementPermissionProviding {
    let status: AppManagementPermission.Status
    private(set) var openCount = 0

    init(status: AppManagementPermission.Status) {
        self.status = status
    }

    func currentStatus() async -> AppManagementPermission.Status {
        status
    }

    func openSystemSettings() {
        openCount += 1
    }
}

@MainActor
private final class HomebrewSettingsSpy: HomebrewSettingsApplying {
    private(set) var customBrewPrefix: String?
    private(set) var appliedPrefixes: [String?] = []
    private(set) var applicationDirectoryOverride: URL?
    private(set) var appliedDirectories: [URL?] = []

    init(customBrewPrefix: String?) {
        self.customBrewPrefix = customBrewPrefix
    }

    func setCustomBrewPrefix(_ prefix: String?) async {
        appliedPrefixes.append(prefix)
        customBrewPrefix = prefix
    }

    func setApplicationDirectory(_ directory: URL?) async {
        appliedDirectories.append(directory)
        applicationDirectoryOverride = directory
    }
}

private nonisolated struct HomebrewLocationResolverStub: HomebrewLocationResolving {
    let prefixes: [String: String]

    func prefix(from selection: URL) -> String? {
        prefixes[selection.path]
    }
}
