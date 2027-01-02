//
//  HomebrewTapLoaderTests.swift
//  CaskHubTests
//
//  Created by Ali Elsokary on 11/11/2026.
//

@testable import CaskHub
import XCTest

final class HomebrewTapLoaderTests: XCTestCase {
    private let tapInfoJSON = """
    [{"name": "homebrew/cask", "path": "/opt/homebrew/Library/Taps/homebrew/homebrew-cask", "official": true,
      "trusted": true, "formula_names": [], "cask_tokens": ["figma"]},
     {"name": "macos-fuse-t/cask", "path": "/opt/homebrew/Library/Taps/macos-fuse-t/homebrew-cask",
      "official": false, "trusted": false, "formula_names": ["macos-fuse-t/cask/sshfs-fuse-t"],
      "cask_tokens": ["macos-fuse-t/cask/fuse-t-sshfs", "macos-fuse-t/cask/fuse-t"],
      "cask_files": ["/opt/homebrew/Library/Taps/macos-fuse-t/homebrew-cask/Casks/fuse-t-sshfs.rb",
                     "/opt/homebrew/Library/Taps/macos-fuse-t/homebrew-cask/Casks/f/fuse-t.rb"],
      "remote": "https://github.com/macos-fuse-t/homebrew-cask"},
     {"name": "paninihouse/brewer-cmd", "path": "/opt/homebrew/Library/Taps/paninihouse/homebrew-brewer-cmd",
      "official": false, "trusted": true, "formula_names": [], "cask_tokens": [], "cask_files": [],
      "remote": "https://github.com/paninihouse/homebrew-brewer-cmd"}]
    """

    private let trustJSON = """
    {"taps": ["paninihouse/brewer-cmd"], "formulae": ["cameroncooke/axe/axe"],
     "casks": ["macos-fuse-t/cask/fuse-t"], "commands": []}
    """

    func test_tap_info_decoding_drops_official_taps_and_counts_items() throws {
        let taps = try XCTUnwrap(HomebrewTapLoader.taps(in: tapInfoJSON))

        XCTAssertEqual(taps.map(\.name), ["macos-fuse-t/cask", "paninihouse/brewer-cmd"])
        XCTAssertEqual(taps[0].caskCount, 2)
        XCTAssertEqual(taps[0].formulaCount, 1)
        XCTAssertFalse(taps[0].trusted)
        XCTAssertEqual(taps[0].remote, "https://github.com/macos-fuse-t/homebrew-cask")
    }

    func test_trust_covers_casks_whole_taps_and_official_casks() throws {
        let trust = try XCTUnwrap(HomebrewTapLoader.trust(in: trustJSON))

        XCTAssertTrue(trust.trusts("macos-fuse-t/cask/fuse-t"))
        XCTAssertTrue(trust.trusts("paninihouse/brewer-cmd/anything"))
        XCTAssertFalse(trust.trusts("macos-fuse-t/cask/fuse-t-sshfs"))
        XCTAssertFalse(trust.trusts("romankurnovskii/awesome-brew/halloy"))
        XCTAssertTrue(trust.trusts("figma"))
    }

    func test_garbage_output_is_rejected() {
        XCTAssertNil(HomebrewTapLoader.taps(in: "garbage"))
        XCTAssertNil(HomebrewTapLoader.trust(in: "Error: oops"))
    }

    func test_index_uses_brew_json_for_trusted_and_text_for_untrusted_casks() throws {
        let taps = try XCTUnwrap(HomebrewTapLoader.taps(in: tapInfoJSON))
        let trust = try XCTUnwrap(HomebrewTapLoader.trust(in: trustJSON))
        let trustedInfo = [try tapInfoCask("fuse-t", tap: "macos-fuse-t/cask", version: "1.2.9")]
        var readPaths: [String] = []

        let index = HomebrewTapLoader.makeIndex(taps: taps, trust: trust, trustedCasks: trustedInfo) { path in
            readPaths.append(path)
            return "cask \"fuse-t-sshfs\" do\n  version \"1.0.2\"\n  name \"SSHFS\"\nend\n"
        }

        XCTAssertEqual(index.casks.map(\.reference), ["macos-fuse-t/cask/fuse-t", "macos-fuse-t/cask/fuse-t-sshfs"])
        XCTAssertEqual(index.casks.map(\.provenance), [.tapInfo, .tapSource])
        XCTAssertEqual(index.casks[1].displayName, "SSHFS")
        XCTAssertEqual(readPaths, ["/opt/homebrew/Library/Taps/macos-fuse-t/homebrew-cask/Casks/fuse-t-sshfs.rb"])
        XCTAssertEqual(index.casks.filter { $0.tap == "macos-fuse-t/cask" }.count, 2)
        XCTAssertTrue(index.casks.filter { $0.tap == "paninihouse/brewer-cmd" }.isEmpty)
    }

    func test_trusted_cask_missing_from_brew_json_falls_back_to_text() throws {
        let taps = try XCTUnwrap(HomebrewTapLoader.taps(in: tapInfoJSON))
        let trust = try XCTUnwrap(HomebrewTapLoader.trust(in: trustJSON))

        let index = HomebrewTapLoader.makeIndex(taps: taps, trust: trust, trustedCasks: nil) { _ in
            "cask \"x\" do\n  version \"9\"\nend\n"
        }

        XCTAssertEqual(index.casks.map(\.provenance), [.tapSource, .tapSource])
    }

    func test_unreadable_cask_file_still_lists_the_token() throws {
        let taps = try XCTUnwrap(HomebrewTapLoader.taps(in: tapInfoJSON))
        let trust = TapTrust(taps: [], casks: [])

        let index = HomebrewTapLoader.makeIndex(taps: taps, trust: trust, trustedCasks: nil) { _ in nil }

        XCTAssertEqual(index.casks.map(\.displayName), ["fuse-t", "fuse-t-sshfs"])
    }

    func test_custom_remote_taps_match_trust_by_remote_url() throws {
        let json = """
        [{"name": "user/casks", "official": false, "trusted": false, "custom_remote": true,
          "remote": "https://GitHub.com/User/casks", "cask_tokens": ["user/casks/tool"], "cask_files": []},
         {"name": "user/whole", "official": false, "trusted": true, "custom_remote": false,
          "remote": "https://github.com/user/homebrew-whole", "cask_tokens": ["user/whole/app"], "cask_files": []}]
        """
        let taps = try XCTUnwrap(HomebrewTapLoader.taps(in: json))
        let trust = TapTrust(taps: [], casks: ["https://github.com/user/casks/tool"])
        let index = HomebrewTapLoader.makeIndex(taps: taps, trust: trust, trustedCasks: nil) { _ in nil }

        XCTAssertTrue(index.trusts("user/casks/tool"))
        XCTAssertTrue(index.trusts("user/whole/app"), "brew's own whole-tap trust flag")
        XCTAssertFalse(index.trusts("user/casks/other"))
        XCTAssertTrue(index.trusts("figma"))
    }

    func test_missing_trust_output_means_nothing_is_trusted() {
        XCTAssertEqual(HomebrewTapLoader.trustOrNone(nil), TapTrust(taps: [], casks: []))
        XCTAssertEqual(HomebrewTapLoader.trustOrNone("Error: Unknown command: trust"), TapTrust(taps: [], casks: []))
        XCTAssertEqual(HomebrewTapLoader.trustOrNone(trustJSON).casks, ["macos-fuse-t/cask/fuse-t"])
    }

    func test_update_gives_up_on_a_hung_brew_at_the_timeout() async throws {
        let brew = try makeScript("#!/bin/sh\nsleep 30\n", name: "hung-brew")
        defer { try? FileManager.default.removeItem(at: brew) }
        let start = Date()

        do {
            try await HomebrewTapLoader().update(from: brew, timeout: 0.3, killGracePeriod: 0.2)
            XCTFail("timed out brew update must throw")
        } catch let LocalHomebrewError.brewCommandFailed(failure) {
            XCTAssertTrue(failure.diagnostic.contains("timed out"))
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func test_update_escalates_to_sigkill_when_process_ignores_sigterm() async throws {
        let dir = try makeTempDir("sigkill-brew")
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("started")
        let brew = try makeScript(
            "#!/bin/sh\ntrap '' TERM\ntouch \"\(marker.path)\"\nsleep 30\n",
            at: dir.appendingPathComponent("brew")
        )
        let start = Date()
        let task = Task {
            try await HomebrewTapLoader().update(from: brew, timeout: 30, killGracePeriod: 0.2)
        }
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        task.cancel()

        do {
            try await task.value
            XCTFail("SIGTERM-ignoring brew update must terminate via SIGKILL on cancellation")
        } catch is CancellationError {
            // expected
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func test_update_passes_quiet_flag_and_succeeds_on_zero_exit() async throws {
        let dir = try makeTempDir("quiet-brew")
        defer { try? FileManager.default.removeItem(at: dir) }
        let argsFile = dir.appendingPathComponent("args.txt")
        let brew = try makeScript(
            "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"\(argsFile.path)\"\nexit 0\n",
            at: dir.appendingPathComponent("brew")
        )

        try await HomebrewTapLoader().update(from: brew, timeout: 5)

        let args = try String(contentsOf: argsFile, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(args, ["update", "--quiet"])
    }

    func test_update_throws_brew_binary_not_found_when_url_is_nil() async {
        do {
            try await HomebrewTapLoader().update(from: nil)
            XCTFail("missing brew binary must throw")
        } catch LocalHomebrewError.brewBinaryNotFound {
            // expected
        } catch {
            XCTFail("unexpected error: \(error)")
        }
    }

    func test_update_throws_with_diagnostic_on_nonzero_exit() async throws {
        let brew = try makeScript("#!/bin/sh\necho 'Error: Failed to download metadata' >&2\nexit 1\n", name: "fail-brew")
        defer { try? FileManager.default.removeItem(at: brew) }

        do {
            try await HomebrewTapLoader().update(from: brew, timeout: 5)
            XCTFail("failing brew update must throw")
        } catch let LocalHomebrewError.brewCommandFailed(failure) {
            XCTAssertEqual(failure.arguments, ["update", "--quiet"])
            XCTAssertEqual(failure.exitCode, 1)
            XCTAssertTrue(failure.diagnostic.contains("Failed to download metadata"))
        }
    }

    func test_update_with_empty_stderr_uses_clean_fallback_without_duplication() async throws {
        let brew = try makeScript("#!/bin/sh\nexit 1\n", name: "silent-fail-brew")
        defer { try? FileManager.default.removeItem(at: brew) }

        do {
            try await HomebrewTapLoader().update(from: brew, timeout: 5)
            XCTFail("failing brew update must throw")
        } catch let error as LocalHomebrewError {
            XCTAssertEqual(error.errorDescription, "`brew update --quiet` failed (exit 1).")
        }
    }

    func test_update_cancels_running_process_when_task_is_cancelled() async throws {
        let dir = try makeTempDir("cancel-brew")
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("started")
        let brew = try makeScript(
            "#!/bin/sh\ntouch \"\(marker.path)\"\nsleep 30\n",
            at: dir.appendingPathComponent("brew")
        )
        let start = Date()
        let task = Task { try await HomebrewTapLoader().update(from: brew, timeout: 30, killGracePeriod: 0.2) }
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: marker.path), Date() < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        task.cancel()

        do {
            try await task.value
            XCTFail("cancelled brew update must throw CancellationError")
        } catch is CancellationError {
            // expected
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func test_update_pre_spawn_cancellation_never_executes_script() async throws {
        let dir = try makeTempDir("prespawn-cancel-brew")
        defer { try? FileManager.default.removeItem(at: dir) }
        let marker = dir.appendingPathComponent("started")
        let brew = try makeScript("#!/bin/sh\ntouch \"\(marker.path)\"\n", at: dir.appendingPathComponent("brew"))

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await HomebrewTapLoader().update(from: brew, timeout: 5)
        }
        do {
            try await task.value
            XCTFail("pre-cancelled task must throw CancellationError")
        } catch is CancellationError {
            // expected
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: marker.path))
    }

    func test_load_survives_a_trusted_tap_larger_than_the_process_argument_limit() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("big-tap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tokens = (0..<5000).map { "\"user/big/app\($0)\"" }.joined(separator: ",")
        try """
        [{"name": "user/big", "path": "/x", "official": false, "trusted": true, "formula_names": [],
          "cask_tokens": [\(tokens)], "cask_files": [], "remote": "https://github.com/user/homebrew-big"}]
        """.write(to: dir.appendingPathComponent("tap-info.json"), atomically: true, encoding: .utf8)
        let brew = dir.appendingPathComponent("brew")
        try """
        #!/bin/sh
        case "$1" in
        tap-info) cat "\(dir.path)/tap-info.json" ;;
        trust) echo '{"taps": ["user/big"], "casks": []}' ;;
        info) echo "$#" >> "\(dir.path)/info-arg-counts"; echo '{"casks": []}' ;;
        esac
        """.write(to: brew, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: brew.path)

        let index = await HomebrewTapLoader().load(from: brew)

        XCTAssertEqual(index?.casks.count, 5000)
        let counts = try String(contentsOf: dir.appendingPathComponent("info-arg-counts"), encoding: .utf8)
            .split(separator: "\n").compactMap { Int($0) }
        XCTAssertEqual(counts.reduce(0) { $0 + $1 - 3 }, 5000, "every trusted cask goes through brew info")
        XCTAssertLessThan(counts.max() ?? .max, 4096)
    }

    private func tapInfoCask(_ token: String, tap: String, version: String) throws -> Cask {
        let json = """
        {"token": "\(token)", "full_token": "\(tap)/\(token)", "tap": "\(tap)", "name": ["\(token)"],
         "homepage": "https://example.com", "version": "\(version)",
         "outdated": false, "deprecated": false, "disabled": false}
        """
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        var cask = try decoder.decode(Cask.self, from: Data(json.utf8))
        cask.provenance = .tapInfo
        return cask
    }
}

private extension HomebrewTapLoaderTests {
    func makeTempDir(_ prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func makeScript(_ body: String, name: String) throws -> URL {
        try makeScript(body, at: FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString)"))
    }

    func makeScript(_ body: String, at url: URL) throws -> URL {
        try body.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
