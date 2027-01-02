//
//  LocalHomebrewService+Taps.swift
//  CaskHub
//
//  Created by Ali Elsokary on 11/11/2026.
//

import Foundation

extension LocalHomebrewService {
    static let lastTapUpdateKey = "lastTapUpdateAt"

    static func tapOperationToken(_ tapName: String) -> String {
        "caskhub-tap:\(tapName)"
    }

    func refreshTaps() async {
        guard let index = await tapIndexProvider() else { return }
        tapIndex = index
    }

    /// Where an installed cask's app should be, from brew's receipt; no disk access, so views may call it.
    func installedAppCandidates(for cask: Cask) -> [URL] {
        guard let installation = installationSnapshot.installation(for: cask.reference) else { return [] }
        return installation.appBundleNames.flatMap { name in
            applicationDirectories.map { $0.appendingPathComponent(name) }
        }
    }

    func isTrusted(_ cask: Cask) -> Bool {
        tapIndex.trusts(cask.reference)
    }

    /// A tap cask's first install waits for `confirmTrustedInstall`; brew trusts it on install.
    /// Trust is re-read first: `brew uninstall` drops a cask's trust, so the cached list goes stale.
    func installRequestingTrust(_ cask: Cask) async throws {
        if cask.thirdPartyTap != nil {
            let trust = await tapTrustProvider()
            tapIndex = TapIndex(taps: tapIndex.taps, casks: tapIndex.casks, trust: trust)
        }
        guard isTrusted(cask) else {
            pendingTrustInstall = cask
            return
        }
        try await install(cask)
    }

    func confirmTrustedInstall(_ cask: Cask) async throws {
        pendingTrustInstall = nil
        defer { Task { await refreshTaps() } }
        try await install(cask)
    }

    /// Only reached after brew refused: without its installed copy, brew must load the cask from the untrusted tap.
    /// brew drops the cask's trust again once the uninstall succeeds.
    func trustAndUninstall(token: String, removingData: Bool) async throws {
        defer { Task { await refreshTaps() } }
        try await runMutationSequence(
            .uninstalling,
            token: token,
            steps: [
                .exclusive(["trust", "--cask", token], cancellation: .never),
                .exclusive(uninstallArguments(token: token, removingData: removingData), cancellation: .never)
            ],
            origin: .individual
        )
    }

    func addTap(_ request: TapAddRequest) async throws {
        let token = Self.tapOperationToken(request.tapName)
        cancelledTapAdds.remove(request.tapName)
        try await runMutationSequence(
            .addingTap,
            token: token,
            steps: [.exclusive(request.brewArguments, cancellation: .untilPerforming)],
            origin: .individual,
            displayName: request.tapName
        )
        await refreshTaps()
        // The coordinator swallows cancellation, so the cancel request itself is the signal.
        guard cancelledTapAdds.remove(request.tapName) != nil else { return }
        if tapIndex.taps.contains(where: { $0.name == request.tapName }) {
            try? await runMutation(.removingTap, token: token, args: ["untap", request.tapName])
            await refreshTaps()
        }
        throw CancellationError()
    }

    /// The failure a tap add or removal left behind, cleared on read so it shows once.
    func takeTapFailureMessage(_ tapName: String) -> String? {
        let token = Self.tapOperationToken(tapName)
        guard case let .failure(failure) = actionAlert(for: token) else { return nil }
        send(.dismissFailure(token: token))
        return failure.message
    }

    func cancelAddTap(_ tapName: String) {
        cancelledTapAdds.insert(tapName)
        cancelInstall(token: Self.tapOperationToken(tapName))
    }

    func removalPreview(for tapName: String) async -> TapRemovalPreview {
        let casks = installationSnapshot.installedCasks.values
            .filter { $0.tap == tapName }
            .sorted { $0.token < $1.token }
            .map { installation in
                tapIndex.casks.first { $0.reference == CaskReference.make(token: installation.token, tap: tapName) }
                    ?? Cask.receiptRow(for: installation)
            }
        return TapRemovalPreview(
            tapName: tapName,
            installedCasks: casks,
            installedFormulae: await installedFormulaeProvider(tapName)
        )
    }

    func removeTap(_ preview: TapRemovalPreview) async throws {
        try await runMutationSequence(
            .removingTap,
            token: Self.tapOperationToken(preview.tapName),
            steps: [.exclusive(["untap"] + (preview.removesInstalledItems ? ["--force"] : []) + [preview.tapName], cancellation: .never)],
            origin: .individual,
            displayName: preview.tapName
        )
        await refreshTaps()
        await refreshHomebrewOutdated()
    }

    static let metadataUpdateOperationToken = "caskhub-homebrew-metadata"

    private var hasNonMetadataActiveOperations: Bool {
        operationStore.isUpdatingAll || operationStore.boxes.contains {
            $0.key != Self.metadataUpdateOperationToken && $0.value.state?.action != nil
        }
    }

    /// Pulls every tap so tap-cask updates appear; never runs beside a cask operation.
    /// `brew update` also updates Homebrew itself, so background runs require a third-party tap.
    func updateTapsIfStale(now: Date, maxAge: TimeInterval) async {
        guard !tapIndex.taps.isEmpty, !hasNonMetadataActiveOperations else { return }
        if let last = defaults.object(forKey: Self.lastTapUpdateKey) as? Date,
           now.timeIntervalSince(last) < maxAge {
            return
        }
        do {
            try await runHomebrewMetadataUpdate(now: now)
        } catch {
            return
        }
        await refresh()
        await refreshTaps()
        await refreshHomebrewOutdated()
    }

    /// Explicit refresh: always runs `brew update --quiet` and bypasses the tap guard and throttle.
    func updateHomebrewMetadata(now: Date = .now) async throws {
        try await runHomebrewMetadataUpdate(now: now)
    }

    private func runHomebrewMetadataUpdate(now: Date) async throws {
        while let existing = activeTapUpdateTask, existing.isCancelled {
            try Task.checkCancellation()
            await existing.value
        }
        guard !hasNonMetadataActiveOperations else {
            throw HomebrewMetadataUpdateError.operationInProgress
        }
        try Task.checkCancellation()
        let task = activeTapUpdateTask ?? startHomebrewMetadataUpdate(now: now)
        let waiterID = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    cancelMetadataWaiter(id: waiterID, task: task)
                    return
                }
                tapUpdateWaiters[waiterID] = continuation
            }
        } onCancel: { [weak self] in
            Task { @MainActor in
                self?.cancelMetadataWaiter(id: waiterID, task: task)
            }
        }
    }

    private func startHomebrewMetadataUpdate(now: Date) -> Task<Void, Never> {
        let token = Self.metadataUpdateOperationToken
        operationStore.send(
            .begin(
                CaskOperationProgress(
                    token: token,
                    displayName: String(localized: "Homebrew"),
                    action: .updatingHomebrew,
                    phase: .performing
                ),
                canCancel: false
            ),
            for: token
        )
        let task = Task { @MainActor [self] in
            var outcome: Result<Void, Error>
            do {
                guard await lanes.acquire(.exclusive, token: token, onWait: {}) else {
                    throw CancellationError()
                }
                defer { lanes.release(.exclusive) }
                try Task.checkCancellation()
                try await tapUpdateProvider()
                defaults.set(now, forKey: Self.lastTapUpdateKey)
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
            finishHomebrewMetadataUpdate(outcome: outcome, token: token)
        }
        activeTapUpdateTask = task
        return task
    }

    private func finishHomebrewMetadataUpdate(outcome: Result<Void, Error>, token: String) {
        activeTapUpdateTask = nil
        operationStore.send(.clear, for: token)
        let waiters = tapUpdateWaiters
        tapUpdateWaiters.removeAll()
        for continuation in waiters.values {
            continuation.resume(with: outcome)
        }
    }

    private func cancelMetadataWaiter(id: UUID, task: Task<Void, Never>) {
        guard activeTapUpdateTask == task else { return }
        if let continuation = tapUpdateWaiters.removeValue(forKey: id) {
            continuation.resume(throwing: CancellationError())
        }
        guard tapUpdateWaiters.isEmpty else { return }
        task.cancel()
        _ = lanes.cancelWaiting(token: Self.metadataUpdateOperationToken)
    }
}

enum HomebrewMetadataUpdateError: LocalizedError, Equatable {
    case operationInProgress

    var errorDescription: String? {
        switch self {
        case .operationInProgress:
            return String(localized: "Wait for the current Homebrew operation to finish before refreshing updates.")
        }
    }
}
