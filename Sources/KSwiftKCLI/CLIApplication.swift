import CompilerBackend
import CompilerCore
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

// Manifest: one case per line, tab-separated.
// `<stdout-file>\t<stderr-file>\t<exit-code-file>\t<kswiftc arg>...`.
enum BatchMode {
    static func run(manifestPath: String) -> Int32 {
        guard let text = try? String(contentsOfFile: manifestPath, encoding: .utf8) else {
            FileHandle.standardError.write(Data("Cannot read batch manifest: \(manifestPath)\n".utf8))
            return 1
        }
        KklibBatchSession.isEnabled = true
        KklibSemaSession.isEnabled = true
        for job in LeanBatchManifestJob.parse(text) {
            guard runJob(stdout: job.stdout, stderr: job.stderr, exitPath: job.exitCode, {
                CLICompilerService.shared.run(args: job.arguments, reuseJVMClasspath: true)
            }) else {
                FileHandle.standardError.write(Data("Cannot safely write batch outputs.\n".utf8))
                return 1
            }
        }
        return 0
    }

    // Do not truncate until all destinations have been checked. O_NONBLOCK
    // prevents a FIFO open from waiting for a reader before fstat rejects it.
    private static func openOutput(_ path: String, create: Bool = true) -> Int32 {
        let flags = O_WRONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | (create ? O_CREAT : 0)
        let fd = open(path, flags, 0o600)
        guard fd >= 0 else { return -1 }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid() else {
            close(fd)
            return -1
        }
        return fd
    }

    private static func runJob(stdout: String, stderr: String, exitPath: String, _ body: () -> Int32) -> Bool {
        let outFD = openOutput(stdout)
        guard outFD >= 0 else { return false }
        defer { close(outFD) }
        let errFD = openOutput(stderr)
        guard errFD >= 0 else { return false }
        defer { close(errFD) }

        // Validate an existing status file without creating or truncating it.
        // A missing status file remains absent until the atomic publication.
        var statusInfo = stat()
        let exitFD: Int32
        if lstat(exitPath, &statusInfo) == 0 {
            exitFD = openOutput(exitPath, create: false)
            guard exitFD >= 0 else { return false }
        } else {
            guard errno == ENOENT else { return false }
            exitFD = -1
        }
        defer { if exitFD >= 0 { close(exitFD) } }

        // Prepare the status staging file before running the job, so an
        // unwritable status destination also fails without compilation.
        var template = Array((exitPath + ".tmp.XXXXXX").utf8CString)
        let statusFD = template.withUnsafeMutableBufferPointer { mkstemp($0.baseAddress!) }
        guard statusFD >= 0 else { return false }
        let temporary = template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
        var published = false
        defer {
            close(statusFD)
            if !published { unlink(temporary) }
        }
        guard fcntl(statusFD, F_SETFD, FD_CLOEXEC) == 0 else { return false }

        // Existing output files may have had permissive modes. Update the
        // validated descriptors, not their paths, before writing anything.
        for fd in [outFD, errFD, exitFD, statusFD] where fd >= 0 {
            guard fchmod(fd, mode_t(0o600)) == 0 else { return false }
        }
        guard ftruncate(outFD, 0) == 0, ftruncate(errFD, 0) == 0 else { return false }
        guard let exitCode = withRedirectedOutput(outFD: outFD, errFD: errFD, body) else { return false }
        published = publishExitCode(exitCode, path: exitPath, originalFD: exitFD,
                                    statusFD: statusFD, temporary: temporary)
        return published
    }

    private static func withRedirectedOutput(outFD: Int32, errFD: Int32, _ body: () -> Int32) -> Int32? {
        fflush(nil)
        let savedOut = fcntl(STDOUT_FILENO, F_DUPFD_CLOEXEC, 3)
        guard savedOut >= 0 else { return nil }
        defer { close(savedOut) }
        let savedErr = fcntl(STDERR_FILENO, F_DUPFD_CLOEXEC, 3)
        guard savedErr >= 0 else { return nil }
        defer { close(savedErr) }
        defer {
            fflush(nil)
            dup2(savedOut, STDOUT_FILENO)
            dup2(savedErr, STDERR_FILENO)
        }
        guard dup2(outFD, STDOUT_FILENO) >= 0,
              dup2(errFD, STDERR_FILENO) >= 0 else { return nil }
        return body()
    }

    // Keep status publication atomic: write a private same-directory file,
    // then rename it over the previously validated destination. A rename
    // never follows a final symlink, and the identity check rejects observed
    // path replacement. This is not a guarantee against parent-directory races.
    private static func publishExitCode(
        _ code: Int32, path: String, originalFD: Int32, statusFD: Int32, temporary: String
    ) -> Bool {
        let bytes = Data("\(code)\n".utf8)
        let written = bytes.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> Bool in
            guard let base = buffer.baseAddress else { return false }
            var offset = 0
            while offset < buffer.count {
                let count = write(statusFD, base.advanced(by: offset), buffer.count - offset)
                if count < 0 && errno == EINTR { continue }
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
        guard written else { return false }
        var current = stat()
        if originalFD >= 0 {
            var original = stat()
            guard fstat(originalFD, &original) == 0, lstat(path, &current) == 0,
                  (current.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
                  current.st_uid == geteuid(), current.st_dev == original.st_dev,
                  current.st_ino == original.st_ino else { return false }
        } else {
            guard lstat(path, &current) != 0, errno == ENOENT else { return false }
        }
        return rename(temporary, path) == 0
    }
}

func printUsage() {
    print(CLIParser.usageText)
}

func printCLIError(_ error: CLIParseError) {
    switch error {
    case .usageRequested, .noInputFiles:
        break
    case let .missingValue(option):
        print("Missing value for option: \(option)")
    case .invalidModuleName:
        print(CompilerOptions.invalidModuleNameMessage)
    case let .unsupportedEmitMode(value):
        print("Unsupported emit mode: \(value)")
    case let .unsupportedOptimizationLevel(value):
        print("Unsupported optimization level: \(value)")
    case let .invalidTargetTriple(value):
        print("Invalid target triple: \(value)")
    case let .unsupportedDiagnosticsFormat(value):
        print("Unsupported diagnostics format: \(value)")
    case let .unsupportedNameBasedDestructuringMode(value):
        print("Unsupported name-based destructuring mode: \(value)")
    case let .unsupportedAssertionsMode(value):
        print("Unsupported assertions mode: \(value) (expected always-enable, always-disable, jvm, or legacy)")
    case let .unknownOption(option):
        print("Unknown option: \(option)")
    case let .incompatibleStdlibOptions(message):
        print(message)
    case let .incompatibleJVMTargetOptions(message), let .incompatibleNativeCodegenOptions(message):
        print(message)
    case let .unsupportedJVMTarget(value):
        print("Unsupported JVM target: \(value) (expected 1.8 or 9–26)")
    case .javaParametersRequireClassOrJar:
        print("-java-parameters requires --emit class or jar")
    case .stdlibOnlyRequiresLibraryEmit:
        print("--stdlib-only requires --emit library")
    case let .unsupportedStdlibProfile(value):
        print("Unsupported stdlib profile: \(value) (expected full or minimal)")
    case .runRequiresExecutableEmit:
        print("--run cannot be combined with --emit other than executable")
    case let .androidOptionsRequireDEXOrAPK(message):
        print(message)
    case let .androidPackagingRequiresAPK(message):
        print(message)
    }
}

enum CLIApplication {
    static func run(args: [String]) -> Int32 {
        if args == ["--daemon"] {
            return CompileDaemonServer().runForeground()
        }
        if args.count == 2, args[0] == "--batch" {
            return BatchMode.run(manifestPath: args[1])
        }
        if args.contains("--watch") {
            return CLIWatchMode.run(args: args)
        }
        return runCompilation(args: args)
    }

    static func runCompilation(args: [String], socketPath: String? = nil) -> Int32 {
        if CLIParser.requestsAndroidSigningPassword(args) {
            return CLICompilerService.shared.run(args: args)
        }
        let response: CompileDaemonResponse?
        if let socketPath {
            response = CompileDaemonClient.request(arguments: args, socketPath: socketPath)
        } else {
            response = CompileDaemonClient.request(arguments: args)
        }
        if let response {
            FileHandle.standardOutput.write(Data(response.stdout.utf8))
            FileHandle.standardError.write(Data(response.stderr.utf8))
            return response.exitCode
        }
        return CLICompilerService.shared.run(args: args)
    }
}

private final class CLIBackendPhaseBox: @unchecked Sendable {
    let phases: [CompilerPhase]

    init(_ phases: [CompilerPhase]) {
        self.phases = phases
    }
}

final class CLICompilerService: @unchecked Sendable {
    static let shared = CLICompilerService()

    private let lock = NSLock()
    private let driver: CompilerDriver

    private init() {
        KklibBatchSession.isEnabled = true
        let phaseBox = CLIBackendPhaseBox(makeBackendPhases(keepLLVMContextAlive: true))
        driver = CompilerDriver(
            backendPhases: { phaseBox.phases },
            backendPrefetch: { prefetchBackendLinkInputs(for: $0) }
        )
    }

    func run(args: [String], reuseJVMClasspath: Bool = false, allowOperatorPluginOptIn: Bool = true) -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        if reuseJVMClasspath { driver.enableJVMClasspathCache() }

        do {
            let parsedOptions = try CLIParser.parse(args: args, allowOperatorPluginOptIn: allowOperatorPluginOptIn)
            if CompilerOptions.shouldUseDefaultStdlib(
                allowDefaultStdlibLibrary: parsedOptions.allowDefaultStdlibLibrary,
                includeStdlib: parsedOptions.includeStdlib,
                stdlibOnly: parsedOptions.stdlibOnly,
                stdlibLibraryPath: parsedOptions.stdlibLibraryPath,
                emit: parsedOptions.emit
            ) {
                do {
                    CompilerOptions.defaultStdlibLibraryPath = try StdlibArtifactCache.resolveOrBuild(
                        target: parsedOptions.target,
                        profile: parsedOptions.stdlibProfile
                    )
                } catch {
                    let message = "KSWIFTK-LIB-0023: Cannot prepare the default bundled stdlib artifact: \(error)\n"
                    FileHandle.standardError.write(Data(message.utf8))
                    return 1
                }
            }

            let options = try CLIParser.parse(args: args, allowOperatorPluginOptIn: allowOperatorPluginOptIn)
            IncrementalCompilationCache.environmentFingerprintProvider = { options in
                incrementalEnvironmentFingerprint(for: options)
            }
            let exitCode = driver.run(options: options)
            if exitCode == 0, options.stdlibOnly {
                StdlibArtifactBuilder.attachRuntimePrelinkIfAvailable(
                    outputBase: options.outputPath,
                    target: options.target
                )
            }
            return Int32(exitCode)
        } catch let error as CLIParseError {
            if error == .usageRequested {
                printUsage()
                return 0
            }
            printCLIError(error)
            printUsage()
            return 1
        } catch {
            print("Compiler internal error: \(error)")
            return 1
        }
    }
}

enum CLIWatchMode {
    private static let pollInterval: TimeInterval = 0.1

    static func run(args: [String]) -> Int32 {
        let compileArguments = args.filter { $0 != "--watch" }
        do {
            let options = try CLIParser.parse(args: compileArguments)
            let watchedPaths = options.inputs.map {
                URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: FileManager.default.currentDirectoryPath))
                    .standardizedFileURL.path
            }
            let effectiveArguments = enablingIncrementalCompilationIfSupported(
                compileArguments,
                emit: options.emit
            )
            var signatures = fileSignatures(paths: watchedPaths)
            var lastExitCode = CLIApplication.runCompilation(args: effectiveArguments)
            print("Watching \(watchedPaths.count) input file(s). Press Ctrl-C to stop.")

            while true {
                Thread.sleep(forTimeInterval: pollInterval)
                let current = fileSignatures(paths: watchedPaths)
                guard current != signatures else { continue }
                signatures = current
                lastExitCode = CLIApplication.runCompilation(args: effectiveArguments)
            }
            return lastExitCode
        } catch let error as CLIParseError {
            if error == .usageRequested { printUsage(); return 0 }
            printCLIError(error)
            printUsage()
            return 1
        } catch {
            print("Compiler internal error: \(error)")
            return 1
        }
    }

    static func enablingIncrementalCompilationIfSupported(_ args: [String], emit: EmitMode) -> [String] {
        let shouldAppend = LeanCLIArguments.shouldAppendWatchIncremental(to: args, emit: emit)
        return shouldAppend ? args + ["--incremental"] : args
    }

    private static func fileSignatures(paths: [String]) -> [String: String] {
        Dictionary(uniqueKeysWithValues: paths.map { path in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path) else {
                return (path, "missing")
            }
            let date = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? -1
            let inode = (attributes[.systemFileNumber] as? NSNumber)?.int64Value ?? -1
            return (path, "\(Int64(date * 1_000_000_000)):\(size):\(inode)")
        })
    }
}
@main
private enum KSwiftKCLIMain {
    static func main() {
        let args = Array(ProcessInfo.processInfo.arguments.dropFirst())
        exit(CLIApplication.run(args: args))
    }
}
