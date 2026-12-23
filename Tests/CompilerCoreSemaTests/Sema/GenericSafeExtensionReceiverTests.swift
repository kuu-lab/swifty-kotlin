@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct GenericSafeExtensionReceiverTests {
    @Test func preservesCallerTypeParameterThroughAnIntersectionBound() throws {
        _ = try semaContext(from: """
        interface Left
        interface Right
        class Copy<T>(val value: T)

        fun <T> T.copied(): Copy<T> where T : Left, T : Right = Copy(this)
        fun <T> copy(value: T?): Copy<T>? where T : Left, T : Right = value?.copied()
        """)
    }

    @Test func preservesNominalAndCompetingExtensionResolution() throws {
        let ctx = try semaContext(from: """
        interface Labelled { fun label(): String }

        fun Labelled.nominal(): String = label()
        fun <T : Labelled> T.choose(key: String): String = key
        fun Labelled.choose(disambiguator: Int = 0): String = "other"

        fun <T : Labelled> useNominal(receiver: T?): String? = receiver?.nominal()
        fun <T : Labelled> useOverloaded(receiver: T?): String? = receiver?.choose()
        """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var calls: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .safeMemberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = ctx.interner.resolve(callee)
            guard name == "nominal" || name == "choose" else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if name == "choose" {
                #expect(signature.parameterTypes == [sema.types.intType])
                #expect(signature.valueParameterHasDefaultValues == [true])
                #expect(signature.typeParameterSymbols.isEmpty)
            } else {
                #expect(signature.parameterTypes.isEmpty)
            }
            calls.insert(name)
        }
        #expect(calls == ["nominal", "choose"])
    }

    @Test func cinteropProducerExtensionRetainsItsTypeArgument() throws {
        _ = try semaContext(from: ["""
        package kotlinx.cinterop
        public fun <T : CStructVar> T.readValue(): CValue<T>? = null
        """, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue

        fun <T : CStructVar> copied(value: T?): CValue<T>? = value?.readValue()
        """])
    }
}
