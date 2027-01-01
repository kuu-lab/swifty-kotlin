@testable import CompilerCore
import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeFoldExplicitDeclarationTests {
    @Test(arguments: [
        "fun bad():Any=(1L..3L).fold<String,Int,Boolean>(0){a,b->a}",
        "fun bad():Any=(1L..3L).fold<String,String>(\"x\"){a,b->a}",
        "fun bad():Any=('a'..'c').foldIndexed<Int,Int,Int>(0){i,a,b->a}",
        "fun bad(op:(String,Long)->String):String=(1L..3L).fold<String>(\"x\",op)",
        "fun bad(op:(String,Long)->String):String=(1L..3L).fold<String,Int,Boolean>(\"x\",op)",
    ])
    func bareBridgeCannotInventAnExplicitGenericDeclaration(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let ids = foldCalls(ctx)
        let id = try #require(ids.first)
        #expect(ids.count == 1)
        #expect(sema.bindings.callBinding(for: id) == nil)
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
        let range = try #require(ast.arena.exprRange(id))
        #expect(ctx.errorDiagnostics.contains {
            $0.primaryRange?.contains(range) == true
        }, "\(ctx.errorDiagnostics)")
    }

    @Test
    func ordinaryGenericIterableOwnsExplicitArgumentsAndAliasedCalls() throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let providers = [
            """
            package owner
            fun <T,R> Iterable<T>.genericFold(initial:R, operation:(R,T)->R):R = initial
            fun <T,R> Iterable<T>.genericIndexed(initial:R, operation:(Int,R,T)->R):R = initial
            """,
            """
            package kotlin.ranges
            abstract class LongRange : Iterable<Long>
            abstract class CharRange : Iterable<Char>
            """,
        ]
        let paths = ["/virtual/fold-generic.kt", "/virtual/fold-carriers.kt"]
        var libraries: [String] = []
        for (index, source) in providers.enumerated() {
            let library = directory.appendingPathComponent("FoldProvider\(index).kklib")
            let producer = makeCompilationContext(
                inputs: [paths[index]], moduleName: "FoldProvider\(index)", emit: .library,
                outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            _ = producer.sourceManager.addFile(path: paths[index], contents: Data(source.utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
            try #require(FileManager.default.fileExists(atPath: library.appendingPathComponent("manifest.json").path))
            libraries.append(library.path)
        }
        let imports = """
        import owner.genericFold as fold
        import owner.genericIndexed as foldIndexed
        import kotlin.ranges.LongRange
        """
        let valid = """
        fun a():String=(1L..3L).fold<Long,String>("x") { a,b -> a }
        fun b():String=('a'..'c').foldIndexed<Char,String>("x") { i,a,b -> a }
        fun c(r:LongRange):String=r.fold<Long,String>(operation={a,b->a},initial="x")
        fun d(r:LongRange?):String?=r?.fold<Long,String>("x"){a,b->a}
        """
        let invalid = """
        fun a():Any=(1L..3L).fold<Long,String,Boolean>("x") { a,b -> a }
        fun b():Any=('a'..'c').foldIndexed<Char,String,Boolean>("x") { i,a,b -> a }
        fun c(r:LongRange):Any=r.fold<String,String>("x") { a,b -> a }
        """
        let path = "/virtual/fold-explicit-client.kt"
        for search in [[], libraries, Array(libraries.reversed())] {
            for (source, bad) in [(valid, false), (invalid, true)] {
                let ctx = makeCompilationContext(
                    inputs: search.isEmpty ? paths + [path] : [path],
                    searchPaths: search, includeStdlib: false, allowDefaultStdlibLibrary: false
                )
                if search.isEmpty {
                    for (providerPath, body) in zip(paths, providers) {
                        _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(body.utf8))
                    }
                }
                _ = ctx.sourceManager.addFile(path: path, contents: Data((imports + "\n" + source).utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                let ids = foldCalls(ctx)
                #expect(ids.count == (bad ? 3 : 4))
                if bad {
                    #expect(ctx.errorDiagnostics.map(\.code) == [
                        "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0002", "KSWIFTK-TYPE-0001"
                    ])
                    for id in ids {
                        #expect(sema.bindings.callBinding(for: id) == nil)
                        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
                    }
                } else {
                    #expect(ctx.errorDiagnostics.isEmpty)
                    for (index, id) in ids.enumerated() {
                        let binding = try #require(sema.bindings.callBinding(for: id))
                        let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                        #expect(symbol.fqName.map(ctx.interner.resolve) == [
                            "owner", index == 1 ? "genericIndexed" : "genericFold"
                        ])
                        #expect(binding.parameterMapping == (index == 2 ? [0:1, 1:0] : [0:0, 1:1]))
                        #expect(sema.bindings.exprType(for: id) == (index == 3
                            ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType))
                    }
                }
            }
        }
    }

    private func foldCalls(_ ctx: CompilationContext) -> [ExprID] {
        guard let ast = ctx.ast else { return [] }
        return ast.arena.exprs.enumerated().compactMap { index, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["fold", "foldIndexed"].contains(ctx.interner.resolve(name))
                    ? ExprID(rawValue: Int32(index)) : nil
            default: return nil
            }
        }
    }
}
