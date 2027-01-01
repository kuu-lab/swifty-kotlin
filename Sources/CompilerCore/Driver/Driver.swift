import Foundation

public final class CompilerDriver {
    private let backendPhases: @Sendable () -> [CompilerPhase]
    private let jvmPhaseProvider: JVMPhaseProvider

    /// Starts program-independent backend work (e.g. resolving runtime link
    /// inputs) in the background while the frontend runs, so Link finds it
    /// ready instead of paying for it after Codegen. Must not block, throw, or
    /// trigger expensive builds; failures are left for the real phase to report.
    private let backendPrefetch: @Sendable (CompilerOptions) -> Void

    package init(
        jvmPhaseProvider: JVMPhaseProvider,
        backendPhases: @escaping @Sendable () -> [CompilerPhase] = { [] },
        backendPrefetch: @escaping @Sendable (CompilerOptions) -> Void = { _ in }
    ) {
        self.backendPhases = backendPhases
        self.backendPrefetch = backendPrefetch
        self.jvmPhaseProvider = jvmPhaseProvider
    }

    /// Both frontend entry points build the same phase sequence. Only the full
    /// Native path continues from Sema into KIR construction and lowering.
    func makeFrontendPhases(
        emit: EmitMode, includeNativeLowering: Bool, allowsJVMClasspathCache: Bool = false,
        earlyBackend: [CompilerPhase]? = nil
    ) -> [CompilerPhase] {
        var phases: [CompilerPhase] = [LoadSourcesPhase()]
        if emit.isJVM {
            let runtimeJarProvider = earlyBackend?.lazy.compactMap { $0 as? any JVMRuntimeJarProviding }.first
            phases.append(jvmPhaseProvider.makePreparationPhase(allowsJVMClasspathCache, runtimeJarProvider))
        }
        phases += [
            LexPhase(),
            ParsePhase(rejectsTopLevelStatementsOutsideScripts: true),
            BuildASTPhase(),
        ]
        if emit.isJVM {
            phases += [
                jvmPhaseProvider.makeValidationPhase(),
                SemaPhase(),
                jvmPhaseProvider.makeFrontendPhase(),
            ]
        } else {
            phases.append(SemaPhase())
            if includeNativeLowering {
                phases += [BuildKIRPhase(), LoweringPhase()]
            }
        }
        return phases
    }

    public func run(options: CompilerOptions) -> Int {
        let result = runInternal(options: options, printDiagnostics: true)
        return result.exitCode
    }

    public func runFrontend(
        options: CompilerOptions,
        inMemorySources: [String: Data] = [:],
        continuationPolicy: FrontendContinuationPolicy = .stopOnError
    ) -> FrontendResult {
        let context = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: KklibSemaSession.makeInterner(options: options) ?? StringInterner()
        )

        if !inMemorySources.isEmpty, !loadBundledLeanRuntime() {
            LeanParser.reportUnavailable(context.diagnostics, at: nil)
            return FrontendResult(context: context, diagnostics: context.diagnostics.diagnostics)
        }
        for (path, data) in inMemorySources {
            _ = context.sourceManager.addFile(path: path, contents: data)
        }
        let earlyBackend = backendPhasesForJavaSources(options)

        let phases = makeFrontendPhases(emit: options.emit, includeNativeLowering: false, earlyBackend: earlyBackend)

        executePhases(ctx: context, phases: phases, continuationPolicy: continuationPolicy)
        context.diagnostics.sortBySourceLocation()
        return FrontendResult(context: context, diagnostics: context.diagnostics.diagnostics)
    }

    package func enableJVMClasspathCache() {
        jvmPhaseProvider.enableClasspathCache(.perDriver)
    }

    /// Android Java sources compile before Sema against the `-include-runtime`
    /// jar. Both entry points create the backend phases up front only for
    /// these requests, so preparation can use this run's backend capability.
    private func backendPhasesForJavaSources(_ options: CompilerOptions) -> [CompilerPhase]? {
        !options.android.javaSources.isEmpty && options.includeJVMRuntime ? backendPhases() : nil
    }

    func runForTesting(options: CompilerOptions) -> (exitCode: Int, diagnostics: [Diagnostic]) {
        jvmPhaseProvider.enableClasspathCache(.sharedTesting)
        return runInternal(options: options, printDiagnostics: false)
    }

    static func fallbackDiagnostic(for error: Error) -> (code: String, message: String)? {
        guard let pipelineError = error as? CompilerPipelineError else {
            return nil
        }
        switch pipelineError {
        case .loadError:
            return (
                code: "KSWIFTK-PIPELINE-0001",
                message: "Compiler pipeline failed while loading input sources."
            )
        case let .invalidInput(detail):
            return (
                code: "KSWIFTK-PIPELINE-0002",
                message: "Compiler pipeline received invalid intermediate state: \(detail)"
            )
        case .outputUnavailable:
            return (
                code: "KSWIFTK-PIPELINE-0003",
                message: "Compiler pipeline could not produce requested output."
            )
        }
    }

    private func runInternal(
        options: CompilerOptions,
        printDiagnostics: Bool,
        inMemorySources: [String: Data] = [:],
        generatedTestRun: Bool = false
    ) -> (exitCode: Int, diagnostics: [Diagnostic]) {
        guard CompilerOptions.isValidModuleName(options.moduleName) else {
            let ctx = CompilationContext(
                options: options, sourceManager: SourceManager(),
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0002", CompilerOptions.invalidModuleNameMessage, range: nil)
            return finalizeRun(ctx: ctx, printDiagnostics: printDiagnostics)
        }
        if options.frontendFlags.contains("generate-test-runner"), !generatedTestRun {
            var preflightOptions = options
            preflightOptions.incrementalCachePath = nil
            preflightOptions.frontendFlags.removeAll { $0 == "incremental" }
            let preflight = runFrontend(options: preflightOptions).context
            if options.emit != .executable || options.stdlibOnly {
                preflight.diagnostics.error("KSWIFTK-TEST-0001", "Test runner generation requires executable emission.", range: nil)
            }
            if !preflight.diagnostics.hasError,
               let generated = TestRunnerGenerator(context: preflight).generate() {
                var generatedOptions = preflightOptions
                generatedOptions.inputs.append(generated.runnerPath)
                generatedOptions.entryPointFQName = TestRunnerGenerator.entryPoint
                return runInternal(options: generatedOptions, printDiagnostics: printDiagnostics,
                                   inMemorySources: generated.sources, generatedTestRun: true)
            }
            return finalizeRun(ctx: preflight, printDiagnostics: printDiagnostics)
        }
        let ctx = prepareContext(options: options, generatedTestRun: generatedTestRun)
        if options.emit == .executable {
            backendPrefetch(options)
        }
        // Preserve CLI input order; dictionary iteration must not assign file IDs.
        for path in options.inputs {
            if let data = inMemorySources[path] {
                _ = ctx.sourceManager.addFile(path: path, contents: data)
            }
        }

        let earlyBackend = backendPhasesForJavaSources(options)
        let phases = makeFrontendPhases(
            emit: options.emit, includeNativeLowering: true, allowsJVMClasspathCache: true, earlyBackend: earlyBackend
        )

        executePhases(ctx: ctx, phases: phases, incrementalCache: ctx.incrementalCache)

        var runExitCode: Int?
        if !ctx.diagnostics.hasError, !ctx.incrementalOutputRestored {
            if ctx.options.emit == .kirDump {
                emitKIRDump(ctx: ctx)
            } else if ctx.options.runsImmediately {
                runExitCode = runImmediately(ctx: ctx)
            } else {
                let backend = earlyBackend ?? backendPhases()
                executePhases(ctx: ctx, phases: backend)
            }
        }

        let result = finalizeRun(ctx: ctx, printDiagnostics: printDiagnostics)
        if let runExitCode, result.exitCode == 0 {
            return (runExitCode, result.diagnostics)
        }
        return result
    }

    private func isIncrementalEnabled(options: CompilerOptions, generatedTestRun: Bool = false) -> Bool {
        // Generated test-runner runs compile in-memory overlay sources that
        // were never written next to the inputs — keep them off the cache
        // even under the default-on scope.
        guard !generatedTestRun else { return false }
        // External plugins may change without source/flag changes. Do not
        // restore an old artifact (or bypass a rejected plugin request).
        guard !options.requestsDynamicJVMPlugins else { return false }
        guard !options.emit.isJVM else { return false }
        // `--run` must execute this compile's KIR, never restore a cached artifact.
        if options.runsImmediately { return false }
        if options.frontendFlags.contains("no-incremental") {
            return false
        }
        // Explicit opt-ins keep working everywhere.
        if options.incrementalCachePath != nil
            || options.frontendFlags.contains("incremental") {
            return true
        }
        // Default-on scope: configurations that compile the bundled stdlib
        // from source would snapshot its entire AST into frontend state —
        // hundreds of MB that make the cache a pure cost. Those stay opt-in;
        // artifact-based stdlib (kklib) and --no-stdlib builds are cached by
        // default.
        return !options.includeStdlib && !options.stdlibOnly
    }

    /// An explicitly configured path is used as-is (it is leaf-validated and
    /// integrity-authenticated at load); without one the cache lives in the
    /// compiler-managed per-user location outside the workspace, never next to
    /// the output where a repository could ship a poisoned `.kswiftk-cache`.
    private func resolveIncrementalCache(options: CompilerOptions) -> IncrementalCompilationCache? {
        if let explicit = options.incrementalCachePath {
            return IncrementalCompilationCache(cachePath: explicit)
        }
        return IncrementalCompilationCache.makeDefault(for: options)
    }

    /// Returns `true` when the rest of the pipeline can be skipped.
    private func prepareIncrementalPipeline(ctx: CompilationContext, cache: IncrementalCompilationCache) -> Bool {
        PhaseTimer.measureSubPhase("incremental-prepare", timer: ctx.phaseTimer) {
            cache.loadPreviousState()
            let allPaths = ctx.sourceManager.fileIDs().map { ctx.sourceManager.path(of: $0) }
            cache.computeCurrentFingerprints(for: allPaths, sourceManager: ctx.sourceManager)

            guard let recompileSet = cache.recompilationSet(allPaths: allPaths, options: ctx.options) else {
                // No compatible previous cache — full build.
                ctx.setIncrementalRecompileSet(nil)
                cache.recordOutcome(.full)
                return false
            }

            if recompileSet.isEmpty {
                if cache.restoreCachedOutput(for: ctx.options) {
                    // Replay the warnings the cached build emitted so a no-op
                    // run prints the same diagnostics a fresh build would.
                    for diagnostic in cache.loadPersistedDiagnostics() {
                        ctx.diagnostics.emit(diagnostic)
                    }
                    ctx.markIncrementalOutputRestored()
                    cache.recordOutcome(.restored)
                    return true
                }
                // Old caches did not persist output artifacts. Fall back to a
                // full build so the requested output is always produced.
                ctx.setIncrementalRecompileSet(nil)
                cache.recordOutcome(.full)
                return false
            }

            if recompileSet.count < allPaths.count,
               let frontendState = cache.loadFrontendState(for: ctx.options) {
                ctx.setIncrementalRecompileSet(recompileSet)
                ctx.interner.preload(frontendState.internerValues)
                ctx.installIncrementalFrontendState(frontendState)
                cache.recordOutcome(.partial)
            } else {
                // Old caches can compute a recompilation set from deps.json, but
                // cannot safely skip unchanged files without reusable frontend
                // state; a set covering every file has nothing to reuse either.
                // Fall back to a full build and refresh the cache.
                ctx.setIncrementalRecompileSet(nil)
                cache.recordOutcome(.full)
            }
            return false
        }
    }

    private func prepareContext(options: CompilerOptions, generatedTestRun: Bool = false) -> CompilationContext {
        var preparedOptions = options
        preparedOptions.lombokConfigSnapshot = nil
        var incrementalEnabled = isIncrementalEnabled(
            options: options, generatedTestRun: generatedTestRun
        )
        if incrementalEnabled, options.frontendFlags.contains(where: { $0.hasPrefix("plugin:") }) {
            let configPaths = CompilerPluginConfig.parse(frontendFlags: options.frontendFlags)
                .optionValues(for: "org.jetbrains.kotlin.lombok", key: "config")
            if !configPaths.isEmpty {
                if let snapshot = LombokConfigSnapshot.capture(paths: configPaths) {
                    preparedOptions.lombokConfigSnapshot = snapshot
                } else {
                    // The aggregate snapshot budget is a cache policy, not
                    // a new restriction on ordinary Lombok evaluation.
                    incrementalEnabled = false
                }
            }
        }
        let context = CompilationContext(
            options: preparedOptions,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: KklibSemaSession.makeInterner(options: options) ?? StringInterner()
        )

        if options.frontendFlags.contains("time-phases") {
            context.installPhaseTimer(PhaseTimer())
        }

        if incrementalEnabled, let cache = resolveIncrementalCache(options: preparedOptions) {
            context.installIncrementalCache(cache)
        }

        return context
    }

    private func executePhases(
        ctx: CompilationContext,
        phases: [CompilerPhase],
        continuationPolicy: FrontendContinuationPolicy = .stopOnError,
        incrementalCache: IncrementalCompilationCache? = nil
    ) {
        var recoveringFromParseError = false
        do {
            for phase in phases {
                let phaseName = type(of: phase).name
                ctx.phaseTimer?.beginPhase(phaseName)
                defer { ctx.phaseTimer?.endPhase() }

                try phase.run(ctx)
                if ctx.diagnostics.hasError {
                    if phase is ParsePhase, continuationPolicy == .continueAfterParseError {
                        recoveringFromParseError = true
                    }
                    // BuildAST validation leaves a complete AST for Sema. LSP
                    // also uses recovered syntax after a parse diagnostic.
                    if phase is BuildASTPhase || recoveringFromParseError { continue }
                    break
                }

                if phase is LoadSourcesPhase, let cache = incrementalCache,
                   cache.withCacheLock({ prepareIncrementalPipeline(ctx: ctx, cache: cache) }) == true
                {
                    return
                }
            }
        } catch {
            if !ctx.diagnostics.hasError {
                if let fallback = Self.fallbackDiagnostic(for: error) {
                    ctx.diagnostics.error(fallback.code, fallback.message, range: nil)
                } else {
                    ctx.diagnostics.error("KSWIFTK-ICE-0001", "Compiler internal error: \(error)", range: nil)
                }
            }
        }
    }

    private func finalizeRun(
        ctx: CompilationContext,
        printDiagnostics: Bool
    ) -> (exitCode: Int, diagnostics: [Diagnostic]) {
        if !ctx.diagnostics.hasError, let cache = ctx.incrementalCache, !ctx.incrementalOutputRestored {
            let depGraph = DependencyGraph.build(from: ctx)
            // The declaration dependency graph only feeds the `incremental-stats`
            // diagnostic; building it (per-declaration source hashing and identifier
            // scans) is expensive, so skip it unless that flag is enabled.
            if ctx.options.frontendFlags.contains("incremental-stats"), let ast = ctx.ast {
                let declarations = DeclarationGraphBuilder.build(
                    ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner
                )
                depGraph.declarationGraph = declarations
                let line: String
                if let previous = cache.dependencyGraph?.declarationGraph {
                    let invalidated = declarations.invalidated(since: previous).count
                    line = "declarations: total=\(declarations.units.count) invalidated=\(invalidated)\n"
                } else {
                    line = "declarations: total=\(declarations.units.count) invalidated=all (no previous graph)\n"
                }
                FileHandle.standardError.write(Data(line.utf8))
            }
            let buildHash = cache.buildConfigurationHash(for: ctx.options)
            let frontendState = IncrementalFrontendState(context: ctx, buildConfigurationHash: buildHash)
            cache.saveState(
                dependencyGraph: depGraph,
                options: ctx.options,
                frontendState: frontendState,
                diagnostics: ctx.diagnostics.diagnostics
            )
        }

        if printDiagnostics {
            ctx.diagnostics.printDiagnostics(format: ctx.options.diagnosticsFormat, from: ctx.sourceManager)
        }

        if ctx.options.frontendFlags.contains("incremental-stats"),
           let cache = ctx.incrementalCache {
            let line = cache.incrementalStatsSummary() + "\n"
            FileHandle.standardError.write(Data(line.utf8))
        }

        if ctx.incrementalOutputRestored || ctx.diagnostics.hasError {
            ctx.incrementalCache?.pruneManagedNamespaces()
        }

        if let timer = ctx.phaseTimer {
            timer.printSummary()
            if let attribution = ctx.typeCheckAttribution {
                FileHandle.standardError.write(Data(attribution.summary().utf8))
            }
        }

        return (ctx.diagnostics.hasError ? 1 : 0, ctx.diagnostics.diagnostics)
    }

    /// `--run`: execute the lowered KIR in-process when the interpreter models
    /// the whole program, otherwise compile natively and run the executable.
    /// Returns the program's exit code, or nil when compilation failed (the
    /// diagnostics already carry the error).
    private func runImmediately(ctx: CompilationContext) -> Int? {
        switch KIRInterpreter.run(context: ctx) {
        case let .completed(stdout):
            FileHandle.standardOutput.write(Data(stdout.utf8))
            return 0
        case let .fallback(reason):
            FileHandle.standardError.write(Data("kswiftc: --run falling back to native execution (\(reason))\n".utf8))
        }
        executePhases(ctx: ctx, phases: backendPhases())
        let isTemporaryOutput = ctx.options.frontendFlags.contains("run-temp-output")
        defer {
            if isTemporaryOutput {
                for suffix in ["", ".o", ".o.objects"] {
                    try? FileManager.default.removeItem(atPath: ctx.options.outputPath + suffix)
                }
            }
        }
        guard !ctx.diagnostics.hasError else { return nil }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ctx.options.outputPath)
        do {
            try process.run()
        } catch {
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0004", "Could not run '\(ctx.options.outputPath)': \(error)", range: nil)
            return nil
        }
        process.waitUntilExit()
        return Int(process.terminationStatus)
    }

    /// Runs outside `executePhases`, so it opens its own top-level phase to
    /// keep dump cost visible in `time-phases` next to the phases it follows.
    func emitKIRDump(ctx: CompilationContext) {
        ctx.phaseTimer?.beginPhase("KIRDump")
        defer { ctx.phaseTimer?.endPhase() }
        guard let kir = ctx.kir else {
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0003", "KIR not available for dump.", range: nil)
            return
        }
        let path = IncrementalCompilationCache.outputArtifactPath(for: ctx.options)
        do {
            // Rendering and writing interleave, so "render" spans both and
            // "write" accumulates just the chunk writes inside it.
            try withSubPhaseTiming("render", timer: ctx.phaseTimer) {
                try Self.writeReplacingAtomically(path: path) { handle in
                    try kir.dump(
                        interner: ctx.interner,
                        symbols: ctx.sema?.symbols,
                        chunkBytes: Self.kirDumpChunkBytes
                    ) { chunk in
                        try withSubPhaseTiming("write", timer: ctx.phaseTimer, accumulating: true) {
                            try handle.write(contentsOf: Data(chunk.utf8))
                        }
                    }
                }
            }
        } catch {
            ctx.diagnostics.error("KSWIFTK-PIPELINE-0003", "Could not write KIR dump: \(error)", range: nil)
        }
    }

    /// Large enough that write syscalls stay rare, small enough that the dump
    /// never holds more than one chunk beyond what it is rendering.
    static let kirDumpChunkBytes = 1 << 20

    /// Same guarantee as `write(atomically: true)` without staging through
    /// the system replacement directory: write a sibling temp file, then
    /// rename it over the destination.
    static func writeReplacingAtomically(path: String, _ body: (FileHandle) throws -> Void) throws {
        let tempPath = path + ".tmp.\(UUID().uuidString)"
        guard FileManager.default.createFile(atPath: tempPath, contents: nil),
              let handle = FileHandle(forWritingAtPath: tempPath)
        else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: tempPath])
        }
        do {
            try body(handle)
            try handle.close()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(atPath: tempPath)
            throw error
        }
        guard rename(tempPath, path) == 0 else {
            let code = errno
            try? FileManager.default.removeItem(atPath: tempPath)
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
    }
}
