@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineOptInMarkerTests {
    private let markerNames = [
        "kotlinx.coroutines.DelicateCoroutinesApi",
        "kotlinx.coroutines.FlowPreview",
        "kotlinx.coroutines.ObsoleteCoroutinesApi",
        "kotlinx.coroutines.InternalCoroutinesApi",
        "kotlinx.coroutines.ExperimentalCoroutinesApi",
    ]

    private let unoptedSource = """
    import kotlinx.coroutines.*
    import kotlinx.coroutines.channels.*
    import kotlinx.coroutines.flow.*
    import kotlin.time.DurationUnit
    import kotlin.time.toDuration

    fun useDelicate() { GlobalScope.launch { } }
    fun useFlowPreview() {
        flowOf(1).debounce(1L)
        flowOf(1).sample(1L)
        flowOf(1).sample(1.toDuration(DurationUnit.MILLISECONDS))
    }
    fun useObsolete(scope: CoroutineScope) { scope.actor<Int> { } }
    fun useActorScope(scope: ActorScope<Int>) { scope.channel }
    suspend fun useInternal(c: CancellableContinuation<Int>) {
        val token = c.tryResume(7)
        if (token != null) c.completeResume(token)
        c.tryResumeWithException(IllegalStateException())
    }
    suspend fun useStableCollectLatest() {
        flowOf(1).buffer().flowOn(Dispatchers.Default).collectLatest { }
    }
    """

    private let optedInSource = """
    import kotlinx.coroutines.*
    import kotlinx.coroutines.channels.*
    import kotlinx.coroutines.flow.*
    import kotlin.time.DurationUnit
    import kotlin.time.toDuration

    @OptIn(DelicateCoroutinesApi::class)
    fun useDelicate() { GlobalScope.launch { } }
    @OptIn(FlowPreview::class)
    fun useFlowPreview() {
        flowOf(1).debounce(1L)
        flowOf(1).sample(1L)
        flowOf(1).sample(1.toDuration(DurationUnit.MILLISECONDS))
    }
    @OptIn(ObsoleteCoroutinesApi::class)
    fun useObsolete(scope: CoroutineScope) { scope.actor<Int> { } }
    @OptIn(ObsoleteCoroutinesApi::class)
    fun useActorScope(scope: ActorScope<Int>) { scope.channel }
    @OptIn(InternalCoroutinesApi::class)
    suspend fun useInternal(c: CancellableContinuation<Int>) {
        val token = c.tryResume(7)
        if (token != null) c.completeResume(token)
        c.tryResumeWithException(IllegalStateException())
    }
    suspend fun useStableCollectLatest() { flowOf(1).collectLatest { } }
    """

    @Test
    func upstreamLevelsAreReportedFromBundledSource() {
        let sourceContext = semaContext(unoptedSource, usingFreshKklib: false)
        let allOptInDiagnostics = userOptInDiagnostics(in: sourceContext)
        let delicate = matchingDiagnostics(for: markerNames[0], in: allOptInDiagnostics)
        #expect(delicate.count == 1, "Expected GlobalScope to require DelicateCoroutinesApi: \(allOptInDiagnostics)")
        #expect(delicate.allSatisfy { $0.severity == .warning })

        let flowPreview = matchingDiagnostics(for: markerNames[1], in: allOptInDiagnostics)
        #expect(flowPreview.count == 3, "Expected canonical debounce and both sample overloads to require FlowPreview: \(allOptInDiagnostics)")
        #expect(flowPreview.allSatisfy { $0.severity == .warning })

        let obsolete = matchingDiagnostics(for: markerNames[2], in: allOptInDiagnostics)
        #expect(obsolete.count >= 2, "Expected actor and ActorScope to require ObsoleteCoroutinesApi: \(allOptInDiagnostics)")
        #expect(obsolete.allSatisfy { $0.severity == .warning })

        let internalApi = matchingDiagnostics(for: markerNames[3], in: allOptInDiagnostics)
        #expect(internalApi.count == 3, "Expected all three continuation helpers to require opt-in: \(allOptInDiagnostics)")
        #expect(internalApi.allSatisfy { $0.severity == .error })
        #expect(!allOptInDiagnostics.contains { $0.message.contains(markerNames[4]) },
                "collectLatest is stable and must not require ExperimentalCoroutinesApi: \(allOptInDiagnostics)")

        let bundledOptInDiagnostics = sourceContext.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.code == "KSWIFTK-SEMA-OPT-IN"
                && diagnostic.primaryRange.map {
                    sourceContext.sourceManager.origin(of: $0.start.file)?.isBundledStdlib == true
                } == true
        }
        #expect(bundledOptInDiagnostics.isEmpty,
                "Bundled coroutine implementations must opt in to their own restricted calls: \(bundledOptInDiagnostics)")
    }

    @Test
    func explicitOptInAcceptsRestrictedCoroutinesApisFromSourceAndFreshKklib() {
        for useFreshKklib in [false, true] {
            let context = semaContext(optedInSource, usingFreshKklib: useFreshKklib)
            #expect(userOptInDiagnostics(in: context).isEmpty,
                    "Explicit @OptIn should suppress coroutines diagnostics: \(context.diagnostics.diagnostics)")
        }
    }

    @Test
    func aliasedDebounceMatchesCanonicalOptInDiagnosticsFromSourceAndFreshKklib() {
        let canonicalSource = """
        import kotlinx.coroutines.flow.*
        fun useFlowPreview() { flowOf(1).debounce(1L) }
        """
        let aliasedSource = """
        import kotlinx.coroutines.flow.*
        import kotlinx.coroutines.flow.debounce as delayed
        fun useFlowPreview() { flowOf(1).delayed(1L) }
        """

        for useFreshKklib in [false, true] {
            let canonicalContext = semaContext(canonicalSource, usingFreshKklib: useFreshKklib)
            let aliasedContext = semaContext(aliasedSource, usingFreshKklib: useFreshKklib)
            let canonicalDiagnostics = matchingDiagnostics(
                for: markerNames[1],
                in: userOptInDiagnostics(in: canonicalContext)
            )
            let aliasedDiagnostics = matchingDiagnostics(
                for: markerNames[1],
                in: userOptInDiagnostics(in: aliasedContext)
            )

            #expect(canonicalDiagnostics.count == 1,
                    "Canonical debounce should report exactly one FlowPreview warning: \(canonicalDiagnostics)")
            #expect(canonicalDiagnostics.allSatisfy { $0.severity == .warning })
            #expect(aliasedDiagnostics.count == 1,
                    "Aliased debounce should report exactly one FlowPreview warning: \(aliasedDiagnostics)")
            #expect(aliasedDiagnostics.allSatisfy { $0.severity == .warning })
            #expect(diagnosticSignatures(canonicalDiagnostics) == diagnosticSignatures(aliasedDiagnostics),
                    "Import aliases should preserve FlowPreview marker and severity")
        }
    }

    @Test
    func optInMarkerDiagnosticsSurviveFreshKklibMetadataRoundTrip() {
        let sourceContext = semaContext(unoptedSource, usingFreshKklib: false)
        let artifactContext = semaContext(unoptedSource, usingFreshKklib: true)
        let sourceDiagnostics = userOptInDiagnostics(in: sourceContext)
        let artifactDiagnostics = userOptInDiagnostics(in: artifactContext)

        #expect(diagnosticSignatures(sourceDiagnostics) == diagnosticSignatures(artifactDiagnostics),
                "Fresh .kklib metadata must preserve the source marker/severity diagnostics")
        let nonUserErrors = artifactContext.diagnostics.diagnostics.filter { diagnostic in
            let isExpectedUserOptInError = diagnostic.code == "KSWIFTK-SEMA-OPT-IN"
                && diagnostic.primaryRange.map {
                    artifactContext.sourceManager.origin(of: $0.start.file) == .user
                } == true
            return diagnostic.severity == .error && !isExpectedUserOptInError
        }
        #expect(nonUserErrors.isEmpty,
                "Only the expected user-facing InternalCoroutinesApi errors should remain: \(nonUserErrors)")
    }

    private func semaContext(_ source: String, usingFreshKklib: Bool) -> CompilationContext {
        if usingFreshKklib {
            TestStdlibCache.shared.prepare()
            let artifactPath = CompilerOptions.defaultStdlibLibraryPath ?? ""
            #expect(FileManager.default.fileExists(atPath: artifactPath),
                    "TestStdlibCache should produce a fresh bundled .kklib before importing it")
        }
        let context = makeContextFromSource(source, includeStdlib: true, allowDefaultStdlibLibrary: usingFreshKklib)
        do {
            try runSema(context)
        } catch {
            // Expected in the unopted source: InternalCoroutinesApi uses are errors.
        }
        return context
    }

    private func userOptInDiagnostics(in context: CompilationContext) -> [Diagnostic] {
        context.diagnostics.diagnostics.filter { diagnostic in
            diagnostic.code == "KSWIFTK-SEMA-OPT-IN"
                && diagnostic.primaryRange.map {
                    context.sourceManager.origin(of: $0.start.file) == .user
                } == true
        }
    }

    private func matchingDiagnostics(for marker: String, in diagnostics: [Diagnostic]) -> [Diagnostic] {
        diagnostics.filter { $0.message.contains(marker) }
    }

    private func diagnosticSignatures(_ diagnostics: [Diagnostic]) -> [String] {
        diagnostics.map { diagnostic in
            let marker = markerNames.first { diagnostic.message.contains($0) } ?? "unknown marker"
            return "\(marker)|\(diagnostic.severity)"
        }.sorted()
    }
}

@Suite
struct CoroutineProduceArgumentApplicabilityTests {
    @Test
    func nearerCallableTypesKeepTheirPriority() throws {
        TestStdlibCache.shared.prepare()
        let cases: [(String, String)] = [
            ("fun CoroutineScope.produce(block: () -> Int): Int = block() + 10", "val result: Int = produce { 3 }; println(result)"),
            ("fun interface IntBlock { fun get(): Int }; fun CoroutineScope.produce(block: IntBlock): Int = block.get() + 20", "val result: Int = produce { 3 }; println(result)"),
            ("fun <T> CoroutineScope.produce(block: () -> T): T = block()", "val result: Int = produce { 5 }; println(result)"),
            ("fun <T> CoroutineScope.produce(value: T): T = value", "val result = produce { 5 }; println(result())"),
            ("fun CoroutineScope.produce(value: Any): Int = 9", "val result: Int = produce { 3 }; println(result)"),
        ]
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let inputs = try cases.enumerated().map { index, entry in
            let (declaration, call) = entry
            let path = directory.appendingPathComponent("Near\(index).kt")
            try """
            package nearcases\(index)
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.*
            \(declaration)
            fun main() { runBlocking { \(call) } }
            """.write(to: path, atomically: true, encoding: .utf8)
            return path.path
        }
        let ctx = makeCompilationContext(
            inputs: inputs, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true
        )
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError,
                Comment(rawValue: ctx.diagnostics.diagnostics.map(\.message).joined(separator: "\n")))
        let sema = try #require(ctx.sema)
        for index in cases.indices {
            let localName = [ctx.interner.intern("nearcases\(index)"), ctx.interner.intern("produce")]
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.symbol($0.chosenCallee)?.fqName == localName
            }, "The nearer callable must remain selected")
        }
    }

    @Test
    func inapplicableNearerOverloadDoesNotSupplyAnUnimportedBuilder() throws {
        TestStdlibCache.shared.prepare()
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.CoroutineScope
        import kotlinx.coroutines.runBlocking
        fun CoroutineScope.produce(required: String): Int = required.length
        fun main() { runBlocking { val channel = produce { send(7) }; println(channel) } }
        """, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "The unimported builder must remain unavailable")
        // kotlinc resolves the nearer `produce(required: String)` and reports
        // an argument-type mismatch for the lambda plus an unresolved `send`
        // inside it; the unimported builder must not supply a receiver.
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" })
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0023" })
    }
}

@Suite
struct CoroutineProduceScopeTests {
    @Test func unimportedBuilderIsNotMadeVisibleFromArtifact() throws {
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        import kotlinx.coroutines.CoroutineScope
        import kotlinx.coroutines.channels.ReceiveChannel
        fun CoroutineScope.produce(from: Int, to: Int): ReceiveChannel<Int> = produce {
            for (i in from..to) send(i)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true, stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
        #expect(ctx.diagnostics.hasError, "The unimported builder must remain unavailable")
    }
}

@Suite
struct CoroutineProduceVisibilityTests {
    @Test
    func produceRequiresAnImportOutsideItsPackage() throws {
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let prefix = """
        import kotlinx.coroutines.CoroutineScope
        import kotlinx.coroutines.channels.ReceiveChannel
        """
        let body = """
        fun CoroutineScope.make(): ReceiveChannel<Int> = produce { send(1) }
        """
        let cases: [(name: String, source: String, error: Bool)] = [
            ("missing", "\(prefix)\n\(body)", true),
            ("explicit", "\(prefix)\nimport kotlinx.coroutines.channels.produce\n\(body)", false),
            ("wildcard", "\(prefix)\nimport kotlinx.coroutines.channels.*\n\(body)", false),
            ("package", "package kotlinx.coroutines.channels\nimport kotlinx.coroutines.CoroutineScope\n\(body)", false),
            ("user", """
            import kotlinx.coroutines.CoroutineScope
            fun CoroutineScope.produce(block: () -> Int): Int = block()
            fun CoroutineScope.make(): Int = produce { 1 }
            """, false),
        ]
        for testCase in cases {
            try withTemporaryFile(contents: testCase.source) { path in
                let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library,
                                                 allowDefaultStdlibLibrary: false)
                try runSema(ctx)
                #expect(ctx.diagnostics.hasError == testCase.error,
                        "\(testCase.name): \(ctx.diagnostics.diagnostics)")
            }
        }
    }
}

/// Sema regressions for receiver-bearing coroutine launcher function values (#7513).
/// Negative diagnostics and user-defined builder shadowing are not visible to
/// diff_kotlinc, so they stay as unit tests.
@Suite
struct CoroutineLauncherFunctionValueTests {
    @Test(arguments: ["bundled", "imported", "user", "synthetic", "wrongLink", "nonStdlibImport"], [0, 1, 2])
    func launcherAuthorityMarksOnlyLiteralArguments(scenario: String, argumentMode: Int) throws {
        let context = try semaContext(from: """
            fun ordinary(a: Int, b: () -> Int, c: () -> Int, d: () -> Int): Int = a
            fun f(): Int {
                val callback: () -> Int = { 3 }
                return ordinary(1, { 2 }, callback, { 4 })
            }
            """, includeStdlib: false)
        let ast = try #require(context.ast)
        let call = try #require(nameRefCallExprID(named: "ordinary", in: ast, interner: context.interner))
        guard case let .call(_, _, sourceArgs, _) = ast.arena.expr(call) else {
            Issue.record("Expected ordinary mixed call")
            return
        }
        try #require(sourceArgs.count == 4)
        let args = argumentMode == 0 ? [] : argumentMode == 1
            ? [sourceArgs[0], sourceArgs[2]] : sourceArgs

        // Direct declaration authority fixture; not a rebuilt stdlib artifact.
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let sema = makeSemaModule(symbols: symbols, types: types).ctx
        let interner = context.interner
        let sourceFile = try #require(ast.files.first?.fileID)
        let bundledFile = context.sourceManager.addFile(
            path: "launcher-authority-fixture.kt", contents: Data("x".utf8), origin: .bundledStdlib
        )
        let site: SourceRange? = switch scenario {
        case "bundled", "wrongLink": makeRange(file: bundledFile)
        case "user": makeRange(file: sourceFile)
        default: nil
        }
        let flags: SymbolFlags = scenario == "imported" || scenario == "nonStdlibImport"
            ? [.importedLibrary] : scenario == "synthetic" ? [.synthetic] : []
        let path = ["kotlinx", "coroutines", "flow", "channelFlow"].map(interner.intern)
        let chosen = symbols.define(kind: .function, name: path.last!, fqName: path,
                                    declSite: site, visibility: .public, flags: flags)
        if scenario == "imported" { symbols.markImportedStdlibSymbol(chosen) }
        symbols.setExternalLinkName(scenario == "wrongLink" ? "wrong" : "kk_channel_flow_create", for: chosen)
        let resolver = OverloadResolver(), flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(ast: ast, sema: sema, sourceManager: context.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: interner, diagnostics: sema.diagnostics)
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: flow, interner: interner,
            scope: PackageScope(parent: nil, symbols: symbols), implicitReceiverType: nil,
            loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: sourceFile, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: symbols, sourceManager: context.sourceManager, interner: interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false,
            useUnrestrictedBuilderInference: false, useProperTypeInferenceConstraintsProcessing: false,
            globalOptInMarkerNames: []
        )
        CallTypeChecker(driver: driver).markSourceBackedCoroutineLauncherArguments(chosen, args: args, ctx: inference)
        let eligible = scenario == "bundled" || scenario == "imported"
        for (index, argument) in sourceArgs.enumerated() {
            #expect(sema.bindings.isCoroutineLauncherLambdaExpr(argument.expr)
                == (eligible && argumentMode == 2 && (index == 1 || index == 3)))
        }
    }

    @Test
    func coroutineLauncherFunctionValueResultTypesAreNotOverriddenByExpectedType() throws {
        let source = """
        import kotlinx.coroutines.*
        fun main() = runBlocking {
            val block: suspend CoroutineScope.() -> Int = { 42 }
            val wrong: String = withContext(Dispatchers.Default, block = block)
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func userDefinedCoroutineBuilderNamePreservesDeclaredReturnType() throws {
        let source = """
        import kotlinx.coroutines.CoroutineScope
        fun runBlocking(block: suspend CoroutineScope.() -> Int): String = "custom"
        fun main() {
            val block: suspend CoroutineScope.() -> Int = { 42 }
            val result: String = runBlocking(block = block)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func coroutineLaunchersAcceptReceiverFunctionValues() throws {
        let source = """
        import kotlinx.coroutines.*

        fun main() {
            val root: suspend CoroutineScope.() -> Int = { 42 }
            val result: Int = runBlocking(block = root)
            runBlocking {
                var side = 0
                val f: suspend CoroutineScope.() -> Unit = { side = 5 }
                launch(block = f).join()
                launch(Dispatchers.Default, block = f).join()
                launch(start = CoroutineStart.LAZY, block = f).join()
                launch { side = 6 }.join()
                launch(Dispatchers.Default) { side = 7 }.join()
                val scope: CoroutineScope = this
                scope.launch(block = f).join()
                val g: suspend CoroutineScope.() -> Int = { side + 7 }
                val value: Int = async(block = g).await()
                val task: Deferred<Int> = async(block = g)
                val savedValue: Int = task.await()
                val lazyValue: Int = async(start = CoroutineStart.LAZY, block = g).await()
                val switched: Int = withContext(Dispatchers.Default, block = g)
                val timed: Int = withTimeout(1000L, block = g)
                val nullable: Int? = withTimeoutOrNull(1000L, block = g)
                val nullableBlock: suspend CoroutineScope.() -> Int? = { null }
                val nullableTimed: Int? = withTimeout(1000, block = nullableBlock)
                val nullableOrNull: Int? = withTimeoutOrNull(1000, block = nullableBlock)
                val timeoutScope: CoroutineScope = withTimeout(1000) { this }
                val nullableTimeoutScope: CoroutineScope? = withTimeoutOrNull(1000) { this }
                val nullableTask: Deferred<Int?> = async(block = nullableBlock)
                val nullableValue: Int? = nullableTask.await()
                val literalTask: Deferred<Int> = async { 11 }
                val literalValue: Int = literalTask.await()
                val nullableLiteralTask: Deferred<Int?> = async { null as Int? }
                val nullableLiteralValue: Int? = nullableLiteralTask.await()
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var firstLambdaCount = 0
        var secondLambdaCount = 0
        for index in ast.arena.exprs.indices {
            guard case let .call(callee, _, args, range) = ast.arena.exprs[index],
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == ctx.interner.intern("launch")
            else { continue }
            if let first = args.first, case .lambdaLiteral = ast.arena.expr(first.expr) {
                #expect(sema.bindings.isCoroutineLauncherLambdaExpr(first.expr))
                firstLambdaCount += 1
            } else if args.count >= 2, case .lambdaLiteral = ast.arena.expr(args[1].expr) {
                #expect(sema.bindings.isCoroutineLauncherLambdaExpr(args[1].expr))
                secondLambdaCount += 1
            }
        }
        #expect(firstLambdaCount == 1)
        #expect(secondLambdaCount == 1)
    }
}

@Suite
struct AmbientCancellationSourceOwnershipTests {
    enum Mode: CaseIterable { case bare, source, artifact }

    @Test(arguments: Mode.allCases)
    func cancelOverloadsKeepTheirSuspendContractAndOrdinaryOwner(mode: Mode) throws {
        if mode == .artifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
            import kotlin.coroutines.cancellation.cancel as cancelAmbient
            suspend fun probe(cause: Any?) {
                cancelAmbient(message = "one")
                cancelAmbient(message = "two", cause = cause)
                cancelAmbient(message = "three", cause = null)
            }
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .bare,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "coroutines", "cancellation"].map(ctx.interner.intern)
        let functions = sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern("cancel")])
        #expect(functions.count == 2)
        var shapes: Set<[TypeID]> = []
        for id in functions {
            let signature = try #require(sema.symbols.functionSignature(for: id))
            shapes.insert(signature.parameterTypes)
            #expect(signature.isSuspend && signature.receiverType == nil && signature.returnType == sema.types.unitType)
            #expect(sema.symbols.symbol(id)?.visibility == .public)
            #expect(sema.symbols.isSyntheticStubSymbol(id) == (mode == .bare))
            if mode == .source { #expect(sema.symbols.isSourceBackedSymbol(id)) }
            if mode == .artifact { #expect(sema.symbols.isImportedStdlibSymbol(id)) }
        }
        #expect(shapes == [[sema.types.stringType], [sema.types.stringType, sema.types.nullableAnyType]])
        let selected = sema.bindings.callBindings.filter { isUserSourceExpr($0.key, in: ctx) }.map { $0.value.chosenCallee }
        #expect(selected.count == 3)
        #expect(Set(selected) == Set(functions))
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("cancel") })
        if mode == .source {
            let bridge = try #require(sema.symbols.lookup(fqName: pkg + [ctx.interner.intern("cancelCurrent")]))
            let signature = try #require(sema.symbols.functionSignature(for: bridge))
            #expect(sema.symbols.symbol(bridge)?.visibility == .private && !signature.isSuspend)
        }
    }
}
