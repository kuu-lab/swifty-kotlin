@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IterableReversedDeclarationTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int>.reversed(label: String): String = label
            """,
            """
            package witness
            import alternate.reversed
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.reversed(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("reversed")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "reversed"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}

@Suite
struct ListAsReversedDeclarationTests {
    @Test
    func sequenceDoesNotAcquireAListReversalView() throws {
        _ = try semaContext(from: """
        fun view(values: Sequence<Int>): Sequence<Int> = values.asReversed()
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func mutableViewRequiresADeclaration() throws {
        _ = try semaContext(from: """
        fun view(values: MutableList<Int>): MutableList<Int> = values.asReversed()
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func mutableReceiverCanSelectTheMoreSpecificDeclaredReturnType() throws {
        _ = try semaContext(from: """
        private fun <T> List<T>.asReversed(): List<T> = this
        private fun <T> MutableList<T>.asReversed(): MutableList<T> = this

        fun readOnly(values: List<Int>): List<Int> = values.asReversed()
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.asReversed()
        fun optional(values: MutableList<Int>?): MutableList<Int>? = values?.asReversed()
        """, includeStdlib: false)
    }
}

#if canImport(Testing)

@Suite
struct CollectionReversedDeclarationTests {
    @Test(arguments: ["List<Int>", "Collection<Int>", "Iterable<Int>", "Sequence<Int>"])
    func withoutADeclarationReportsAnUnresolvedMember(receiver: String) throws {
        let ctx = try semaContext(from: """
        fun probe(values: \(receiver)) = values.reversed()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024")], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func anExplicitSameNamedExtensionStillResolves() throws {
        let ctx = try semaContext(from: """
        fun probe(values: List<String>): String {
            fun List<String>.reversed(): String = "lexical"
            return values.reversed()
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
