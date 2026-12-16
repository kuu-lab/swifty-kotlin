@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

struct PartitionSourceResolutionTests {
    @Test(arguments: [false, true])
    func infersNestedAndNullableReceiverTypesWithoutRuntimeLambdaABI(fromArtifact: Bool) throws {
        if fromArtifact {
            TestStdlibCache.shared.prepare()
        }
        let ctx = try semaContext(from: """
        fun fromList(items: List<List<String?>>): Pair<List<List<String?>>, List<List<String?>>> =
            items.partition { it[0]?.length == 1 }

        fun fromIterable(items: Iterable<String?>, min: Int, max: Int): Pair<List<String?>, List<String?>> =
            items.partition(predicate = { (it?.length ?: 0) in min..max })

        fun fromSequence(items: Sequence<String?>): Pair<List<String?>, List<String?>> =
            items.partition { it?.length == 1 }

        fun fromRange(items: IntRange): Pair<List<Int>, List<Int>> =
            items.partition { it > 0 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: fromArtifact)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")

        let ids = memberCallExprIDs(
            named: "partition",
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
            let arg = try #require(args.first)
            #expect(sema.symbols.isSourceBackedSymbol(target))
            #expect(sema.symbols.externalLinkName(for: target) == nil)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(arg.expr))
        }
    }

    @Test
    func rejectsPredicateWithNonBooleanReturn() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        fun invalid(items: List<Int>) = items.partition { it + 1 }
        """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }
}
