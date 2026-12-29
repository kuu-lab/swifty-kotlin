@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapSelectorComparatorDeclarationTests {
    @Test
    func selectorResultAndComparatorDetermineOrdinaryGenericType() throws {
        let ctx = try semaContext(from: """
            fun check(
                values: Map<out Number, String?>,
                comparator: Comparator<Any?>,
                selector: (Map.Entry<Number, String?>) -> String
            ) {
                val maximum: String = values.maxOfWith(selector = selector, comparator = comparator)
                val minimum: String = values.minOfWith(comparator = comparator, selector = selector)
                val maybeMaximum: String? = values.maxOfWithOrNull(comparator = comparator) { it.value ?: "?" }
                val maybeMinimum: String? = values.minOfWithOrNull(selector = selector, comparator = comparator)
            }
            """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let members = ["maxOfWith", "minOfWith", "maxOfWithOrNull", "minOfWithOrNull"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return members.contains(ctx.interner.resolve(name))
        }
        #expect(calls.count == 4)
        for call in calls {
            guard case let .memberCall(_, name, _, arguments, _) = ast.arena.expr(call) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let member = ctx.interner.resolve(name)
            #expect(callee.fqName == ["kotlin", "collections", member].map(ctx.interner.intern))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments.count == 3)
            let mapping = arguments[0].label == ctx.interner.intern("selector")
                ? [0: 1, 1: 0] : [0: 0, 1: 1]
            #expect(binding.parameterMapping == mapping)
            let expected = member.hasSuffix("OrNull")
                ? sema.types.makeNullable(sema.types.stringType) : sema.types.stringType
            #expect(sema.bindings.exprType(for: call) == expected)
        }
    }

    @Test
    func unrelatedComparatorAndUnknownSelectorLabelAreRejected() throws {
        let ctx = try semaContext(from: """
            fun check(values: Map<Int, String>, wrong: Comparator<Int>, valid: Comparator<String>) {
                values.maxOfWith(comparator = wrong, selector = { it.value })
                values.minOfWithOrNull(comparator = valid, transform = { it.value })
            }
            """, expecting: [.error(count: 2)], includeStdlib: true)
        #expect(ctx.errorDiagnostics.count == 2)
    }
}
