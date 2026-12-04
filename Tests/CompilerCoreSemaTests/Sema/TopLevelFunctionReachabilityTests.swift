@testable import CompilerCore
import Foundation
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
