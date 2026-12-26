@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FloatingRangeCoercionDispatchTests {
    @Test
    func selectedExtensionsRetainTheirOwnResultInsteadOfRangeBridge() throws {
        let ctx = try kirContext(from: [
            """
            package sample
            fun Float.coerceIn(range: ClosedFloatingPointRange<Float>): String = "customFloat"
            fun Double.coerceIn(range: ClosedFloatingPointRange<Double>): String = "customDouble"
            fun floatUser(x: Float): String = x.coerceIn(0f..1f)
            fun doubleUser(x: Double): String = x.coerceIn(0.0..1.0)
            """,
            """
            package canonical
            fun floatNormal(x: Float): Float = x.coerceIn(0f..1f)
            fun doubleNormal(x: Double): Double = x.coerceIn(0.0..1.0)
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let overloads = sema.symbols.lookupAll(fqName: ["sample", "coerceIn"].map(ctx.interner.intern))
        for (user, normal, type, bridge) in [
            ("floatUser", "floatNormal", sema.types.floatType, "__kk_float_coerceIn_range"),
            ("doubleUser", "doubleNormal", sema.types.doubleType, "__kk_double_coerceIn_range"),
        ] {
            let selected = try #require(overloads.first {
                sema.symbols.functionSignature(for: $0)?.receiverType == type
            })
            let userBody = try findKIRFunctionBody(named: user, in: module, interner: ctx.interner)
            #expect(kirCalls(in: userBody).contains {
                $0.symbol == selected && $0.arguments.count == 2
            })
            #expect(!kirCalls(in: userBody).contains { ctx.interner.resolve($0.callee) == bridge })
            let normalBody = try findKIRFunctionBody(named: normal, in: module, interner: ctx.interner)
            #expect(kirCalls(in: normalBody).contains {
                ctx.interner.resolve($0.callee) == bridge
                    && $0.arguments.count == 2 && $0.canThrow && $0.thrownResult != nil
            })
        }
    }
}
