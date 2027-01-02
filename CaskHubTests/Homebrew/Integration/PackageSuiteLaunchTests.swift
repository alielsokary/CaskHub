//
//  PackageSuiteLaunchTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 01/01/2027.
//  Copyright © 2027 BuildingLink. All rights reserved.
//

@testable import CaskHub
import SwiftUI
import XCTest

@MainActor
final class PackageSuiteLaunchTests: XCTestCase {
    private struct Suite {
        let cask: Cask
        let service: LocalHomebrewService
        let launcher: RecordingApplicationLauncher
    }

    private var root: URL!
    private let officeApps = [
        "Microsoft Defender Shim.app", "Microsoft Defender.app", "Microsoft Excel.app", "Microsoft Word.app"
    ]

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = FileManager.default.temporaryDirectory.appendingPathComponent("suite-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
        try super.tearDownWithError()
    }

    func test_open_prefers_the_app_named_after_the_cask() async throws {
        let scenarios = [
            ("RecognizeMe", ["RecognizeMe Settings.app", "RecognizeMe.app"], "RecognizeMe.app"),
            ("digiKam", ["avplayer.app", "digikam.app", "showfoto.app"], "digikam.app"),
            ("BlueStacks", ["BlueStacks Air multi-instance manager.app", "BlueStacks.app"], "BlueStacks.app")
        ]
        for (name, apps, expected) in scenarios {
            let sut = try await makeSuite(name: name, apps: apps)
            sut.service.send(.open(sut.cask))
            XCTAssertEqual(sut.launcher.lastOpenedURL?.lastPathComponent, expected, name)
        }
    }

    func test_open_skips_installer_stubs_and_uninstallers() async throws {
        let scenarios = [
            ("Microsoft Office", ["Microsoft Defender Shim.app", "Microsoft Excel.app"], "Microsoft Excel.app"),
            ("Spyder", ["Spyder 6 Uninstaller.app", "Spyder 6.app"], "Spyder 6.app")
        ]
        for (name, apps, expected) in scenarios {
            let sut = try await makeSuite(name: name, apps: apps)
            sut.service.send(.open(sut.cask))
            XCTAssertEqual(sut.launcher.lastOpenedURL?.lastPathComponent, expected, name)
        }
    }

    func test_suite_offers_each_installed_app_and_opens_the_chosen_one() async throws {
        let sut = try await makeSuite(name: "Microsoft Office", apps: officeApps)
        let applications = sut.service.localState(for: sut.cask).packageApplications
        XCTAssertEqual(applications.map(\.displayName), ["Microsoft Defender", "Microsoft Excel", "Microsoft Word"])

        let word = try XCTUnwrap(applications.last)
        sut.service.send(.openApplication(word, from: sut.cask))
        XCTAssertEqual(sut.launcher.lastOpenedURL?.standardizedFileURL, word.url.standardizedFileURL)
    }

    func test_choosing_an_app_removed_since_the_scan_reports_it_missing() async throws {
        let sut = try await makeSuite(name: "Microsoft Office", apps: officeApps)
        let word = try XCTUnwrap(sut.service.localState(for: sut.cask).packageApplications.last)
        try FileManager.default.removeItem(at: word.url)

        sut.service.send(.openApplication(word, from: sut.cask))
        XCTAssertNil(sut.launcher.lastOpenedURL)
        XCTAssertNotNil(sut.service.actionAlert(for: sut.cask.reference))
    }

    func test_removed_selection_does_not_open_another_copy_with_the_same_name() async throws {
        let sut = try await makeSuite(name: "Microsoft Office", apps: officeApps)
        let word = try XCTUnwrap(sut.service.localState(for: sut.cask).packageApplications.last)
        try FileManager.default.removeItem(at: word.url)
        try makeApplicationBundle(in: otherDirectory, named: word.bundleName, bundleIdentifier: "com.other.word")

        sut.service.send(.openApplication(word, from: sut.cask))

        XCTAssertNil(sut.launcher.lastOpenedURL)
        XCTAssertNotNil(sut.service.actionAlert(for: sut.cask.reference))
    }

    func test_selection_rejects_a_different_bundle_at_the_original_url() async throws {
        let sut = try await makeSuite(name: "Microsoft Office", apps: officeApps)
        let word = try XCTUnwrap(sut.service.localState(for: sut.cask).packageApplications.last)
        try FileManager.default.removeItem(at: word.url)
        try makeApplicationBundle(in: word.url.deletingLastPathComponent(), named: word.bundleName, bundleIdentifier: "com.other.word")

        sut.service.send(.openApplication(word, from: sut.cask))

        XCTAssertNil(sut.launcher.lastOpenedURL)
        XCTAssertNotNil(sut.service.actionAlert(for: sut.cask.reference))
    }

    func test_external_package_opens_non_store_owner_when_store_copy_is_scanned_first() async throws {
        let name = "Microsoft Word.app"
        try makeApplicationBundle(in: otherDirectory, named: name, bundleIdentifier: "com.other.word", macAppStoreReceipt: true)
        let sut = try await makeSuite(name: "Example Suite", apps: [name], external: true)
        let snapshot = sut.service.installationSnapshot
        let owner = try XCTUnwrap(snapshot.externalPackageApplicationOwners[sut.cask.token])
        XCTAssertFalse(owner.isMacAppStore)
        XCTAssertEqual(snapshot.detectedApplicationsByBundleName[name]?.first?.isMacAppStore, true)
        let state = sut.service.localState(for: sut.cask)
        XCTAssertEqual(state.installationSource, .packageInstaller)
        XCTAssertEqual(state.packageApplications, [owner])

        sut.service.send(.openExternal(sut.cask))

        XCTAssertEqual(sut.launcher.lastOpenedURL, owner.url)
    }

    func test_cask_that_declares_its_apps_opens_the_first_one() async throws {
        let sut = try await makeSuite(name: "Suite", apps: ["Writer.app", "Calc.app"], isPackage: false)
        XCTAssertTrue(sut.service.localState(for: sut.cask).packageApplications.isEmpty)
        sut.service.send(.open(sut.cask))
        XCTAssertEqual(sut.launcher.lastOpenedURL?.lastPathComponent, "Writer.app")
    }

    func test_package_installed_outside_homebrew_offers_the_same_choice() async throws {
        let sut = try await makeSuite(name: "Example Suite", apps: officeApps, external: true)
        let state = sut.service.localState(for: sut.cask)
        XCTAssertEqual(state.installationSource, .packageInstaller)
        XCTAssertEqual(state.packageApplications.count, 3)
        sut.service.send(.openExternal(sut.cask))
        XCTAssertEqual(sut.launcher.lastOpenedURL?.lastPathComponent, "Microsoft Defender.app")
    }

    func test_open_menu_beside_update_fits_the_list_action_slot() async throws {
        let sut = try await makeSuite(name: "Microsoft Office", apps: officeApps, version: "2.0")
        XCTAssertTrue(sut.service.localState(for: sut.cask).hasAvailableUpdate)
        let originalStyle = AppStyle.current
        defer { AppStyle.current = originalStyle }
        for style in AppStyle.allCases {
            AppStyle.current = style
            let actions = CaskActionsView(cask: sut.cask, usesIconOnlyOpenAndUpdate: true)
                .environment(sut.service)
                .fixedSize()
            let slot = CGSize(width: CHSize.listActionWidth, height: 100)
            XCTAssertLessThanOrEqual(NSHostingController(rootView: actions).sizeThatFits(in: slot).width, slot.width, "\(style)")
            render(CaskActionsView(cask: sut.cask).environment(sut.service), width: 280, height: 60)
        }
    }

    private var otherDirectory: URL { root.appendingPathComponent("Other") }

    private func makeSuite(
        name: String, apps: [String], isPackage: Bool = true, version: String = "1.0", external: Bool = false
    ) async throws -> Suite {
        let token = name.lowercased().replacingOccurrences(of: " ", with: "-")
        let prefix = root.appendingPathComponent(token)
        let applications = prefix.appendingPathComponent("Applications")
        for app in apps {
            try makeApplicationBundle(in: applications, named: app, bundleIdentifier: "com.example.app")
        }
        if !external { try installPackageCask(token, in: prefix) }
        let launcher = RecordingApplicationLauncher()
        let defaults = makeScratchDefaults("suite-\(UUID().uuidString)")
        defaults.set(prefix.path, forKey: HomebrewLocator.customPrefixKey)
        let service = LocalHomebrewService(defaults: defaults) {
            $0.applicationDirectories = [otherDirectory, applications]
            $0.softwareScanner = HomebrewInstallationScanner(packageReceiptResolver: PackageReceiptResolver { arguments in
                external && arguments == ["--pkgs"] ? "com.example.pkg" : nil
            })
            $0.applicationLauncher = launcher
            $0.brewBinaryProvider = { nil }
            $0.brewVersionProvider = { "test" }
            $0.caskPlatformProvider = { CaskPlatform(tag: "arm64_sequoia") }
            $0.homebrewOutdatedProvider = { nil }
        }
        await service.refresh()
        let (viewModel, _) = await makeSUT(
            casks: [isPackage
                ? makeCask(token, name: name, version: version, packageIdentifiers: ["com.example.pkg"], packageAppNames: apps)
                : makeCask(token, name: name, version: version, appNames: apps)],
            localHomebrew: service
        )
        return Suite(cask: try XCTUnwrap(viewModel.casks.first), service: service, launcher: launcher)
    }

    /// A package cask's receipt names no apps.
    private func installPackageCask(_ token: String, in prefix: URL) throws {
        let caskroom = prefix.appendingPathComponent("Caskroom/\(token)")
        let metadata = caskroom.appendingPathComponent(".metadata")
        let caskfile = metadata.appendingPathComponent("1.0/20270101000000.000/Casks/\(token).json")
        for directory in [caskroom.appendingPathComponent("1.0"), caskfile.deletingLastPathComponent()] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try Data("{}".utf8).write(to: caskfile)
        try Data(#"{"uninstall_artifacts":[{"pkg":["Suite.pkg"]}]}"#.utf8)
            .write(to: metadata.appendingPathComponent("INSTALL_RECEIPT.json"))
    }
}
