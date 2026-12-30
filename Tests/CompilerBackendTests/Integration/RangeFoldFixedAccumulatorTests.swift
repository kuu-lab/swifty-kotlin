@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeFoldFixedAccumulatorTests {
    @Test
    func fixedOrdinaryCallbackConstrainsRetainedRangeAccumulatorResult() throws {
        let ctx = try kirContext(from: """
            fun text(op:(String,Long)->String):String=(1L..3L).fold("s",op)
            fun indexed(op:(Int,String,Char)->String):String=('a'..'c').foldIndexed("s",op)
            fun nullable(op:(String?,Long)->String?):String?=(1L..3L).fold(null as String?,op)
            fun number(op:(Long,Long)->Long):Long=(1L..3L).fold(0L,op)
            fun named(op:(String,Long)->String):String=(1L..3L).fold(initial="s",operation=op)
            fun widened(op:(Any,Long)->String):Any=(1L..3L).fold(0,op)
            fun erased(op:(Any,Long)->Any):Any=(1L..3L).fold(0,op)
            """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callIDs = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, _, _) = expression,
                  ["fold", "foldIndexed"].contains(ctx.interner.resolve(name))
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(callIDs.count == 7)
        #expect(callIDs.compactMap { sema.bindings.exprType(for: $0) } == [
            sema.types.stringType, sema.types.stringType, sema.types.makeNullable(sema.types.stringType),
            sema.types.longType, sema.types.stringType, sema.types.anyType, sema.types.anyType,
        ])
        try LoweringPhase().run(ctx)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (name, runtime) in [
            ("text", "__kk_range_fold"), ("indexed", "__kk_range_foldIndexed"),
            ("nullable", "__kk_range_fold"), ("number", "__kk_range_fold"),
            ("named", "__kk_range_fold"), ("widened", "__kk_range_fold"), ("erased", "__kk_range_fold"),
        ] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            #expect(function.body.filter {
                guard case let .call(symbol, callee, args, _, canThrow, _, _, _) = $0 else { return false }
                return symbol == nil && ctx.interner.resolve(callee) == runtime && args.count == 4 && canThrow
            }.count == 1, "\(name)")
        }
    }

    @Test
    func incompatibleElementCannotAuthorizeNarrowedAccumulator() throws {
        let ctx = makeContextFromSource("""
            fun bad(op:(String,String)->String):String=(1L..3L).fold("s",op)
            fun badIndexed(op:(String,String,Char)->String):String=('a'..'c').foldIndexed("s",op)
            """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
    }
}
