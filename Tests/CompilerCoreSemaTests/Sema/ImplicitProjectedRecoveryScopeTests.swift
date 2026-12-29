@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitProjectedRecoveryScopeTests {
    private static let declarations = """
        interface Read<out E>
        class IntRead : Read<Int>
        class EmptyRead : Read<Nothing>
        class Sink<T> { fun put(source: Read<T>): Boolean = false }
        class Other
        fun Other.enter(body: Other.()->Boolean): Boolean = body()
        fun <T> copy(source: Read<T>): Read<T> = source
        fun <T> deferred(): Read<T> = null as Read<T>
        """

    @Test
    func outerProjectionRejectsWriteAcrossReceiverLambda() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
            fun Sink<out Int>.bad(v: Read<Int>): Boolean = Other().enter { put(v) }
            fun Sink<*>.badStar(v: Read<Int>): Boolean = Other().enter { put(v) }
            """, expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func outerBottomKeepsOrdinaryMemberBinding() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun Sink<out Int>.good(v: Read<Nothing>): Boolean = Other().enter { put(v) }
            fun Sink<Int>.ordinary(v: Read<Int>): Boolean = Other().enter { put(v) }
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let puts = sema.bindings.callBindings.filter {
            sema.symbols.symbol($0.value.chosenCallee)?.fqName ==
                [ctx.interner.intern("Sink"), ctx.interner.intern("put")]
        }
        #expect(puts.count == 2)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func nestedGenericInputCannotWidenProjectedWrite() throws {
        let ctx = try semaContext(from: Self.declarations + "\n" + """
            fun Sink<out Int>.bad(v: Read<Int>): Boolean = put(copy(v))
            fun Sink<*>.badStar(v: Read<Int>): Boolean = put(source = copy(v))
            """, expecting: [.error(count: 2)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-VAR-OUT" })
    }

    @Test
    func nestedGenericBottomAndContextRemainApplicable() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun Sink<out Int>.good(v: Read<Nothing>): Boolean = put(copy(v))
            fun Sink<out Int>.context(): Boolean = put(deferred())
            fun Sink<Int>.ordinary(v: Read<Int>): Boolean = put(copy(v))
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let copy = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("copy")]))
        let deferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("deferred")]))
        let copies = sema.bindings.callBindings.values.filter { $0.chosenCallee == copy }
        #expect(copies.count == 2)
        #expect(Set(copies.map(\.substitutedTypeArguments)) == Set([[sema.types.nothingType], [sema.types.intType]]))
        let deferredBindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == deferred }
        #expect(deferredBindings.count == 1)
        // Context may infer bottom/a capture; check its actual lowered member call,
        // not a hand-authored numeric type guess.
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}
