import Foundation
import CompilerCore
@testable import KSwiftKCLI
import Testing
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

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

    @Test
    func guardedJVMStdlibOnlyRejectsWithoutWritingJar() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let compiler = try compilerExecutable()
        let environment = ["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS": "1",
                           "KSWIFTK_DAEMON_SOCKET": root.appendingPathComponent("direct.sock").path]
        let output = root.appendingPathComponent("stdlib.jar")
        do {
            _ = try CommandRunner.run(
                executable: compiler, arguments: ["--stdlib-only", "--emit", "jar", "-o", output.path],
                environmentOverrides: environment, timeout: 30)
            Issue.record("Expected the no-stock guard to reject JVM stdlib-only compilation")
        } catch CommandRunnerError.nonZeroExit(let result) {
            #expect(result.stderr.contains("KSWIFTK-SOURCE-0104"))
            #expect(result.stderr.contains("KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1"))
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))

        let input = root.appendingPathComponent("Ordinary.kt")
        try Data("class Ordinary(val value: Int)\n".utf8).write(to: input)
        for mode in ["class", "jar"] {
            let userOutput = root.appendingPathComponent(mode == "jar" ? "ordinary.jar" : "classes")
            let result = try CommandRunner.run(
                executable: compiler, arguments: ["--emit", mode, "-o", userOutput.path, input.path],
                environmentOverrides: environment, timeout: 30)
            #expect(result.exitCode == 0)
            #expect(FileManager.default.fileExists(atPath: userOutput.path))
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
    func daemonTimeoutClosesIdlePeerAndAcceptsNextRequest() throws {
        let (socketPath, socketDirectory) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: socketDirectory) }
        let server = CompileDaemonServer(socketPath: socketPath, clientTimeoutMilliseconds: 150) { request in
            CompileDaemonResponse(exitCode: 0, stdout: request.arguments.joined(separator: " "), stderr: "")
        }
        try server.start()
        defer { server.stop() }

        // Connect the idle peer first so it is definitely at the head of the
        // accept queue. Bound the test's own read even on the old implementation.
        #if os(Linux)
        let idle = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let idle = socket(AF_UNIX, SOCK_STREAM, 0)
        #endif
        guard idle >= 0 else {
            server.stop()
            Issue.record("Could not create test peer")
            return
        }
        var idleOpen = true
        defer { if idleOpen { close(idle) } }
        var address = sockaddr_un()
        let bytes = Array(socketPath.utf8CString)
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        try #require(bytes.count <= capacity)
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutablePointer(to: &address.sun_path) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: capacity) { destination in
                bytes.withUnsafeBufferPointer { source in
                    destination.update(from: source.baseAddress!, count: bytes.count)
                }
            }
        }
        let addressLength = MemoryLayout<sockaddr_un>.size - capacity + bytes.count
        #if canImport(Darwin)
        address.sun_len = UInt8(addressLength)
        #endif
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(idle, $0, socklen_t(addressLength))
            }
        }
        try #require(connected == 0)
        var timeout = timeval()
        timeout.tv_sec = 2
        try #require(setsockopt(idle, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size)) == 0)

        let serverStopped = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            server.serveUntilStopped()
            serverStopped.signal()
        }
        defer {
            server.stop()
            _ = serverStopped.wait(timeout: .now() + 5)
        }
        var byte: UInt8 = 0
        let count = recv(idle, &byte, 1, 0)
        #expect(count == 0, "Idle peer should be closed, not receive a response or remain blocked.")
        close(idle)
        idleOpen = false

        let result = DaemonResponseBox()
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            result.store(CompileDaemonClient.request(arguments: ["after-idle"], socketPath: socketPath), for: 0)
            done.signal()
        }
        #expect(done.wait(timeout: .now() + 5) == .success)
        #expect(result.response(for: 0) == CompileDaemonResponse(exitCode: 0, stdout: "after-idle", stderr: ""))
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
        let exited = DispatchSemaphore(value: 0)
        daemonProcess.terminationHandler = { _ in exited.signal() }
        try CommandRunner.withProcessLaunchLock { try daemonProcess.run() }
        defer {
            #expect(CommandRunner.terminateAndWait(daemonProcess, exitSignal: exited))
        }

        let source = root.appendingPathComponent("output.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("program").path
        let arguments = ["--emit", "kir", "--no-stdlib", "-o", output, source.path]
        let direct = try runDirectCompilation(compiler, arguments: arguments, root: root)
        let directArtifact = try Data(contentsOf: URL(fileURLWithPath: output + ".kir"))

        let digest = IncrementalEnvironmentFingerprint.daemonDigest(
            environment: ProcessInfo.processInfo.environment,
            executablePath: compiler
        )
        let startupDeadline = Date(timeIntervalSinceNow: 10)
        var response: CompileDaemonResponse?
        while daemonProcess.isRunning && Date() < startupDeadline {
            response = CompileDaemonClient.request(
                arguments: arguments, socketPath: socketPath, environmentDigest: digest
            )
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
            socketPath: socketPath,
            environmentDigest: digest
        ))
        #expect(declarationResult.exitCode == 0)

        let consumer = root.appendingPathComponent("consumer.kt")
        try "fun main() { retainedByPreviousRequest() }\n".write(to: consumer, atomically: true, encoding: .utf8)
        let consumerArguments = ["--emit", "kir", "--no-stdlib", "-o", root.appendingPathComponent("consumer").path, consumer.path]
        let daemonConsumer = try #require(CompileDaemonClient.request(
            arguments: consumerArguments,
            socketPath: socketPath,
            environmentDigest: digest
        ))
        let isolatedConsumer = try runDirectCompilation(compiler, arguments: consumerArguments, root: root)
        #expect(daemonConsumer.exitCode != 0)
        #expect(daemonConsumer.exitCode == isolatedConsumer.exitCode)
        #expect(daemonConsumer.stderr == isolatedConsumer.stderr)
    }

    @Test(arguments: [["--run"], ["-Xfrontend", "run"]])
    func runRequestsNeverReachTheDaemon(_ arguments: [String]) throws {
        let (socketPath, root) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let received = ConcurrentRequestTracker()
        let server = CompileDaemonServer(socketPath: socketPath) { _ in
            _ = received.enter()
            return CompileDaemonResponse(exitCode: 42, stdout: "", stderr: "")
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

        #expect(CLIApplication.runCompilation(args: arguments, socketPath: socketPath) != 42)
    }

    @Test
    func daemonWithAnotherEnvironmentDoesNotCompile() throws {
        let (socketPath, root) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let server = CompileDaemonServer(socketPath: socketPath, environmentDigest: "another-binary") { _ in
            CompileDaemonResponse(exitCode: 42, stdout: "", stderr: "")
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

        #expect(CompileDaemonClient.request(arguments: ["alpha"], socketPath: socketPath) == nil)
    }

    @Test
    func clientAndDaemonRejectTheOtherProtocolWithoutCompiling() throws {
        let oldReply = Data(#"{"exitCode":2,"stdout":"","stderr":"Invalid compile daemon request."}"#.utf8)
        #expect(try JSONDecoder().decode(CompileDaemonReply.self, from: oldReply).result == nil)
        let request = try JSONEncoder().encode(
            CompileDaemonRequest(arguments: [], workingDirectory: "/", environmentDigest: "")
        )
        let object = try #require(try JSONSerialization.jsonObject(with: request) as? [String: Any])
        #expect(object["arguments"] == nil)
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

    @Test
    func daemonRejectsSymlinkParentWithoutChangingTargetPermissions() throws {
        let (_, root) = try makeTemporarySocketPath()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = root.appendingPathComponent("target", isDirectory: true)
        let link = root.appendingPathComponent("link", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: target.path)
        try fm.createSymbolicLink(at: link, withDestinationURL: target)
        let server = CompileDaemonServer(socketPath: link.appendingPathComponent("daemon.sock").path) { _ in nil }
        defer { server.stop() }
        do {
            try server.start()
            Issue.record("Daemon unexpectedly accepted a symbolic-link parent")
        } catch {
            // Expected rejection before a socket is created or the target is chmod'ed.
        }
        let attributes = try fm.attributesOfItem(atPath: target.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o755)
        #expect(try fm.contentsOfDirectory(atPath: target.path).isEmpty)
    }

    @Test
    func daemonSecuresDirectoryAndSocketAndDoesNotUnlinkReplacement() throws {
        let (socketPath, directory) = try makeTemporarySocketPath()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: directory) }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        let server = CompileDaemonServer(socketPath: socketPath) { _ in nil }
        defer { server.stop() }
        try server.start()
        let directoryAttributes = try fm.attributesOfItem(atPath: directory.path)
        #expect((directoryAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        let socketAttributes = try fm.attributesOfItem(atPath: socketPath)
        #expect((socketAttributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)

        server.stop()
        #expect(!fm.fileExists(atPath: socketPath))

        // A pathname replacement is not the socket this server bound.
        try server.start()
        try fm.removeItem(atPath: socketPath)
        let replacement = Data([1, 2, 3])
        try replacement.write(to: URL(fileURLWithPath: socketPath))
        server.stop()
        #expect(try Data(contentsOf: URL(fileURLWithPath: socketPath)) == replacement)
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
