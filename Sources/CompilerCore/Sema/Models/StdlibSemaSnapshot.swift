import Foundation

struct SemaSnapshotInlineFunction: Codable {
    let symbol: SymbolID
    let relativePath: String
    let signature: FunctionSignature?
    let name: String
    let reifiedComponentTokens: Bool
    let packedValueParameterTypes: [TypeID]?
}

struct SemaSnapshotArchivePayload: Codable {
    let schemaVersion: Int
    let compilerVersion: String
    let target: String
    let moduleName: String
    let metadataFingerprint: String
    let symbols: SymbolTableSemaSnapshot
    let types: TypeSystemSemaSnapshot
    let inlineFunctions: [SemaSnapshotInlineFunction]
}

public enum StdlibSemaSnapshotArchive {
    static let fileName = "sema.snapshot"
    // v2: snapshots written by schema 1 omitted the deferred inline-body
    // descriptors (only eagerly registered `$default` stubs were captured),
    // so consumers of such an artifact could not expand any stdlib inline
    // call and failed at link time. Rejecting them here falls the import
    // back to the compact-index lazy path, which registers every pending
    // binding correctly.
    static let schemaVersion = 2

    public static func write(
        forArtifactAt artifactPath: String,
        target: TargetTriple,
        profile: StdlibProfile = .full
    ) throws {
        let root = URL(fileURLWithPath: artifactPath).standardizedFileURL
        let manifestURL = root.appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(LibraryManifest.self, from: manifestData),
              let moduleName = manifest.moduleName,
              let relativeMetadataPath = manifest.metadata,
              let metadataURL = CompilerFileSystem.containedURL(relativePath: relativeMetadataPath, under: root),
              CompilerFileSystem.isRegularFile(at: metadataURL)
        else {
            throw SnapshotError.invalidArtifact("manifest or metadata is unavailable")
        }
        guard let metadata = try? Data(contentsOf: metadataURL, options: .mappedIfSafe) else {
            throw SnapshotError.invalidArtifact("metadata is unreadable")
        }

        // A snapshot already sitting in the artifact would be loaded by the
        // capture compile below and short-circuit the lazy import, leaving no
        // pending inline bindings to serialise — the rewrite would inherit
        // the old snapshot's gaps. Remove it so the capture always rebuilds
        // the full import state. The snapshot file is regenerated atomically
        // at the end of this function; a failed capture simply leaves the
        // artifact on the lazy path.
        let snapshotURL = root.appendingPathComponent(fileName)
        if CompilerFileSystem.isRegularFile(at: snapshotURL) {
            do {
                try FileManager.default.removeItem(at: snapshotURL)
            } catch {
                throw SnapshotError.write(
                    "Could not remove existing snapshot for rewrite: \(error.localizedDescription)"
                )
            }
        }

        let emptyInput = root.appendingPathComponent(".sema-snapshot-empty.kt").path
        let sourceManager = SourceManager()
        _ = sourceManager.addFile(path: emptyInput, contents: Data())
        let options = CompilerOptions(
            moduleName: "KSwiftKSemaSnapshot",
            inputs: [emptyInput],
            outputPath: root.appendingPathComponent(".sema-snapshot-output").path,
            emit: .executable,
            target: target,
            includeStdlib: false,
            stdlibLibraryPath: root.path,
            allowDefaultStdlibLibrary: false,
            stdlibProfile: profile
        )
        let context = CompilationContext(
            options: options,
            sourceManager: sourceManager,
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )

        do {
            try LoadSourcesPhase().run(context)
            try LexPhase().run(context)
            try ParsePhase().run(context)
            try BuildASTPhase().run(context)
            try DataFlowSemaPhase(capturingImportedStdlibSnapshot: true).run(context)
        } catch {
            throw SnapshotError.semaBuild(String(describing: error))
        }
        guard let sema = context.sema, !context.diagnostics.hasError else {
            let details = context.diagnostics.diagnostics
                .filter { $0.severity == .error }
                .map { "\($0.code): \($0.message)" }
                .joined(separator: "; ")
            throw SnapshotError.semaBuild(details.isEmpty ? "Sema did not produce a module" : details)
        }

        sema.symbols.materializeAllIndexedLibraryState()
        guard !context.diagnostics.hasError else {
            let details = context.diagnostics.diagnostics
                .filter { $0.severity == .error }
                .map { "\($0.code): \($0.message)" }
                .joined(separator: "; ")
            throw SnapshotError.semaBuild(details)
        }
        let inlineFunctions = try sema.importedInlineFunctions.descriptors
            .sorted(by: { $0.key.rawValue < $1.key.rawValue })
            .map { symbol, descriptor in
                let path = URL(fileURLWithPath: descriptor.path).standardizedFileURL
                let relativePath = relativePath(of: path, under: root)
                guard let relativePath,
                      let contained = CompilerFileSystem.containedURL(relativePath: relativePath, under: root),
                      CompilerFileSystem.isRegularFile(at: contained)
                else {
                    throw SnapshotError.invalidArtifact("inline KIR path escaped the artifact")
                }
                return SemaSnapshotInlineFunction(
                    symbol: symbol,
                    relativePath: relativePath,
                    signature: descriptor.signature,
                    name: context.interner.resolve(descriptor.name),
                    reifiedComponentTokens: descriptor.reifiedComponentTokens,
                    packedValueParameterTypes: descriptor.packedValueParameterTypes
                )
            }
        let payload = SemaSnapshotArchivePayload(
            schemaVersion: schemaVersion,
            compilerVersion: CompilerBuildInfo.version,
            target: targetIdentifier(target),
            moduleName: moduleName,
            metadataFingerprint: fingerprint(metadata),
            symbols: sema.symbols.makeSemaSnapshot(interner: context.interner),
            types: sema.types.makeSemaSnapshot(),
            inlineFunctions: inlineFunctions
        )
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let encoded: Data
        do {
            encoded = try encoder.encode(payload)
        } catch {
            throw SnapshotError.encoding(String(describing: error))
        }
        do {
            try encoded.write(to: root.appendingPathComponent(fileName), options: .atomic)
        } catch {
            throw SnapshotError.write(String(describing: error))
        }
    }

    static func load(
        from artifactPath: String,
        metadataPath: String,
        target: TargetTriple,
        moduleName: String?
    ) -> SemaSnapshotArchivePayload? {
        let root = URL(fileURLWithPath: artifactPath).standardizedFileURL
        guard let snapshotURL = CompilerFileSystem.containedURL(relativePath: fileName, under: root),
              CompilerFileSystem.isRegularFile(at: snapshotURL),
              let data = try? Data(contentsOf: snapshotURL, options: .mappedIfSafe),
              let payload = try? PropertyListDecoder().decode(SemaSnapshotArchivePayload.self, from: data),
              let metadata = try? Data(contentsOf: URL(fileURLWithPath: metadataPath), options: .mappedIfSafe),
              payload.schemaVersion == schemaVersion,
              payload.compilerVersion == CompilerBuildInfo.version,
              payload.target == targetIdentifier(target),
              payload.moduleName == moduleName,
              payload.metadataFingerprint == fingerprint(metadata)
        else {
            return nil
        }
        for descriptor in payload.inlineFunctions {
            guard let url = CompilerFileSystem.containedURL(relativePath: descriptor.relativePath, under: root),
                  CompilerFileSystem.isRegularFile(at: url)
            else {
                return nil
            }
        }
        return payload
    }

    private enum SnapshotError: Error, CustomStringConvertible {
        case invalidArtifact(String)
        case semaBuild(String)
        case encoding(String)
        case write(String)

        var description: String {
            switch self {
            case let .invalidArtifact(message): "Invalid stdlib snapshot input: \(message)"
            case let .semaBuild(message): "Could not build stdlib Sema snapshot: \(message)"
            case let .encoding(message): "Could not encode stdlib Sema snapshot: \(message)"
            case let .write(message): "Could not write stdlib Sema snapshot: \(message)"
            }
        }
    }

    private static func targetIdentifier(_ target: TargetTriple) -> String {
        "\(target.arch)-\(target.vendor)-\(target.os)"
    }

    static func fingerprint(_ data: Data) -> String {
        let first = StableFNV1a64.digest(bytes: data)
        let second = requireLeanResult(
            LeanParser.runScan(StdlibSnapshotFingerprintInput(bytes: Array(data)))
        ).secondLane
        return "\(data.count)-\(String(first, radix: 16))-\(String(second, radix: 16))"
    }

    private static func relativePath(of url: URL, under root: URL) -> String? {
        let rootPath = root.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        guard path.hasPrefix(rootPath + "/") else { return nil }
        return String(path.dropFirst(rootPath.count + 1))
    }
}

// Cached tables and arenas are frozen before publication. Compilations mutate
// only their copy-on-write clones.
final class StdlibSemaSnapshot: @unchecked Sendable {
    private static let shared = try? LargeStackExecutor.run { try build() }

    private let sourceManager: SourceManager
    private let interner: StringInterner
    private let allTokens: [Token]
    private let tokensByFile: [(FileID, [Token])]
    private let syntaxTrees: [(FileID, SyntaxArena, NodeID)]
    let frontendState: IncrementalFrontendState
    private let syntaxDiagnostics: [Diagnostic]
    private let semaDiagnostics: [Diagnostic]
    private let sema: SemaModule
    private let collectedHeaders: SemaModule?
    private let headerDiagnostics: [Diagnostic]
    private let predeclared: [DeclID: SymbolID]
    private let reservedPackageRoots: Set<InternedString>

    private init(
        context: CompilationContext,
        frontendState: IncrementalFrontendState,
        syntaxDiagnostics: [Diagnostic],
        sema: SemaModule,
        collectedHeaders: SemaModule?,
        predeclared: [DeclID: SymbolID]
    ) {
        sourceManager = context.sourceManager
        interner = context.interner
        allTokens = context.tokens
        tokensByFile = context.tokensByFile
        syntaxTrees = context.syntaxTrees
        self.frontendState = frontendState
        self.syntaxDiagnostics = syntaxDiagnostics
        semaDiagnostics = Array(context.diagnostics.diagnostics.dropFirst(syntaxDiagnostics.count))
        self.sema = sema
        self.collectedHeaders = collectedHeaders
        headerDiagnostics = collectedHeaders?.diagnostics.diagnostics ?? []
        self.predeclared = predeclared
        reservedPackageRoots = Set(sema.symbols.allSymbols().compactMap { $0.fqName.first })
    }

    private static func build() throws -> StdlibSemaSnapshot? {
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KSwiftKBundledStdlibSnapshot",
                inputs: [],
                outputPath: "",
                emit: .kirDump,
                target: .hostDefault(),
                stdlibOnly: true,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        // The source snapshot is a process-wide lazy singleton. Record its
        // one-time build separately from each caller waiting for shared.
        let timing = ProcessInfo.processInfo.environment["KSWIFTK_TEST_SEMA_TIMING"] == "1"
            ? PhaseTimer() : nil
        if let timing { context.installPhaseTimer(timing) }
        timing?.beginPhase("TestSema.snapshotBuild")
        defer {
            timing?.endPhase()
            timing?.printSummary()
        }
        try runFrontendSyntaxPhases(context, timing: timing)
        guard let ast = context.ast, !context.diagnostics.hasError,
              let frontendState = withSubPhaseTiming("captureFrontendState", timer: timing, {
                  IncrementalFrontendState(context: context, buildConfigurationHash: "")
              })
        else { return nil }
        let syntaxDiagnostics = context.diagnostics.diagnostics
        let phase = DataFlowSemaPhase()
        let (sema, _, predeclared) = withSubPhaseTiming("prepareModule", timer: timing) {
            phase.prepareModule(ctx: context, ast: ast)
        }
        guard !context.diagnostics.hasError else { return nil }

        let headerContext = CompilationContext(
            options: context.options, sourceManager: context.sourceManager,
            diagnostics: DiagnosticEngine(), interner: context.interner
        )
        headerContext.storeAST(ast)
        if let timing { headerContext.installPhaseTimer(timing) }
        let collectedHeaders = withSubPhaseTiming("cloneHeaderBase", timer: timing) {
            cloneModule(
                sema, diagnostics: headerContext.diagnostics, interner: context.interner, options: context.options
            )
        }
        let scopes = withSubPhaseTiming("buildHeaderFileScopes", timer: timing) {
            phase.buildFileScopes(ast: ast, symbols: collectedHeaders.symbols, interner: context.interner)
        }
        withSubPhaseTiming("collectAllHeaders", timer: timing) {
            phase.collectAllHeaders(
                ast: ast, fileScopes: scopes,
                symbols: collectedHeaders.symbols, types: collectedHeaders.types,
                bindings: collectedHeaders.bindings, ctx: headerContext,
                predeclared: predeclared, bundledIndex: sema.bundledIndex
            )
        }

        return withSubPhaseTiming("freezeSnapshot", timer: timing) {
            StdlibSemaSnapshot(
                context: context,
                frontendState: frontendState,
                syntaxDiagnostics: syntaxDiagnostics,
                sema: sema,
                collectedHeaders: headerContext.diagnostics.hasError ? nil : collectedHeaders,
                predeclared: predeclared
            )
        }
    }

    // This is an eligibility check, not an artifact cache key. Keep each
    // reason fixed and free of source paths so opt-in timing is easy to read.
    static func eligibilityFailure(options: CompilerOptions) -> String? {
        guard options.includeStdlib else { return "stdlib-disabled" }
        guard !options.stdlibOnly else { return "stdlib-producer" }
        guard options.stdlibProfile == .full else { return "profile" }
        guard options.emit == .kirDump else { return "emit" }
        guard options.target == .hostDefault() else { return "target" }
        guard options.effectiveLibrarySearchPaths.isEmpty else { return "library-search-paths" }
        guard options.frontendFlags.isEmpty else { return "frontend-flags" }
        guard options.incrementalCachePath == nil else { return "incremental-cache" }
        guard !options.inputs.isEmpty else { return "no-inputs" }
        guard options.inputs.allSatisfy({ !$0.hasPrefix("__bundled_") }) else { return "bundled-inputs" }
        return nil
    }

    static func makeContext(options: CompilerOptions, timing: PhaseTimer? = nil) -> CompilationContext? {
        if let reason = eligibilityFailure(options: options) {
            withSubPhaseTiming("snapshot.ineligible.\(reason)", timer: timing) {}
            return nil
        }
        // First access includes build time; concurrent callers can wait for
        // static publication. Subsequent hits only read the frozen singleton.
        let cached = withSubPhaseTiming("snapshot.sharedLookupOrWait", timer: timing) { shared }
        guard let snapshot = cached else {
            withSubPhaseTiming("snapshot.unavailable", timer: timing) {}
            return nil
        }
        return withSubPhaseTiming("snapshot.cloneContext", timer: timing) {
            let context = CompilationContext(
                options: options,
                sourceManager: snapshot.sourceManager.makeSnapshotCopy(),
                diagnostics: DiagnosticEngine(),
                interner: snapshot.interner.makeWorkerInterner()
            )
            context.stdlibSemaSnapshot = snapshot
            return context
        }
    }

    func contains(_ file: FileID) -> Bool {
        (0 ..< sourceManager.fileCount).contains(Int(file.rawValue))
    }

    func restoreSyntax(in ctx: CompilationContext) {
        ctx.storeLexResults(allTokens: ctx.tokens + allTokens, tokensByFile: ctx.tokensByFile + tokensByFile)
        ctx.storeSyntaxTrees(ctx.syntaxTrees + syntaxTrees.map { ($0.0, $0.1.makeSnapshotCopy(), $0.2) })
        for diagnostic in syntaxDiagnostics {
            ctx.diagnostics.emit(diagnostic)
        }
        ctx.diagnostics.sortBySourceLocation()
    }

    func canRestoreSema(in ast: ASTModule) -> Bool {
        // Package symbols exist before synthetic bootstrap. A user package
        // in a bundled namespace can change its lookups and early header plan.
        ast.files.allSatisfy { file in
            guard !contains(file.fileID), let root = file.packageFQName.first else { return true }
            return !reservedPackageRoots.contains(root)
        }
    }

    func canRestoreHeaders(in ast: ASTModule) -> Bool {
        guard collectedHeaders != nil else { return false }
        // Nominals, aliases, and file annotations run in passes interleaved
        // with bundled header collection and can affect what it resolves.
        return ast.files.allSatisfy { file in
            contains(file.fileID) || file.annotations.isEmpty && file.topLevelDecls.allSatisfy { id in
                switch ast.arena.decl(id) {
                case .funDecl, .propertyDecl: true
                default: false
                }
            }
        }
    }

    func restoreSema(
        phase: DataFlowSemaPhase, ctx: CompilationContext, ast: ASTModule, reuseBundledHeaders: Bool
    ) -> (SemaModule, [Int32: FileScope], [DeclID: SymbolID]) {
        for diagnostic in semaDiagnostics {
            ctx.diagnostics.emit(diagnostic)
        }
        let base = reuseBundledHeaders ? collectedHeaders ?? sema : sema
        if reuseBundledHeaders {
            ctx.diagnostics.copySuppressions(from: base.diagnostics)
            for diagnostic in headerDiagnostics {
                ctx.diagnostics.emit(diagnostic)
            }
        }
        let module = withSubPhaseTiming("snapshot.cloneModule", timer: ctx.phaseTimer) {
            Self.cloneModule(
                base, diagnostics: ctx.diagnostics, interner: ctx.interner, options: ctx.options
            )
        }
        let scopes = withSubPhaseTiming("snapshot.fileScopes", timer: ctx.phaseTimer) {
            phase.buildFileScopes(ast: ast, symbols: module.symbols, interner: ctx.interner)
        }
        return (module, scopes, reuseBundledHeaders ? [:] : predeclared)
    }

    private static func cloneModule(
        _ base: SemaModule, diagnostics: DiagnosticEngine, interner: StringInterner, options: CompilerOptions
    ) -> SemaModule {
        let symbols = base.symbols.makeSemaWorkerSymbols()
        let types = base.types.makeSemaWorkerTypes()
        types.symbolTable = symbols
        let module = SemaModule(
            symbols: symbols,
            types: types,
            bindings: base.bindings.makeSemaWorkerBindings(),
            diagnostics: diagnostics,
            interner: interner,
            nameBasedDestructuringMode: options.nameBasedDestructuringMode,
            bundledIndex: base.bundledIndex
        )
        module.stdlibProfile = options.stdlibProfile
        module.implicitSignedToUnsignedIntegerConversionEnabled =
            options.implicitSignedToUnsignedIntegerConversionEnabled
        return module
    }
}
