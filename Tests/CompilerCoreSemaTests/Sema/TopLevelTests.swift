@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-2813: opt-in `reachability-sema` skips body analysis for top-level
/// functions that are not (lexically) reachable from `main`.
struct TopLevelFunctionReachabilityTests {
    private static let source = """
    fun used(x: Int): Int = helper(x) + 1
    fun helper(x: Int): Int = x
    operator fun Int.unaryPlus(): Int = this
    fun overloaded(x: Int): Int = x
    fun overloaded(x: String): Int = 0
    fun unused(x: Int): Int {
        val s: String = x
        return 0
    }
    fun main() {
        println(used(41) + overloaded(1))
    }
    """

    private func semaDiagnosticCodes(source: String = Self.source, flags: [String], emit: EmitMode = .executable) throws -> (codes: [String], skipped: Int) {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [fakePath], emit: emit, frontendFlags: flags, includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        try runSema(ctx)
        return (ctx.diagnostics.diagnostics.map(\.code), ctx.sema?.unreachableTopLevelFunctionDecls.count ?? -1)
    }

    @Test
    func deadCodeBodyIsNotCheckedWhenFlagEnabled() throws {
        let off = try semaDiagnosticCodes(flags: [])
        #expect(off.codes.contains("KSWIFTK-SEMA-0468"))
        #expect(off.skipped == 0)

        let on = try semaDiagnosticCodes(flags: ["reachability-sema"])
        #expect(!on.codes.contains("KSWIFTK-SEMA-0468"))
        // Only `unused` is skipped: `used`/`helper`/`overloaded` are reachable
        // by name and the `operator` function is a root.
        #expect(on.skipped == 1)
    }

    @Test
    func nonExecutableEmitKeepsAllBodies() throws {
        let result = try semaDiagnosticCodes(flags: ["reachability-sema"], emit: .library)
        #expect(result.codes.contains("KSWIFTK-SEMA-0468"))
        #expect(result.skipped == 0)
    }
    private func unreachableNames(source: String, fileExtension: String = "kt") throws -> (lean: Set<String>, legacy: Set<String>, leanCount: Int, legacyCount: Int) {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "." + fileExtension).path
        let ctx = makeCompilationContext(
            inputs: [path], emit: .executable, frontendFlags: ["reachability-sema"], includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        func names(of declIDs: Set<DeclID>) -> Set<String> {
            Set(declIDs.compactMap { declID in
                guard let decl = ast.arena.decl(declID),
                      case let .funDecl(function) = decl
                else { return nil }
                return ctx.interner.resolve(function.name)
            })
        }
        let lean = TopLevelFunctionReachability.unreachableFunctionDecls(
            ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner
        )
        let legacy = TopLevelFunctionReachability.legacyUnreachableFunctionDecls(
            ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner
        )
        return (names(of: lean), names(of: legacy), lean.count, legacy.count)
    }

    @Test
    func leanBridgeReturnsOmittedCandidatePositions() throws {
        let input: [UInt64] = [
            6, 1, 7, 0,
            0, 1, 1,
            1, 0,
            2, 0,
            3, 1, 4,
            4, 1, 3,
            5, 0,
            5, 0,
        ]
        let omitted = try #require(LeanParser.topLevelFunctionReachability(input, outputCapacity: 7))
        #expect(omitted == [2, 3, 4, 5, 6])
    }

    @Test
    func reachableAndIsolatedCyclesMatchLegacyAndDiagnostics() throws {
        let source = """
        fun cycleA(x: Int): Int = if (x <= 0) 0 else cycleB(x - 1)
        fun cycleB(x: Int): Int = cycleA(x)
        fun isolatedA(x: Int): Int {
            val s: String = x
            return isolatedB(x)
        }
        fun isolatedB(x: Int): Int = isolatedA(x)
        fun main() {
            println(cycleA(2))
        }
        """
        let result = try unreachableNames(source: source)
        #expect(result.lean == ["isolatedA", "isolatedB"])
        #expect(result.lean == result.legacy)

        let sema = try semaDiagnosticCodes(source: source, flags: ["reachability-sema"])
        #expect(!sema.codes.contains("KSWIFTK-SEMA-0468"))
        #expect(sema.skipped == 2)
    }

    @Test
    func sameNameDeclarationsShareTheSameDecision() throws {
        let unused = """
        fun overloaded(x: Int): Int = x
        fun overloaded(x: String): Int = 0
        fun main() {}
        """
        let unusedResult = try unreachableNames(source: unused)
        #expect(unusedResult.lean == ["overloaded"])
        #expect(unusedResult.legacy == ["overloaded"])
        #expect(unusedResult.leanCount == 2)
        #expect(unusedResult.legacyCount == 2)

        let used = """
        fun overloaded(x: Int): Int = x
        fun overloaded(x: String): Int = 0
        fun main() {
            println(overloaded(1))
        }
        """
        let usedResult = try unreachableNames(source: used)
        #expect(usedResult.lean.isEmpty)
        #expect(usedResult.legacy.isEmpty)
    }

    @Test
    func noMainInputKeepsAllCandidates() throws {
        let source = """
        fun unused(x: Int): Int {
            val s: String = x
            return 0
        }
        """
        let result = try unreachableNames(source: source)
        #expect(result.lean.isEmpty)
        #expect(result.legacy.isEmpty)

    }

    @Test
    func measuresLeanInputPreparationAgainstLazyScanning() throws {
        let functions = (0 ..< 300).map { index in
            "fun f\(index)(x: Int): Int = x"
        }.joined(separator: "\n")
        let source = functions + """

        fun main() {
            println(f0(1))
        }
        """
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], emit: .executable, frontendFlags: ["reachability-sema"], includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)

        func milliseconds(_ body: () -> Void) -> Double {
            let start = Date().timeIntervalSince1970
            body()
            return (Date().timeIntervalSince1970 - start) * 1000
        }

        var leanResult = Set<DeclID>()
        var legacyResult = Set<DeclID>()
        var leanMilliseconds = Double.infinity
        var legacyMilliseconds = Double.infinity
        for _ in 0 ..< 5 {
            leanMilliseconds = min(leanMilliseconds, milliseconds {
                leanResult = TopLevelFunctionReachability.unreachableFunctionDecls(
                    ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner
                )
            })
            legacyMilliseconds = min(legacyMilliseconds, milliseconds {
                legacyResult = TopLevelFunctionReachability.legacyUnreachableFunctionDecls(
                    ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner
                )
            })
        }
        #expect(leanResult == legacyResult)
        #expect(leanResult.count == 299)
        let leanText = String(format: "%.3f", leanMilliseconds)
        let legacyText = String(format: "%.3f", legacyMilliseconds)
        print(
            "reachability measurement: lean input preparation+decision \(leanText) ms, "
                + "legacy lazy scan \(legacyText) ms (300 candidates)"
        )
    }

    @Test
    func scriptInputKeepsAllCandidates() throws {
        let source = """
        fun unused(x: Int): Int = x
        println("script")
        """
        let result = try unreachableNames(source: source, fileExtension: "kts")
        #expect(result.lean.isEmpty)
        #expect(result.legacy.isEmpty)
    }

}

@Suite
struct TopLevelInferredRangeContainsTests {
    @Test(arguments: [false, true])
    func inferredTopLevelRangesResolveContainsAlongsideControls(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let libraryPath = useArtifact ? CompilerOptions.defaultStdlibLibraryPath : nil
        let source = """
        val inferredCharRange = '1'..'3'
        val inferredIntRange = 1..3

        fun topLevelContains(): Boolean =
            inferredCharRange.contains('2') && inferredIntRange.contains(2)

        fun topLevelMembership(): Boolean =
            '2' in inferredCharRange && 2 in inferredIntRange

        fun explicitTypeControls(): Boolean {
            val explicitCharRange: CharRange = CharRange('1', '3')
            val explicitIntRange: IntRange = IntRange(1, 3)
            return explicitCharRange.contains('2') && explicitIntRange.contains(2)
        }

        fun literalControls(): Boolean =
            ('1'..'3').contains('2') && (1..3).contains(2)

        fun localInferenceControls(): Boolean {
            val localCharRange = '1'..'3'
            val localIntRange = 1..3
            return localCharRange.contains('2') && localIntRange.contains(2)
        }
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: !useArtifact,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            let userErrors = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard diagnostic.severity == .error,
                      let range = diagnostic.primaryRange
                else { return false }
                return ctx.sourceManager.origin(of: range.start.file) == .user
            }
            #expect(userErrors.isEmpty, "Unexpected user source diagnostics: \(userErrors)")

            let expectedTopLevelCallOffsets = Set([
                "inferredCharRange.contains('2')",
                "inferredIntRange.contains(2)"
            ].compactMap { call -> Int? in
                guard let match = source.range(of: call) else { return nil }
                return source[..<match.lowerBound].utf8.count
            })
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            var resolvedTopLevelCalls: Set<Int> = []
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard let range = ast.arena.exprRange(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      let binding = sema.bindings.callBinding(for: id),
                      let symbol = sema.symbols.symbol(binding.chosenCallee),
                      ctx.interner.resolve(symbol.name) == "contains"
                else { continue }
                if expectedTopLevelCallOffsets.contains(range.start.offset) {
                    resolvedTopLevelCalls.insert(range.start.offset)
                }
            }
            #expect(
                resolvedTopLevelCalls == expectedTopLevelCallOffsets,
                "Top-level inferred contains calls should bind: \(resolvedTopLevelCalls)"
            )
        }
    }

    @Test(arguments: [false, true])
    func inferredTopLevelCharRangeStillRejectsAnIntArgument(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let libraryPath = useArtifact ? CompilerOptions.defaultStdlibLibraryPath : nil
        let source = """
        val inferredCharRange = '1'..'3'
        fun wrongArgument(): Boolean = inferredCharRange.contains(2)
        """

        let ctx = try semaContext(
            from: source,
            expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)],
            includeStdlib: !useArtifact,
            stdlibLibraryPath: libraryPath,
            allowDefaultStdlibLibrary: false
        )
        let userErrors = ctx.diagnostics.diagnostics.filter { diagnostic in
            guard diagnostic.severity == .error,
                  let range = diagnostic.primaryRange
            else { return false }
            return ctx.sourceManager.origin(of: range.start.file) == .user
        }
        #expect(
            userErrors.contains { $0.code == "KSWIFTK-SEMA-0473" },
            "A CharRange must reject an Int contains argument: \(userErrors)"
        )
    }
}

/// KUU-3007: Kotlin function declarations need `::` before they can be used as values.
@Suite
struct TopLevelFunctionInvocationSyntaxTests {

    private func compileAndCollectDiagnostics(_ source: String) throws -> DiagnosticEngine {
        var result: DiagnosticEngine?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path])
            try runSema(ctx)
            result = ctx.diagnostics
        }
        return try requireTestValue(result, "Expected diagnostics after Sema")
    }

    @Test
    func bareTopLevelAndLocalFunctionsAreRejectedAsValues() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun f() = 1
        val g = f

        fun main() {
            val p = println
            listOf(1).forEach(println)
            println(assert)
            fun localFunction() = 2
            val localValue = localFunction
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        let invocationErrors = errors.filter { $0.code == "KSWIFTK-SEMA-0309" }
        #expect(invocationErrors.count == 5, "Expected one invocation-required diagnostic per bare function, got: \(errors)")
    }

    @Test
    func callableReferencesAndDirectInvocationsRemainValid() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun f() = 1

        fun main() {
            val g = ::f
            println(g())
            println(f())
            fun localFunction() = 2
            val local = ::localFunction
            println(local())
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected errors for explicit invocations and callable references: \(errors)")
    }

    @Test
    func localExtensionFunctionShadowsTopLevelExtensionWithoutBareValueError() throws {
        let diagnostics = try compileAndCollectDiagnostics("""
        fun Int.twice(): Int = this * 100

        fun main() {
            fun Int.twice(): Int = this * 2
            println(3.twice())
        }
        """)

        let errors = diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "A local extension call must shadow the top-level one, got: \(errors)")
    }
}

@Suite
struct TopLevelPropertySmartCastMemberCallTests {
    @Test
    func immutableTopLevelPropertyNarrowsAndMaterializesForMemberCalls() throws {
        let source = """
        fun initial(): Any = 'A'
        val G: Any = initial()
        val Char.code: Int get() = 65
        fun Char.toInt(): Int = 65
        fun probe(): Int {
            if (G is Char) return G.code + G.toInt()
            return 0
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let global = try #require(ctx.symbol("G"))
        let globalLoads = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .loadGlobal(result, symbol) = instruction, symbol == global else { return nil }
            return result
        })
        #expect(!globalLoads.isEmpty, "Expected probe to read the G global")
        #expect(body.contains { instruction in
            guard case let .copy(from, to) = instruction, globalLoads.contains(from) else { return false }
            return module.arena.exprType(from) == sema.types.anyType
                && module.arena.exprType(to) == sema.types.charType
        })
    }

    @Test
    func mutableTopLevelPropertyRemainsUnstable() throws {
        let source = """
        var G: Any = 'A'
        val Char.code: Int get() = 65
        fun probe(): Int {
            if (G is Char) return G.code
            return 0
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "A mutable top-level property must not be smartcast: \(ctx.diagnostics.diagnostics)")
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
            "Expected unresolved-member diagnostic for the unstable property, got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }
}
