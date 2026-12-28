import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

package struct CommandResult: Sendable {
    package let exitCode: Int32
    package let stdout: String
    package let stderr: String
    // Raw captures are retained only when the caller opts into bounded output.
    package let stdoutBytes: Data?
    package let stderrBytes: Data?

    package init(exitCode: Int32, stdout: String, stderr: String, stdoutBytes: Data? = nil, stderrBytes: Data? = nil) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.stdoutBytes = stdoutBytes
        self.stderrBytes = stderrBytes
    }
}

package enum CommandRunnerError: Error, Sendable {
    case launchFailed(String)
    case nonZeroExit(CommandResult)
    case timedOut(String)
}

/// Separate from CommandRunnerError so existing callers' exhaustive switches
/// do not change when they continue using unbounded capture.
package enum CommandRunnerBoundedOutputError: Error, Sendable {
    case invalidLimit
    case limitExceeded
    case readFailed
}

private enum CommandOutputStream {
    case stdout
    case stderr
}

private final class LockedCommandOutput: @unchecked Sendable {
    private let lock = NSLock()
    private var stdoutData = Data()
    private var stderrData = Data()
    private var exceededLimit = false
    private var failedRead = false

    func store(_ data: Data, for stream: CommandOutputStream, exceeded: Bool = false, readFailed: Bool = false) {
        lock.lock()
        switch stream {
        case .stdout:
            stdoutData = data
        case .stderr:
            stderrData = data
        }
        exceededLimit = exceededLimit || exceeded
        failedRead = failedRead || readFailed
        lock.unlock()
    }

    func boundedFailure() -> CommandRunnerBoundedOutputError? {
        lock.lock()
        defer { lock.unlock() }
        if exceededLimit { return .limitExceeded }
        if failedRead { return .readFailed }
        return nil
    }

    func data(for stream: CommandOutputStream) -> Data {
        lock.lock()
        defer { lock.unlock() }
        switch stream {
        case .stdout:
            return stdoutData
        case .stderr:
            return stderrData
        }
    }
}

private final class CommandPipeDrain: @unchecked Sendable {
    private let handle: FileHandle
    private let output: LockedCommandOutput
    private let stream: CommandOutputStream
    private let group: DispatchGroup
    private let name: String
    private let maximumBytes: Int?

    init(handle: FileHandle, output: LockedCommandOutput, stream: CommandOutputStream, group: DispatchGroup, name: String, maximumBytes: Int?) {
        self.handle = handle
        self.output = output
        self.stream = stream
        self.group = group
        self.name = name
        self.maximumBytes = maximumBytes
    }

    func start() {
        group.enter()
        let thread = Thread { [self] in
            defer { group.leave() }
            guard let maximumBytes else {
                output.store(handle.readDataToEndOfFile(), for: stream)
                return
            }
            var retained = Data()
            var exceeded = false
            var readFailed = false
            do {
                while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
                    // Keep draining after overflow to avoid blocking the child
                    // on a full pipe, but never retain bytes beyond the limit.
                    let available = maximumBytes - retained.count
                    if chunk.count > available { exceeded = true }
                    if available > 0 { retained.append(contentsOf: chunk.prefix(available)) }
                }
            } catch {
                readFailed = true
            }
            output.store(retained, for: stream, exceeded: exceeded, readFailed: readFailed)
        }
        thread.name = name
        thread.start()
    }
}

package enum CommandRunner {
    private static let drainTimeoutSeconds: TimeInterval = 20
    private static let terminationGracePeriodSeconds: TimeInterval = 1
#if os(Linux)
    /// swift-corelibs-foundation's `Process.run()` is not thread-safe on Linux:
    /// concurrent launches race on posix_spawn / `/proc/self/fd` and can SIGSEGV
    /// (see CommandRunnerTests timeout note). Serialize only the spawn window so
    /// child processes still run in parallel.
    private static let processLaunchLock = NSLock()
#endif

    package static func withProcessLaunchLock<T>(_ body: () throws -> T) rethrows -> T {
#if os(Linux)
        processLaunchLock.lock()
        defer { processLaunchLock.unlock() }
#endif
        return try body()
    }

    package static func resolveExecutable(_ name: String, fallback: String) -> String {
        resolveExecutable(
            name,
            fallback: fallback,
            pathEnvironment: ProcessInfo.processInfo.environment["PATH"] ?? ""
        )
    }

    package static func resolveExecutable(
        _ name: String,
        fallback: String,
        pathEnvironment: String
    ) -> String {
        let fileManager = FileManager.default
        for directory in pathEnvironment.split(separator: ":", omittingEmptySubsequences: false) {
            let directoryPath = String(directory)
            // An empty entry resolves to the current working directory and a
            // relative entry can be influenced by the process's CWD; neither
            // is trustworthy, so require an absolute path.
            guard directoryPath.hasPrefix("/") else { continue }
            guard TrustedFileSystem.isTrustedDirectory(directoryPath, fileManager: fileManager) else { continue }
            let candidate = directoryPath + "/" + name
            if inspectedExecutablePath(candidate, fileManager: fileManager) != nil {
                return candidate
            }
        }
        return fallback
    }

    /// Checks the opened final target rather than relying on attributes of the
    /// candidate path (which may itself be a symlink). The target's immediate
    /// containing directory must also be protected: otherwise another user
    /// could replace a trusted, read-only executable between this check and
    /// launch. Only the immediate parent is verified; deeper ancestors are not
    /// required to be trusted because shared tool-install roots (e.g. the
    /// runner toolcache) are commonly owned by a different provisioning user.
    private static func inspectedExecutablePath(_ path: String, fileManager: FileManager) -> String? {
        guard fileManager.isExecutableFile(atPath: path) else { return nil }

        let resolvedPath = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
        let parentPath = URL(fileURLWithPath: resolvedPath).deletingLastPathComponent().path
        guard TrustedFileSystem.isTrustedDirectory(parentPath, fileManager: fileManager) else { return nil }

        // Do not block opening a non-regular candidate (e.g. a FIFO); fstat rejects it below.
        let descriptor = open(resolvedPath, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        defer { _ = close(descriptor) }

        var status = stat()
        guard fstat(descriptor, &status) == 0 else { return nil }
        guard status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG) else { return nil }
        guard status.st_mode & mode_t(0o111) != 0 else { return nil }
        guard status.st_mode & mode_t(0o022) == 0 else { return nil }
        guard status.st_uid == 0 || status.st_uid == getuid() else { return nil }
        return resolvedPath
    }

    /// Resolve an explicitly selected executable to the exact inspected target.
    /// Match the PATH resolver's source-directory and final-target trust checks.
    package static func trustedExecutablePath(_ path: String, fileManager: FileManager = .default) -> String? {
        guard path.hasPrefix("/") else { return nil }
        let directory = (path as NSString).deletingLastPathComponent
        guard TrustedFileSystem.isTrustedDirectory(directory, fileManager: fileManager) else { return nil }
        return inspectedExecutablePath(path, fileManager: fileManager)
    }

    package static func run(
        executable: String,
        arguments: [String],
        currentDirectoryPath: String? = nil,
        environmentOverrides: [String: String] = [:],
        phaseTimer: PhaseTimer? = nil,
        subPhaseName: String? = nil,
        timeout: TimeInterval = 120,
        maximumOutputBytesPerStream: Int? = nil
    ) throws -> CommandResult {
        if let maximumOutputBytesPerStream, maximumOutputBytesPerStream < 0 {
            throw CommandRunnerBoundedOutputError.invalidLimit
        }
        let startTime: UInt64 = (phaseTimer != nil && subPhaseName != nil) ? DispatchTime.now().uptimeNanoseconds : 0
        defer {
            if let timer = phaseTimer, let label = subPhaseName {
                timer.recordSubPhase(label, startTime: startTime, endTime: DispatchTime.now().uptimeNanoseconds)
            }
        }
        let process = Process()
        let output = LockedCommandOutput()
        let drainGroup = DispatchGroup()
        let terminatedSemaphore = DispatchSemaphore(value: 0)
        var didStartDrain = false

        do {
            try withProcessLaunchLock {
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments
                if !environmentOverrides.isEmpty {
                    process.environment = ProcessInfo.processInfo.environment.merging(environmentOverrides) { _, value in value }
                }
                if let currentDirectoryPath {
                    process.currentDirectoryURL = URL(fileURLWithPath: currentDirectoryPath)
                }

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                let stdoutReadHandle = stdoutPipe.fileHandleForReading
                let stderrReadHandle = stderrPipe.fileHandleForReading
                let stdoutWriteHandle = stdoutPipe.fileHandleForWriting
                let stderrWriteHandle = stderrPipe.fileHandleForWriting
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                // Drain both pipes before waiting for process termination to avoid
                // deadlocks when child output exceeds the kernel pipe buffer.
                let stdoutDrain = CommandPipeDrain(
                    handle: stdoutReadHandle,
                    output: output,
                    stream: .stdout,
                    group: drainGroup,
                    name: "CommandRunner.stdout", maximumBytes: maximumOutputBytesPerStream
                )
                let stderrDrain = CommandPipeDrain(
                    handle: stderrReadHandle,
                    output: output,
                    stream: .stderr,
                    group: drainGroup,
                    name: "CommandRunner.stderr", maximumBytes: maximumOutputBytesPerStream
                )
                stdoutDrain.start()
                stderrDrain.start()
                didStartDrain = true

                process.terminationHandler = { _ in
                    terminatedSemaphore.signal()
                }

                do {
                    try process.run()
                } catch {
                    stdoutWriteHandle.closeFile()
                    stderrWriteHandle.closeFile()
                    throw error
                }
                stdoutWriteHandle.closeFile()
                stderrWriteHandle.closeFile()
            }
        } catch {
            if didStartDrain {
                _ = wait(for: drainGroup, timeout: drainTimeoutSeconds)
            }
            throw CommandRunnerError.launchFailed("Failed to launch \(executable): \(error)")
        }

        var didExit = wait(for: terminatedSemaphore, timeout: timeout)
        let didTimeOut = !didExit
        if !didExit {
            process.terminate()
            didExit = wait(for: terminatedSemaphore, timeout: terminationGracePeriodSeconds)
            if !didExit {
                if process.isRunning {
                    _ = kill(process.processIdentifier, SIGKILL)
                }
                didExit = wait(for: terminatedSemaphore, timeout: terminationGracePeriodSeconds)
            }
        }

        let didDrain = wait(for: drainGroup, timeout: drainTimeoutSeconds)

        let stdoutBytes = output.data(for: .stdout)
        let stderrBytes = output.data(for: .stderr)
        let stdout = String(decoding: stdoutBytes, as: UTF8.self)
        let stderr = String(decoding: stderrBytes, as: UTF8.self)

        if didTimeOut {
            if maximumOutputBytesPerStream != nil {
                // Do not echo potentially sensitive request arguments or
                // partial plugin output into a bounded transport diagnostic.
                throw CommandRunnerError.timedOut("Timed out after \(timeout)s")
            }
            throw CommandRunnerError.timedOut(timeoutMessage(
                executable: executable,
                arguments: arguments,
                timeout: timeout,
                stdout: stdout.trimmingCharacters(in: .whitespacesAndNewlines),
                stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines),
                didExit: didExit,
                didDrain: didDrain
            ))
        }

        if maximumOutputBytesPerStream != nil {
            guard didDrain else { throw CommandRunnerBoundedOutputError.readFailed }
            if let error = output.boundedFailure() { throw error }
        }
        let result = CommandResult(
            exitCode: process.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            stdoutBytes: maximumOutputBytesPerStream == nil ? nil : stdoutBytes,
            stderrBytes: maximumOutputBytesPerStream == nil ? nil : stderrBytes
        )

        if !didDrain {
            if result.exitCode == 0 {
                throw CommandRunnerError.timedOut(timeoutMessage(
                    executable: executable,
                    arguments: arguments,
                    timeout: timeout,
                    stdout: result.stdout.trimmingCharacters(in: .whitespacesAndNewlines),
                    stderr: result.stderr.trimmingCharacters(in: .whitespacesAndNewlines),
                    didExit: didExit,
                    didDrain: didDrain
                ))
            }
        }
        if result.exitCode != 0 {
            throw CommandRunnerError.nonZeroExit(result)
        }
        return result
    }

    private static func wait(for group: DispatchGroup, timeout: TimeInterval) -> Bool {
        let milliseconds = max(1, Int((timeout * 1000).rounded()))
        return group.wait(timeout: .now() + .milliseconds(milliseconds)) == .success
    }

    private static func wait(for semaphore: DispatchSemaphore, timeout: TimeInterval) -> Bool {
        let milliseconds = max(1, Int((timeout * 1000).rounded()))
        return semaphore.wait(timeout: .now() + .milliseconds(milliseconds)) == .success
    }

    private static func timeoutMessage(
        executable: String,
        arguments: [String],
        timeout: TimeInterval,
        stdout: String,
        stderr: String,
        didExit: Bool,
        didDrain: Bool
    ) -> String {
        let command = ([executable] + arguments).joined(separator: " ")
        let phase: String
        if !didExit {
            phase = "waiting for process exit"
        } else if !didDrain {
            phase = "draining process output"
        } else {
            phase = "running command"
        }
        let stdoutSuffix = stdout.isEmpty ? "" : "\nSTDOUT: \(stdout)"
        let stderrSuffix = stderr.isEmpty ? "" : "\nSTDERR: \(stderr)"
        return "Timed out after \(timeout)s while \(phase): \(command)\(stdoutSuffix)\(stderrSuffix)"
    }
}
