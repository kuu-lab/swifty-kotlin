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
        #expect(deferredBindings.first?.substitutedTypeArguments == [sema.types.nothingType])
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
    @Test
    func nestedGenericInputUsesApplicableLexicalExtension() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            fun Sink<*>.put(source: Read<Int>): Boolean = true
            fun Sink<out Int>.ext(v: Read<Int>): Boolean = put(copy(v))
            fun Sink<*>.star(v: Read<Int>): Boolean = put(source = copy(v))
            fun Sink<out Int>.bottom(v: Read<Nothing>): Boolean = put(copy(v))
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let member = [ctx.interner.intern("Sink"), ctx.interner.intern("put")]
        let extensionName = [ctx.interner.intern("put")]
        let calls = sema.bindings.callBindings.filter {
            let fqName = sema.symbols.symbol($0.value.chosenCallee)?.fqName
            return fqName == member || fqName == extensionName
        }
        #expect(calls.count == 3)
        #expect(calls.values.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == extensionName }.count == 2)
        #expect(calls.values.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == member }.count == 1)
        let copy = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("copy")]))
        let copyCalls = sema.bindings.callBindings.values.filter { $0.chosenCallee == copy }
        #expect(copyCalls.count == 3)
        #expect(copyCalls.filter { $0.substitutedTypeArguments == [sema.types.intType] }.count == 2)
        #expect(copyCalls.filter { $0.substitutedTypeArguments == [sema.types.nothingType] }.count == 1)
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func nullableAndContravariantContextsKeepTheirActualWriteBounds() throws {
        let ctx = try kirContext(from: Self.declarations + "\n" + """
            class NullableSink<T> { fun putNullable(source: Read<T?>): Boolean = false }
            fun Sink<in Int>.contravariant(v: Read<Int>): Boolean = put(copy(v))
            fun Sink<out Int?>.bottom(v: Read<Nothing>): Boolean = put(copy(v))
            fun Sink<out Int?>.deferredNullable(): Boolean = put(deferred())
            fun NullableSink<out Int>.nullableBottom(v: Read<Nothing?>): Boolean = putNullable(copy(v))
            fun NullableSink<out Int>.nullableDeferred(): Boolean = putNullable(deferred())
            """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        let sema = try #require(ctx.sema)
        let copy = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("copy")]))
        let deferred = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("deferred")]))
        let copies = sema.bindings.callBindings.values.filter { $0.chosenCallee == copy }
        #expect(copies.count == 3)
        #expect(Set(copies.map(\.substitutedTypeArguments)) == Set([
            [sema.types.intType], [sema.types.nothingType], [sema.types.nullableNothingType],
        ]))
        let deferredBindings = sema.bindings.callBindings.values.filter { $0.chosenCallee == deferred }
        #expect(deferredBindings.count == 2)
        #expect(deferredBindings.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.nothingType]
                || $0.substitutedTypeArguments == [sema.types.nullableNothingType]
        })
        try LoweringPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
    }

}
