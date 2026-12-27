#if canImport(Testing)
@testable import CompilerProcessSupport
import Dispatch
import Foundation
import Testing

private final class CommandRunnerConcurrentResults: @unchecked Sendable {
    private let lock = NSLock()
    private var successes = 0
    private var failures: [String] = []

    func record(_ result: CommandResult, token: String) {
        lock.lock()
        defer { lock.unlock() }
        if result.exitCode == 0 && result.stdout.contains(token) {
            successes += 1
        } else {
            failures.append("unexpected result for \(token): exit=\(result.exitCode) stdout=\(result.stdout)")
        }
    }

    func recordFailure(_ message: String) {
        lock.lock()
        defer { lock.unlock() }
        failures.append(message)
    }

    func snapshot() -> (successes: Int, failures: [String]) {
        lock.lock()
        defer { lock.unlock() }
        return (successes, failures)
    }
}

@Suite
struct CommandRunnerTests {
    // MARK: - resolveExecutable

    @Test
    func testResolveExecutableFindsExistingCommand() {
        let resolved = CommandRunner.resolveExecutable(
            "ls",
            fallback: "/nonexistent/ls",
            pathEnvironment: Self.systemPath
        )
        #expect(resolved.hasSuffix("/ls"), "Expected resolved path to end with /ls, got: \(resolved)")
        #expect(resolved != "/nonexistent/ls", "Should have found ls in PATH")
    }

    @Test
    func testResolveExecutableFallsBackForMissingCommand() {
        let fallback = "/this/path/does/not/exist/in/PATH"
        let resolved = CommandRunner.resolveExecutable(
            "__command_that_definitely_does_not_exist__",
            fallback: fallback,
            pathEnvironment: Self.systemPath
        )
        #expect(resolved == fallback)
    }

    @Test
    func testResolveExecutableReturnsFullPath() {
        let resolved = CommandRunner.resolveExecutable(
            "echo",
            fallback: "/bin/echo",
            pathEnvironment: Self.systemPath
        )
        #expect(resolved.hasPrefix("/"), "Resolved path should be absolute, got: \(resolved)")
    }

    @Test
    func testResolveExecutableSkipsUntrustedPATHDirectory() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let fallback = "/this/path/does/not/exist/\(toolName)"
        let directory = try makeTemporaryToolDirectory(permissions: 0o777, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: directory) }

        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: directory.path
        )
        #expect(resolved == fallback)
    }

    @Test
    func testResolveExecutableReturnsTrustedPATHDirectoryExecutable() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let directory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: directory) }

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: directory.path
        )
        #expect(resolved == directory.appendingPathComponent(toolName).path)
    }

    @Test
    func testResolveExecutableRejectsWritableExecutableInTrustedPATHDirectory() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let directory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: directory) }
        let toolURL = directory.appendingPathComponent(toolName)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o777))],
            ofItemAtPath: toolURL.path
        )

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: directory.path
        )
        #expect(resolved == fallback)
    }

    @Test
    func testResolveExecutableRejectsSymlinkToWritableTarget() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let directory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: directory) }

        let targetDirectory = try makeTemporaryDirectory(permissions: 0o755)
        defer { try? FileManager.default.removeItem(at: targetDirectory) }
        let targetURL = targetDirectory.appendingPathComponent(toolName)
        try FileManager.default.copyItem(at: directory.appendingPathComponent(toolName), to: targetURL)
        try FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o777))],
            ofItemAtPath: targetURL.path
        )
        try FileManager.default.removeItem(at: directory.appendingPathComponent(toolName))
        try makeSymbolicLink(at: directory.appendingPathComponent(toolName), pointingTo: targetURL)

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: directory.path
        )
        #expect(resolved == fallback)
    }

    @Test
    func testResolveExecutableAcceptsSymlinkToTrustedTarget() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let directory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: directory) }

        let targetDirectory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        defer { try? FileManager.default.removeItem(at: targetDirectory) }
        let toolPath = directory.appendingPathComponent(toolName)
        try FileManager.default.removeItem(at: toolPath)
        try makeSymbolicLink(at: toolPath, pointingTo: targetDirectory.appendingPathComponent(toolName))

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: directory.path
        )
        #expect(resolved == toolPath.path)
    }

    @Test
    func testResolveExecutableAcceptsSymlinkedTrustedPATHDirectory() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let trustedDirectory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        let symlinkParent = try makeTemporaryDirectory(permissions: 0o755)
        let symlinkDirectory = symlinkParent.appendingPathComponent(UUID().uuidString)
        try makeSymbolicLink(at: symlinkDirectory, pointingTo: trustedDirectory)
        defer {
            try? FileManager.default.removeItem(at: symlinkParent)
            try? FileManager.default.removeItem(at: trustedDirectory)
        }

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: symlinkDirectory.path
        )
        #expect(resolved == symlinkDirectory.appendingPathComponent(toolName).path)
    }

    @Test
    func testResolveExecutableRejectsSymlinkedPATHDirectoryInUntrustedParent() throws {
        let toolName = "kswiftk_fake_tool_\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
        let trustedDirectory = try makeTemporaryToolDirectory(permissions: 0o755, toolName: toolName)
        let untrustedParent = try makeTemporaryDirectory(permissions: 0o777)
        let symlinkDirectory = untrustedParent.appendingPathComponent(UUID().uuidString)
        try makeSymbolicLink(at: symlinkDirectory, pointingTo: trustedDirectory)
        defer {
            try? FileManager.default.removeItem(at: untrustedParent)
            try? FileManager.default.removeItem(at: trustedDirectory)
        }

        let fallback = "/this/path/does/not/exist/\(toolName)"
        let resolved = CommandRunner.resolveExecutable(
            toolName,
            fallback: fallback,
            pathEnvironment: symlinkDirectory.path
        )
        #expect(resolved == fallback)
    }

    // MARK: - run: stdout / exit code

    @Test
    func testRunSuccessfulCommandReturnsZeroExitCode() throws {
        let result = try CommandRunner.run(executable: "/bin/echo", arguments: [])
        #expect(result.exitCode == 0)
    }

    @Test
    func testRunCommandCapturesStdout() throws {
        let result = try CommandRunner.run(executable: "/bin/echo", arguments: ["hello world"])
        #expect(result.stdout.contains("hello world"),
                      "Expected stdout to contain 'hello world', got: \(result.stdout)")
    }

    @Test
    func testRunCommandCapturesMultipleArguments() throws {
        let result = try CommandRunner.run(executable: "/bin/echo", arguments: ["foo", "bar"])
        #expect(result.stdout.contains("foo"), "Expected stdout to contain 'foo'")
        #expect(result.stdout.contains("bar"), "Expected stdout to contain 'bar'")
    }

    // MARK: - run: nonzero exit

    @Test
    func testRunNonZeroExitThrowsNonZeroExitError() {
        do {
            _ = try CommandRunner.run(executable: "/usr/bin/false", arguments: [])
            Issue.record("Expected nonZeroExit error to be thrown")
        } catch let CommandRunnerError.nonZeroExit(result) {
            #expect(result.exitCode != 0)
        } catch {
            Issue.record("Expected nonZeroExit error, got: \(error)")
        }
    }

    // MARK: - run: launch failure

    @Test
    func testRunNonexistentExecutableThrowsLaunchFailed() {
        do {
            _ = try CommandRunner.run(executable: "/nonexistent/binary/path", arguments: [])
            Issue.record("Expected launchFailed error to be thrown")
        } catch CommandRunnerError.launchFailed {
            // expected
        } catch {
            Issue.record("Expected launchFailed error, got: \(error)")
        }
    }

    // MARK: - run: stderr capture

    @Test
    func testRunCommandCapturesStderr() throws {
        // /bin/sh -c "echo errormsg >&2" writes to stderr
        let result = try CommandRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "echo errormsg >&2"]
        )
        #expect(result.stderr.contains("errormsg"),
                      "stderr should contain the error message")
    }

    @Test
    func testRunLargeOutputDoesNotDeadlock() throws {
        let result = try CommandRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "yes x | head -c 131072"]
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout.count == 131_072)
    }

    @Test
    func testRunLargeStderrDoesNotDeadlock() throws {
        let result = try CommandRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "yes e | head -c 131072 1>&2"]
        )
        #expect(result.exitCode == 0)
        #expect(result.stderr.count == 131_072)
    }

    @Test
    func boundedCaptureDrainsBothLargeStreamsAndKeepsRawBytes() throws {
        let result = try CommandRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", "yes x | head -c 131072; yes e | head -c 131072 >&2"],
            timeout: 10, maximumOutputBytesPerStream: 131_072
        )
        #expect(result.stdoutBytes?.count == 131_072)
        #expect(result.stderrBytes?.count == 131_072)
        #expect(result.stdoutBytes == Data(result.stdout.utf8))
        #expect(result.stderrBytes == Data(result.stderr.utf8))
    }

    @Test(arguments: ["yes x | head -c 131073", "yes e | head -c 131073 >&2"])
    func boundedCaptureRejectsOverflowWithoutBlockingChild(command: String) throws {
        do {
            _ = try CommandRunner.run(
                executable: "/bin/sh", arguments: ["-c", command],
                timeout: 10, maximumOutputBytesPerStream: 131_072
            )
            Issue.record("Expected bounded capture to reject excess output")
        } catch CommandRunnerBoundedOutputError.limitExceeded {}
    }

    @Test
    func boundedCapturePreservesNonzeroExitAndRawInvalidUTF8() throws {
        do {
            _ = try CommandRunner.run(
                executable: "/bin/sh", arguments: ["-c", "printf '\\377'; printf 'message' >&2; exit 7"],
                timeout: 10, maximumOutputBytesPerStream: 1024
            )
            Issue.record("Expected nonzero child exit")
        } catch let CommandRunnerError.nonZeroExit(result) {
            #expect(result.exitCode == 7)
            #expect(result.stdoutBytes == Data([0xff]))
            #expect(result.stderrBytes == Data("message".utf8))
        }
    }

    @Test
    func boundedCaptureRejectsNegativeLimitAndAcceptsEmptyAtZero() throws {
        do {
            _ = try CommandRunner.run(executable: "/nonexistent/binary/path", arguments: [],
                                      maximumOutputBytesPerStream: -1)
            Issue.record("Expected invalid limit before launch")
        } catch CommandRunnerBoundedOutputError.invalidLimit {}
        let result = try CommandRunner.run(executable: "/bin/sh", arguments: ["-c", "exit 0"],
                                           timeout: 10, maximumOutputBytesPerStream: 0)
        #expect(result.stdoutBytes == Data())
        #expect(result.stderrBytes == Data())
    }

    @Test
    func testRunConcurrentCommandsCaptureDistinctStdout() throws {
        let group = DispatchGroup()
        let results = CommandRunnerConcurrentResults()
        let launchCount = 8
        for index in 0..<launchCount {
            group.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                defer { group.leave() }
                let token = "concurrent-\(index)"
                do {
                    let result = try CommandRunner.run(
                        executable: "/bin/echo",
                        arguments: [token]
                    )
                    results.record(result, token: token)
                } catch {
                    results.recordFailure("\(token): \(error)")
                }
            }
        }
        let finished = group.wait(timeout: .now() + 30) == .success
        let snapshot = results.snapshot()
        #expect(finished, "Concurrent CommandRunner.run timed out")
        #expect(snapshot.failures.isEmpty, "Concurrent Process launches failed: \(snapshot.failures)")
        #expect(snapshot.successes == launchCount)
    }

    @Test
    func testRunTimedOutProcessThrowsTimedOutError() throws {
        #if !os(Linux)
        // On Linux, swift-corelibs-foundation's Process termination is unreliable and
        // can raise SIGABRT under heavy parallelism. Test is macOS-only.
        do {
            _ = try CommandRunner.run(
                executable: "/bin/sh",
                arguments: ["-c", "sleep 10"],
                timeout: 0.1
            )
            Issue.record("Expected timedOut error to be thrown")
        } catch let CommandRunnerError.timedOut(message) {
            #expect(message.contains("Timed out"))
            #expect(message.contains("sleep 10"))
        } catch {
            Issue.record("Expected timedOut error, got: \(error)")
        }
        #endif
    }

    @Test
    func boundedCaptureUsesExistingTimeoutAndTermination() throws {
        #if !os(Linux)
        // Match the existing timeout test's Swift Foundation platform guard.
        do {
            _ = try CommandRunner.run(
                executable: "/bin/sleep", arguments: ["10"], timeout: 0.1,
                maximumOutputBytesPerStream: 1024
            )
            Issue.record("Expected bounded child timeout")
        } catch CommandRunnerError.timedOut {}
        #endif
    }

    // MARK: - run: currentDirectoryPath

    @Test
    func testRunCurrentDirectoryPathSetsWorkingDirectory() throws {
        let tmpDir = FileManager.default.temporaryDirectory.path
        let result = try CommandRunner.run(
            executable: "/bin/pwd",
            arguments: [],
            currentDirectoryPath: tmpDir
        )
        let normalized = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        // On macOS, /var/folders may be a symlink to /private/var/folders.
        // Accept either the original or resolved path.
        let resolvedTmp = (try? FileManager.default.destinationOfSymbolicLink(atPath: tmpDir)) ?? tmpDir
        #expect(
            normalized == tmpDir || normalized == resolvedTmp || normalized.hasPrefix("/private"),
            "Expected pwd output to match tmpDir, got: \(normalized)"
        )
    }

    private func makeTemporaryToolDirectory(permissions: Int16, toolName: String) throws -> URL {
        let fileManager = FileManager.default
        let directory = try makeTemporaryDirectory(permissions: permissions)

        let toolURL = directory.appendingPathComponent(toolName)
        let script = "#!/bin/sh\nexit 0\n"
        guard fileManager.createFile(atPath: toolURL.path, contents: script.data(using: .utf8)) else {
            throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue)
        }
        try fileManager.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o755))],
            ofItemAtPath: toolURL.path
        )
        return directory
    }

    private func makeTemporaryDirectory(permissions: Int16) throws -> URL {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        try fileManager.setAttributes(
            [.posixPermissions: NSNumber(value: permissions)],
            ofItemAtPath: directory.path
        )
        return directory
    }

    private func makeSymbolicLink(at linkURL: URL, pointingTo destinationURL: URL) throws {
        try FileManager.default.createSymbolicLink(atPath: linkURL.path, withDestinationPath: destinationURL.path)
    }

    private static let systemPath = "/usr/bin:/bin"
}
#endif
