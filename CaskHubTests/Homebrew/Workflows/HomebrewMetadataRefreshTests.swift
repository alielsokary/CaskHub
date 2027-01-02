//
//  HomebrewMetadataRefreshTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 02/01/2027.
//

@testable import CaskHub
import SwiftUI
import XCTest

@MainActor
final class HomebrewMetadataRefreshTests: XCTestCase {
    private final class Gate {
        var onEnter: (() -> Void)?
        private var continuation: CheckedContinuation<Void, Error>?
        private(set) var entered = false

        func enter() async throws {
            entered = true
            onEnter?()
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { self.continuation = $0 }
            } onCancel: { [weak self] in
                Task { @MainActor in self?.resume(throwing: CancellationError()) }
            }
        }

        func resume() {
            let cont = continuation
            continuation = nil
            cont?.resume()
        }

        func resume(throwing error: Error) {
            let cont = continuation
            continuation = nil
            cont?.resume(throwing: error)
        }
    }

    private final class SUT {
        let service: LocalHomebrewService
        let lanes: HomebrewLaneLimiter
        var indexes: [TapIndex?]
        var updateCount = 0
        var updateError: Error?
        var updateGate: Gate?
        var outdatedCount = 0
        var events: [String] = []

        init(service: LocalHomebrewService, lanes: HomebrewLaneLimiter, indexes: [TapIndex?]) {
            self.service = service
            self.lanes = lanes
            self.indexes = indexes
        }
    }

    private func makeSUT(indexes: [TapIndex?]) -> SUT {
        var sut: SUT!
        let lanes = HomebrewLaneLimiter(downloadLimit: 3)
        let service = LocalHomebrewService(defaults: makeScratchDefaults("metadata-refresh-\(UUID().uuidString)")) {
            $0.laneLimiter = lanes
            $0.fileManager = NoFilesFileManager()
            $0.processRunner = StubBrewProcessRunner()
            $0.softwareScanner = MutableInstalledSoftwareScanner()
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
            $0.homebrewOutdatedProvider = {
                sut.outdatedCount += 1
                sut.events.append("outdated")
                return HomebrewOutdatedReport(upgradable: [:], pinned: [])
            }
            $0.tapIndexProvider = { sut.indexes.isEmpty ? nil : sut.indexes.removeFirst() }
            $0.tapUpdateProvider = {
                sut.updateCount += 1
                sut.events.append("update")
                if let gate = sut.updateGate { try await gate.enter() }
                if let error = sut.updateError { throw error }
            }
        }
        sut = SUT(service: service, lanes: lanes, indexes: indexes)
        return sut
    }

    func test_background_load_stays_conservative_without_taps_and_within_throttle() async {
        let sut = makeSUT(indexes: [makeTapIndex([:]), makeTapIndex(["saffsanity/sill": []])])
        let vm = makeViewModel(api: MockBrewAPIClient(), localHomebrew: sut.service, defaults: makeScratchDefaults("bg-conservative"))

        await vm.load()
        XCTAssertEqual(sut.updateCount, 0)
        XCTAssertEqual(sut.outdatedCount, 1)

        sut.service.defaults.set(Date.now, forKey: LocalHomebrewService.lastTapUpdateKey)
        await vm.load()
        XCTAssertEqual(sut.updateCount, 0)
    }

    func test_refresh_updates_runs_brew_update_before_outdated_without_taps_and_ignores_throttle() async {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let now = Date()
        sut.service.defaults.set(now.addingTimeInterval(-60), forKey: LocalHomebrewService.lastTapUpdateKey)
        let vm = makeViewModel(api: MockBrewAPIClient(), localHomebrew: sut.service, defaults: makeScratchDefaults("refresh-uncond"))

        await vm.refreshUpdates(now: now)

        XCTAssertEqual(sut.events, ["update", "outdated"])
        XCTAssertEqual(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey) as? Date, now)
        XCTAssertNil(vm.updatesRefreshError)

        sut.indexes = [makeTapIndex(["saffsanity/sill": []])]
        await vm.load()
        XCTAssertEqual(sut.updateCount, 1)
    }

    func test_failed_tap_update_does_not_stamp_last_update_and_allows_retry() async {
        let sut = makeSUT(indexes: [makeTapIndex(["saffsanity/sill": []])])
        sut.service.tapIndex = makeTapIndex(["saffsanity/sill": []])
        sut.updateError = LocalHomebrewError.brewCommandFailed(args: ["update", "--quiet"], exitCode: 1, stderr: "Error: offline")
        let start = Date()

        await sut.service.updateTapsIfStale(now: start, maxAge: 3600)
        XCTAssertEqual(sut.updateCount, 1)
        XCTAssertNil(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
        XCTAssertEqual(sut.outdatedCount, 0)

        sut.updateError = nil
        await sut.service.updateTapsIfStale(now: start.addingTimeInterval(10), maxAge: 3600)
        XCTAssertEqual(sut.updateCount, 2)
        XCTAssertEqual(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey) as? Date, start.addingTimeInterval(10))
        XCTAssertEqual(sut.outdatedCount, 1)
    }

    func test_refresh_updates_surfaces_failure_and_clears_on_retry_or_load() async {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let api = MockBrewAPIClient()
        api.casks = [makeCask("firefox")]
        sut.updateError = LocalHomebrewError.brewCommandFailed(args: ["update", "--quiet"], exitCode: 1, stderr: "Error: remote hung up")
        let vm = makeViewModel(api: api, localHomebrew: sut.service, defaults: makeScratchDefaults("refresh-failure"))

        await vm.refreshUpdates()
        XCTAssertEqual(sut.events, ["update"])
        XCTAssertNil(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
        XCTAssertEqual(vm.casks.map(\.token), ["firefox"])
        XCTAssertNil(vm.errorMessage)
        XCTAssertTrue(vm.updatesRefreshError?.contains("remote hung up") == true)

        sut.updateError = nil
        await vm.refreshUpdates()
        XCTAssertNil(vm.updatesRefreshError)

        sut.updateError = LocalHomebrewError.brewCommandFailed(args: ["update", "--quiet"], exitCode: 1, stderr: "Error: again")
        await vm.refreshUpdates()
        XCTAssertNotNil(vm.updatesRefreshError)
        await vm.load()
        XCTAssertNil(vm.updatesRefreshError)
    }

    func test_explicit_metadata_update_rejects_while_operation_running() async {
        let sut = makeSUT(indexes: [])
        sut.service.operationStore.send(.enqueue(.installing), for: "figma")
        let vm = makeViewModel(api: MockBrewAPIClient(), localHomebrew: sut.service, defaults: makeScratchDefaults("op-running"))

        await vm.refreshUpdates()

        XCTAssertEqual(vm.updatesRefreshError, HomebrewMetadataUpdateError.operationInProgress.errorDescription)
        XCTAssertEqual(sut.updateCount, 0)
        XCTAssertEqual(sut.outdatedCount, 0)
        XCTAssertNil(vm.lastLoadedAt)
        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.isRefreshingUpdates)
        XCTAssertNil(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
    }

    func test_concurrent_background_and_explicit_metadata_updates_coalesce() async throws {
        let sut = makeSUT(indexes: [makeTapIndex(["saffsanity/sill": []])])
        sut.service.tapIndex = makeTapIndex(["saffsanity/sill": []])
        let gate = Gate()
        sut.updateGate = gate
        let entered = expectation(description: "tap update entered")
        gate.onEnter = { entered.fulfill() }

        let background = Task { await sut.service.updateTapsIfStale(now: .now, maxAge: 0) }
        await fulfillment(of: [entered], timeout: 5)
        XCTAssertTrue(sut.service.isUpdatingHomebrew)
        let explicit = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        await waitForWaiters(2, in: sut.service)

        gate.resume()
        await background.value
        try await explicit.value

        XCTAssertEqual(sut.updateCount, 1)
        XCTAssertFalse(sut.service.isUpdatingHomebrew)
    }

    private func waitForWaiters(_ count: Int, in service: LocalHomebrewService) async {
        let deadline = Date().addingTimeInterval(5)
        while service.tapUpdateWaiters.count < count, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(service.tapUpdateWaiters.count, count)
    }

    func test_cancelling_sole_waiter_cancels_provider_and_releases_exclusive_lane() async throws {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let gate = Gate()
        sut.updateGate = gate
        let entered = expectation(description: "provider entered")
        gate.onEnter = { entered.fulfill() }

        let task = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        await fulfillment(of: [entered], timeout: 5)
        let underlyingTask = sut.service.activeTapUpdateTask
        task.cancel()

        do {
            try await task.value
            XCTFail("expected CancellationError")
        } catch is CancellationError {
            // expected
        }
        await underlyingTask?.value
        XCTAssertFalse(sut.service.isUpdatingHomebrew)
        XCTAssertNil(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
        let acquired = await sut.lanes.acquire(.exclusive, token: "probe") {}
        XCTAssertTrue(acquired)
        sut.lanes.release(.exclusive)
    }

    func test_cancelling_one_coalesced_waiter_keeps_other_running() async throws {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let gate = Gate()
        sut.updateGate = gate
        let entered = expectation(description: "provider entered")
        gate.onEnter = { entered.fulfill() }

        let first = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        await fulfillment(of: [entered], timeout: 5)
        let second = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        await waitForWaiters(2, in: sut.service)

        first.cancel()
        do {
            try await first.value
            XCTFail("first waiter must cancel")
        } catch is CancellationError {
            // expected
        }
        gate.resume()
        try await second.value
        XCTAssertEqual(sut.updateCount, 1)
        XCTAssertNotNil(sut.service.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
    }

    func test_fresh_caller_waits_for_cancelled_teardown_and_starts_new_run() async throws {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let firstGate = Gate()
        let firstEntered = expectation(description: "first entered")
        firstGate.onEnter = { firstEntered.fulfill() }
        sut.updateGate = firstGate

        let first = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        await fulfillment(of: [firstEntered], timeout: 5)
        let firstUnderlying = sut.service.activeTapUpdateTask
        first.cancel()
        let deadline = Date().addingTimeInterval(5)
        while firstUnderlying?.isCancelled != true, Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertEqual(firstUnderlying?.isCancelled, true)
        sut.updateGate = nil
        let second = Task { try await sut.service.updateHomebrewMetadata(now: .now) }
        do {
            try await first.value
            XCTFail("first waiter must cancel")
        } catch is CancellationError {
            // expected
        }
        try await second.value
        XCTAssertEqual(sut.updateCount, 2)
    }

    func test_refresh_updates_cancelled_clears_loading_and_refreshing_state() async {
        let sut = makeSUT(indexes: [makeTapIndex([:])])
        let gate = Gate()
        sut.updateGate = gate
        let entered = expectation(description: "provider entered")
        gate.onEnter = { entered.fulfill() }
        let vm = makeViewModel(api: MockBrewAPIClient(), localHomebrew: sut.service, defaults: makeScratchDefaults("refresh-cancel"))

        let task = Task { await vm.refreshUpdates() }
        await fulfillment(of: [entered], timeout: 5)
        let underlyingTask = sut.service.activeTapUpdateTask
        XCTAssertTrue(vm.isLoading)
        XCTAssertTrue(vm.isRefreshingUpdates)
        task.cancel()
        await task.value
        await underlyingTask?.value

        XCTAssertFalse(vm.isLoading)
        XCTAssertFalse(vm.isRefreshingUpdates)
        XCTAssertFalse(sut.service.isUpdatingHomebrew)
        XCTAssertNil(vm.updatesRefreshError)
    }
}

@MainActor
final class MaintenanceMetadataRefreshTests: XCTestCase {
    func test_updateHomebrew_refreshes_outdated_and_clears_updates_refresh_error() async {
        let executor = RecordingHomebrewCommandExecutor()
        var outdatedCount = 0
        let homebrew = makeMaintenanceHomebrew(
            defaults: makeScratchDefaults("maint-outdated"),
            executor: executor,
            outdatedProvider: {
                outdatedCount += 1
                return HomebrewOutdatedReport(upgradable: ["firefox": ["1.0"]], pinned: [])
            }
        )
        let sutError = LocalHomebrewService(defaults: makeScratchDefaults("seed-err")) {
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { nil }
            $0.tapIndexProvider = { nil }
            $0.tapUpdateProvider = { throw LocalHomebrewError.brewCommandFailed(args: ["update", "--quiet"], exitCode: 1, stderr: "err") }
            $0.homebrewOutdatedProvider = { nil }
        }
        let failingCatalog = makeViewModel(api: MockBrewAPIClient(), localHomebrew: sutError, defaults: makeScratchDefaults("fail-cat"))
        await failingCatalog.refreshUpdates()
        XCTAssertNotNil(failingCatalog.updatesRefreshError)
        let failingModel = MaintenanceViewModel(
            localHomebrew: homebrew,
            catalog: failingCatalog,
            clearImageCache: {},
            probe: RecordingMaintenanceProbe(),
            defaults: makeScratchDefaults("maint-clear")
        )

        await failingModel.updateHomebrew()

        XCTAssertEqual(executor.requests.map(\.arguments), [["update"], ["update"]])
        XCTAssertEqual(outdatedCount, 1)
        XCTAssertEqual(homebrew.homebrewOutdated?.upgradable, ["firefox": ["1.0"]])
        XCTAssertNotNil(homebrew.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
        XCTAssertNil(failingCatalog.updatesRefreshError)
    }

    func test_updateHomebrew_failure_skips_outdated_and_stamp() async {
        let runner = StubBrewProcessRunner()
        runner.queuedResults = [BrewProcessResult(exitCode: 1, output: "Error: update failed")]
        var outdatedCount = 0
        let homebrew = makeMaintenanceHomebrew(
            defaults: makeScratchDefaults("maint-fail"),
            processRunner: runner,
            outdatedProvider: {
                outdatedCount += 1
                return nil
            }
        )
        let model = makeMaintenanceModel(homebrew: homebrew)

        await model.updateHomebrew()

        XCTAssertTrue(model.homebrewFailed)
        XCTAssertEqual(model.homebrewState, .idle)
        XCTAssertEqual(outdatedCount, 0)
        XCTAssertNil(homebrew.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
    }

    func test_updateHomebrew_skipped_while_operation_running_never_stamps_or_refreshes_outdated() async throws {
        var outdatedCount = 0
        let homebrew = makeMaintenanceHomebrew(
            defaults: makeScratchDefaults("maint-skip"),
            executor: RecordingHomebrewCommandExecutor(),
            outdatedProvider: {
                outdatedCount += 1
                return nil
            }
        )
        homebrew.operationStore.send(.enqueue(.installing), for: "figma")

        let succeeded = try await homebrew.updateHomebrew(for: MaintenanceViewModel.homebrewOperationToken)

        XCTAssertFalse(succeeded)
        XCTAssertEqual(outdatedCount, 0)
        XCTAssertNil(homebrew.defaults.object(forKey: LocalHomebrewService.lastTapUpdateKey))
    }

    func test_updates_refresh_error_banner_renders_and_dismisses_on_updates_page() async {
        let api = MockBrewAPIClient()
        api.casks = [makeCask("firefox")]
        let categories = CategoryService()
        let local = LocalHomebrewService(defaults: makeScratchDefaults("updates-banner")) {
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { nil }
            $0.tapIndexProvider = { nil }
            $0.tapUpdateProvider = {
                throw LocalHomebrewError.brewCommandFailed(args: ["update", "--quiet"], exitCode: 1, stderr: "Error: offline")
            }
            $0.homebrewOutdatedProvider = { nil }
        }
        let vm = makeViewModel(api: api, categories: categories, localHomebrew: local)
        vm.selectedSidebar = .library(.updates)
        await vm.refreshUpdates()
        XCTAssertNotNil(vm.updatesRefreshError)

        renderInWindow(vm, categories: categories, local: local)
        vm.dismissUpdatesRefreshError()
        XCTAssertNil(vm.updatesRefreshError)
    }
}
