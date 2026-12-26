#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowContextResolutionTests {
    @Test func flowOnUsesTheImportedReceiverOverload() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.SharedFlow
        import kotlinx.coroutines.flow.flowOn
        import kotlinx.coroutines.flow.flowOn as withContextTag
        import kotlin.coroutines.EmptyCoroutineContext

        fun <T> direct(value: Flow<T>): Flow<T> = value.flowOn(context = EmptyCoroutineContext)
        fun <T> alias(value: Flow<T>): Flow<T> = value.withContextTag(EmptyCoroutineContext)
        fun <T> nullable(value: Flow<T>?): Flow<T>? = value?.flowOn(EmptyCoroutineContext)
        fun <T> shared(value: SharedFlow<T>): SharedFlow<T> = value.flowOn(EmptyCoroutineContext)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "flowOn"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 4)
        #expect(Set(bindings.map(\.chosenCallee)).count == 2)
        #expect(bindings.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test func flowOnDoesNotInventAnImport() throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        import kotlin.coroutines.EmptyCoroutineContext
        fun missing(value: Flow<Int>): Flow<Int> = value.flowOn(EmptyCoroutineContext)
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func flowOnRejectsValuesOutsideCoroutineContext() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.flowOn
        fun wrong(value: Flow<Int>): Flow<Int> = value.flowOn(1)
        """, expecting: [.error("KSWIFTK-SEMA-0473")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func flowOnUsesALocalExtension() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.flowOn(context: Int): String = "user"
        fun <T> selected(value: Flow<T>): String = value.flowOn(context = 7)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["sample", "flowOn"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }
}
#endif
