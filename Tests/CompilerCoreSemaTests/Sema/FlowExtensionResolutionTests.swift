#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowExtensionResolutionTests {
    @Test func asFlowUsesImportedGenericOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.asFlow
        import kotlinx.coroutines.flow.asFlow as flowFrom

        fun <T> iterable(value: Iterable<T>): Flow<T> = value.asFlow()
        fun <T> sequence(value: Sequence<T>): Flow<T> = value.flowFrom()
        fun <T> nullable(value: Sequence<T>?): Flow<T>? = value?.asFlow()
        fun inferredRange(): Flow<Int> = (1..3).asFlow()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "asFlow"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 4)
        #expect(Set(bindings.map(\.chosenCallee)).count == 2)
        #expect(bindings.allSatisfy { $0.substitutedTypeArguments.count == 1 })
    }

    @Test func asFlowDoesNotInventAnImport() throws {
        _ = try semaContext(from: """
        package sample
        fun missing(value: Sequence<Int>) = value.asFlow()
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func asFlowUsesLocalExtension() throws {
        let ctx = try semaContext(from: """
        package sample
        fun <T> Iterable<T>.asFlow(): String = "user"
        fun <T> selected(value: Iterable<T>): String = value.asFlow()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["sample", "asFlow"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }
}
#endif
