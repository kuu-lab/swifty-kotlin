@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ProjectedGenericReturnCarrierTests {
    @Test
    func projectionsDoNotReplaceTheResolvedReturnCarrier() throws {
        let ctx = makeContextFromSource("""
        class Cell<T>(val value: T)
        fun <T : Any> Cell<T?>.read(): T? = value
        fun <T : Any> Cell<T?>.readWith(fallback: T): T? = value ?: fallback
        fun <T> Cell<out T>.readOut(): T? = value
        fun <T> Cell<out T>.readOutWith(fallback: T): T? = value ?: fallback

        fun captured(box: Cell<in String?>): Any? = box.read()
        fun capturedWithArgument(box: Cell<in String?>): Any? = box.readWith("fallback")
        fun covariant(box: Cell<out String?>): String? = box.readOut()
        fun star(box: Cell<*>): Any? = box.readOut()
        fun starWithArgument(box: Cell<*>): Any? = box.readOutWith("fallback")
        fun invariantString(box: Cell<String?>): String? = box.read()
        fun invariantLong(box: Cell<Long?>): Long? = box.read()
        fun invariantDouble(box: Cell<Double?>): Double? = box.read()
        """)
        try runToKIR(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)

        let projections = [
            ("captured", "read"), ("capturedWithArgument", "readWith"),
            ("covariant", "readOut"), ("star", "readOut"),
            ("starWithArgument", "readOutWith"),
        ]
        var beforeLowering: [String: TypeID] = [:]
        for (caller, callee) in projections {
            beforeLowering[caller] = try callResultType(caller: caller, callee: callee, ctx: ctx)
        }
        #expect(beforeLowering["captured"] == sema.types.nullableAnyType)
        #expect(beforeLowering["starWithArgument"] == sema.types.nullableAnyType)

        try LoweringPhase().run(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        for (caller, callee) in projections {
            #expect(try callResultType(caller: caller, callee: callee, ctx: ctx) == beforeLowering[caller], "\(caller)")
        }
        for (caller, type) in [
            ("invariantString", sema.types.makeNullable(sema.types.stringType)),
            ("invariantLong", sema.types.makeNullable(sema.types.longType)),
            ("invariantDouble", sema.types.makeNullable(sema.types.doubleType)),
        ] {
            #expect(try callResultType(caller: caller, callee: "read", ctx: ctx) == type, "\(caller)")
        }
    }

    private func callResultType(caller: String, callee: String, ctx: CompilationContext) throws -> TypeID {
        let module = try #require(ctx.kir)
        let results = module.arena.declarations.flatMap { declaration -> [KIRExprID] in
            guard case let .function(function) = declaration,
                  ctx.interner.resolve(function.name) == caller
            else { return [] }
            return function.body.compactMap { instruction in
                guard case let .call(_, name, _, result, _, _, _, _) = instruction,
                      ctx.interner.resolve(name) == callee
                else { return nil }
                return result
            }
        }
        #expect(results.count == 1)
        let result = try #require(results.first)
        return try #require(module.arena.exprType(result))
    }
}
