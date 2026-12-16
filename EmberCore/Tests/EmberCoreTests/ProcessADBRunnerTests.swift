import Foundation
import Testing
@testable import EmberCore

@Suite struct ProcessADBRunnerTests {
    @Test func locatePrefersEmberADBEnv() {
        let path = ProcessADBRunner.locateADB(
            env: ["EMBER_ADB": "/custom/adb", "PATH": "/usr/bin"],
            fileExists: { $0 == "/custom/adb" || $0 == "/usr/bin/adb" })
        #expect(path == "/custom/adb")
    }

    @Test func locateSearchesPathThenHomebrew() {
        let path = ProcessADBRunner.locateADB(
            env: ["PATH": "/a:/b"], fileExists: { $0 == "/b/adb" })
        #expect(path == "/b/adb")
        let brew = ProcessADBRunner.locateADB(
            env: ["PATH": "/usr/bin"], fileExists: { $0 == "/opt/homebrew/bin/adb" })
        #expect(brew == "/opt/homebrew/bin/adb")
        let sdk = ProcessADBRunner.locateADB(
            env: [:], fileExists: { $0 == "/opt/homebrew/share/android-commandlinetools/platform-tools/adb" })
        #expect(sdk == "/opt/homebrew/share/android-commandlinetools/platform-tools/adb")
    }

    @Test func locateReturnsNilWhenMissing() {
        #expect(ProcessADBRunner.locateADB(env: ["PATH": "/usr/bin"], fileExists: { _ in false }) == nil)
    }

    @Test func missingADBThrowsNotFound() async {
        let runner = ProcessADBRunner(adbPath: nil, env: [:], fileExists: { _ in false })
        await #expect(throws: ADBError.adbNotFound) {
            _ = try await runner.run(["devices"], timeout: 1)
        }
    }

    @Test func notFoundMessageNamesTheFix() {
        #expect(ADBError.adbNotFound.userMessage.contains("brew install android-platform-tools"))
    }

    @Test func timeoutKillsChildQuickly() async {
        let runner = ProcessADBRunner(adbPath: "/bin/sleep")
        let start = Date()
        await #expect(throws: ADBError.timedOut(seconds: 0.3)) {
            _ = try await runner.run(["30"], timeout: 0.3)
        }
        #expect(Date().timeIntervalSince(start) < 10)   // killed, not waited out
    }

    @Test func capturesStdoutAndExitCode() async throws {
        let runner = ProcessADBRunner(adbPath: "/bin/sh")
        let r = try await runner.run(["-c", "printf hello; echo oops >&2; exit 3"], timeout: 5)
        #expect(r.text == "hello")
        #expect(r.stderr.contains("oops"))
        #expect(r.exitCode == 3)
    }

    @Test func largeOutputDoesNotDeadlock() async throws {
        let runner = ProcessADBRunner(adbPath: "/bin/sh")
        let r = try await runner.run(["-c", "head -c 3000000 /dev/zero"], timeout: 10)
        #expect(r.stdout.count == 3_000_000)
    }
}
