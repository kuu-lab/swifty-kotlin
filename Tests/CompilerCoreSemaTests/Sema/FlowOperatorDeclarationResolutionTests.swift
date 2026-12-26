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
        // Keep imports isolated in different user files while sharing a single
        // Sema context and the actual bundled Flow declarations.
        let ctx = try semaContext(from: [
            """
            import kotlinx.coroutines.flow.Flow
            fun missing(value: Flow<Int>): Flow<Int> = value.buffer(1)
            """,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.buffer
            fun wrongType(value: Flow<Int>): Flow<Int> = value.buffer(onBufferOverflow = 1)
            """,
            """
            import kotlinx.coroutines.flow.Flow
            import kotlinx.coroutines.flow.buffer
            fun wrongLabel(value: Flow<Int>): Flow<Int> = value.buffer(overflow = 1)
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0024"),
            .error("KSWIFTK-SEMA-0473"),
            .error("KSWIFTK-SEMA-0002"),
        ], includeStdlib: true, allowDefaultStdlibLibrary: true)
        let expectedCodes = ["KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0002"]
        #expect(ctx.errorDiagnostics.count == expectedCodes.count)
        for (index, code) in expectedCodes.enumerated() {
            let file = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(index)))
            let errors = ctx.errorDiagnostics.filter { $0.primaryRange?.start.file == file }
            #expect(errors.map(\.code) == [code])
        }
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

@Suite
struct FlowRetryResolutionTests {
    @Test func retryUsesTheVisibleKotlinExtensionAndItsDefaultArguments() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.retry
        import kotlinx.coroutines.flow.retry as withRetry

        fun <T> defaulted(source: Flow<T>): Flow<T> = source.retry()
        fun <T> alias(source: Flow<T>, count: Long): Flow<T> =
            source.withRetry(predicate = { _: Throwable -> true }, retries = count)
        fun <T> safe(source: Flow<T>?): Flow<T>? = source?.retry(retries = 1L)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["kotlinx", "coroutines", "flow", "retry"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(bindings.count == 3)
        #expect(Set(bindings.map(\.chosenCallee)).count == 1)
        #expect(bindings.contains { $0.parameterMapping.isEmpty })
        #expect(bindings.contains { $0.parameterMapping == [0: 1, 1: 0] })
    }

    @Test func retryDoesNotInventAnImport() throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<Int> = source.retry(1)
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }

    @Test func retryRespectsALocalExtensionWithADifferentReturnType() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun <T> Flow<T>.retry(retries: Int): String = "user"
        fun selected(source: Flow<Int>): String = source.retry(1)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let name = ["sample", "retry"].map(ctx.interner.intern)
        #expect(sema.bindings.callBindings.values.contains {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
    }
}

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
