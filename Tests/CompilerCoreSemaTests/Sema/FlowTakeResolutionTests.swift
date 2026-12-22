#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowTakeResolutionTests {
    @Test func declaredExtensionMatchesNamedAliasAndNullableInvocations() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.take
        import kotlinx.coroutines.flow.take as firstItems

        fun <T> named(value: Flow<T>, count: Int): Flow<T> = value.take(count = count)
        fun <T> aliased(value: Flow<T>): Flow<T> = value.firstItems(1)
        fun <T> nullable(value: Flow<T>?): Flow<T>? = value?.take(1)
        fun collection(value: List<Int>): List<Int> = value.take(1)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let flowName = ["kotlinx", "coroutines", "flow", "take"].map(ctx.interner.intern)
        let collectionName = ["kotlin", "collections", "take"].map(ctx.interner.intern)
        let names = sema.bindings.callBindings.values.compactMap {
            sema.symbols.symbol($0.chosenCallee)?.fqName
        }
        #expect(names.filter { $0 == flowName }.count == 3)
        #expect(names.filter { $0 == collectionName }.count == 1)
    }

    @Test func normalResolutionRejectsMissingImportAndWrongCount() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun missing(value: Flow<Int>): Flow<Int> = value.take(1)
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.take
        fun wrong(value: Flow<Int>, count: Long): Flow<Int> = value.take(count)
        """, expecting: [.error("KSWIFTK-SEMA-0473")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func implicitFlowReceiverDoesNotInventTakeWithoutItsDeclaration() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun Flow<Int>.missing() { take(1) }
        """, expecting: [.error("KSWIFTK-SEMA-0023")],
            includeStdlib: false, allowDefaultStdlibLibrary: false)
    }

    @Test func unrelatedLocalTakeExtensionIsNotShadowed() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.take(count: String): String = "user"
        fun <T> selected(value: Flow<T>): String = value.take(count = "name")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
