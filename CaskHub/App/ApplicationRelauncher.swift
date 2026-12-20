//
//  ApplicationRelauncher.swift
//  CaskHub
//
//  Created by Ali Elsokary on 19/12/2026.
//

import Foundation

nonisolated enum ApplicationRelauncher {
    /// `open` on a bundle that is still running only activates the quitting copy, so the helper waits for the pid first.
    static func helperArguments(waitingFor pid: pid_t, thenRun executable: String, target: String) -> [String] {
        [
            "-c",
            "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; exec \"$2\" \"$3\"",
            "sh",
            String(pid),
            executable,
            target
        ]
    }

    static func relaunch(
        bundleURL: URL = Bundle.main.bundleURL,
        pid: pid_t = ProcessInfo.processInfo.processIdentifier
    ) throws {
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = helperArguments(waitingFor: pid, thenRun: "/usr/bin/open", target: bundleURL.path)
        try helper.run()
    }
}
