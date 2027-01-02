//
//  UpdateSettingsViewTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 02/08/2026.
//

@testable import CaskHub
import SwiftUI
import XCTest

final class UpdateSettingsViewTests: XCTestCase {
    @MainActor
    func test_update_settings_and_about_support_render() {
        render(
            UpdateSettingsView()
                .environment(UpdaterService()),
            width: 460, height: 480)
        render(AboutSettingsView(), width: 460, height: 480)
    }

    @MainActor
    func test_sparkle_modal_alert_hooks_pause_and_resume_hang_tracking() {
        let spy = SpyCrashReporterProvider()
        let original = CrashReporter.provider
        let wasActive = CrashReporter.isApplicationActive
        let pauseDepth = CrashReporter.hangTrackingPauseDepth
        defer {
            CrashReporter.provider = original
            CrashReporter.isApplicationActive = wasActive
            CrashReporter.hangTrackingPauseDepth = pauseDepth
        }
        CrashReporter.provider = spy
        CrashReporter.isApplicationActive = true
        CrashReporter.hangTrackingPauseDepth = 0

        let updater = UpdaterService()
        updater.standardUserDriverWillShowModalAlert()
        updater.standardUserDriverDidShowModalAlert()

        XCTAssertEqual(spy.hangTrackingEvents, ["pause", "resume"])
    }

    @MainActor
    func test_updater_mirrors_sparkle_state() async throws {
        let defaults = UserDefaults.standard
        let original = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(original, forName: UserDefaults.argumentDomain) }
        let lastCheck = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.setVolatileDomain(
            original.merging(["SUEnableAutomaticChecks": false, "SULastCheckTime": lastCheck]) { $1 },
            forName: UserDefaults.argumentDomain
        )

        let updater = UpdaterService()
        XCTAssertEqual(updater.lastUpdateCheckDate, lastCheck)
        XCTAssertFalse(updater.canCheckForUpdates)

        updater.start()
        for _ in 0 ..< 200 where !updater.canCheckForUpdates {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(updater.canCheckForUpdates)
    }

    @MainActor
    func test_about_support_uses_caskhub_issue_chooser() {
        XCTAssertEqual(
            CaskHubLinks.issues.absoluteString,
            "https://github.com/alielsokary/CaskHub/issues/new/choose"
        )
    }
}
