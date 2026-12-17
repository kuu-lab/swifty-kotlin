@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct RangeStepSourceRoutingTests {
    @Test func keepsSelectedCustomStepOverloads() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            class LongProgression
            class CharRange
            """,
            """
            import kotlin.ranges.LongProgression
            import kotlin.ranges.CharRange

            fun LongProgression.step(label: String): String = label
            fun CharRange.step(label: String): String = label
            fun customLong(values: LongProgression): String = values.step("long")
            fun customChar(values: CharRange): String = values.step("char")
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let callee = ctx.interner.intern("step")
        let sourceCallees = Set(sema.symbols.lookupAll(fqName: [callee]))
        #expect(sourceCallees.count == 2)
        for function in ["customLong", "customChar"] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(.some(symbol), name, arguments, _, _, _, _, _) = instruction {
                    return sourceCallees.contains(symbol) && name == callee && arguments.count == 2
                }
                return false
            })
        }
        #expect(sourceCallees.isSubset(of: Set(sema.bindings.callBindings.values.map(\.chosenCallee))))
    }

    @Test func keepsCanonicalSignedAndCharStepBridges() throws {
        let ctx = try kirContext(from: [
            """
            package kotlin.ranges
            class LongProgression
            class CharRange

            fun LongProgression.step(step: Long): LongProgression = this
            fun CharRange.step(step: Int): CharRange = this
            """,
            """
            import kotlin.ranges.step
            import kotlin.ranges.LongProgression
            import kotlin.ranges.CharRange

            fun builtinLong(values: LongProgression): LongProgression = values.step(2L)
            fun builtinChar(values: CharRange): CharRange = values.step(2)
            """,
        ], includeStdlib: false)
        let module = try #require(ctx.kir)
        for (function, runtimeLink) in [
            ("builtinLong", "__kk_op_step"),
            ("builtinChar", "__kk_char_range_step"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                if case let .call(_, name, arguments, _, canThrow, _, _, _) = instruction {
                    return ctx.interner.resolve(name) == runtimeLink && arguments.count == 2 && canThrow
                }
                return false
            })
        }
    }
}
