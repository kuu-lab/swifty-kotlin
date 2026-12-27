import Foundation
import CompilerCore
@testable import KSwiftKCLI
import Testing

@Suite("CLI.CompileDaemon", .serialized)
struct CompileDaemonTests {
    @Test(arguments: [EmitMode.executable, .object, .llvmIR, .kirDump, .library])
    func watchAppendsIncrementalForNonJVMEmit(_ emit: EmitMode) {
        let arguments = ["-o", "出力", "input.kt"]
        #expect(CLIWatchMode.enablingIncrementalCompilationIfSupported(arguments, emit: emit)
            == arguments + ["--incremental"])
    }

    @Test
    func watchAndDirectParseFailuresHaveIdenticalDiagnosticsAndExitStatus() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let compiler = try compilerExecutable()
        let cases: [([String], Int32, String)] = [
            (["--help"], 0, ""),
            ([], 1, ""),
            (["--emit", "invalid-mode"], 1, "Unsupported emit mode: invalid-mode\n"),
            (["--unknown-test-option"], 1, "Unknown option: --unknown-test-option\n"),
            (["--emit"], 1, "Missing value for option: --emit\n"),
            (["--emit", "apk", "--android-store-pass=private-test-sentinel"], 1,
             "Missing value for option: --android-store-pass requires env:<name> for a set environment variable\n"),
        ]
        for (arguments, status, prefix) in cases {
            // Every watch input is invalid or help, so it must terminate before
            // reaching the polling loop. CommandRunner enforces a time bound.
            let direct = try runDirectCompilation(compiler, arguments: arguments, root: root)
            let watch = try runDirectCompilation(compiler, arguments: ["--watch"] + arguments, root: root)
            #expect(direct.exitCode == status)
            #expect(watch.exitCode == status)
            #expect(direct.stdout == prefix + CLIParser.usageText + "\n")
            #expect(watch.stdout == direct.stdout)
            #expect(watch.stderr == direct.stderr)
            #expect(!direct.stdout.contains("private-test-sentinel"))
            #expect(!direct.stderr.contains("private-test-sentinel"))
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar, .dex, .apk])
    func watchPreservesArgumentsForJVMEmit(_ emit: EmitMode) {
        let arguments = ["input.kt"]
        #expect(CLIWatchMode.enablingIncrementalCompilationIfSupported(arguments, emit: emit) == arguments)
    }

    @Test(arguments: [
        ["--incremental"],
        ["--incremental-cache", "cache"],
        ["--no-incremental"],
        ["-Xfrontend", "incremental"],
        ["-Xfrontend", "no-incremental"],
        ["-Xfrontend", "-Xfrontend", "incremental"],
        ["--incremental", "--no-incremental"],
    ])
    func watchPreservesExplicitIncrementalArguments(_ flags: [String]) {
        let arguments = ["input.kt"] + flags
        #expect(CLIWatchMode.enablingIncrementalCompilationIfSupported(arguments, emit: .executable) == arguments)
    }

    @Test(arguments: [
        [],
        ["incremental", "no-incremental"],
        ["-Xfrontend"],
        ["-Xfrontend", "", "no-incremental"],
        ["-Xfrontend", "incremental-stats"],
        ["--incremental-cache=cache"],
        ["-Xfrontend=incremental"],
    ])
    func watchAppendsIncrementalWhenNoExactFlagOrPairMatches(_ arguments: [String]) {
        #expect(CLIWatchMode.enablingIncrementalCompilationIfSupported(arguments, emit: .executable)
            == arguments + ["--incremental"])
    }

    @Test
    func daemonSerializesConcurrentRequestsAndKeepsTheirResponsesSeparate() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (socketPath, socketDirectory) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: socketDirectory) }
        let tracker = ConcurrentRequestTracker()
        let server = CompileDaemonServer(socketPath: socketPath) { request in
            let ordinal = tracker.enter()
            Thread.sleep(forTimeInterval: 0.05)
            tracker.leave()
            return CompileDaemonResponse(
                exitCode: 0,
                stdout: request.arguments.joined(separator: " "),
                stderr: "request-\(ordinal)\n"
            )
        }
        try server.start()
        let serverStopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            server.serveUntilStopped()
            serverStopped.signal()
        }
        defer {
            server.stop()
            _ = serverStopped.wait(timeout: .now() + 5)
        }

        let results = DaemonResponseBox()
        let firstDone = DispatchSemaphore(value: 0)
        let secondDone = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            results.store(
                CompileDaemonClient.request(arguments: ["alpha"], socketPath: socketPath),
                for: 0
            )
            firstDone.signal()
        }
        DispatchQueue.global().async {
            results.store(
                CompileDaemonClient.request(arguments: ["beta"], socketPath: socketPath),
                for: 1
            )
            secondDone.signal()
        }

        #expect(firstDone.wait(timeout: .now() + 10) == .success)
        #expect(secondDone.wait(timeout: .now() + 10) == .success)
        #expect(results.response(for: 0)?.stdout == "alpha")
        #expect(results.response(for: 1)?.stdout == "beta")
        #expect(tracker.maximumConcurrent == 1)
    }

    @Test
    func daemonMatchesDirectOutputAndDoesNotLeakUserSymbolsAcrossRequests() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (socketPath, socketDirectory) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: socketDirectory) }
        let compiler = try compilerExecutable()
        // The daemon captures process-wide stdio. Running it in this test
        // process would also capture concurrent Swift Testing event output.
        let daemonProcess = Process()
        daemonProcess.executableURL = URL(fileURLWithPath: compiler)
        daemonProcess.arguments = ["--daemon"]
        daemonProcess.environment = ProcessInfo.processInfo.environment.merging(
            ["KSWIFTK_DAEMON_SOCKET": socketPath]
        ) { _, testSocket in testSocket }
        daemonProcess.standardOutput = FileHandle.nullDevice
        daemonProcess.standardError = FileHandle.nullDevice
        try CommandRunner.withProcessLaunchLock { try daemonProcess.run() }
        defer {
            if daemonProcess.isRunning { daemonProcess.terminate() }
            daemonProcess.waitUntilExit()
        }

        let source = root.appendingPathComponent("output.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("program").path
        let arguments = ["--emit", "kir", "--no-stdlib", "-o", output, source.path]
        let direct = try runDirectCompilation(compiler, arguments: arguments, root: root)
        let directArtifact = try Data(contentsOf: URL(fileURLWithPath: output + ".kir"))

        let startupDeadline = Date(timeIntervalSinceNow: 10)
        var response: CompileDaemonResponse?
        while daemonProcess.isRunning && Date() < startupDeadline {
            response = CompileDaemonClient.request(arguments: arguments, socketPath: socketPath)
            if response != nil { break }
            Thread.sleep(forTimeInterval: 0.01)
        }
        let daemon = try #require(response, "Expected the isolated compile daemon to answer on its test socket")
        let daemonArtifact = try Data(contentsOf: URL(fileURLWithPath: output + ".kir"))
        #expect(daemon.exitCode == direct.exitCode)
        #expect(daemon.stdout == direct.stdout)
        #expect(daemon.stderr == direct.stderr)
        #expect(daemonArtifact == directArtifact)

        let declaration = root.appendingPathComponent("declaration.kt")
        try "fun retainedByPreviousRequest(): Int = 7\n".write(to: declaration, atomically: true, encoding: .utf8)
        let declarationResult = try #require(CompileDaemonClient.request(
            arguments: ["--emit", "kir", "--no-stdlib", "-o", root.appendingPathComponent("declaration").path, declaration.path],
            socketPath: socketPath
        ))
        #expect(declarationResult.exitCode == 0)

        let consumer = root.appendingPathComponent("consumer.kt")
        try "fun main() { retainedByPreviousRequest() }\n".write(to: consumer, atomically: true, encoding: .utf8)
        let consumerArguments = ["--emit", "kir", "--no-stdlib", "-o", root.appendingPathComponent("consumer").path, consumer.path]
        let daemonConsumer = try #require(CompileDaemonClient.request(
            arguments: consumerArguments,
            socketPath: socketPath
        ))
        let isolatedConsumer = try runDirectCompilation(compiler, arguments: consumerArguments, root: root)
        #expect(daemonConsumer.exitCode != 0)
        #expect(daemonConsumer.exitCode == isolatedConsumer.exitCode)
        #expect(daemonConsumer.stderr == isolatedConsumer.stderr)
    }

    @Test
    func missingDaemonFallsBackToDirectCompilation() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("fallback.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("fallback").path
        let exitCode = CLIApplication.runCompilation(
            args: ["--emit", "kir", "--no-stdlib", "-o", output, source.path],
            socketPath: root.appendingPathComponent("missing.sock").path
        )
        #expect(exitCode == 0)
        #expect(FileManager.default.fileExists(atPath: output + ".kir"))
    }

    @Test
    func interruptedDaemonResponseFallsBackToDirectCompilation() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let (socketPath, socketDirectory) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: socketDirectory) }
        let server = CompileDaemonServer(socketPath: socketPath) { _ in nil }
        try server.start()
        let serverStopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            server.serveUntilStopped()
            serverStopped.signal()
        }
        defer {
            server.stop()
            _ = serverStopped.wait(timeout: .now() + 5)
        }

        let source = root.appendingPathComponent("interrupted.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("interrupted").path
        let exitCode = CLIApplication.runCompilation(
            args: ["--emit", "kir", "--no-stdlib", "-o", output, source.path],
            socketPath: socketPath
        )
        #expect(exitCode == 0)
        #expect(FileManager.default.fileExists(atPath: output + ".kir"))
    }

    private func compilerExecutable() throws -> String {
        #if os(macOS)
        let products = Bundle(for: CompileDaemonTestBundle.self).bundleURL.deletingLastPathComponent()
        #else
        let products = try #require(Bundle.main.executableURL).deletingLastPathComponent()
        #endif
        let compiler = products.appendingPathComponent("kswiftc").path
        try #require(FileManager.default.isExecutableFile(atPath: compiler), "Expected SwiftPM's compiler at \(compiler)")
        return compiler
    }

    private func runDirectCompilation(_ compiler: String, arguments: [String], root: URL) throws -> CommandResult {
        do {
            return try CommandRunner.run(
                executable: compiler,
                arguments: arguments,
                environmentOverrides: ["KSWIFTK_DAEMON_SOCKET": root.appendingPathComponent("direct.sock").path],
                timeout: 30
            )
        } catch let CommandRunnerError.nonZeroExit(result) {
            return result
        }
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-cli-daemon-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeTemporarySocketPath() throws -> (String, URL) {
        let directory = URL(fileURLWithPath: "/tmp", isDirectory: true)
            .appendingPathComponent("ksw-\(UUID().uuidString.prefix(10))", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        return (directory.appendingPathComponent("daemon.sock").path, directory)
    }
}

private final class ConcurrentRequestTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var maximum = 0
    private var nextOrdinal = 0

    var maximumConcurrent: Int {
        lock.lock()
        defer { lock.unlock() }
        return maximum
    }

    func enter() -> Int {
        lock.lock()
        defer { lock.unlock() }
        active += 1
        maximum = max(maximum, active)
        nextOrdinal += 1
        return nextOrdinal
    }

    func leave() {
        lock.lock()
        defer { lock.unlock() }
        active -= 1
    }
}

private final class DaemonResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [Int: CompileDaemonResponse?] = [:]

    func store(_ response: CompileDaemonResponse?, for index: Int) {
        lock.lock()
        defer { lock.unlock() }
        values[index] = response
    }

    func response(for index: Int) -> CompileDaemonResponse? {
        lock.lock()
        defer { lock.unlock() }
        return values[index] ?? nil
    }
}

#if os(macOS)
private final class CompileDaemonTestBundle: NSObject {}
#endif
