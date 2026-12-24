@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeStepOverloadResolutionTests {
    private let declarations = """
    package kotlin.ranges
    open class IntProgression { val step: Int = 2 }
    class IntRange : IntProgression()
    infix fun IntRange.step(step: Int): IntProgression = IntProgression()
    """

    @Test
    func preservesStepPropertySafeCallsAndVisibleUserOverloads() throws {
        let context = try semaContext(from: [
            declarations,
            """
            private fun IntRange.step(marker: String): String = marker
            fun typed(range: IntRange): IntProgression = range.step(step = 2)
            fun safe(range: IntRange?): IntProgression? = range?.step(step = 2)
            fun property(range: IntProgression): Int = range.step
            fun scoped(): String = (1..4).step(marker = "local")
            """,
        ])
        #expect(context.errorDiagnostics.isEmpty)
    }

    @Test
    func rejectsWrongLabelForStepOnRangeLiteral() throws {
        _ = try semaContext(from: [
            declarations,
            """
            fun invalid() = (1..4).step(other = 2)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002")])
    }

    @Test
    func lowersDeclaredStepCallsToTheirSelectedSymbols() throws {
        let context = try kirContext(from: [
            """
            package kotlin.ranges
            class IntRange
            class LongRange
            class CharRange
            fun IntRange.step(step: Int): Int = step
            fun LongRange.step(step: Long): Long = step
            fun CharRange.step(step: Int): Int = step
            """,
            """
            fun ints(range: IntRange, amount: Int): Int = range.step(step = amount)
            fun longs(range: LongRange, amount: Long): Long = range.step(step = amount)
            fun chars(range: CharRange?, amount: Int): Int? = range?.step(step = amount)
            """,
        ], includeStdlib: false)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let name = context.interner.intern("step")
        for (function, parameter) in [
            ("ints", sema.types.intType),
            ("longs", sema.types.longType),
            ("chars", sema.types.intType),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: context.interner)
            let target = try #require(body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                      callee == name, arguments.count == 2
                else { return nil }
                return symbol
            }.first)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == target })
            let signature = try #require(sema.symbols.functionSignature(for: target))
            #expect(signature.parameterTypes == [parameter])
        }
    }

}
