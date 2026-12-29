#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RetainedFloatingModuloTests {
    @Test
    func safeWideningModuloUsesUnboxedReceiverAfterNullGuard() throws {
        let ctx = try loweringContext(from: """
        fun other(): Double = 3.0
        fun direct(a: Float): Double = a.mod(other())
        fun safe(a: Float?): Double? = a?.mod(other = other())
        """, moduleName: "RetainedFloatingModulo", includeStdlib: false)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "safe", in: module, interner: ctx.interner)
        let guardIndex = try #require(body.firstIndex {
            if case .jumpIfNotNull = $0 { return true }
            return false
        })
        let unboxIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_unbox_float_static"
        })
        let argumentIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "other"
        })
        let wideningIndex = try #require(body.firstIndex {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "__kk_float_to_double_bits"
        })
        #expect(guardIndex < unboxIndex)
        #expect(unboxIndex < argumentIndex)
        #expect(argumentIndex < wideningIndex)
        guard case let .call(_, _, _, unboxed?, _, _, _, _) = body[unboxIndex],
              case let .call(_, _, wideningArgs, _, _, _, _, _) = body[wideningIndex]
        else {
            Issue.record("Expected unboxed receiver value and widening call.")
            return
        }
        #expect(wideningArgs == [unboxed])
        #expect(body.contains {
            guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_op_dfloor_mod" && args.count == 2
        })
    }
}
#endif
