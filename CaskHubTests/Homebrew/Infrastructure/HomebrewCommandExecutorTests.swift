//
//  HomebrewCommandExecutorTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 25/07/2026.
//

@testable import CaskHub
import XCTest

@MainActor
final class HomebrewCommandExecutorTests: XCTestCase {
    func test_nonzero_install_requires_its_own_success_and_a_changed_healthy_receipt() async {
        let old = installation("zed", version: "1.0")
        let fresh = installation("zed", version: "2.0")
        let zombie = LocalCaskInstallation(token: "zed", installedVersion: "2.0", installedAt: nil,
                                          appBundleNames: ["Zed.app"], isZombie: true,
                                          tap: "homebrew/cask")
        // swiftlint:disable:next large_tuple
        let cases: [(previous: LocalCaskInstallation?, refreshed: LocalCaskInstallation?, marker: String,
                     failure: HomebrewFailureKind?)] = [
            (nil, fresh, "zed", nil), (old, fresh, "zed", nil),
            (old, old, "zed", .exitNonzeroAfterSuccess),
            (nil, nil, "zed", .exitNonzeroAfterSuccess),
            (nil, zombie, "zed", .exitNonzeroAfterSuccess),
            (nil, fresh, "dependency", .filesystemPermissionDenied)
        ]
        for testCase in cases {
            let runner = StubBrewProcessRunner()
            runner.queuedResults = [.success, BrewProcessResult(exitCode: 1, output:
                "🍺  \(testCase.marker) was successfully installed!\n"
                    + "Error: Permission denied @ apply2files - /usr/local/share/doc/unrelated/file"
            )]
            let snapshot = InstallationSnapshot(installedCasks: testCase.refreshed.map { ["zed": $0] } ?? [:])
            let service = LocalHomebrewService(defaults: makeScratchDefaults("install-reconciliation")) {
                $0.processRunner = runner
                $0.softwareScanner = FixedInstalledSoftwareScanner(snapshot: snapshot)
                $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
                $0.brewVersionProvider = { "test" }
                $0.askpassProvider = { _ in URL(fileURLWithPath: "/private/tmp/caskhub-test-install-reconciliation") }
            }
            if let previous = testCase.previous { updateInstalledCask(previous, in: service) }
            var failure: HomebrewFailureKind?
            do { try await service.install(token: "zed") } catch let error as LocalHomebrewError {
                failure = error.failureKind
            } catch { XCTFail("unexpected error: \(error)") }
            XCTAssertEqual(failure, testCase.failure)
            XCTAssertEqual(service.actionAlert(for: "zed") == nil, testCase.failure == nil)
            if testCase.marker == "zed" { XCTAssertEqual(service.installedCasks["zed"], testCase.refreshed) }
            XCTAssertEqual(runner.requests.map(\.arguments), [["fetch", "--cask", "zed"], ["install", "--cask", "zed"]])
        }
    }

    func test_incompatible_brew_is_rejected_before_process_start() async {
        let executor = SuspendingHomebrewCommandExecutor()
        let incompatiblePrefix = HomebrewLocator.isAppleSilicon
            ? HomebrewLocator.intelPrefix
            : HomebrewLocator.appleSiliconPrefix
        let incompatibleBrewURL = URL(fileURLWithPath: incompatiblePrefix)
            .appendingPathComponent("bin/brew")
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("incompatible-brew")
        ) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { incompatibleBrewURL }
            $0.brewVersionProvider = { "test" }
        }

        do {
            try await service.install(token: "gamehub")
            XCTFail("incompatible Homebrew must fail before starting a process")
        } catch LocalHomebrewError.incompatibleBrewPath {
            XCTAssertTrue(executor.requests.isEmpty)
            XCTAssertTrue(
                service.operationStore.state(for: "gamehub")?
                    .failure?.message.contains("Settings") == true
            )
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_service_cancellation_routes_through_executor_and_state_machine() async {
        let executor = SuspendingHomebrewCommandExecutor()
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("command-cancellation")
        ) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = {
                URL(fileURLWithPath: "/test/bin/brew")
            }
            $0.brewVersionProvider = { "test" }
        }

        let mutation = Task {
            try? await service.install(token: "firefox")
        }
        while executor.requests.isEmpty {
            await Task.yield()
        }

        XCTAssertTrue(service.operationStore.state(for: "firefox")?.canCancel == true)
        service.cancelInstall(token: "firefox")
        XCTAssertEqual(executor.cancelledTokens, ["firefox"])
        XCTAssertTrue(
            service.operationStore.state(for: "firefox")?.cancellationRequested == true
        )

        executor.finish(BrewProcessResult(
            exitCode: 2,
            output: "interrupted",
            wasTerminatedBySignal: true
        ))
        await mutation.value

        XCTAssertNil(service.operationStore.state(for: "firefox"))
    }

    func test_failure_after_cancel_request_is_not_mistaken_for_process_cancellation() async {
        let executor = SuspendingHomebrewCommandExecutor()
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("cancel-race-failure")
        ) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
        }
        let mutation = Task { try? await service.install(token: "firefox") }
        while executor.requests.isEmpty { await Task.yield() }

        service.cancelInstall(token: "firefox")
        executor.finish(BrewProcessResult(
            exitCode: 1,
            output: "Error: rollback failed"
        ))
        await mutation.value

        XCTAssertNotNil(service.operationStore.state(for: "firefox")?.failure)
    }

    func test_install_cancellation_preserves_error_and_success_reporting() async {
        let originalProvider = CrashReporter.provider
        let originalDefaults = CrashReporter.defaults
        let originalTestState = CrashReporter.isRunningTests
        let originalCaptureCounts = CrashReporter.captureCounts
        let originalAnalyticsDefaults = Analytics.defaults
        let defaults = makeScratchDefaults("install-cancellation-reporting")
        defaults.set(true, forKey: CrashReporter.enabledKey)
        defaults.set(false, forKey: Analytics.enabledKey)
        CrashReporter.defaults = defaults
        CrashReporter.isRunningTests = false
        Analytics.defaults = defaults
        defer {
            CrashReporter.provider = originalProvider
            CrashReporter.defaults = originalDefaults
            CrashReporter.isRunningTests = originalTestState
            CrashReporter.captureCounts = originalCaptureCounts
            Analytics.defaults = originalAnalyticsDefaults
        }
        // swiftlint:disable:next large_tuple
        let cases: [(exitCode: Int32, cancel: Bool, output: String, failure: HomebrewFailureKind?)] = [
            (130, true, "", nil),
            (130, true, "Downloading example\n", nil),
            (130, false, "", .processKilled),
            (1, true, "Error: rollback failed", .unknown),
            (0, true, "", nil)
        ]
        for testCase in cases {
            let spy = SpyCrashReporterProvider()
            CrashReporter.provider = spy
            CrashReporter.captureCounts = [:]
            await assertInstallOutcome(
                result: BrewProcessResult(exitCode: testCase.exitCode, output: testCase.output),
                cancel: testCase.cancel, expectedFailure: testCase.failure, spy: spy
            )
        }
    }

    private func assertInstallOutcome(
        result: BrewProcessResult, cancel: Bool, expectedFailure: HomebrewFailureKind?, spy: SpyCrashReporterProvider
    ) async {
        let executor = SuspendingHomebrewCommandExecutor()
        let service = LocalHomebrewService(defaults: makeScratchDefaults("install-outcome")) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
        }
        let mutation = Task { () -> Bool in
            do { try await service.install(token: "firefox"); return true } catch { return false }
        }
        while executor.requests.isEmpty { await Task.yield() }
        executor.finish(.success)
        while executor.requests.count < 2 { await Task.yield() }
        if cancel { service.cancelInstall(token: "firefox") }
        XCTAssertEqual(service.operationStore.state(for: "firefox")?.cancellationRequested, cancel)
        executor.finish(result)
        let completedWithoutError = await mutation.value

        XCTAssertEqual(completedWithoutError, expectedFailure == nil)
        let state = service.operationStore.state(for: "firefox")
        XCTAssertEqual(state == nil, expectedFailure == nil)
        XCTAssertEqual(state?.failure != nil, expectedFailure != nil)
        XCTAssertEqual(spy.capturedErrors.count, expectedFailure == nil ? 0 : 1)
        XCTAssertEqual((spy.capturedErrors.first as? LocalHomebrewError)?.failureKind, expectedFailure)
        let messages = spy.breadcrumbs.map(\.message)
        XCTAssertEqual(messages.contains("Cask.actionFailed"), expectedFailure != nil)
        XCTAssertEqual(messages.contains("Cask.installed"), result.exitCode == 0)
        XCTAssertEqual(spy.spans.last?.span.finished, true)
        XCTAssertEqual(spy.spans.last?.span.finishedError != nil, expectedFailure != nil)
        if expectedFailure != nil {
            XCTAssertEqual(spy.capturedErrorTags.first?["brew.cancellation_requested"], cancel ? "true" : nil)
        }
    }

    func test_services_share_the_exclusive_lane() async throws {
        let overlap = expectation(description: "Homebrew processes overlap")
        overlap.isInverted = true
        let runner = ControlledBrewProcessRunner(overlapExpectation: overlap)
        func makeService(_ name: String) -> LocalHomebrewService {
            LocalHomebrewService(defaults: makeScratchDefaults(name)) {
                $0.fileManager = NoFilesFileManager()
                $0.commandExecutor = SystemHomebrewCommandExecutor(processRunner: runner)
                $0.softwareScanner = EmptyInstalledSoftwareScanner()
                $0.askpassProvider = { token in
                    URL(fileURLWithPath: "/private/tmp/caskhub-test-askpass-\(token)")
                }
                $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
                $0.brewVersionProvider = { "test" }
            }
        }
        let firstService = makeService("serialized-homebrew-first")
        let secondService = makeService("serialized-homebrew-second")

        let first = Task { try await firstService.uninstall(token: "firefox") }
        await runner.waitForStarts(1)
        let second = Task { try await secondService.uninstall(token: "gimp") }

        await fulfillment(of: [overlap], timeout: 0.1)
        runner.finishNext()
        await runner.waitForStarts(2)
        runner.finishNext()

        try await first.value
        try await second.value
        XCTAssertEqual(runner.maxActiveCount, 1)
        XCTAssertEqual(runner.requests, [
            ["uninstall", "--cask", "firefox"],
            ["uninstall", "--cask", "gimp"]
        ])
        XCTAssertNil(firstService.operationStore.state(for: "firefox"))
        XCTAssertNil(secondService.operationStore.state(for: "gimp"))
    }

    func test_maintenance_probe_waits_for_running_mutation() async {
        let maintenanceFinished = expectation(description: "maintenance finished early")
        maintenanceFinished.isInverted = true
        let executor = SuspendingHomebrewCommandExecutor()
        let service = LocalHomebrewService(defaults: makeScratchDefaults("maintenance-waits")) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
        }
        let mutation = Task { try? await service.uninstall(token: "firefox") }
        while executor.requests.count < 1 { await Task.yield() }
        let maintenance = Task {
            let result = await SystemMaintenanceProbe().run(
                URL(fileURLWithPath: "/usr/bin/true"),
                arguments: [],
                environment: nil
            )
            maintenanceFinished.fulfill()
            return result
        }

        await fulfillment(of: [maintenanceFinished], timeout: 0.1)
        executor.finish(BrewProcessResult(exitCode: 0, output: ""))

        await mutation.value
        let maintenanceResult = await maintenance.value
        XCTAssertEqual(maintenanceResult?.exitCode, 0)
    }

    func test_homebrew_update_blocks_other_tokens_until_both_passes_finish() async {
        let executor = SuspendingHomebrewCommandExecutor()
        let service = LocalHomebrewService(
            defaults: makeScratchDefaults("global-homebrew-update")
        ) {
            $0.commandExecutor = executor
            $0.softwareScanner = EmptyInstalledSoftwareScanner()
            $0.brewBinaryProvider = { URL(fileURLWithPath: "/test/bin/brew") }
            $0.brewVersionProvider = { "test" }
        }

        let update = Task { try? await service.updateHomebrew(for: "gimp") }
        while executor.requests.count < 1 { await Task.yield() }

        try? await service.install(token: "firefox")
        await service.updateAll(tokens: ["zed", "zoom"])
        XCTAssertEqual(executor.requests.map(\.arguments), [["update"]])
        XCTAssertNil(service.operationStore.state(for: "zed"))
        XCTAssertNil(service.operationStore.state(for: "zoom"))
        XCTAssertFalse(service.isUpdatingAll)

        executor.finish(BrewProcessResult(exitCode: 0, output: "first pass"))
        while executor.requests.count < 2 { await Task.yield() }

        try? await service.install(token: "firefox")
        XCTAssertEqual(executor.requests.map(\.arguments), [["update"], ["update"]])

        executor.finish(BrewProcessResult(exitCode: 0, output: "second pass"))
        await update.value

        let install = Task { try? await service.install(token: "firefox") }
        while executor.requests.count < 3 { await Task.yield() }
        XCTAssertEqual(executor.requests.last?.arguments, ["fetch", "--cask", "firefox"])
        XCTAssertEqual(service.brewVersion, "test")

        try? await service.updateHomebrew(for: "gimp")
        XCTAssertEqual(service.brewVersion, "test")
        XCTAssertEqual(executor.requests.count, 3)

        executor.finish(.success)
        while executor.requests.count < 4 { await Task.yield() }
        XCTAssertEqual(executor.requests.last?.arguments, ["install", "--cask", "firefox"])
        executor.finish(BrewProcessResult(exitCode: 0, output: "installed"))
        await install.value
    }
}

@MainActor
private final class ControlledBrewProcessRunner: BrewProcessRunning {
    private let overlapExpectation: XCTestExpectation
    private var activeCount = 0
    private var continuations: [CheckedContinuation<BrewProcessResult, Never>] = []
    private var startWaiters: [(Int, CheckedContinuation<Void, Never>)] = []

    private(set) var maxActiveCount = 0
    private(set) var requests: [[String]] = []

    init(overlapExpectation: XCTestExpectation) {
        self.overlapExpectation = overlapExpectation
    }

    func run(
        executableURL _: URL,
        arguments: [String],
        environment _: [String: String],
        onStart: @escaping (Process) -> Void,
        onChunk _: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> BrewProcessResult {
        requests.append(arguments)
        activeCount += 1
        maxActiveCount = max(maxActiveCount, activeCount)
        if activeCount > 1 { overlapExpectation.fulfill() }
        resumeStartWaiters()
        onStart(Process())
        return await withCheckedContinuation { continuations.append($0) }
    }

    func waitForStarts(_ count: Int) async {
        guard requests.count < count else { return }
        await withCheckedContinuation { startWaiters.append((count, $0)) }
    }

    func finishNext() {
        precondition(!continuations.isEmpty)
        activeCount -= 1
        continuations.removeFirst().resume(
            returning: BrewProcessResult(exitCode: 0, output: "")
        )
    }

    private func resumeStartWaiters() {
        let ready = startWaiters.filter { $0.0 <= requests.count }
        startWaiters.removeAll { $0.0 <= requests.count }
        ready.forEach { $0.1.resume() }
    }
}

@MainActor
private final class SuspendingHomebrewCommandExecutor: HomebrewCommandExecuting {
    private(set) var requests: [HomebrewCommandRequest] = []
    private(set) var cancelledTokens: [String] = []
    private var continuation: CheckedContinuation<BrewProcessResult, Never>?

    func execute(
        _ request: HomebrewCommandRequest,
        onStart: @escaping @MainActor @Sendable () -> Void,
        onChunk _: @escaping @MainActor @Sendable (String) -> Void
    ) async throws -> BrewProcessResult {
        requests.append(request)
        onStart()
        return await withCheckedContinuation { continuation = $0 }
    }

    func cancel(token: String) -> Bool {
        guard continuation != nil else { return false }
        cancelledTokens.append(token)
        return true
    }

    func finish(_ result: BrewProcessResult) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
