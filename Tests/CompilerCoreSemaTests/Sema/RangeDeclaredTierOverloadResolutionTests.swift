@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeDeclaredTierOverloadResolutionTests {
    private let declarations = """
    package kotlin.ranges
    class IntRange
    fun IntRange.map(transform: (Int) -> Int): Int = transform(0)
    fun IntRange.map(marker: (String) -> String): String = marker("x")
    """

    @Test
    func contextualizesEachVisibleDeclaredOverloadWithoutLeakingDiagnostics() throws {
        let ctx = try semaContext(from: [
            declarations,
            """
            private fun IntRange.map(own: (Boolean) -> Boolean): Boolean = own(true)
            fun numeric(range: IntRange): Int = range.map(transform = { it + 2 })
            fun lexical(range: IntRange?): Boolean? = range?.map(own = { !it })
            fun text(range: IntRange?): String? = range?.map(marker = { it + "y" })
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("map")
        var labels: Set<String> = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let callee: InternedString
            switch expression {
            case let .memberCall(_, candidate, _, _, _), let .safeMemberCall(_, candidate, _, _, _):
                callee = candidate
            default:
                continue
            }
            guard callee == name else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.valueParameterSymbols.first.flatMap(sema.symbols.symbol))
            #expect(binding.parameterMapping == [0: 0])
            labels.insert(ctx.interner.resolve(parameter.name))
        }
        #expect(labels == ["transform", "own", "marker"])
    }

    @Test
    func rejectsWrongLabelsWithOnlyOneDeclaredRangeOverload() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(value: Int): Int = value
            """,
            """
            fun typed(range: IntRange): Int = range.random(other = 1)
            fun literal(): Int = (1..3).random(other = 1)
            fun safe(range: IntRange?): Int? = range?.random(other = 1)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 3)])
    }

    @Test
    func rejectsWrongTypesAfterMappingTheDeclaredRangeArgument() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(value: Int): Int = value
            """,
            """
            fun typed(range: IntRange): Int = range.random(value = "invalid")
            fun literal(): Int = (1..3).random(value = "invalid")
            fun safe(range: IntRange?): Int? = range?.random(value = "invalid")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0473", count: 3)])
    }

    @Test
    func preservesCanonicalRangeSourceBindingForScalarArguments() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(seed: Int): Int = seed
            """,
            """
            fun typed(range: IntRange): Int = range.random(seed = 1)
            fun literal(): Int = (1..3).random(seed = 1)
            fun safe(range: IntRange?): Int? = range?.random(seed = 1)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callee = ctx.interner.intern("random")
        var calls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == callee else { continue }
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "random"])
            #expect(binding.parameterMapping == [0: 0])
            calls += 1
        }
        #expect(calls == 3)
    }
}
