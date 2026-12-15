#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct SemaIndependentBodyLeanMigrationTests {
    private func analyze(_ sources: [String], jobs: Int) throws -> CompilationContext {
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

    private func bindings(_ ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        return sema.bindings.exprTypes.compactMap { expr, type in
            guard let range = ast.arena.exprRange(expr) else { return nil }
            let symbol = sema.bindings.identifierSymbols[expr]?.rawValue ?? -1
            let callee = sema.bindings.callBindings[expr]?.chosenCallee.rawValue ?? -1
            return "\(range.start.file.rawValue):\(range.start.offset):\(range.end.offset):\(type.rawValue):\(symbol):\(callee)"
        }.sorted()
    }

    private func node(
        form: UInt64,
        id: UInt64,
        name: UInt64 = 0,
        binaryOp: UInt64 = 0,
        localFlags: UInt64 = 0,
        returnFlags: UInt64 = 0,
        children: [UInt64] = []
    ) -> [UInt64] {
        [form, id, name, binaryOp, localFlags, returnFlags, UInt64(children.count)] + children
    }

    private func bridgeWords(
        bodyKind: UInt64 = 2,
        functionMask: UInt64 = 77,
        signatureMask: UInt64 = 31,
        roots: [UInt64] = [0, 4],
        nodes: [[UInt64]]
    ) -> [UInt64] {
        var words: [UInt64] = [
            2,
            functionMask,
            signatureMask,
            bodyKind,
            1,
            1,
            1, 10,
            1, 1,
            1, 0,
            1, 0,
            UInt64(roots.count),
        ]
        words.append(contentsOf: roots)
        words.append(UInt64(nodes.count))
        for node in nodes {
            words.append(contentsOf: node)
        }
        return words
    }

    private func supportedNodeRecords(binaryOp: UInt64 = 0, localFlags: UInt64 = 4, referenceName: UInt64 = 20) -> [[UInt64]] {
        [
            node(form: 10, id: 100, name: 20, localFlags: localFlags, children: [1]),
            node(form: 9, id: 101, name: 10),
            node(form: 15, id: 102, binaryOp: binaryOp, children: [3, 5]),
            node(form: 0, id: 103),
            node(form: 12, id: 104, returnFlags: 2, children: [2]),
            node(form: 9, id: 105, name: referenceName),
        ]
    }

    private func scan(_ words: [UInt64]) -> IndependentScalarExpressionsResult? {
        LeanParser.runScan(IndependentScalarExpressionsInput(words: words))
    }

    @Test
    func generatedScanTraversesGraphSelectsClosedScalarBodyAndReturnsNodeIDs() throws {
        var nodes = supportedNodeRecords()
        nodes.append(node(form: 17, id: 199))
        let result = try #require(scan(bridgeWords(nodes: nodes)))
        #expect(result.valid == 1)
        #expect(result.eligible == 1)
        #expect(result.expressions == [100, 101, 102, 103, 104, 105])
    }

    @Test(arguments: [
        UInt64(14),
        UInt64(15),
    ])
    func generatedScanEnforcesBinaryOperatorBoundary(op: UInt64) throws {
        let result = try #require(scan(bridgeWords(nodes: supportedNodeRecords(binaryOp: op))))
        #expect(result.valid == 1)
        #expect(result.eligible == (op < 15 ? 1 : 0))
        #expect(result.expressions.isEmpty == (op >= 15))
    }

    @Test
    func generatedScanRejectsOpenReferencesAndInvalidExpressionForms() throws {
        for nodes in [
            supportedNodeRecords(referenceName: 99),
            supportedNodeRecords(localFlags: 0),
        ] {
            let result = try #require(scan(bridgeWords(nodes: nodes)))
            #expect(result.valid == 1)
            #expect(result.eligible == 0)
            #expect(result.expressions.isEmpty)
        }

        let unsupported = try #require(scan(bridgeWords(
            roots: [0],
            nodes: [node(form: 17, id: 100)]
        )))
        #expect(unsupported.valid == 1)
        #expect(unsupported.eligible == 0)
        #expect(unsupported.expressions.isEmpty)
    }

    @Test
    func generatedScanRejectsUnitBodiesAndMalformedWords() throws {
        let unit = try #require(scan(bridgeWords(bodyKind: 0, roots: [], nodes: [])))
        #expect(unit.valid == 1)
        #expect(unit.eligible == 0)

        let malformedInputs: [[UInt64]] = [[], [0], Array(bridgeWords(nodes: supportedNodeRecords()).dropLast())]
        for malformed in malformedInputs {
            let result = try #require(scan(malformed))
            #expect(result.valid == 0)
            #expect(result.eligible == 0)
            #expect(result.expressions.isEmpty)
        }
    }

    @Test(arguments: [2, 4])
    func scalarExpressionFormsPreserveSequentialTypesAndDiagnostics(jobs: Int) throws {
        let sources = [
            """
            fun forms(x: Int): Int {
                val one = 1
                var acc = x + one
                if (x > 0) { acc = acc * 2 }
                return -acc
            }
            """,
            """
            fun booleans(x: Boolean): Boolean = x && true || false
            fun text(x: String): String {
                val copy = x
                return copy
            }
            """,
        ]
        let serial = try analyze(sources, jobs: 1)
        #expect(!serial.diagnostics.hasError, "\(serial.diagnostics.diagnostics)")
        #expect(serial.sema?.independentBodyCount == 0)
        let parallel = try analyze(sources, jobs: jobs)
        #expect(!parallel.diagnostics.hasError, "\(parallel.diagnostics.diagnostics)")
        #expect(parallel.sema?.independentBodyCount == 3)
        #expect(parallel.diagnostics.diagnostics == serial.diagnostics.diagnostics)
        #expect(try bindings(parallel) == bindings(serial))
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
        let serial = try analyze(sources, jobs: 1)
        let parallel = try analyze(sources, jobs: jobs)
        #expect(parallel.sema?.independentBodyCount == 2)
        #expect(parallel.diagnostics.diagnostics == serial.diagnostics.diagnostics)
        #expect(try bindings(parallel) == bindings(serial))
    }
}
#endif
