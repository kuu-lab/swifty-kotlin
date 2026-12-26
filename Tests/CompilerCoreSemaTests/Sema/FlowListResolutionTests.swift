#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowListResolutionTests {
    @Test func toListSelectsTheVisibleSuspendExtension() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.toList
        import kotlinx.coroutines.flow.toList as values

        suspend fun <T> named(value: Flow<T>): List<T> = value.toList()
        suspend fun <T> alias(value: Flow<T>): List<T> = value.values()
        suspend fun <T> optional(value: Flow<T>?): List<T>? = value?.toList()
        fun collection(value: Iterable<Int>): List<Int> = value.toList()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let flowName = ["kotlinx", "coroutines", "flow", "toList"].map(ctx.interner.intern)
        let collectionName = ["kotlin", "collections", "toList"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values
        let flowCalls = calls.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == flowName }
        #expect(flowCalls.count == 3)
        #expect(calls.filter { sema.symbols.symbol($0.chosenCallee)?.fqName == collectionName }.count == 1)
        for call in flowCalls {
            #expect(sema.symbols.functionSignature(for: call.chosenCallee)?.isSuspend == true)
        }
    }

    @Test func missingImportAndIllegalSuspendContextAreDiagnosed() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        suspend fun missing(value: Flow<Int>): List<Int> = value.toList()
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.toList
        fun wrong(value: Flow<Int>): List<Int> = value.toList()
        """, expecting: [.error("KSWIFTK-SEMA-0308")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func toListDoesNotShadowANonSuspendLocalExtension() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.toList(): String = "user"
        fun <T> selected(value: Flow<T>): String = value.toList()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
    }
}
#endif
