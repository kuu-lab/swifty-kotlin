@testable import CompilerCore
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceShuffledArgumentOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(42)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(wrong = 42)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled { 1 }",
        "fun cb(): Int = 1; fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(::cb)",
        "fun bad(xs: Sequence<Int>, values: Array<Int>): Sequence<Int> = xs.shuffled(*values)",
        "fun bad(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(null)",
        """
        package kotlin.random
        abstract class Random
        fun bad(xs: Sequence<Int>, value: Random): Sequence<Int> = xs.shuffled(wrong = value)
        """,
    ])
    func incompatibleBootstrapRandomArgumentsRequireDeclarations(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func zeroArgumentRouteAndBottomRemainValid() throws {
        let ctx = try kirContext(from: """
            fun zero(xs: Sequence<Int>): Sequence<Int> = xs.shuffled()
            fun bottom(): Nothing = bottom()
            fun fail(xs: Sequence<Int>): Sequence<Int> = xs.shuffled(bottom())
            """, includeStdlib: false)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "zero", in: kir, interner: ctx.interner)
        #expect(body.contains {
            guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_sequence_shuffled" && args.count == 1
        })
    }

    @Test
    func actualNominalRandomTypeRetainsArgumentApplicability() throws {
        // A real user-defined nominal declaration in a bare context, not
        // a claim that the runtime can execute this substitute Random.
        let ctx = try semaContext(from: """
            package kotlin.random
            abstract class Random
            abstract class Derived : Random()
            fun good(xs: Sequence<Int>, value: Random): Sequence<Int> = xs.shuffled(random = value)
            fun derived(xs: Sequence<Int>, value: Derived): Sequence<Int> = xs.shuffled(value)
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceAndFreshProjectAlternateOverloadsRemainOrdinary() throws {
        let declarations = """
            package sample
            fun Sequence<Int>.shuffled(other: (Int) -> String): String = other(1)
            fun Sequence<Int>.shuffled(marker: Int): String = marker.toString()
            """
        let calls = """
            fun scalar(xs: Sequence<Int>): String = xs.shuffled(marker = 7)
            fun callback(xs: Sequence<Int>): String = xs.shuffled(other = { it.toString() })
            fun typed(xs: Sequence<Int>, f: (Int) -> String): String = xs.shuffled(other = f)
            fun safe(xs: Sequence<Int>?): String? = xs?.shuffled(marker = 7)
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let name = ctx.interner.intern("shuffled")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                    guard member == name else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(Set(selected).count == 2)
            for symbol in selected {
                #expect(sema.symbols.symbol(symbol)?.fqName == ["sample", "shuffled"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ShuffledProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "ShuffledProject", inputs: [input], outputPath: library.path,
                emit: .library, target: defaultTargetTriple(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import sample.shuffled
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
