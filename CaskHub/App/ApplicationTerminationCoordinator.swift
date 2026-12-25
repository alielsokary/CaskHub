//
//  ApplicationTerminationCoordinator.swift
//  CaskHub
//
//  Created by Ali Elsokary on 29/07/2026.
//

import AppKit

@MainActor
final class ApplicationTerminationCoordinator: NSObject, NSApplicationDelegate {
    typealias ActiveOperationsProvider = @MainActor () -> Bool
    typealias TerminationRequester = @MainActor () -> Void
    typealias QuitConfirmationPresenter = @MainActor () -> Bool
    typealias Relauncher = @MainActor () -> Void

    private var hasActiveOperations: ActiveOperationsProvider
    private let requestApplicationTermination: TerminationRequester
    private let presentQuitConfirmation: QuitConfirmationPresenter
    private let relaunchApplication: Relauncher
    private var relaunchRequested = false

    override init() {
        hasActiveOperations = { false }
        requestApplicationTermination = {
            NSApplication.shared.terminate(nil)
        }
        presentQuitConfirmation = {
            let alert = NSAlert()
            alert.messageText = String(localized: "Quit CaskHub?")
            alert.informativeText = String(localized: .alertQuitDuringOperation)
            alert.alertStyle = .warning
            alert.addButton(withTitle: String(localized: "Quit CaskHub"))
            alert.addButton(withTitle: String(localized: "Keep Running"))
            alert.buttons.first?.hasDestructiveAction = true
            alert.buttons.last?.keyEquivalent = "\u{1b}"
            return CrashReporter.withHangTrackingPaused {
                alert.runModal()
            } == .alertFirstButtonReturn
        }
        relaunchApplication = {
            do {
                try ApplicationRelauncher.relaunch()
            } catch {
                CrashReporter.capture(error)
            }
        }
        super.init()
    }

    init(
        hasActiveOperations: @escaping ActiveOperationsProvider,
        requestApplicationTermination: @escaping TerminationRequester,
        presentQuitConfirmation: @escaping QuitConfirmationPresenter,
        relaunchApplication: @escaping Relauncher
    ) {
        self.hasActiveOperations = hasActiveOperations
        self.requestApplicationTermination = requestApplicationTermination
        self.presentQuitConfirmation = presentQuitConfirmation
        self.relaunchApplication = relaunchApplication
        super.init()
    }

    func configure(hasActiveOperations: @escaping ActiveOperationsProvider) {
        self.hasActiveOperations = hasActiveOperations
    }

    func requestTermination() {
        requestApplicationTermination()
    }

    func requestRelaunch() {
        relaunchRequested = true
        requestApplicationTermination()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        CrashReporter.setApplicationActive(true)
    }

    func applicationWillResignActive(_ notification: Notification) {
        CrashReporter.setApplicationActive(false)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard hasActiveOperations() else {
            return .terminateNow
        }

        guard presentQuitConfirmation() else {
            relaunchRequested = false
            return .terminateCancel
        }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard relaunchRequested else { return }
        relaunchApplication()
    }
}
