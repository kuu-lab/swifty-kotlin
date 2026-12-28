#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension SemaIndependentBodyTests {
    private func analyzeFixtureBodies(_ sources: [String], jobs: Int) throws -> CompilationContext {
        let paths = sources.indices.map { "/virtual/sema-independent-lean/input\($0).kt" }
        let ctx = makeCompilationContext(
            inputs: paths,
            frontendFlags: ["jobs=1"],
            includeStdlib: false
        )
        for (path, source) in zip(paths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }
        try runFrontend(ctx)
        var options = ctx.options
        options.frontendFlags = ["jobs=\(jobs)", "sema-parallel"]
        let semaContext = CompilationContext(
            options: options, sourceManager: ctx.sourceManager,
            diagnostics: ctx.diagnostics, interner: ctx.interner
        )
        semaContext.tokens = ctx.tokens
        semaContext.tokensByFile = ctx.tokensByFile
        semaContext.storeSyntaxTrees(ctx.syntaxTrees)
        semaContext.ast = ctx.ast
        try SemaPhase().run(semaContext)
        return semaContext
    }

    private func fixtureBindingRecords(_ ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        return sema.bindings.exprTypes.compactMap { expr, type in
            guard let range = ast.arena.exprRange(expr) else { return nil }
            let symbol = sema.bindings.identifierSymbols[expr]?.rawValue ?? -1
            let callee = sema.bindings.callBindings[expr]?.chosenCallee.rawValue ?? -1
            let sourceExpected = sema.bindings.sourceDeclaredExpectedTypeExprIDs.contains(expr)
            return "\(range.start.file.rawValue):\(range.start.offset):\(range.end.offset):\(type.rawValue):\(symbol):\(callee):\(sourceExpected)"
        }.sorted()
    }

    @Test(arguments: [2, 4])
    func scalarExpressionFormsPreserveSequentialTypesAndDiagnostics(jobs: Int) throws {
        let sources = [
            """
            fun forms(x: Int): Int {
                val one: Int = 1
                var acc = x + one
                if (x > 0) { acc = acc * 2 }
                return -acc
            }
            """,
            """
            fun booleans(x: Boolean): Boolean = x && true || false
            fun text(x: String): String {
                val copy: String = x
                return copy
            }
            """,
        ]
        let serial = try analyzeFixtureBodies(sources, jobs: 1)
        #expect(!serial.diagnostics.hasError, "\(serial.diagnostics.diagnostics)")
        #expect(serial.sema?.independentBodyCount == 0)
        #expect(serial.sema?.bindings.sourceDeclaredExpectedTypeExprIDs.isEmpty == false)
        let parallel = try analyzeFixtureBodies(sources, jobs: jobs)
        #expect(!parallel.diagnostics.hasError, "\(parallel.diagnostics.diagnostics)")
        #expect(parallel.sema?.independentBodyCount == 3)
        #expect(parallel.diagnostics.diagnostics == serial.diagnostics.diagnostics)
        #expect(try fixtureBindingRecords(parallel) == fixtureBindingRecords(serial))
    }

    @Test(arguments: [2, 4])
    func branchingScalarGraphPreservesSerialBindingOrder(jobs: Int) throws {
        let sources = [
            """
            fun branch(x: Int, y: Int): Int {
                var total = x + y
                if (x > y) {
                    total = -total
                } else {
                    total = total + 1
                }
                return total * 2
            }
            """,
            """
            fun choose(x: Int, y: Int): Int = if (x > y) x - y else y - x
            """,
        ]
        let serial = try analyzeFixtureBodies(sources, jobs: 1)
        let parallel = try analyzeFixtureBodies(sources, jobs: jobs)
        #expect(!serial.diagnostics.hasError, "\(serial.diagnostics.diagnostics)")
        #expect(!parallel.diagnostics.hasError, "\(parallel.diagnostics.diagnostics)")
        #expect(serial.sema?.independentBodyCount == 0)
        #expect(parallel.sema?.independentBodyCount == 2)
        #expect(parallel.diagnostics.diagnostics == serial.diagnostics.diagnostics)
        #expect(try fixtureBindingRecords(parallel) == fixtureBindingRecords(serial))
    }

    @Test(arguments: [2, 4])
    func fallbackDeclarationsPreserveSequentialTypesAndDiagnostics(jobs: Int) throws {
        let sources = [
            """
            val seed = 40
            fun externalReference(): Int = seed
            fun good(x: Int): Int = x + 1
            fun inferred(x: Int) = x + 1
            """,
            """
            fun helper(x: Int) = x + 1
            fun call(x: Int): Int = helper(x)
            fun whenExpr(x: Int): Int = when (x) {
                1 -> 1
                else -> 0
            }
            fun lambdaCapture(x: Int): Int { val f = { x }; return f() }
            fun uninitialized(x: Int): Int {
                val y: Int
                y = x
                return y
            }
            fun <T> generic(x: Int): Int = x
            fun defaulted(x: Int = 1): Int = x
            fun variadic(vararg values: Int): Int = 0
            inline fun inlined(x: Int): Int = x + 1
            suspend fun suspended(x: Int): Int = x + 1
            annotation class Marker
            @Marker fun annotated(x: Int): Int = x + 1
            fun Int.receiver(x: Int): Int = x
            fun otherGood(x: Int): Int = x * 2
            """,
        ]
        let serial = try analyzeFixtureBodies(sources, jobs: 1)
        let parallel = try analyzeFixtureBodies(sources, jobs: jobs)
        #expect(parallel.sema?.independentBodyCount == 2)
        #expect(parallel.diagnostics.diagnostics == serial.diagnostics.diagnostics)
        #expect(try fixtureBindingRecords(parallel) == fixtureBindingRecords(serial))
    }
}
#endif
