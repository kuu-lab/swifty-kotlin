@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct GroupBySourceResolutionTests {
    @Test
    func bindsBothSelectorsFromNestedReceiverTypes() throws {
        let ctx = try semaContext(from: """
        fun keyOnly(items: List<List<String?>>): Map<String?, List<List<String?>>> =
            items.groupBy { it[0] }

        fun byValues(items: Iterable<String?>): Map<String?, List<Int?>> =
            items.groupBy(valueTransform = { it?.length }, keySelector = { it })

        fun sequenceValues(items: Sequence<String?>): Map<Int?, List<String?>> =
            items.groupBy({ it?.length }) { it }

        fun rangeValues(items: IntRange): Map<Boolean, List<Int>> =
            items.groupBy { it > 0 }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let ids = memberCallExprIDs(
            named: "groupBy",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(ids.count == 4)
        for id in ids {
            guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(id) else {
                Issue.record("Expected a member call")
                continue
            }
            let target = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            #expect(args.allSatisfy { !sema.bindings.isCollectionHOFLambdaExpr($0.expr) })
        }
    }

    @Test
    func diagnosesMissingRequiredSelector() throws {
        let ctx = try semaContext(from: """
        fun invalid(items: List<Int>) = items.groupBy()
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }
}
