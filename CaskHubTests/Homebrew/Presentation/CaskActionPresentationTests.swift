//
//  CaskActionPresentationTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 25/07/2026.
//

@testable import CaskHub
import SwiftUI
import XCTest

@MainActor
final class CaskActionPresentationTests: XCTestCase {
    func test_running_presentation_exposes_one_coherent_operation() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("presentation-running"))
        let cask = makeCask("firefox", name: "Firefox")
        service.mutationCoordinator.beginOperation(
            .installing,
            token: cask.token,
            displayName: cask.displayName
        )
        service.operationStore.send(.setCancellable(true), for: cask.token)

        let presentation = service.actionPresentation(for: cask)

        XCTAssertEqual(presentation.activeAction, .installing)
        XCTAssertEqual(presentation.progress?.token, cask.token)
        XCTAssertTrue(presentation.canCancel)
        XCTAssertTrue(presentation.isBusy)
        XCTAssertNil(service.actionAlert(for: cask.token))
    }

    func test_homebrew_update_blocks_other_cask_mutations() {
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("presentation-global-update")
        )
        service.mutationCoordinator.beginOperation(
            .updatingHomebrew,
            token: "gimp",
            displayName: "Homebrew"
        )

        let presentation = service.actionPresentation(for: makeCask("firefox"))

        XCTAssertTrue(presentation.isHomebrewMutationBlocked)
        XCTAssertTrue(presentation.isBusy)
        XCTAssertNil(presentation.activeAction)
    }

    func test_failure_presentation_carries_message_and_recovery_together() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("presentation-failure"))
        let cask = makeCask("tabby")
        let failure = CaskOperationFailure(
            kind: .brewCommand,
            message: "Repair is available",
            recoveries: [.repairAndReinstall]
        )
        service.operationStore.send(.fail(failure), for: cask.token)

        let presentation = service.actionPresentation(for: cask)

        XCTAssertEqual(service.actionAlert(for: cask.token), .failure(failure))
        XCTAssertFalse(presentation.isBusy)
        XCTAssertNil(presentation.activeAction)
    }

    func test_homebrew_missing_has_a_distinct_alert() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("presentation-brew"))
        let cask = makeCask("firefox")
        let failure = CaskOperationFailure(
            kind: .homebrewMissing,
            message: "Homebrew not found"
        )
        service.operationStore.send(.fail(failure), for: cask.token)

        XCTAssertEqual(
            service.actionAlert(for: cask.token),
            .homebrewMissing(message: "Homebrew not found")
        )
    }

    func test_alert_query_reads_only_the_operation_state_for_a_token() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("presentation-alert"))
        let failure = CaskOperationFailure(
            kind: .brewCommand,
            message: "Repair is available",
            recoveries: [.repairAndReinstall]
        )

        XCTAssertNil(service.actionAlert(for: "tabby"))

        service.operationStore.send(.fail(failure), for: "tabby")

        XCTAssertEqual(service.actionAlert(for: "tabby"), .failure(failure))
    }

    func test_adoption_card_and_confirmation_use_their_own_labels() {
        let cask = makeCask("sample", name: "Sample")
        let updatePlan = CaskAdoptionPlan(
            artifact: .applicationBundle,
            versionRelationship: .homebrewNewer,
            operation: .updateAndAdopt,
            execution: .replaceApplication,
            installedVersion: "1.0",
            homebrewVersion: "2.0",
            blockingInstalledCask: nil
        )
        let downgradePlan = CaskAdoptionPlan(
            artifact: .packageInstaller,
            versionRelationship: .homebrewOlder,
            operation: .downgradeAndAdopt,
            execution: .replacePackage,
            installedVersion: "2.0",
            homebrewVersion: "1.0",
            blockingInstalledCask: nil
        )

        XCTAssertEqual(CaskActionStyle.adopt.title, "Adopt")
        XCTAssertEqual(updatePlan.confirmationTitle(for: cask), "Update & Adopt Sample?")
        XCTAssertEqual(updatePlan.confirmationButtonTitle, "Update & Adopt")
        XCTAssertEqual(updatePlan.confirmationButtonSymbol, "arrow.up.circle")
        XCTAssertEqual(
            updatePlan.confirmationMessage(for: cask),
            "Homebrew will replace the current Sample app bundle with version 2.0, then manage future updates."
        )
        XCTAssertEqual(downgradePlan.confirmationButtonSymbol, "arrow.down.circle")
    }
}

final class AdoptionViewRenderTests: XCTestCase {
    @MainActor
    func test_cask_actions_render_every_external_state() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("render-actions"))
        updateInstallationSnapshot(of: service) {
            $0.installedCasks = [
                "managed": LocalCaskInstallation(
                    token: "managed",
                    installedVersion: "1.0",
                    installedAt: nil,
                    appBundleNames: ["Managed.app"],
                    tap: "homebrew/cask"
                )
            ]
            $0.externalAppNames = ["Chrome.app"]
            $0.macAppStoreAppNames = ["Store.app"]
            $0.externalBinaryPaths = [
                "claude": URL(fileURLWithPath: "/usr/local/bin/claude")
            ]
        }

        let adoptable = makeCask("chrome", appNames: ["Chrome.app"])
        render(CaskActionsView(cask: adoptable).environment(service).environment(\.isAdoptPage, true), width: 420, height: 400)
        render(
            CaskActionsView(cask: adoptable, usesIconOnlyOpenAndUpdate: true)
                .environment(service),
            width: 420, height: 400)
        render(CaskActionsView(cask: makeCask("store", appNames: ["Store.app"])).environment(service), width: 420, height: 400)
        render(CaskActionsView(cask: makeCask("claude-code", binaryNames: ["claude"])).environment(service), width: 420, height: 400)
        render(CaskActionsView(cask: makeCask("plain")).environment(service), width: 420, height: 400)
        render(
            CaskActionsView(cask: makeCask("managed", version: "2.0"), onUninstall: {})
                .environment(service),
            width: 420, height: 400)
    }

    @MainActor
    func test_cask_action_alerts_render_with_pending_permission_and_error() async {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("render-alerts"))
        service.permissionProbe = { _ in
            AppManagementPermission.Assessment(status: .denied, evidence: .target)
        }
        let cask = makeCask("chrome", appNames: ["Chrome.app"])
        let plan = CaskAdoptionPlan(
            artifact: .applicationBundle,
            versionRelationship: .same,
            operation: .adopt,
            execution: .adoptApplication,
            installedVersion: "1.0",
            homebrewVersion: "1.0",
            blockingInstalledCask: nil
        )
        service.operationStore.send(
            .awaitPermission(CaskAdoptionRequest(
                cask: cask,
                intent: .planned,
                plan: plan
            )),
            for: cask.token
        )

        render(
            Text("host")
                .caskActionAlerts(for: cask, showUninstallConfirmation: .constant(false))
                .environment(service),
            width: 420, height: 400)
    }

    @MainActor
    func test_info_popover_renders_external_and_installed_versions() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("render-popover"))
        render(
            CaskInfoPopover(
                cask: makeCask("mystery", appNames: ["NoSuchApp.app"]),
                category: nil
            )
            .environment(service),
            width: 420, height: 400)

        updateInstalledCask(LocalCaskInstallation(
            token: "known", installedVersion: "3.1", installedAt: .now, appBundleNames: [],
            tap: "homebrew/cask"
        ), in: service)
        render(CaskInfoPopover(cask: makeCask("known"), category: nil).environment(service), width: 420, height: 400)
    }

    @MainActor
    func test_alert_sheet_presentation_waits_for_the_current_update_to_finish() async {
        var presented = false
        CaskActionAlertFactory.presentAfterUpdate { presented = true }

        XCTAssertFalse(presented)
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        XCTAssertTrue(presented)
    }

    @MainActor
    func test_uninstall_sheet_runs_uninstall_only_when_confirmed() async throws {
        let runner = StubBrewProcessRunner()
        let uninstallRequested = expectation(description: "brew uninstall requested")
        uninstallRequested.assertForOverFulfill = false
        runner.onRequest = { if $0.arguments.contains("uninstall") { uninstallRequested.fulfill() } }
        let service = makeMutationService(runner: runner, scanner: FixedInstalledSoftwareScanner(snapshot: .empty))
        let cask = makeCask("zed")
        let window = makeSheetHost()
        var dismissals = 0

        CaskActionAlertFactory.presentUninstallConfirmation(for: cask, service: service, in: nil) { dismissals += 1 }
        XCTAssertEqual(dismissals, 1)

        CaskActionAlertFactory.presentUninstallConfirmation(for: cask, service: service, in: window) { dismissals += 1 }
        try window.endSheet(XCTUnwrap(window.attachedSheet), returnCode: .alertSecondButtonReturn)
        XCTAssertEqual(dismissals, 2)
        XCTAssertTrue(runner.requests.isEmpty)

        CaskActionAlertFactory.presentUninstallConfirmation(for: cask, service: service, in: window) { dismissals += 1 }
        try window.endSheet(XCTUnwrap(window.attachedSheet), returnCode: .alertFirstButtonReturn)
        XCTAssertEqual(dismissals, 3)
        await fulfillment(of: [uninstallRequested], timeout: 5)
    }

    @MainActor
    func test_error_sheet_dismisses_the_failure_when_closed() throws {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("error-sheet"))
        let cask = makeCask("tabby")
        let failure = CaskOperationFailure(kind: .brewCommand, message: "Install failed")
        service.operationStore.send(.fail(failure), for: cask.token)
        let window = makeSheetHost()

        CaskActionAlertFactory.presentError(failure, for: cask, service: service, in: nil)
        XCTAssertNotNil(service.actionAlert(for: cask.token))

        CaskActionAlertFactory.presentError(failure, for: cask, service: service, in: window)
        try window.endSheet(XCTUnwrap(window.attachedSheet), returnCode: .alertFirstButtonReturn)
        XCTAssertNil(service.actionAlert(for: cask.token))
    }

    @MainActor
    private func makeSheetHost() -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 400),
            styleMask: .titled,
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in window.close() }
        return window
    }

    @MainActor
    func test_uninstall_alert_shows_copyable_command_with_destructive_button() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("uninstall-alert"))
        service.fullDiskAccessProbe = { .granted }
        let alert = CaskActionAlertFactory.uninstallAlert(for: makeCask("iina", name: "IINA"), service: service).alert

        XCTAssertEqual(alert.messageText, "Uninstall IINA?")
        XCTAssertEqual(alert.informativeText, "This will run:")
        XCTAssertNotNil(alert.accessoryView)
        XCTAssertEqual(alert.buttons.map(\.title), ["Uninstall", "Cancel"])
        XCTAssertTrue(alert.buttons[0].hasDestructiveAction)

        service.setZapOnUninstall(true)
        let zapAlert = CaskActionAlertFactory.uninstallAlert(for: makeCask("iina"), service: service).alert
        XCTAssertTrue(zapAlert.informativeText.contains("preferences, caches, and support files"))
        XCTAssertNotNil(zapAlert.accessoryView)
    }

    @MainActor
    func test_uninstall_alert_offers_keeping_data_when_full_disk_access_is_denied() async {
        let runner = StubBrewProcessRunner()
        let uninstallRequested = expectation(description: "brew uninstall requested")
        runner.onRequest = { _ in uninstallRequested.fulfill() }
        let service = makeMutationService(runner: runner, scanner: FixedInstalledSoftwareScanner(snapshot: .empty))
        service.setZapOnUninstall(true)
        service.fullDiskAccessProbe = { .denied }

        let (alert, actions) = CaskActionAlertFactory.uninstallAlert(for: makeCask("iina", name: "IINA"), service: service)

        XCTAssertEqual(alert.messageText, "Uninstall IINA?")
        XCTAssertTrue(alert.informativeText.contains("Full Disk Access"))
        XCTAssertEqual(
            alert.buttons.map(\.title),
            ["Uninstall Without Removing Data", "Open System Settings", "Cancel"]
        )
        XCTAssertTrue(alert.buttons[0].hasDestructiveAction)
        XCTAssertEqual(actions.count, 3)

        // The grant may land while the sheet is open; the promise to keep data must still hold.
        service.fullDiskAccessProbe = { .granted }
        actions[2]()
        actions[0]()
        await fulfillment(of: [uninstallRequested], timeout: 5)
        XCTAssertEqual(runner.requests.map(\.arguments), [["uninstall", "--cask", "iina"]])
    }

    @MainActor
    func test_error_alert_orders_recovery_buttons_before_ok() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("alert-buttons"))
        let failure = CaskOperationFailure(
            kind: .brewCommand,
            message: "short message",
            recoveries: [.replaceWithHomebrew, .adoptExisting]
        )

        let (alert, actions) = CaskActionAlertFactory.errorAlert(
            for: makeCask("wireshark-app", name: "Wireshark"), failure: failure, service: service
        )

        XCTAssertEqual(alert.messageText, "Wireshark Failed")
        XCTAssertEqual(alert.informativeText, "short message")
        XCTAssertNil(alert.accessoryView)
        XCTAssertEqual(
            alert.buttons.map(\.title),
            ["Adopt Existing App", "Replace with Homebrew Version", "OK"]
        )
        XCTAssertEqual(actions.count, alert.buttons.count)
    }

    @MainActor
    func test_update_homebrew_recovery_is_disabled_while_an_operation_runs() {
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("blocked-homebrew-recovery")
        )
        service.mutationCoordinator.beginOperation(
            .installing,
            token: "firefox",
            displayName: "Firefox"
        )
        let failure = CaskOperationFailure(
            kind: .brewCommand,
            message: "Update Homebrew first",
            recoveries: [.updateHomebrew]
        )

        let (alert, _) = CaskActionAlertFactory.errorAlert(
            for: makeCask("gimp"),
            failure: failure,
            service: service
        )

        XCTAssertFalse(alert.buttons[0].isEnabled)
        XCTAssertEqual(
            alert.buttons[0].toolTip,
            String(localized: "Wait for the current action to finish.")
        )
        XCTAssertTrue(alert.buttons[1].isEnabled)
    }

    @MainActor
    func test_installation_preflight_alert_does_not_call_the_conflict_a_failure() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("install-conflict-alert"))
        let failure = CaskOperationFailure(
            kind: .installationPreflight,
            message: "conflict"
        )

        let (alert, _) = CaskActionAlertFactory.errorAlert(
            for: makeCask("zen-privacy", name: "Zen"), failure: failure, service: service
        )

        XCTAssertEqual(alert.messageText, "Can't Install Zen")
    }

    @MainActor
    func test_error_alert_scrolls_long_output_instead_of_growing() {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("alert-scroll"))
        let message = String(repeating: "brew output line\n", count: 60)
        let failure = CaskOperationFailure(kind: .brewCommand, message: message)

        let (alert, _) = CaskActionAlertFactory.errorAlert(
            for: makeCask("kdrive"), failure: failure, service: service
        )

        XCTAssertEqual(alert.informativeText, "")
        let scroll = try? XCTUnwrap(alert.accessoryView as? NSScrollView)
        let textView = scroll?.documentView as? NSTextView
        XCTAssertEqual(textView?.string, message)
        XCTAssertEqual(textView?.isEditable, false)
        XCTAssertLessThanOrEqual(scroll?.frame.height ?? .infinity, 200)
    }

    @MainActor
    func test_error_alert_covers_every_recovery_button_title_and_action() async {
        let runner = StubBrewProcessRunner()
        let service = LocalHomebrewService(defaults: makeScratchDefaults("alert-titles")) {
            $0.fileManager = NoFilesFileManager()
            $0.processRunner = runner
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
        }
        service.permissionProbe = { _ in
            AppManagementPermission.Assessment(status: .denied, evidence: .target)
        }
        let failure = CaskOperationFailure(
            kind: .brewCommand,
            message: "short",
            recoveries: Set(CaskRecoveryAction.allCases)
        )

        let (alert, actions) = CaskActionAlertFactory.errorAlert(
            for: makeCask("firefox"), failure: failure, service: service
        )

        XCTAssertEqual(alert.buttons.map(\.title), [
            "Adopt Existing App",
            "Replace with Homebrew Version",
            "Repair & Reinstall",
            "Force Update",
            "Update Homebrew",
            "Force Uninstall",
            "Trust and Uninstall",
            "Trust and Uninstall",
            "Open System Settings",
            "Open System Settings",
            "OK"
        ])
        XCTAssertEqual(actions.count, 11)

        // Every action except the two Open System Settings (launch the real app) and OK.
        for action in actions[0...7] {
            action()
            try? await Task.sleep(for: .milliseconds(150))
        }
        XCTAssertTrue(
            runner.requests.contains { $0.arguments.contains("--force") },
            "force uninstall reached the runner"
        )
        XCTAssertTrue(
            runner.requests.contains { $0.arguments == ["trust", "--cask", "firefox"] },
            "trust and uninstall reached the runner"
        )
        actions.last?()
    }
}

@MainActor
final class FailureAlertWhileInactiveTests: XCTestCase {
    func test_deferred_alert_waits_for_a_window_not_just_activation_and_runs_once() {
        let center = NotificationCenter()
        let window = NSWindow()
        var received: [NSWindow?] = []

        CaskActionAlertFactory.whenAWindowBecomesKey(on: center) { received.append($0) }
        center.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        XCTAssertTrue(received.isEmpty, "a Dock click activates CaskHub before it restores the minimized window")
        center.post(name: NSWindow.didBecomeKeyNotification, object: window)
        center.post(name: NSWindow.didBecomeKeyNotification, object: window)

        XCTAssertEqual(received, [window], "NSApp.keyWindow is still nil at this point, so the window comes from the notification")
    }

    func test_deferred_alert_is_dropped_once_the_failure_is_dismissed() throws {
        let service = LocalHomebrewService(defaults: makeScratchDefaults("inactive-alert-\(UUID().uuidString)")) {
            $0.notificationCenter = NotificationCenter()
        }
        let cask = makeCask("lapce")
        service.noteFailure(
            token: cask.reference,
            error: LocalHomebrewError.brewCommandFailed(args: ["install", "--cask", "lapce"], exitCode: 1, stderr: "Error: boom")
        )
        guard case let .failure(failure) = service.actionAlert(for: cask.reference) else {
            return XCTFail("the failure should be pending")
        }

        XCTAssertTrue(CaskActionAlertFactory.isPending(failure, for: cask, service: service))
        service.send(.dismissFailure(token: cask.reference))
        XCTAssertFalse(CaskActionAlertFactory.isPending(failure, for: cask, service: service))
    }
}
