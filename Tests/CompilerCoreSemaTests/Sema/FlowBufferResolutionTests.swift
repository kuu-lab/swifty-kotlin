#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowBufferResolutionTests {
    @Test func defaultsAndNamedArgumentsUseDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.channels.BufferOverflow
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.SharedFlow
        import kotlinx.coroutines.flow.buffer
        import kotlinx.coroutines.flow.buffer as buffered

        fun <T> defaulted(value: Flow<T>): Flow<T> = value.buffer()
        fun <T> overflowOnly(value: Flow<T>): Flow<T> =
            value.buffer(onBufferOverflow = BufferOverflow.DROP_OLDEST)
        fun <T> aliased(value: Flow<T>): Flow<T> =
            value.buffered(onBufferOverflow = BufferOverflow.DROP_LATEST, capacity = 0)
        fun <T> nullable(value: Flow<T>?): Flow<T>? = value?.buffer(capacity = 1)
        fun <T> shared(value: SharedFlow<T>): SharedFlow<T> = value.buffer()
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "buffer"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 5)
        #expect(bindings.filter { $0.parameterMapping.isEmpty }.count == 2)
        #expect(bindings.contains { $0.parameterMapping == [0: 1] })
        #expect(bindings.contains { $0.parameterMapping == [0: 0] })
        #expect(bindings.contains { $0.parameterMapping == [0: 1, 1: 0] })
        let declarations = Set(bindings.map(\.chosenCallee))
        #expect(declarations.count == 2)
        for declaration in declarations {
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            let labels = signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }
            #expect(labels.map(ctx.interner.resolve) == ["capacity", "onBufferOverflow"])
            #expect(signature.valueParameterHasDefaultValues == [true, true])
            #expect(signature.parameterTypes.first == sema.types.intType)
            let overflow = try #require(signature.parameterTypes.last)
            guard case let .classType(type) = sema.types.kind(of: overflow) else {
                Issue.record("Expected the BufferOverflow enum, got \(overflow)")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(type.classSymbol))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlinx", "coroutines", "channels", "BufferOverflow"])
        }
    }

    @Test func rejectsUnimportedAndMistypedCalls() throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun missing(value: Flow<Int>): Flow<Int> = value.buffer(1)
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.buffer
        fun wrong(value: Flow<Int>): Flow<Int> = value.buffer(onBufferOverflow = 1)
        """, expecting: [.error("KSWIFTK-SEMA-0473")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.buffer
        fun wrong(value: Flow<Int>): Flow<Int> = value.buffer(overflow = 1)
        """, expecting: [.error("KSWIFTK-SEMA-0002")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func userBufferExtensionRetainsItsOwnSignature() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.buffer(capacity: String): String = capacity
        fun <T> chosen(value: Flow<T>): String = value.buffer(capacity = "user")
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)

    }
}
#endif
