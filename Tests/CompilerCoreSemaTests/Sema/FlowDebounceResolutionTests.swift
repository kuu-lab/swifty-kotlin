#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowDebounceResolutionTests {
    @Test func declaredTimeoutAndOptInAreUsed() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.FlowPreview
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.debounce
        import kotlinx.coroutines.flow.debounce as delayed

        fun <T> named(value: Flow<T>, delay: Long): Flow<T> =
            value.debounce(timeoutMillis = delay)
        fun <T> aliased(value: Flow<T>): Flow<T> = value.delayed(0L)
        @OptIn(FlowPreview::class)
        fun <T> nullable(value: Flow<T>?): Flow<T>? = value?.debounce(0L)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let previews = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN"
                && $0.message.contains("kotlinx.coroutines.FlowPreview")
        }
        #expect(previews.count == 2)
        #expect(previews.allSatisfy { $0.severity == .warning })
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "debounce"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 3)
        let declaration = try #require(bindings.first?.chosenCallee)
        #expect(Set(bindings.map(\.chosenCallee)) == [declaration])
        let signature = try #require(sema.symbols.functionSignature(for: declaration))
        #expect(signature.parameterTypes == [sema.types.longType])
    }

    @Test func rejectsMissingImportsAndIntTimeoutVariables() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun missing(value: Flow<Int>): Flow<Int> = value.debounce(0L)
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        import kotlinx.coroutines.FlowPreview
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.debounce
        @OptIn(FlowPreview::class)
        fun wrong(value: Flow<Int>, timeout: Int): Flow<Int> = value.debounce(timeout)
        """, expecting: [.error("KSWIFTK-SEMA-0473")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func aLocalDebounceExtensionRetainsItsOwnSignature() throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.debounce(timeoutMillis: Int): String = "user"
        fun <T> selected(value: Flow<T>): String = value.debounce(timeoutMillis = 7)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
#endif
