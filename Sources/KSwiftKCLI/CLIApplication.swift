import CompilerBackend
import CompilerCore
import Foundation

/// Manifest: one case per line, tab-separated —
/// `<stdout-file>\t<stderr-file>\t<exit-code-file>\t<kswiftc arg>...`.
enum BatchMode {
    static func run(manifestPath: String) -> Int32 {
        guard let text = try? String(contentsOfFile: manifestPath, encoding: .utf8) else {
            FileHandle.standardError.write(Data("Cannot read batch manifest: \(manifestPath)\n".utf8))
            return 1
        }
        KklibBatchSession.isEnabled = true
        KklibSemaSession.isEnabled = true
        let savedOut = dup(STDOUT_FILENO)
        let savedErr = dup(STDERR_FILENO)
        defer {
            dup2(savedOut, STDOUT_FILENO)
            dup2(savedErr, STDERR_FILENO)
            close(savedOut)
            close(savedErr)
        }
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 4 else { continue }
            let exitCode = withRedirectedOutput(stdout: fields[0], stderr: fields[1]) {
                CLICompilerService.shared.run(args: Array(fields.dropFirst(3)), reuseJVMClasspath: true)
            }
            try? "\(exitCode)\n".write(toFile: fields[2], atomically: true, encoding: .utf8)
        }
        return 0
    }

    private static func withRedirectedOutput(stdout: String, stderr: String, _ body: () -> Int32) -> Int32 {
        fflush(nil)
        let outFD = open(stdout, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        let errFD = open(stderr, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        let savedOut = dup(STDOUT_FILENO)
        let savedErr = dup(STDERR_FILENO)
        if outFD >= 0 { dup2(outFD, STDOUT_FILENO) }
        if errFD >= 0 { dup2(errFD, STDERR_FILENO) }
        let code = body()
        fflush(nil)
        dup2(savedOut, STDOUT_FILENO)
        dup2(savedErr, STDERR_FILENO)
        for fd in [outFD, errFD, savedOut, savedErr] where fd >= 0 { close(fd) }
        return code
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
    case let .incompatibleJVMTargetOptions(message):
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
        if args == ["--cached-stdlib-path"] {
            return resolveCachedStdlib()
        }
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

    static func resolveCachedStdlib(
        resolve: () throws -> String = { try DiffStdlibCache.resolve() },
        writeOutput: (String) -> Void = { print($0) },
        writeError: (String) -> Void = { FileHandle.standardError.write(Data($0.utf8)) }
    ) -> Int32 {
        do {
            writeOutput(try resolve())
            return 0
        } catch DiffStdlibCache.Error.fingerprintUnavailable {
            writeError("kswiftc: stdlib cache identity unavailable\n")
            return 2
        } catch {
            writeError("kswiftc: stdlib cache failed: \(error)\n")
            return 1
        }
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

    func run(args: [String], reuseJVMClasspath: Bool = false) -> Int32 {
        lock.lock()
        defer { lock.unlock() }
        if reuseJVMClasspath { driver.enableJVMClasspathCache() }

        do {
            let parsedOptions = try CLIParser.parse(args: args)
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

            let options = try CLIParser.parse(args: args)
            IncrementalCompilationCache.environmentFingerprintProvider = { options in
                incrementalEnvironmentFingerprint(for: options)
            }
            let timing = options.stdlibOnly ? StdlibBuildTiming.start(kind: "cli-stdlib-only") : nil
            let exitCode = driver.run(options: options)
            if exitCode == 0, options.stdlibOnly {
                StdlibArtifactBuilder.attachRuntimePrelinkIfAvailable(
                    outputBase: options.outputPath,
                    target: options.target
                )
            }
            timing?.finish(success: exitCode == 0)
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
