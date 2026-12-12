@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct TypeCheckScopeBuilderTests {
    private func importVisibilityContext(_ sources: [String]) -> CompilationContext {
        let context = makeContextFromSources(sources, includeStdlib: true)
        var options = context.options
        options.includeStdlib = false
        return CompilationContext(
            options: options, sourceManager: context.sourceManager,
            diagnostics: context.diagnostics, interner: context.interner
        )
    }

    @Test(arguments: [false, true])
    func unusedPrivateImportsAreRejectedWithoutHidingPublicOverloads(aliases: Bool) throws {
        let classAlias = aliases ? " as HiddenAlias" : ""
        let functionAlias = aliases ? " as hiddenAlias" : ""
        let ctx = importVisibilityContext([
            """
            package secret
            private class Hidden
            private fun hidden() {}
            fun mixed() {}
            private fun mixed(value: Int) {}
            """,
            """
            package app
            import secret.Hidden\(classAlias)
            import secret.hidden\(functionAlias)
            import secret.mixed
            fun main() { mixed() }
            """,
        ])
        do { try runSema(ctx) } catch {}
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0040" }, "\(errors)")
        let lines = Set(errors.compactMap { $0.primaryRange?.start }.map {
            ctx.sourceManager.lineColumn(of: $0).line
        })
        #expect(lines == [2, 3])
    }

    @Test
    func sameFilePrivateImportIsAllowed() throws {
        let ctx = importVisibilityContext([
            "package secret\nimport secret.hidden\nprivate fun hidden() {}\nfun main() {}",
        ])
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func inaccessibleWildcardMemberDoesNotShadowDefaultImport() throws {
        let ctx = try semaContext(from: [
            "package kotlin\nfun answer(): Int = 1",
            "package imported\nprivate fun answer(): Int = 2",
            "package app\nimport imported.*\nfun consume(): Int = answer()",
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let scopes = TypeCheckScopeBuilder().buildFileScopes(
            ast: ast, sema: sema, interner: ctx.interner, sourceManager: ctx.sourceManager
        )
        let appFile = try #require(ast.sortedFiles.first {
            $0.packageFQName == [ctx.interner.intern("app")]
        })
        let scope = try #require(scopes[appFile.fileID.rawValue])
        let answer = ctx.interner.intern("answer")
        #expect(scope.lookup(answer) == sema.symbols.lookupAll(fqName: [ctx.interner.intern("kotlin"), answer]))
    }

    @Test(arguments: [false, true])
    func enumEntriesRequiresAnExplicitImportEvenWithOptIn(optIn: Bool) throws {
        let annotation = optIn ? "@OptIn(ExperimentalStdlibApi::class)\n" : ""
        try withTemporaryFile(contents: """
        enum class Color { RED, GREEN, BLUE }
        \(annotation)fun useEntries() = enumEntries<Color>()
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(
                ctx.diagnostics.diagnostics.contains {
                    $0.severity == .error && $0.message.contains("enumEntries")
                },
                "Unqualified enumEntries should not be available without importing kotlin.enums: \(ctx.diagnostics.diagnostics)"
            )
        }
    }

    @Test
    func defaultImportsPreserveFileSpecificShadowingAndAliases() throws {
        let sources = [
            """
            package kotlin
            class ScopeChoice
            class ScopeDefaultOnly
            """,
            """
            package imported
            class ScopeChoice
            class ScopeImportedOnly
            """,
            """
            package explicitUse
            import imported.ScopeChoice
            import imported.ScopeImportedOnly as LocalAlias
            fun choose(value: ScopeChoice): ScopeChoice = value
            fun alias(value: LocalAlias): LocalAlias = value
            """,
            """
            package wildcardUse
            import imported.*
            fun choose(value: ScopeChoice): ScopeChoice = value
            """,
            """
            package defaultUse
            fun choose(value: ScopeChoice): ScopeChoice = value
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            let scopes = TypeCheckScopeBuilder().buildFileScopes(
                ast: try #require(ctx.ast), sema: sema, interner: ctx.interner
            )
            let fileScopes = try paths.map { path in
                let fileID = try #require(ctx.sourceManager.fileID(forPath: path))
                return try #require(scopes[fileID.rawValue])
            }
            let choice = ctx.interner.intern("ScopeChoice")
            let defaultChoice = sema.symbols.lookupAll(fqName: [ctx.interner.intern("kotlin"), choice])
            let importedChoice = sema.symbols.lookupAll(fqName: [ctx.interner.intern("imported"), choice])
            let importedOnly = sema.symbols.lookupAll(
                fqName: [ctx.interner.intern("imported"), ctx.interner.intern("ScopeImportedOnly")]
            )
            #expect(defaultChoice.count == 1)
            #expect(importedChoice.count == 1)
            #expect(importedOnly.count == 1)
            #expect(fileScopes[2].lookup(choice) == importedChoice)
            #expect(fileScopes[3].lookup(choice) == importedChoice)
            #expect(fileScopes[4].lookup(choice) == defaultChoice)
            #expect(fileScopes[2].lookup(ctx.interner.intern("LocalAlias")) == importedOnly)
            #expect(fileScopes[3].lookup(ctx.interner.intern("LocalAlias")).isEmpty)
            #expect(fileScopes[4].lookup(ctx.interner.intern("ScopeImportedOnly")).isEmpty)
            #expect(fileScopes[4].lookup(ctx.interner.intern("LocalAlias")).isEmpty)
            #expect(fileScopes[2].lookupMergingChain(choice) == importedChoice + defaultChoice)
            let defaultOnly = sema.symbols.lookupAll(
                fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern("ScopeDefaultOnly")]
            )
            #expect(defaultOnly.count == 1)
            for scope in fileScopes[2 ... 4] {
                #expect(scope.lookup(ctx.interner.intern("ScopeDefaultOnly")) == defaultOnly)
            }

            // Adding a file-local binding must not affect another file's defaults.
            let localChoice = sema.symbols.define(
                kind: .local, name: choice, fqName: [ctx.interner.intern("local"), choice],
                declSite: nil, visibility: .private
            )
            fileScopes[2].insert(localChoice)
            #expect(fileScopes[2].lookup(choice) == [localChoice])
            #expect(fileScopes[4].lookup(choice) == defaultChoice)
        }
    }

    @Test
    func defaultImportsDoNotLeakBetweenCompilations() throws {
        let builder = TypeCheckScopeBuilder()
        for (index, name) in ["FirstDefault", "SecondDefault", "FirstDefault"].enumerated() {
            let absentName = name == "FirstDefault" ? "SecondDefault" : "FirstDefault"
            try withTemporaryFiles(contents: ["package kotlin\nclass \(name)", "package app"]) { paths in
                // Vary interned IDs so a stale scope cannot accidentally match
                // the next compilation's names at the same numeric positions.
                let interner = StringInterner()
                for offset in 0 ..< index * 7 {
                    _ = interner.intern("preexisting-\(offset)")
                }
                let ctx = makeCompilationContext(inputs: paths, includeStdlib: false, interner: interner)
                try runSema(ctx)
                #expect(!ctx.diagnostics.hasError)
                let sema = try #require(ctx.sema)
                let scopes = builder.buildFileScopes(
                    ast: try #require(ctx.ast), sema: sema, interner: ctx.interner
                )
                let fileID = try #require(ctx.sourceManager.fileID(forPath: paths[1]))
                let scope = try #require(scopes[fileID.rawValue])
                let expected = sema.symbols.lookupAll(
                    fqName: [ctx.interner.intern("kotlin"), ctx.interner.intern(name)]
                )
                #expect(expected.count == 1)
                #expect(scope.lookup(ctx.interner.intern(name)) == expected)
                #expect(scope.lookup(ctx.interner.intern(absentName)).isEmpty)
            }
        }
    }
}

@Suite
struct TypeCheckAttributionTests {
    private func analyze(
        _ sources: [String],
        frontendFlags: [String] = [],
        timed: Bool
    ) throws -> CompilationContext {
        let paths = sources.indices.map { "/virtual/typecheck-attribution/input\($0).kt" }
        let ctx = makeCompilationContext(
            inputs: paths, frontendFlags: frontendFlags, includeStdlib: false
        )
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runFrontend(ctx)
        if timed {
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            timer.beginPhase("Sema")
        }
        try SemaPhase().run(ctx)
        ctx.phaseTimer?.endPhase()
        return ctx
    }

    @Test
    func installsCollectorOnlyWhenPhaseTimerIsActive() throws {
        let sources = [
            """
            package timing
            fun result(): Int = later + identity(2)
            fun identity(x: Int): Int = x
            """,
            """
            package timing
            val later = 40
            """,
        ]
        let untimed = try analyze(sources, timed: false)
        #expect(untimed.typeCheckAttribution == nil)

        let timed = try analyze(sources, timed: true)
        let attribution = try #require(timed.typeCheckAttribution)
        #expect(attribution.value(.exprInferences) > 0)
        #expect(attribution.value(.callSites) > 0)
        #expect(attribution.value(.scopeLookupVisits) > 0)
        #expect(attribution.value(.symbolTableLookups) >= 0)
        #expect(attribution.value(.resolveCallAttempts) > 0)
        #expect(attribution.value(.candidatesEvaluated) >= attribution.value(.viableCandidates))
        #expect(attribution.value(.subtypeChecks) > 0)
        // The collector detaches when the type-check sub-phase ends so later
        // pipeline stages do not pollute the counters.
        let sema = try #require(timed.sema)
        #expect(sema.types.attribution == nil)
        #expect(sema.symbols.attribution == nil)
    }

    @Test
    func collectsUnderParallelBodyWorkers() throws {
        let ctx = try analyze(
            [
                "package p\nfun a(): Int = helperA(1)\nfun helperA(x: Int): Int = x",
                "package q\nfun b(): Int = helperB(2)\nfun helperB(x: Int): Int = x",
            ],
            frontendFlags: ["jobs=4", "sema-parallel"],
            timed: true
        )
        #expect(!ctx.diagnostics.hasError)
        let attribution = try #require(ctx.typeCheckAttribution)
        #expect(attribution.value(.exprInferences) > 0)
        #expect(attribution.value(.callSites) > 0)
    }

    @Test
    func measureScopesOnlyAccumulateAtOutermostLevel() throws {
        let attribution = TypeCheckAttribution()
        try attribution.measure(.resolveCall) {
            try attribution.measure(.resolveCall) {
                // Nested same-scope work is attributed to the outer invocation.
            }
            try attribution.measure(.constraintSolve) {}
        }
        #expect(attribution.nanos(.resolveCall) >= attribution.nanos(.constraintSolve))
        #expect(attribution.nanos(.resolveCall) > 0)
    }

    @Test
    func measureRethrowsAndRecords() {
        enum Failure: Error { case expected }
        let attribution = TypeCheckAttribution()
        #expect(throws: Failure.self) {
            try attribution.measure(.scopeLookup) {
                throw Failure.expected
            }
        }
        #expect(attribution.nanos(.scopeLookup) >= 0)
        // The scope was deactivated even though the body threw, so a fresh
        // measurement still inserts and times.
        attribution.measure(.scopeLookup) {}
        #expect(attribution.nanos(.scopeLookup) > 0)
    }

    @Test
    func nilAttributionRunsBodyWithoutCounters() throws {
        var ran = false
        let result = withAttributionTiming(.scopeLookup, attribution: nil) {
            ran = true
            return 7
        }
        #expect(ran)
        #expect(result == 7)
    }

    @Test
    func summaryReportsEveryBucket() {
        let attribution = TypeCheckAttribution()
        attribution.increment(.exprInferences)
        attribution.increment(.callSites, by: 2)
        attribution.increment(.candidatesEvaluated, by: 6)
        attribution.increment(.resolveCallAttempts, by: 2)
        let summary = attribution.summary()
        for line in [
            "inferExpr visits",
            "call sites checked",
            "scope lookup visits",
            "package-scope queries",
            "member-scope queries",
            "symbol-table fqName lookups",
            "compact-index drains",
            "resolveCall / probeCall attempts",
            "candidates evaluated",
            "viable candidates",
            "generic instantiations",
            "constraint solves",
            "isSubtype checks",
            "scopeLookup:",
            "deferredScopeCandidates:",
            "resolveCall:",
            "constraintSolve:",
        ] {
            #expect(summary.contains(line), "missing \(line)")
        }
        #expect(summary.contains("avg 3.0/attempt"))
    }
}

#if canImport(Dispatch)
import Dispatch
#endif
import Testing
@testable import CompilerTestSupport

// MARK: - TypeCheckSemaPhase large-stack regression
//
// Regression coverage for a SIGBUS (signal 10) crash in `TypeCheckSemaPhase`:
// expression type inference (`ExprTypeChecker`/`CallTypeChecker`) recurses
// with a large per-frame `TypeInferenceContext` threaded by value through
// every call, and Swift Testing executes tests as tasks on the Swift
// Concurrency cooperative pool, whose worker threads have only 512 KiB
// stacks (vs. 8 MiB on the main thread). A chain of flow-sensitive
// collection member calls with trailing lambdas (`.map { }.filter { }...`)
// recurses through `CallTypeChecker.tryInferMemberCallCollectionFlowSpecials`
// / `tryBuiltinFlowMemberCall` / `ExprTypeChecker.inferLambdaLiteralExpr` for
// every link in the chain, and in a debug build even a handful of chained
// calls was enough to exhaust the 512 KiB stack and crash the whole test
// process with `___chkstk_darwin` / EXC_BAD_ACCESS before any test could
// report pass/fail.
//
// The fix runs `TypeCheckSemaPhase`'s type-checking pass on a dedicated
// large-stack thread via `LargeStackExecutor`, mirroring the existing fix
// for the analogous issue in `BuildKIRPhase` (KIR lowering).
//
// The bundled stdlib itself hits the same recursion through its own flow /
// collection HOF bodies (`flow { source.collect { transform(v).collect {
// emit } } }` nests `tryBuiltinFlowMemberCall` -> `inferLambdaLiteralExpr`
// cycles): a one-line input compiled with bundled-source stdlib injection
// was enough to exhaust a 512 KiB thread and record "Thread stack size
// exceeded" in the host crash log (BUG-213).
@Suite
struct TypeCheckSemaPhaseLargeStackRegressionTests {

    @Test
    func testDeeplyChainedCollectionFlowCallsDoNotOverflowStack() throws {
        let source = """
            package repro

            fun deepChain(seq: Sequence<Int>): Sequence<Int> =
                seq
            \(chainedMapFilterCalls)

            fun main() {
                println(deepChain(sequenceOf(1, 2, 3)).toList())
            }

            """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)

            // Reaching this point at all (rather than crashing the process
            // with SIGBUS) is the regression signal.
            try runSema(ctx)

            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")
        }
    }

    /// 30 chained `.map { }.filter { }` links -- comfortably more than the
    /// handful of links that reproduced the original crash.
    private var chainedMapFilterCalls: String {
        Array(repeating: "        .map { it + 1 }.filter { it > 0 }", count: 30)
            .joined(separator: "\n")
    }

    @Test
    func testBundledStdlibSemaDoesNotOverflowThinCallerStack() throws {
        // BUG-213 repro: the stack-heavy work lives entirely inside the
        // bundled stdlib's own flow/collection bodies, so the user input is
        // a one-line file compiled with bundled-source stdlib injection
        // (`makeCompilationContext` defaults `allowDefaultStdlibLibrary:
        // false`, i.e. source injection rather than the .kklib artifact).
        try withTemporaryFile(contents: "fun noop() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)

            // `swiftpm-testing-helper` runs tests on Swift Concurrency
            // cooperative-pool threads with 512 KiB stacks. Invoke `runSema`
            // from an identically sized thread so the check does not depend
            // on which pool thread the harness happens to pick -- without
            // `TypeCheckSemaPhase`'s `LargeStackExecutor` hop this overflows
            // the caller's stack and kills the test process (SIGSEGV).
            try runOnThread(stackSize: 512 << 10) {
                try runSema(ctx)
            }

            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")
        }
    }

    /// Runs `body` synchronously on a dedicated `Thread` with `stackSize`
    /// bytes of stack, then rethrows its result. The semaphore join makes
    /// the hand-off back to the caller thread safe.
    private func runOnThread(stackSize: Int, _ body: @escaping () throws -> Void) throws {
        let box = ThinStackWorkBox(body)
        let done = DispatchSemaphore(value: 0)
        let thread = Thread {
            box.run()
            done.signal()
        }
        thread.stackSize = stackSize
        thread.start()
        done.wait()
        try box.result!.get()
    }

    /// Carries the closure and its `Result` across the thread boundary.
    /// `@unchecked Sendable` because the join back to the caller thread
    /// provides the synchronization that makes the hand-off safe.
    private final class ThinStackWorkBox: @unchecked Sendable {
        let body: () throws -> Void
        var result: Result<Void, any Error>?

        init(_ body: @escaping () throws -> Void) {
            self.body = body
        }

        func run() {
            result = Result(catching: body)
        }
    }
}

@Suite
struct TypeCheckHelpersCoverageTests {}

struct HelpersFixture {
    let interner: StringInterner
    let diagnostics: DiagnosticEngine
    let symbols: SymbolTable
    let types: TypeSystem
    let bindings: BindingTable
    let sema: SemaModule
    let astArena: ASTArena
    let ast: ASTModule
}

func makeHelpersFixture() -> HelpersFixture {
    let interner = StringInterner()
    let diagnostics = DiagnosticEngine()
    let symbols = SymbolTable()
    let types = TypeSystem()
    let bindings = BindingTable()
    let sema = SemaModule(
        symbols: symbols,
        types: types,
        bindings: bindings,
        diagnostics: diagnostics
    )

    let astArena = ASTArena()
    let ast = ASTModule(
        files: [
            ASTFile(
                fileID: FileID(rawValue: 0),
                packageFQName: [interner.intern("pkg")],
                imports: [],
                topLevelDecls: [],
                scriptBody: []
            ),
        ],
        arena: astArena,
        declarationCount: 0,
        tokenCount: 0
    )

    return HelpersFixture(
        interner: interner,
        diagnostics: diagnostics,
        symbols: symbols,
        types: types,
        bindings: bindings,
        sema: sema,
        astArena: astArena,
        ast: ast
    )
}
