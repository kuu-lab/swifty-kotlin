@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CInteropReadValueExtensionResolutionTests {
    // A declaration-only stand-in for an extension supplied by a CInterop
    // producer. The nullable result keeps this fixture independent of memory.
    private let producer = """
    package kotlinx.cinterop
    public fun <T : CStructVar> T.readValue(): CValue<T>? = null
    """

    @Test func importedGenericExtensionResolvesByDeclaration() throws {
        let ctx = try semaContext(from: [producer, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue
        import kotlinx.cinterop.readValue as snapshot

        fun <T : CStructVar> direct(value: T): CValue<T>? = value.readValue()
        fun <T : CStructVar> aliased(value: T): CValue<T>? = value.snapshot()
        """])
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var seen: Set<String> = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = ctx.interner.resolve(callee)
            guard name == "readValue" || name == "snapshot" else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlinx", "cinterop", "readValue"])
            #expect(binding.substitutedTypeArguments.count == 1)
            seen.insert(name)
        }
        #expect(seen == ["readValue", "snapshot"])
    }

    @Test func importAndUpperBoundAreStillRequired() throws {
        _ = try semaContext(from: [producer, """
        package unimported
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue

        fun <T : CStructVar> missing(value: T): CValue<T>? = value.readValue()
        """, """
        package wrongreceiver
        import kotlinx.cinterop.readValue

        fun bad(value: String) = value.readValue()
        """], expecting: [
            .error("KSWIFTK-SEMA-0024", containing: "readValue"),
            .error("KSWIFTK-SEMA-BOUND"),
        ])
    }

    @Test func privateProducerExtensionCannotBeImported() throws {
        let privateProducer = """
        package kotlinx.cinterop
        private fun <T : CStructVar> T.readValue(): CValue<T>? = null
        """
        _ = try semaContext(from: [privateProducer, """
        package consumer
        import kotlinx.cinterop.CStructVar
        import kotlinx.cinterop.CValue
        import kotlinx.cinterop.readValue

        fun <T : CStructVar> inaccessible(value: T): CValue<T>? = value.readValue()
        """], expecting: [
            .error("KSWIFTK-SEMA-0040", containing: "readValue"),
            .error("KSWIFTK-SEMA-0024", containing: "readValue"),
        ])
    }
}
