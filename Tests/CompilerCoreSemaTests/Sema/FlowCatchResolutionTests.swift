#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowCatchResolutionTests {
    @Test func ordinaryDeclarationProvidesSuspendCollectorReceiverAndThrowable() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.FlowCollector
        import kotlinx.coroutines.flow.catch
        import kotlinx.coroutines.flow.catch as recover

        fun alias(source: Flow<Int>): Flow<Int> = source.recover { cause ->
            if (cause.message != null) emit(3)
        }
        fun typed(source: Flow<Int>, action: suspend FlowCollector<Int>.(Throwable) -> Unit): Flow<Int> =
            source.catch(action = action)
        fun safe(source: Flow<Int>?): Flow<Int>? = source?.catch { _ -> }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "catch"].map(ctx.interner.intern)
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
        #expect(predicate.params.count == 1)
        let cause = try #require(predicate.params.first)
        guard case let .classType(causeType) = sema.types.kind(of: cause) else {
            Issue.record("Expected the declared Throwable parameter")
            return
        }
        #expect(sema.symbols.symbol(causeType.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Throwable"])
        #expect(predicate.returnType == sema.types.unitType)
        #expect(predicate.isSuspend)
    }

    @Test(arguments: [true, false])
    func missingImportDoesNotInventACatchMember(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.catch { _ -> }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }
}
#endif
