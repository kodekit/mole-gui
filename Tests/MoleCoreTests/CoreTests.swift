import Foundation
import Testing
@testable import MoleCore

@Suite struct CommandTests {
    @Test func displayQuotesPaths() {
        let command = MoleCommand.uninstall(paths: ["/Applications/It's Here.app"], dryRun: true, permanent: false, data: .keep)
        #expect(command.arguments == ["uninstall", "--dry-run", "--keep-data", "--", "/Applications/It's Here.app"])
        #expect(command.displayString == #"mo uninstall --dry-run --keep-data -- '/Applications/It'\''s Here.app'"#)
    }

    @Test func debugStaysAheadOfPositionalArguments() {
        let command = MoleCommand.uninstall(paths: ["/Applications/A.app"], dryRun: false, permanent: false, data: .standard)
        #expect(command.debugging(true).arguments == ["uninstall", "--debug", "--", "/Applications/A.app"])
        #expect(command.debugging(false) == command)
    }

    @Test func realRunsNeverCarryDryRunAndPreviewsAlwaysDo() {
        for (preview, real) in [
            (MoleCommand.clean(dryRun: true), MoleCommand.clean(dryRun: false)),
            (.optimize(dryRun: true), .optimize(dryRun: false)), (.purge(dryRun: true), .purge(dryRun: false)),
            (.installer(dryRun: true), .installer(dryRun: false)), (.slim(dryRun: true), .slim(dryRun: false)),
            (.remove(dryRun: true), .remove(dryRun: false)), (.completion(dryRun: true), .completion(dryRun: false)),
        ] {
            #expect(preview.arguments.contains("--dry-run"))
            #expect(!real.arguments.contains("--dry-run"))
        }
    }
}

@Suite struct InstallationTests {
    private let executable = URL(fileURLWithPath: "/usr/local/bin/mo")

    @Test func parsesVersion() throws {
        let installation = try #require(MoleInstallation(executable: executable, versionOutput: """

        Mole version 1.78.0
        Channel: Nightly (b4be6be)
        macOS: 26.7.3
        Architecture: x86_64
        Install: Manual
        """))
        #expect(installation.version == "1.78.0")
        #expect(installation.isNightly)
        #expect(!installation.isHomebrew)
        #expect(installation.details.map(\.label) == ["Channel", "macOS", "Architecture", "Install"])
        #expect(MoleInstallation(executable: executable, versionOutput: "command not found") == nil)
    }

    @Test func environmentKeepsShellPathFirst() {
        let environment = ShellEnvironment.compose(base: ["HOME": "/Users/a", "PATH": "/usr/bin:/bin"], shellPath: "/opt/tool/bin:/usr/bin")
        let path = environment["PATH"]!.split(separator: ":").map(String.init)
        #expect(path.first == "/opt/tool/bin")
        #expect(path.contains("/usr/local/bin"))
        #expect(path.filter { $0 == "/usr/bin" }.count == 1)
    }
}

@Suite struct FormatTests {
    @Test func versions() throws {
        let old = try #require(SemanticVersion("1.9.0")), new = try #require(SemanticVersion("V1.78.0"))
        #expect(old < new)
        #expect(SemanticVersion("1.2") == SemanticVersion("1.2.0"))
        #expect(SemanticVersion("main") == nil)
        #expect(ReleaseChecker.version(from: Data(#"{"tag_name":"V1.78.0"}"#.utf8)) == new)
    }

    @Test func sizes() {
        #expect(ByteFormat.bytes("4.50GB") == 4_500_000_000)
        #expect(ByteFormat.bytes("18KB") == 18_000)
        #expect(ByteFormat.bytes("0B") == 0)
        #expect(ByteFormat.bytes("size unknown") == nil)
        #expect(ByteFormat.string(12_600_000_000) == "12.6 GB")
        #expect(ByteFormat.string(512) == "512 B")
    }
}

@Suite struct ParserTests {
    @Test func cleanPreview() throws {
        let preview = CleanPreview(text: """
        # Mole Cleanup Preview - 2026-12-29 13:58:00
        #
        # Example:
        #   /Users/*/Library/Caches/com.example.app
        #

        === User essentials ===
        /Users/a/Library/Caches/com.demo  # 1.20GB, 18 items
        /Users/a/Library/Caches/com.demo/inner  # 200.0MB, counted under /Users/a/Library/Caches/com.demo
        /Users/a/Library/Logs/x # y  # size unknown

        === Empty ===

        === Browsers ===
        /Users/a/Library/Caches/Safari  # 642.1MB

        # ============================================
        # Potential cleanup: 1.84GB+
        # Items: 20
        # Categories: 2
        """)
        #expect(preview.createdAt == "2026-12-29 13:58:00")
        #expect(preview.sections.map(\.name) == ["User essentials", "Browsers"])
        #expect(preview.sections[0].items[0].note == "18 items")
        #expect(preview.sections[0].items[2].path == "/Users/a/Library/Logs/x # y")
        #expect(preview.sections[0].totalBytes == 1_200_000_000)
        #expect(preview.potentialSpace == "1.84GB+")
        #expect(preview.itemCount == 20)
    }

    @Test func purgeEstimate() {
        let estimate = PurgeEstimate(output: "Would free approximately: \u{1B}[0;32m12.60GB\u{1B}[0m + 1 unmeasured | Items: 4 | Free: 223GB")
        #expect(estimate.size == "12.60GB")
        #expect(estimate.items == 4)
        #expect(PurgeEstimate(output: "Nothing found").items == 0)
        #expect(PurgePaths.parse("# note\n~/Work\n\n  ~/Code  \n") == ["~/Work", "~/Code"])
    }

    @Test func statusToleratesNulls() throws {
        let json = #"{"host":"mac","health_score":92,"health_score_msg":"Good","cpu":{"usage":45.2,"per_core":null,"load1":1.5},"disks":null,"network":[{"name":"en0","rx_rate_mbs":0.5,"tx_rate_mbs":0.1,"ip":""}],"disk_io":{"read_rate":2.1},"zombie_parents":null}"#
        let status = try MoleJSON.decoder.decode(StatusSnapshot.self, from: Data(json.utf8))
        #expect(status.healthScore == 92)
        #expect(status.cpu?.load1 == 1.5)
        #expect(status.network?.first?.rxRateMbs == 0.5)
        #expect(status.diskIo?.readRate == 2.1)
    }

    @Test func historyLabels() throws {
        let json = #"{"logs":{},"limit":5,"sessions":[{"command":"clean-dry-run","run_id":"1","started_at":"2026-12-29 13:58:00","ended_at":"2026-12-29 13:59:00","items":84,"size":"4.80GB","failed_tasks":0,"actions":{"removed":0}},{"command":"purge","started_at":"x","ended_at":"","items":0,"size":""},{"command":"optimize","started_at":"x","ended_at":"y","items":0,"size":"0B","actions":{"rebuilt":3}},{"command":"installer","started_at":"x","ended_at":"","items":0,"size":"","actions":{"removed":1}}],"deletions":[{"timestamp":"t","mode":"trash","status":"ok","size_kb":null,"path":"/x"}]}"#
        let history = try MoleJSON.decoder.decode(HistoryReport.self, from: Data(json.utf8))
        #expect(history.sessions[0].isPreview)
        #expect(history.sessions[0].baseCommand == "clean")
        #expect(history.sessions.map(\.resultLabel) == ["4.80GB (84 items)", "Did not finish", "3 changes", "1 change"])
    }
}

@Suite struct RunnerTests {
    private let shell = URL(fileURLWithPath: "/bin/sh")

    @Test func capturesBothStreamsAndStatus() async throws {
        let output = try await CLIRunner().run(shell, ["-c", "echo out; echo err >&2; exit 3"], environment: [:])
        #expect(output.exitCode == 3)
        #expect(String(decoding: output.stdout, as: UTF8.self) == "out\n")
        #expect(output.errorText == "err")
    }

    @Test func survivesLargeOutput() async throws {
        let output = try await CLIRunner().run(shell, ["-c", "head -c 400000 /dev/zero; head -c 400000 /dev/zero >&2"], environment: ["PATH": "/usr/bin:/bin"])
        #expect(output.stdout.count == 400_000)
        #expect(output.stderr.count == 400_000)
    }

    @Test func timeoutEndsTheProcess() async throws {
        let start = ContinuousClock.now
        let output = try await CLIRunner().run(URL(fileURLWithPath: "/bin/sleep"), ["30"], environment: [:], timeout: .milliseconds(300))
        #expect(output.exitCode != 0)
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @Test func streamsLines() async throws {
        var lines: [String] = []
        for try await line in CLIRunner().lines(shell, ["-c", "printf 'a\\nb\\n'"], environment: [:]) {
            lines.append(String(decoding: line, as: UTF8.self))
        }
        #expect(lines == ["a", "b"])
    }

    @Test func missingExecutableThrows() async {
        await #expect(throws: CLIError.self) {
            _ = try await CLIRunner().run(URL(fileURLWithPath: "/nonexistent/mo"), [], environment: [:])
        }
    }
}
