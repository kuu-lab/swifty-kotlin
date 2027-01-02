@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionMinusDeclarationOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: List<Int>): Any = xs.minus(1)",
        "fun bad(xs: List<Pair<Int, String>>, p: Pair<Int, String>): Any = xs.minus(p)",
        "fun bad(xs: MutableList<Int>): Any = xs.minus(element = 1)",
        "fun bad(xs: List<Int>?): Any? = xs?.minus(1)",
        "fun bad(xs: List<Int>): Any = xs.minus(wrong = 1)",
        """
        package kotlin.collections
        class Set<T>
        fun bad(xs: Set<Int>): Any = xs.minus(1)
        """,
    ])
    func absentCollectionMinusDeclarationCannotFabricateAResult(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("minus")
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            switch ast.arena.exprs[index] {
            case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                return member == name ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
        try #require(calls.count == 1)
        for id in calls {
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(sema.bindings.callableTarget(for: id) == nil)
        }
    }

    @Test
    func sequenceCatalogAndPrimitiveOperatorsKeepRealRoutes() throws {
        let ctx = try kirContext(from: """
            fun sequence(xs: Sequence<Int>): Sequence<Int> = xs.minus(1)
            fun safe(xs: Sequence<Int>?): Sequence<Int>? = xs?.minus(1)
            fun primitive(x: Int): Int = x.minus(1)
            fun addition(x: Int): Int = x.plus(1)
            """, includeStdlib: false)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for (name, link) in [("sequence", "kk_sequence_minus"), ("safe", "kk_sequence_minus"),
                             ("primitive", "kk_op_sub"), ("addition", "kk_op_add")] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == link
            }, "\(name): \(link)")
        }
    }

    @Test
    func ordinarySourceAndFreshProjectOperatorsKeepSelectedDeclarations() throws {
        // Actual user source in a bare context: the Set and Map types
        // here are deliberately user declarations, not a bundled stdlib.
        let declarations = """
            package kotlin.collections
            class Set<T> { operator fun minus(value: T): Set<T> = this }
            class Map<K, V> {
                operator fun plus(pair: Pair<K, V>): Map<K, V> = this
                operator fun minus(key: K): Map<K, V> = this
            }
            operator fun List<Int>.minus(other: String): String = other
            fun List<Int>.minus(element: Int): List<Int> = this
            """
        let calls = """
            fun set(xs: Set<Int>): Set<Int> = xs.minus(value = 1)
            fun map(xs: Map<Int, String>, p: Pair<Int, String>): Map<Int, String> = xs.plus(p).minus(1)
            fun list(xs: List<Int>): List<Int> = xs.minus(element = 1)
            fun lexical(xs: List<Int>?): String? = xs?.minus(other = "ok")
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let names = Set(["minus", "plus"].map(ctx.interner.intern))
            let chosen = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    guard names.contains(name) else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(chosen.count == 5)
            #expect(Set(chosen).count == 5)
            for symbol in chosen {
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("CollectionMinusProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "CollectionMinusProject", inputs: [input], outputPath: library.path,
                emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import kotlin.collections.Set
            import kotlin.collections.Map
            import kotlin.collections.minus
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
