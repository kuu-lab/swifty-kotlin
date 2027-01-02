@testable import CompilerCore
import JVMFrontend
import CompilerBackend
import Foundation
@testable import CompilerTestSupport
import Testing

@Suite
struct ToCollectionDestinationOwnershipTests {
    @Test(arguments: [
        "fun bad(xs: List<Int>): Any = xs.toCollection(\"x\")",
        "fun bad(xs: Sequence<Int>): Any = xs.toCollection(\"x\")",
        "fun bad(xs: Sequence<Int>, dst: MutableCollection<Int>): Any = xs.toCollection(wrong = dst)",
        "fun bad(xs: Sequence<Int>, dst: MutableCollection<String>): Any = xs.toCollection(dst)",
        "fun bad(xs: List<Int>, dst: MutableCollection<out Int>): Any = xs.toCollection(dst)",
        "fun bad(xs: Sequence<Int>, dst: MutableCollection<*>): Any = xs.toCollection(dst)",
        "fun bad(xs: List<Int>, dst: MutableCollection<Int>?): Any? = xs.toCollection(dst)",
        "fun bad(xs: List<Int>, dst: Collection<Int>): Any = xs.toCollection(dst)",
        "fun bad(xs: Sequence<Int>, dst: MutableList<out Int>): Any = xs.toCollection(dst)",
        "fun bad(xs: List<Int>, dst: MutableList<*>): Any = xs.toCollection(dst)",
        "fun bad(xs: List<Int?>, dst: MutableList<in Int>): Any = xs.toCollection(dst)",
        "fun bad(xs: Sequence<Nothing?>, dst: MutableList<*>): Any = xs.toCollection(dst)",
        "fun bad(xs: List<Int>, destinations: Array<MutableCollection<Int>>): Any = xs.toCollection(*destinations)",
        "fun bad(xs: Sequence<Int>?): Any? = xs?.toCollection(\"x\")",
    ])
    func incompatibleBareDestinationsRequireOrdinaryDiagnostics(source: String) throws {
        let ctx = makeContextFromSource(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "\(source): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contravariantAndNestedDestinationsKeepTheirActualType() throws {
        let ctx = try kirContext(from: """
            fun wide(xs: List<Int>, dst: MutableCollection<Number>): MutableCollection<Number> = xs.toCollection(dst)
            fun projected(xs: Sequence<Int>, dst: MutableCollection<in Int>): MutableCollection<in Int> = xs.toCollection(destination = dst)
            fun inherited(xs: List<Int>, dst: MutableList<Number>): MutableList<Number> = xs.toCollection(dst)
            fun inheritedIn(xs: Sequence<Int>, dst: MutableList<in Int>): MutableList<in Int> = xs.toCollection(dst)
            fun nullableIn(xs: List<Int?>, dst: MutableList<in Int?>): MutableList<in Int?> = xs.toCollection(dst)
            fun bottom(xs: List<Nothing>, dst: MutableCollection<*>): MutableCollection<*> = xs.toCollection(dst)
            fun bottomInherited(xs: Sequence<Nothing>, dst: MutableList<out Int>): MutableList<out Int> = xs.toCollection(dst)
            fun safe(xs: Sequence<Int>?, dst: MutableCollection<Int>): MutableCollection<Int>? = xs?.toCollection(dst)
            fun <T> destination(): MutableCollection<T> = destination<T>()
            fun nested(xs: List<Int>): MutableCollection<Int> = xs.toCollection(destination())
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("toCollection")
        var matched = 0
        for index in ast.arena.exprs.indices {
            let args: [CallArgument]
            let safe: Bool
            switch ast.arena.exprs[index] {
            case let .memberCall(_, member, _, values, _) where member == name:
                args = values; safe = false
            case let .safeMemberCall(_, member, _, values, _) where member == name:
                args = values; safe = true
            default: continue
            }
            let arg = try #require(args.first)
            let destination = try #require(sema.bindings.exprType(for: arg.expr))
            let result = try #require(sema.bindings.exprType(for: ExprID(rawValue: Int32(index))))
            #expect(result == (safe ? sema.types.makeNullable(destination) : destination))
            matched += 1
        }
        #expect(matched == 9)
        try LoweringPhase().run(ctx)
        let kir = try #require(ctx.kir)
        for (name, link) in [("wide", "__kk_collection_toCollection"), ("projected", "kk_sequence_toCollection")] {
            let body = try findKIRFunctionBody(named: name, in: kir, interner: ctx.interner)
            #expect(body.contains {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == link && args.count == 2
            })
        }
    }

    @Test
    func ordinarySourceAndFreshProjectAlternateDestinationsRemainSelected() throws {
        let declarations = """
            package sample
            fun List<Int>.toCollection(other: String): String = other
            fun Sequence<Int>.toCollection(other: String): String = other
            fun List<Int>.toCollection(callback: (Int) -> String): String = callback(1)
            """
        let calls = """
            fun one(xs: List<Int>): String = xs.toCollection(other = "x")
            fun two(xs: Sequence<Int>): String = xs.toCollection(other = "y")
            fun safe(xs: List<Int>?): String? = xs?.toCollection(other = "z")
            fun callback(xs: List<Int>): String = xs.toCollection(callback = { it.toString() })
            """
        func check(_ ctx: CompilationContext) throws {
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let name = ctx.interner.intern("toCollection")
            let selected = ast.arena.exprs.indices.compactMap { index -> SymbolID? in
                switch ast.arena.exprs[index] {
                case let .memberCall(_, member, _, _, _), let .safeMemberCall(_, member, _, _, _):
                    guard member == name else { return nil }
                    return sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                default: return nil
                }
            }
            #expect(selected.count == 4)
            #expect(Set(selected).count == 3)
            for symbol in selected {
                #expect(sema.symbols.symbol(symbol)?.fqName == ["sample", "toCollection"].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(symbol))
            }
        }
        try check(kirContext(from: declarations + "\n" + calls, includeStdlib: false))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let library = directory.appendingPathComponent("ToCollectionProject.kklib")
        try withTemporaryFile(contents: declarations) { input in
            let options = CompilerOptions(
                moduleName: "ToCollectionProject", inputs: [input], outputPath: library.path,
                emit: .library, target: TargetTriple.hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            let result = CompilerDriver(backendPhases: makeBackendPhases).runForTesting(options: options)
            try #require(result.exitCode == 0, "\(result.diagnostics)")
        }
        try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("metadata.bin").path))
        try withTemporaryFile(contents: """
            package client
            import sample.toCollection
            """ + "\n" + calls) { input in
            let ctx = makeCompilationContext(inputs: [input], searchPaths: [directory.path],
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            try check(ctx)
        }
    }
}
