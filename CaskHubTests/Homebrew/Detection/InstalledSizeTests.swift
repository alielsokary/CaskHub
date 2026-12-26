//
//  InstalledSizeTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 25/12/2026.
//

@testable import CaskHub
import SwiftUI
import XCTest

@MainActor
final class InstalledSizeTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var applications: URL!
    private var caskroom: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        root = fm.temporaryDirectory.appendingPathComponent("installed-size-\(UUID().uuidString)")
        applications = root.appendingPathComponent("Applications")
        caskroom = root.appendingPathComponent("Caskroom")
        try fm.createDirectory(at: applications, withIntermediateDirectories: true)
        try fm.createDirectory(at: caskroom, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? fm.removeItem(at: root)
        try super.tearDownWithError()
    }

    // MARK: - Apps

    func test_homebrew_app_measures_its_bundle() throws {
        let app = try makeApp("Studio.app")
        let cask = makeCask("studio", appNames: ["Studio.app"])

        XCTAssertEqual(measuredPaths(cask, homebrew("studio", apps: ["Studio.app"])), [app.path])
    }

    func test_homebrew_cask_with_several_apps_measures_each_once() throws {
        let first = try makeApp("One.app")
        let second = try makeApp("Two.app")
        let cask = makeCask("pair", appNames: ["One.app", "Two.app"])

        XCTAssertEqual(measuredPaths(cask, homebrew("pair", apps: ["One.app", "Two.app"])), [first.path, second.path])
    }

    func test_receipt_names_win_over_an_app_the_catalog_renamed() throws {
        let installed = try makeApp("Old.app")
        try makeApp("New.app")
        let cask = makeCask("renamed", appNames: ["New.app"])

        XCTAssertEqual(measuredPaths(cask, homebrew("renamed", apps: ["Old.app"])), [installed.path])
    }

    func test_package_cask_measures_its_app_not_the_leftover_installer() throws {
        let app = try makeApp("Meetings.app")
        try makeVersionFolder("meetings", version: "1.0")
        let cask = makeCask("meetings", packageIdentifiers: ["com.example.meetings"], packageAppNames: ["Meetings.app"])

        XCTAssertEqual(measuredPaths(cask, homebrew("meetings")), [app.path])
    }

    func test_app_store_app_measures_its_bundle() {
        let app = makeDetectedApplication("Notes.app", isMacAppStore: true)
        let snapshot = InstallationSnapshot(installationIndex: CaskInstallationIndex(
            catalogTokens: ["notes"], macAppStoreApplications: ["notes": app], externalCLIPaths: [:], homebrewApplications: [:]
        ))

        XCTAssertEqual(measuredPaths(makeCask("notes", appNames: ["Notes.app"]), snapshot), ["/Applications/Notes.app"])
    }

    func test_external_app_measures_its_bundle() {
        let snapshot = InstallationSnapshot(applications: ApplicationInstallationSnapshot(
            externalAppNames: ["Editor.app"],
            externalApplicationOwners: ["editor": makeDetectedApplication("Editor.app")],
            externalPackageApplicationOwners: [:], macAppStoreAppNames: [], macAppStoreBundleIdentifiers: [:],
            detectedApplications: []
        ))

        XCTAssertEqual(measuredPaths(makeCask("editor", appNames: ["Editor.app"]), snapshot), ["/Applications/Editor.app"])
    }

    func test_external_package_measures_every_installed_app() throws {
        let first = try makeApp("Word.app")
        let second = try makeApp("Sheet.app")
        let cask = makeCask("office", packageIdentifiers: ["com.example.office"])
        let snapshot = InstallationSnapshot(
            externalPackageInstallations: ["office": ExternalPackageInstallation(appBundleNames: ["Word.app", "Sheet.app"])]
        )

        XCTAssertEqual(measuredPaths(cask, snapshot), [first.path, second.path])
    }

    // MARK: - Command-line tools

    func test_homebrew_command_line_tool_measures_its_installed_version_folder() throws {
        try makeVersionFolder("codex", version: "0.9")
        let current = try makeVersionFolder("codex", version: "1.0")

        XCTAssertEqual(measuredPaths(makeCask("codex", binaryNames: ["codex"]), homebrew("codex")), [current.path])
    }

    func test_package_without_an_app_measures_the_files_its_receipts_list() throws {
        try makeVersionFolder("gcm", version: "1.0")
        let share = root.appendingPathComponent("share")
        try fm.createDirectory(at: share.appendingPathComponent("lib"), withIntermediateDirectories: true)
        try Data("tool".utf8).write(to: share.appendingPathComponent("gcm"))
        try Data("library".utf8).write(to: share.appendingPathComponent("lib/core.dylib"))
        try Data("outside".utf8).write(to: root.appendingPathComponent("outside"))
        try fm.createSymbolicLink(
            at: share.appendingPathComponent("alias"), withDestinationURL: share.appendingPathComponent("gcm")
        )
        let receipts = try makeReceipts(
            ["com.example.gcm.core", "com.example.gcm.extra", "com.other.tool"],
            location: share, files: "gcm\nlib/core.dylib\nlib\nalias\ndeleted\n../outside\n"
        )
        let cask = makeCask("gcm", packageIdentifiers: ["com.example.gcm.*"])

        XCTAssertEqual(
            measuredPaths(cask, homebrew("gcm"), receipts: receipts),
            [share.appendingPathComponent("gcm").path, share.appendingPathComponent("lib/core.dylib").path]
        )
    }

    func test_package_without_a_matching_receipt_has_no_size() throws {
        try makeVersionFolder("gcm", version: "1.0")
        let receipts = try makeReceipts(["com.other.tool"], location: root, files: "gcm\n")

        XCTAssertEqual(measuredPaths(makeCask("gcm", packageIdentifiers: ["com.example.gcm"]), homebrew("gcm"), receipts: receipts), [])
    }

    func test_installer_that_leaves_no_tool_in_the_caskroom_has_no_size() throws {
        try makeVersionFolder("flasher", version: "1.0")
        var cask = makeCask("flasher")
        cask.artifacts = [ArtifactStanza(keys: ["command_wrapper"]), ArtifactStanza(keys: ["installer"])]

        XCTAssertEqual(measuredPaths(cask, homebrew("flasher")), [])
    }

    func test_command_line_tool_linked_out_of_the_caskroom_measures_the_linked_folder() throws {
        let version = try makeVersionFolder("gcloud", version: "1.0")
        let shared = root.appendingPathComponent("share/sdk")
        try fm.createDirectory(at: shared, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: version.appendingPathComponent("sdk"), withDestinationURL: shared)
        try Data("inside".utf8).write(to: version.appendingPathComponent("readme"))
        try fm.createSymbolicLink(
            at: version.appendingPathComponent("alias"), withDestinationURL: version.appendingPathComponent("readme")
        )

        XCTAssertEqual(
            measuredPaths(withInstaller(makeCask("gcloud", binaryNames: ["gcloud"])), homebrew("gcloud")),
            [version.path, shared.resolvingSymlinksInPath().path]
        )
    }

    func test_command_line_tool_installed_beside_its_version_measures_the_declared_folder() throws {
        try makeVersionFolder("conda", version: "1.0")
        let base = try makeVersionFolder("conda", version: "base")
        let cask = makeCask(
            "conda", binaryNames: ["conda"], binarySourcePaths: ["$HOMEBREW_PREFIX/Caskroom/conda/base/condabin/conda"]
        )

        XCTAssertEqual(measuredPaths(withInstaller(cask), homebrew("conda")), [base.path])
    }

    func test_declared_folder_of_a_newer_version_falls_back_to_the_installed_one() throws {
        let installed = try makeVersionFolder("compiler", version: "1.0")
        let cask = makeCask(
            "compiler", binaryNames: ["cc"], binarySourcePaths: ["$HOMEBREW_PREFIX/Caskroom/compiler/2.0/bin/cc"]
        )

        XCTAssertEqual(measuredPaths(withInstaller(cask), homebrew("compiler")), [installed.path])
    }

    func test_installer_cask_with_a_receipt_measures_the_files_it_lists() throws {
        try Data("app".utf8).write(to: root.appendingPathComponent("boinc"))
        let receipts = try makeReceipts(["edu.example.boinc"], location: root, files: "boinc\n")
        var cask = makeCask("boinc")
        cask.artifacts = [
            ArtifactStanza(keys: ["installer"]),
            ArtifactStanza(keys: ["uninstall"], packageIdentifiers: ["edu.example.boinc"])
        ]

        XCTAssertEqual(
            measuredPaths(cask, homebrew("boinc"), receipts: receipts), [root.appendingPathComponent("boinc").path]
        )
    }

    func test_external_compiled_tool_measures_its_file() {
        let snapshot = InstallationSnapshot(externalBinaryPaths: ["ls": URL(fileURLWithPath: "/bin/ls")])

        XCTAssertEqual(measuredPaths(makeCask("ls", binaryNames: ["ls"]), snapshot), ["/bin/ls"])
    }

    func test_external_launcher_script_has_no_size() throws {
        let script = root.appendingPathComponent("tool")
        try Data("#!/usr/bin/env node\n".utf8).write(to: script)
        let snapshot = InstallationSnapshot(externalBinaryPaths: ["tool": script])

        XCTAssertEqual(measuredPaths(makeCask("tool", binaryNames: ["tool"]), snapshot), [])
    }

    // MARK: - Nothing to measure

    func test_font_and_uninstalled_casks_have_no_size() throws {
        try makeVersionFolder("font-inter", version: "1.0")
        var font = makeCask("font-inter")
        font.artifacts = [ArtifactStanza(keys: ["font"])]

        XCTAssertEqual(measuredPaths(font, homebrew("font-inter")), [])
        XCTAssertEqual(measuredPaths(makeCask("absent", appNames: ["Absent.app"]), .empty), [])
    }

    // MARK: - Production wiring

    func test_service_adds_up_the_file_sizes_of_every_app() async throws {
        try makeApp("One.app", payload: 40_000)
        try makeApp("Two.app", payload: 60_000)
        let service = makeService()
        updateInstalledCask(LocalCaskInstallation(
            token: "pair", installedVersion: "1.0", installedAt: nil, appBundleNames: ["One.app", "Two.app"], tap: "homebrew/cask"
        ), in: service)

        let size = await service.installedSize(for: makeCask("pair", appNames: ["One.app", "Two.app"]), probe: SystemMaintenanceProbe())

        XCTAssertGreaterThanOrEqual(size, 100_000)
        XCTAssertLessThan(size, 102_000)
    }

    func test_popover_measures_again_when_the_installed_version_changes() async throws {
        let app = try makeApp("Studio.app")
        let cask = makeCask("studio", appNames: ["Studio.app"])
        let service = makeService()
        let probe = RecordingMaintenanceProbe()
        install("1.0", in: service)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 600), styleMask: .borderless, backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: CaskInfoPopover(
            cask: cask, category: nil, downloadMetadataProvider: DownloadMetadataProvider { _ in nil }, sizeProbe: probe
        ).environment(service))
        window.orderFrontRegardless()
        defer { window.close() }

        try await waitUntil { probe.measuredURLs.count == 1 }
        XCTAssertEqual(probe.measuredURLs.map(\.standardizedFileURL.path), [app.standardizedFileURL.path])

        install("2.0", in: service)
        try await waitUntil { probe.measuredURLs.count == 2 }
    }

    // MARK: - Helpers

    private func install(_ version: String, in service: LocalHomebrewService) {
        updateInstalledCask(LocalCaskInstallation(
            token: "studio", installedVersion: version, installedAt: nil, appBundleNames: ["Studio.app"], tap: "homebrew/cask"
        ), in: service)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(10)
        while !condition() {
            guard Date.now < deadline else { return XCTFail("Condition was never met") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func makeService() -> LocalHomebrewService {
        let directory: URL = applications
        return LocalHomebrewService(defaults: makeScratchDefaults("installed-size")) {
            $0.applicationDirectories = [directory]
            $0.softwareScanner = MutableInstalledSoftwareScanner()
        }
    }

    private func homebrew(_ token: String, apps: [String] = []) -> InstallationSnapshot {
        InstallationSnapshot(installedCasks: [token: LocalCaskInstallation(
            token: token, installedVersion: "1.0", installedAt: nil, appBundleNames: apps, tap: "homebrew/cask"
        )])
    }

    private func withInstaller(_ cask: Cask) -> Cask {
        var cask = cask
        cask.artifacts?.append(ArtifactStanza(keys: ["installer"]))
        return cask
    }

    private func makeReceipts(_ identifiers: [String], location: URL, files: String) throws -> PackageReceiptResolver {
        let plists = try Dictionary(uniqueKeysWithValues: identifiers.map { identifier in
            let data = try PropertyListSerialization.data(
                fromPropertyList: ["pkgid": identifier, "volume": "/", "install-location": String(location.path.dropFirst())],
                format: .xml, options: 0
            )
            return (identifier, String(bytes: data, encoding: .utf8))
        })
        return PackageReceiptResolver { arguments in
            switch arguments.first {
            case "--pkgs": identifiers.joined(separator: "\n")
            case "--pkg-info-plist": plists[arguments[1]] ?? nil
            default: arguments == ["--only-files", "--files", arguments.last ?? ""] ? files : nil
            }
        }
    }

    private func measuredPaths(
        _ cask: Cask, _ snapshot: InstallationSnapshot, receipts: PackageReceiptResolver = PackageReceiptResolver { _ in nil }
    ) -> [String] {
        CaskLocalStateResolver(
            snapshot: snapshot, hasRegisteredApplicationCatalog: false, greedyUpdates: false,
            homebrewOutdated: nil, platform: nil, applicationDirectories: [applications], fileManager: fm
        ).installedItemURLs(for: cask, caskroomURL: caskroom, receipts: receipts).map(\.path)
    }

    @discardableResult
    private func makeApp(_ name: String, payload: Int = 0) throws -> URL {
        let app = try makeApplicationBundle(in: applications, named: name, bundleIdentifier: "com.example.\(name)")
        try Data(repeating: 1, count: payload).write(to: app.appendingPathComponent("Contents/payload"))
        return app
    }

    @discardableResult
    private func makeVersionFolder(_ token: String, version: String) throws -> URL {
        let folder = caskroom.appendingPathComponent("\(token)/\(version)")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
