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
}

extension RangeStepSourceRoutingTests {
    @Test
    func preservesWellTypedBootstrapRangeStepCalls() throws {
        _ = try kirContext(from: """
        fun ints(amount: Int) = (1..7).step(step = amount)
        fun longs(amount: Long) = (1L..7L).step(step = amount)
        fun longLiteral() = (1L..7L).step(2)
        fun chars(amount: Int) = ('a'..'g').step(step = amount)
        """, includeStdlib: false)
    }

    @Test(arguments: [
        "fun wrongLabel() = (1..7).step(other = 2)",
        "fun wrongType() = (1..7).step(\"not an Int\")",
        "fun wrongCount() = (1..7).step()",
        "fun wrongWidth(amount: Int) = (1L..7L).step(amount)",
        "fun missingUnsigned() = (1u..7u).step(2)",
        "fun missingUnsignedLong() = (1uL..7uL).step(2L)",
    ])
    func diagnosesUnsupportedBootstrapRangeStepCalls(source: String) throws {
        _ = try semaContext(from: [source], expecting: [.error("KSWIFTK-SEMA-0024")])
    }
}
