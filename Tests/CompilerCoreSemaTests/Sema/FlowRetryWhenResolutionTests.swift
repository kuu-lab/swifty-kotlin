#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowRetryWhenResolutionTests {
    @Test func ordinaryDeclarationProvidesSuspendCollectorReceiverAndLongAttempt() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.FlowCollector
        import kotlinx.coroutines.flow.retryWhen
        import kotlinx.coroutines.flow.retryWhen as retryIf

        fun alias(source: Flow<Int>): Flow<Int> = source.retryIf { cause, attempt ->
            emit(attempt.toInt())
            cause.message != null && attempt < 2L
        }
        fun typed(source: Flow<Int>, predicate: suspend FlowCollector<Int>.(Throwable, Long) -> Boolean): Flow<Int> =
            source.retryWhen(predicate = predicate)
        fun safe(source: Flow<Int>?): Flow<Int>? = source?.retryWhen { _, _ -> false }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "retryWhen"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 3)
        let binding = try #require(bindings.first)
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let callback = try #require(signature.parameterTypes.first)
        guard case let .functionType(predicate) = sema.types.kind(of: callback) else {
            Issue.record("Expected a suspend predicate with a receiver")
            return
        }
        let receiver = try #require(predicate.receiver)
        guard case let .classType(owner) = sema.types.kind(of: receiver) else {
            Issue.record("Expected the declared FlowCollector receiver")
            return
        }
        #expect(sema.symbols.symbol(owner.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlinx", "coroutines", "flow", "FlowCollector"])
        #expect(predicate.params.count == 2)
        #expect(predicate.params.last == sema.types.longType)
        #expect(predicate.returnType == sema.types.booleanType)
        #expect(predicate.isSuspend)
    }

    @Test(arguments: [true, false])
    func missingImportDoesNotInventARetryWhenMember(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.retryWhen { _, attempt -> attempt == 0L }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }
}
#endif
