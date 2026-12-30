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


    @Test
    func bootstrapInfixStepUsesTheSameArgumentWidthsAsDotStep() throws {
        _ = try semaContext(from: """
            fun iLong(v: Long) = (1..8) step v
            fun iFloat(v: Float) = (1..8) step v
            fun iShort(v: Short) = (1..8) step v
            fun lInt(v: Int) = (1L..8L) step v
            fun cLong(v: Long) = ('a'..'z') step v
            fun iNullable(v: Int?) = (1..8) step v
            """, expecting: [.error("KSWIFTK-SEMA-0002", count: 6)], includeStdlib: false)
        _ = try kirContext(from: """
            fun ints() = (1..8) step 2
            fun longs() = (1L..8L) step 2
            fun longTyped(v: Long) = (1L..8L) step v
            fun chars() = ('a'..'z') step 2
            fun unsigned() = (1u..8u) step 2
            fun ulong() = (1uL..8uL) step 2
            fun bottom(v: Nothing) = (1..8) step v
            """, includeStdlib: false)
    }

    @Test
    func sourceOwnedInfixRangeRequiresAnOrdinaryStepDeclaration() throws {
        _ = try semaContext(from: """
            package kotlin.ranges
            class IntRange
            class LongRange
            class CharRange
            fun ints() = (1..8) step 2
            fun longs() = (1L..8L) step 2L
            fun chars() = ('a'..'z') step 2
            """, expecting: [.error("KSWIFTK-SEMA-0024", count: 3)], includeStdlib: false)
        let context = try kirContext(from: """
            package kotlin.ranges
            class IntRange
            class LongRange
            class CharRange
            infix fun IntRange.step(v: String): String = v
            infix fun LongRange.step(v: String): String = v
            infix fun CharRange.step(v: String): String = v
            fun ints(): String = (1..8) step "i"
            fun longs(): String = (1L..8L) step "l"
            fun chars(): String = ('a'..'z') step "c"
            """, includeStdlib: false)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let name = context.interner.intern("step")
        for function in ["ints", "longs", "chars"] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: context.interner)
            let target = try #require(body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                      callee == name, arguments.count == 2 else { return nil }
                return symbol
            }.first)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == target })
            #expect(sema.symbols.functionSignature(for: target)?.parameterTypes == [sema.types.stringType])
            #expect(sema.symbols.functionSignature(for: target)?.returnType == sema.types.stringType)
        }
    }
}
