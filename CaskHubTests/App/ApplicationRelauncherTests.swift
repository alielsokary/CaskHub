//
//  ApplicationRelauncherTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 19/12/2026.
//

@testable import CaskHub
import XCTest

final class ApplicationRelauncherTests: XCTestCase {
    func test_helper_waits_for_the_process_to_exit_before_running() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ApplicationRelauncherTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = directory.appendingPathComponent("Cask Hub marker").path

        let stdin = Pipe()
        let oldApp = Process()
        oldApp.executableURL = URL(fileURLWithPath: "/bin/cat")
        oldApp.standardInput = stdin
        try oldApp.run()

        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ApplicationRelauncher.helperArguments(
            waitingFor: oldApp.processIdentifier,
            thenRun: "/usr/bin/touch",
            target: marker
        )
        try helper.run()

        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker))
        XCTAssertTrue(helper.isRunning)

        try stdin.fileHandleForWriting.close()
        oldApp.waitUntilExit()
        helper.waitUntilExit()

        XCTAssertTrue(FileManager.default.fileExists(atPath: marker))
        XCTAssertEqual(helper.terminationStatus, 0)
    }
}
