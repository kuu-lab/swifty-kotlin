@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionDestinationResolutionTests {
    @Test func applicableDeclaredDestinationBeatsCollectionRecovery() throws {
        let ctx = try semaContext(from: [
            """
            package imported
            fun Sequence<Int>.toCollection(destination: String, suffix: String = "!"): String =
                destination + suffix
            """,
            """
            package witness
            import imported.toCollection
            private fun Sequence<Int>.toCollection(destination: String): String = "package"
            fun literal(values: Sequence<Int>): String = values.toCollection(destination = "literal")
            fun typed(values: Sequence<Int>?, value: String): String? = values?.toCollection(value)
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberName = ctx.interner.intern("toCollection")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == memberName else { return nil }
                return ExprID(rawValue: Int32(index))
            default:
                return nil
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName == ["imported", "toCollection"].map(ctx.interner.intern))
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}
