#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowConflationResolutionTests {
    @Test func conflateUsesTheImportedReceiverOverload() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.SharedFlow
        import kotlinx.coroutines.flow.conflate
        import kotlinx.coroutines.flow.conflate as conflated

        fun <T> direct(value: Flow<T>): Flow<T> = value.conflate()
        fun <T> alias(value: Flow<T>): Flow<T> = value.conflated()
        fun <T> nullable(value: Flow<T>?): Flow<T>? = value?.conflate()
        fun <T> shared(value: SharedFlow<T>): SharedFlow<T> = value.conflate()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "conflate"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 4)
        #expect(Set(bindings.map(\.chosenCallee)).count == 2)
        #expect(bindings.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test func conflateDoesNotInventAnImport() throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(value: Flow<Int>): Flow<Int> = value.conflate()
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func conflateUsesALocalExtension() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.conflate(): String = "user"
        fun <T> selected(value: Flow<T>): String = value.conflate()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["sample", "conflate"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }
}
#endif
