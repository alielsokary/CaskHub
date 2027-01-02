//
//  HomebrewTapLoader.swift
//  CaskHub
//
//  Created by Ali Elsokary on 11/11/2026.
//

import Foundation

nonisolated struct HomebrewTapLoader: Sendable {
    private static let environment = ["HOMEBREW_NO_AUTO_UPDATE": "1"]

    /// Reads taps without evaluating tap Ruby: only trusted casks go through `brew info`.
    @concurrent
    func load(from brewURL: URL?) async -> TapIndex? {
        guard let brewURL,
              let tapInfo = Self.run(brewURL, ["tap-info", "--json", "--installed"]),
              let taps = Self.taps(in: tapInfo)
        else { return nil }
        let trust = Self.trustOrNone(Self.run(brewURL, ["trust", "--json=v1"]))
        let provisional = TapIndex(taps: taps, casks: [], trust: trust)
        let trustedReferences = taps.flatMap(\.caskTokens).filter(provisional.trusts)
        // Process raises an uncaught exception past 4096 arguments, so big trusted taps go in batches.
        let batches = stride(from: 0, to: trustedReferences.count, by: 1000).map {
            Array(trustedReferences[$0..<min($0 + 1000, trustedReferences.count)])
        }
        let trustedCasks = batches.flatMap {
            Self.run(brewURL, ["info", "--cask", "--json=v2"] + $0).flatMap(Self.infoCasks) ?? []
        }
        return Self.makeIndex(taps: taps, trust: trust, trustedCasks: trustedCasks) {
            try? String(contentsOfFile: $0, encoding: .utf8)
        }
    }

    @concurrent
    func installedFormulae(in tap: String, from brewURL: URL?) async -> [String] {
        guard let brewURL, let output = Self.run(brewURL, ["list", "--formula", "--full-name"]) else { return [] }
        return output.split(whereSeparator: \.isNewline).map(String.init).filter { $0.hasPrefix("\(tap)/") }
    }

    @concurrent
    func trust(from brewURL: URL?) async -> TapTrust {
        Self.trustOrNone(brewURL.flatMap { Self.run($0, ["trust", "--json=v1"]) })
    }

    // ponytail: fixed 5 min ceiling while holding the exclusive lane.
    /// Writes to a temp file so git children outliving a terminated brew cannot hold a pipe open.
    @concurrent
    func update(
        from brewURL: URL?,
        arguments: [String] = ["update", "--quiet"],
        timeout: TimeInterval = 300,
        killGracePeriod: TimeInterval = 5
    ) async throws {
        guard let brewURL else { throw LocalHomebrewError.brewBinaryNotFound }
        try Task.checkCancellation()
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("caskhub-brew-update-\(UUID().uuidString).log")
        guard FileManager.default.createFile(atPath: outputURL.path, contents: nil),
              let outputHandle = try? FileHandle(forWritingTo: outputURL) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw LocalHomebrewError.brewCommandFailed(
                args: arguments,
                exitCode: -1,
                stderr: String(localized: "Could not open output log for brew update.")
            )
        }
        defer {
            try? outputHandle.close()
            try? FileManager.default.removeItem(at: outputURL)
        }

        let outcome = try await Self.runUpdateProcess(
            brewURL: brewURL,
            arguments: arguments,
            outputHandle: outputHandle,
            timeout: timeout,
            killGracePeriod: killGracePeriod
        )
        let shouldReadLog = outcome.wasTimedOut || outcome.status != 0 || outcome.reason == .uncaughtSignal
        let rawOutput = shouldReadLog && !outcome.wasCancelled ? Self.readLogTail(at: outputURL) : ""
        try Self.validateUpdateOutcome(outcome, arguments: arguments, output: rawOutput)
    }

    private struct UpdateOutcome: Sendable {
        let status: Int32
        let reason: Process.TerminationReason
        let wasCancelled: Bool
        let wasTimedOut: Bool
    }

    private static func readLogTail(at url: URL, maxBytes: UInt64 = 65_536) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let offset = fileSize > maxBytes ? fileSize - maxBytes : 0
        try? handle.seek(toOffset: offset)
        let data = (try? handle.readToEnd()) ?? Data()
        // swiftlint:disable:next optional_data_string_conversion
        return String(decoding: data, as: UTF8.self)
    }

    private static func runUpdateProcess(
        brewURL: URL,
        arguments: [String],
        outputHandle: FileHandle,
        timeout: TimeInterval,
        killGracePeriod: TimeInterval
    ) async throws -> UpdateOutcome {
        let process = Process()
        process.executableURL = brewURL
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outputHandle
        process.standardError = outputHandle

        let state = UpdateProcessState(killGracePeriod: killGracePeriod)
        let result: (status: Int32, reason: Process.TerminationReason) = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                guard state.beginLaunch(isTaskCancelled: Task.isCancelled) else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                process.terminationHandler = { finished in
                    state.markFinished()
                    continuation.resume(returning: (finished.terminationStatus, finished.terminationReason))
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    state.markFinished()
                    continuation.resume(throwing: error)
                    return
                }
                state.markStarted(process, timeout: timeout)
            }
        } onCancel: {
            state.requestCancel()
        }
        return UpdateOutcome(
            status: result.status,
            reason: result.reason,
            wasCancelled: state.wasCancelled,
            wasTimedOut: state.wasTimedOut
        )
    }

    private static func validateUpdateOutcome(_ outcome: UpdateOutcome, arguments: [String], output: String) throws {
        if outcome.wasCancelled { throw CancellationError() }
        let diagnostic = HomebrewOutputDiagnostics.make(from: output)
        if outcome.wasTimedOut {
            throw LocalHomebrewError.brewCommandFailed(
                args: arguments,
                exitCode: outcome.status,
                stderr: diagnostic.isEmpty ? String(localized: "Homebrew update timed out.") : diagnostic
            )
        }
        guard outcome.status == 0 && outcome.reason != .uncaughtSignal else {
            throw LocalHomebrewError.brewCommandFailed(
                args: arguments,
                exitCode: outcome.status,
                stderr: diagnostic
            )
        }
    }

    static func taps(in tapInfoJSON: String) -> [TapSummary]? {
        guard let taps = try? decoder.decode([TapSummary].self, from: Data(tapInfoJSON.utf8)) else { return nil }
        return taps.filter { !$0.official && !CaskReference.isOfficial(tap: $0.name) }.sorted { $0.name < $1.name }
    }

    /// Older brew has no `trust` command; then nothing counts as trusted and every first install asks.
    static func trustOrNone(_ output: String?) -> TapTrust {
        output.flatMap(trust(in:)) ?? TapTrust(taps: [], casks: [])
    }

    static func trust(in trustJSON: String) -> TapTrust? {
        try? decoder.decode(TapTrust.self, from: Data(trustJSON.utf8))
    }

    static func makeIndex(
        taps: [TapSummary],
        trust: TapTrust,
        trustedCasks: [Cask]?,
        readFile: (String) -> String?
    ) -> TapIndex {
        let infoByReference = Dictionary((trustedCasks ?? []).map { ($0.reference, $0) }) { first, _ in first }
        let casks = taps.flatMap { tap in
            let files = Dictionary(tap.caskFiles.map { (fileToken($0), $0) }) { first, _ in first }
            return tap.caskTokens.map { reference in
                if let info = infoByReference[reference] { return info }
                let token = CaskReference.bareToken(reference)
                let source = files[token].flatMap(readFile) ?? ""
                return CaskFileTextParser.cask(fromSource: source, token: token, tap: tap.name)
            }
        }
        return TapIndex(taps: taps, casks: casks.sorted { $0.reference < $1.reference }, trust: trust)
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }()

    private static func infoCasks(_ output: String) -> [Cask]? {
        struct Output: Decodable { let casks: [Cask] }
        return (try? decoder.decode(Output.self, from: Data(output.utf8)))?.casks.map {
            var cask = $0
            cask.provenance = .tapInfo
            return cask
        }
    }

    private static func fileToken(_ path: String) -> String {
        URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }

    private static func run(_ brewURL: URL, _ arguments: [String]) -> String? {
        guard let result = ProcessCapture.capture(brewURL, arguments: arguments, environment: environment),
              result.status == 0
        else { return nil }
        return result.output
    }
}

private nonisolated final class UpdateProcessState: @unchecked Sendable {
    private let lock = NSLock()
    private let killGracePeriod: TimeInterval
    private var process: Process?
    private var cancelled = false
    private var timedOut = false
    private var finished = false
    private var escalationScheduled = false
    private var deadlineWorkItem: DispatchWorkItem?
    private var killWorkItem: DispatchWorkItem?

    init(killGracePeriod: TimeInterval) {
        self.killGracePeriod = killGracePeriod
    }

    var wasCancelled: Bool { lock.withLock { cancelled } }
    var wasTimedOut: Bool { lock.withLock { timedOut } }
    var isFinished: Bool { lock.withLock { finished } }

    func beginLaunch(isTaskCancelled: Bool) -> Bool {
        lock.withLock {
            if isTaskCancelled || cancelled {
                cancelled = true
                finished = true
                return false
            }
            return true
        }
    }

    func markStarted(_ process: Process, timeout: TimeInterval) {
        let escalationPID: Int32?
        let deadline: DispatchWorkItem?
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        self.process = process
        if cancelled {
            escalationPID = terminateLocked()
            deadline = nil
        } else {
            escalationPID = nil
            let item = DispatchWorkItem { [weak self] in self?.requestTimeout() }
            deadlineWorkItem = item
            deadline = item
        }
        lock.unlock()
        if let escalationPID { scheduleKillEscalation(pid: escalationPID) }
        if let deadline { DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: deadline) }
    }

    func requestCancel() {
        let escalationPID: Int32? = lock.withLock {
            cancelled = true
            return terminateLocked()
        }
        if let escalationPID { scheduleKillEscalation(pid: escalationPID) }
    }

    private func requestTimeout() {
        let escalationPID: Int32? = lock.withLock {
            guard !finished, !cancelled else { return nil }
            timedOut = true
            return terminateLocked()
        }
        if let escalationPID { scheduleKillEscalation(pid: escalationPID) }
    }

    private func terminateLocked() -> Int32? {
        guard !finished, let running = process, running.isRunning else { return nil }
        let pid = running.processIdentifier
        running.terminate()
        guard !escalationScheduled else { return nil }
        escalationScheduled = true
        return pid
    }

    private func scheduleKillEscalation(pid: Int32) {
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let stillRunningPID: Int32? = self.lock.withLock {
                guard !self.finished, let running = self.process, running.isRunning,
                      running.processIdentifier == pid else { return nil }
                return pid
            }
            guard let stillRunningPID else { return }
            SystemHomebrewCommandExecutor.signalTree(pid: stillRunningPID, signal: SIGKILL)
        }
        let shouldSchedule: Bool = lock.withLock {
            guard !finished else { return false }
            killWorkItem = item
            return true
        }
        if shouldSchedule {
            DispatchQueue.global().asyncAfter(deadline: .now() + killGracePeriod, execute: item)
        }
    }

    func markFinished() {
        lock.withLock {
            finished = true
            process = nil
            deadlineWorkItem?.cancel()
            deadlineWorkItem = nil
            killWorkItem?.cancel()
            killWorkItem = nil
        }
    }
}
