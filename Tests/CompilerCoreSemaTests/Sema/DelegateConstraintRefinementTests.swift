@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct DelegateConstraintRefinementTests {
    @Test func propagatesThroughUpperBoundChainFromGetterResult() throws {
        let ctx = try semaContext(from: """
        class ChainDelegate<A, B, C> {
            operator fun getValue(receiver: Any?, property: Any?): A = null as A
        }

        fun <A : B, B : C, C> chainFactory(): ChainDelegate<A, B, C> = ChainDelegate()
        val chained: String by chainFactory()
        """, includeStdlib: false)

        try expectInferredStringArguments(for: "chained", delegate: "ChainDelegate", count: 3, in: ctx)
    }

    @Test func propagatesFromSupertypeWhenOnlyReceiverIsKnown() throws {
        let ctx = try semaContext(from: """
        class ReceiverDelegate<A, B> {
            operator fun getValue(receiver: B, property: Any?): String = "OK"
        }

        fun <A : B, B> receiverFactory(): ReceiverDelegate<A, B> = ReceiverDelegate()
        val String.receiverBound: String by receiverFactory()
        """, includeStdlib: false)

        try expectInferredStringArguments(for: "receiverBound", delegate: "ReceiverDelegate", count: 2, in: ctx)
    }

    @Test func leavesUnanchoredVarianceCycleUnresolved() throws {
        let ctx = try semaContext(
            from: """
            class VarianceDelegate<out O, in I, V>

            fun <A, V> varianceFactory(): VarianceDelegate<A, A, V> = VarianceDelegate()
            operator fun <B, V> VarianceDelegate<B, B, V>.getValue(receiver: Any?, property: Any?): V =
                null as V

            val cyclic: String by varianceFactory()
            """,
            expecting: [.error("KSWIFTK-SEMA-INFER")],
            includeStdlib: false
        )

        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(String(ctx.sourceManager.slice(range)) == "varianceFactory()")
    }

    private func expectInferredStringArguments(
        for propertyName: String,
        delegate delegateName: String,
        count: Int,
        in ctx: CompilationContext
    ) throws {
        let sema = try #require(ctx.sema)
        let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(propertyName)]))
        let delegate = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(delegateName)]))
        let delegateType = try #require(sema.symbols.propertyType(for: SymbolID(rawValue: -(property.rawValue + 50000))))
        guard case let .classType(type) = sema.types.kind(of: delegateType) else {
            Issue.record("Expected an inferred delegate class for \(propertyName).")
            return
        }

        #expect(type.classSymbol == delegate)
        #expect(type.args == Array(repeating: .invariant(sema.types.stringType), count: count))
    }
}
