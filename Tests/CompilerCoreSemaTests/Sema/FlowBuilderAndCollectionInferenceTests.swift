#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ContinuationFactoryTypeInferenceTests {
    @Test
    func infersContinuationTypeFromResultAssignment() throws {
        let source = """
        import kotlin.coroutines.*
        val s: suspend () -> Int = { 5 }
        fun create() {
            var result: Result<Int>? = null
            s.startCoroutine(Continuation(EmptyCoroutineContext) { result = it })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "Continuation", path: ctx.inputPath(), in: ctx)
        guard case let .classType(continuationType) = sema.types.kind(
            of: try #require(sema.bindings.exprType(for: call))
        ) else {
            Issue.record("Expected the Continuation factory to have a nominal type")
            return
        }
        #expect(continuationType.args == [.invariant(sema.types.intType)])
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [sema.types.intType])
    }

    private func call(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}

@Suite
struct ContinuationSourceContractTests {
    @Test func standardContinuationExtensionsUseOrdinaryGenericArguments() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.resume
        import kotlin.coroutines.resumeWithException as reject
        fun success(continuation: Continuation<Number>) { continuation.resume(value = 7) }
        fun failure(continuation: Continuation<Number>, cause: Throwable) {
            continuation.reject(exception = cause)
        }
        fun nullable(continuation: Continuation<String?>?) { continuation?.resume(value = null) }
        fun Continuation<Int>.resume(value: String): String = value
        fun shadow(continuation: Continuation<Int>): String = continuation.resume(value = "custom")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let extensions = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve).joined(separator: ".")
        }
        #expect(extensions.filter { $0 == "kotlin.coroutines.resume" }.count == 2)
        #expect(extensions.filter { $0 == "kotlin.coroutines.resumeWithException" }.count == 1)
        #expect(extensions.contains("sample.resume"))
    }

    @Test func malformedContinuationExtensionCallsAreRejected() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.resume
        import kotlin.coroutines.resumeWithException
        fun argument(continuation: Continuation<Int>) { continuation.resume(value = "wrong") }
        fun label(continuation: Continuation<Int>) { continuation.resume(item = 1) }
        fun failure(continuation: Continuation<Int>) { continuation.resumeWithException(exception = 1) }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.count == 3)
    }

    @Test
    func sourceContractUsesDefaultResumeWithImplementation() throws {
        let source = """
        import kotlin.coroutines.*
        class Missing : Continuation<Int> {
            override val context = EmptyCoroutineContext
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceContractAcceptsBothMembersAndResumeExtensions() throws {
        let source = """
        import kotlin.coroutines.*
        class Complete : Continuation<Int> {
            override val context = EmptyCoroutineContext
            override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
        }
        fun probe(continuation: Continuation<Int>) {
            continuation.resume(7)
            continuation.resumeWithException(IllegalStateException("failed"))
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

/// KUU-1466: Channel factories require a channels import even inside a
/// receiver lambda supplied to the bundled select DSL.
@Suite
struct SelectChannelFactoryVisibilityTests {
    @Test
    func unimportedChannelFactoryRemainsUnresolvedInsideSelect() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.selects.*

        fun probe() = runBlocking {
            val outside = Channel<Int>(1)
            select<Int> {
                val channel = Channel<Int>(1)
                channel.onReceive { it }
            }
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        let unresolvedChannelCalls = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("Channel")
        }
        #expect(
            unresolvedChannelCalls.count == 2,
            "Expected both Channel factories to be unresolved without the channels import, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func importedChannelFactoryResolvesInsideSelect() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*
        import kotlinx.coroutines.selects.*

        fun probe() = runBlocking {
            val outside = Channel<Int>(1)
            select<Int> {
                val channel = Channel<Int>(1)
                channel.onReceive { it }
            }
        }
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ReceiveCatchingInlineTypeInferenceTests {
    @Test
    func genericExtensionCallbackKeepsItsReceiverInputType() throws {
        let ctx = try semaContext(
            from: """
        class LetInput {
            fun value(): Int = 1
        }

        private inline fun <T, R> T.letLike(block: (T) -> R): R = block(this)

        fun readValue(input: LetInput): Int = input.letLike { it.value() }
        """,
            includeStdlib: false
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected the extension receiver to specialize the callback input, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }

    @Test
    func inlineReceiveImplUsesExpectedReturnForResultOnlyFactory() throws {
        let ctx = try semaContext(
            from: """
        // Mirrors the relevant bundled ChannelResult generic shape while keeping
        // this regression focused on inference rather than stdlib loading. The
        // `closed` parameter type is opaque because only its result-only `T` matters.
        class ChannelResult<out T> {
            companion object {
                fun <T> success(value: T): ChannelResult<T> = ChannelResult()
                fun <T> closed(cause: Any?): ChannelResult<T> = ChannelResult()
            }
        }

        class BufferedChannel<E> {
            private inline fun <R> receiveImpl(
                onElementRetrieved: (E) -> R,
                onSuspend: (Any?, Int, Long) -> R,
                onClosed: () -> R,
                onNoWaiterSuspend: (Any?, Int, Long) -> R
            ): R = onClosed()

            suspend fun receiveCatching(): ChannelResult<E> = receiveImpl(
                onElementRetrieved = { element -> ChannelResult.success(element) },
                onSuspend = { _, _, _ -> null!! },
                onClosed = { ChannelResult.closed(null) },
                onNoWaiterSuspend = { _, _, _ -> null!! }
            )
        }
        """,
            includeStdlib: false
        )
        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected receiveImpl's callback result to infer as ChannelResult<E>, got: \(errors.map { "\($0.code): \($0.message)" })"
        )
    }
}

/// KUU-1351: `onErrorReturn`/`onErrorResume`/`delayEach` are not
/// kotlinx-coroutines `Flow` operators (kotlinx has `catch`/`retry`/`retryWhen`
/// for error handling and `debounce`/`sample`/`onEach`+`delay` for timing).
/// The compiler-synthesized fallback admitted them, so KSwiftK accepted code
/// that kotlinc rejects as unresolved. These calls must now produce member
/// resolution errors on every Flow receiver shape.
@Suite
struct FlowMemberAvailabilityTests {
    @Test
    func phantomFlowMembersAreRejectedOnFlowReceiver() throws {
        let expressions = [
            "f.onErrorReturn { 9 }",
            "f.onErrorResume { flowOf(0) }",
            "f.onErrorResume(flowOf(0))",
            "f.delayEach(10)",
            "flowOf(1, 2).onErrorReturn { 9 }",
            "flowOf(1).onErrorResume { flowOf(0) }",
            "flowOf(1).delayEach(10)",
            "flow { emit(1) }.delayEach(10)",
            "flow { emit(1) }.map { it }.onErrorReturn { 0 }",
            "listOf(1).asFlow().delayEach(5)",
        ]
        let sources = expressions.enumerated().map { index, expression in
            """
            package rejected\(index)
            import kotlinx.coroutines.flow.*
            fun probe(f: Flow<Int>) {
                \(expression)
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected rejection of \(expressions[index])")
                #expect(
                    errors.contains { [
                        "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0022", "KSWIFTK-SEMA-0023",
                        "KSWIFTK-SEMA-0024", "KSWIFTK-TYPE-0001",
                    ].contains($0.code) },
                    "Expected member resolution diagnostic for \(expressions[index]), got \(errors)"
                )
            }
        }
    }

    @Test
    func realFlowOperatorsRemainAvailable() throws {
        let source = """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*
        fun failOnTwo(value: Int): Int {
            if (value == 2) throw RuntimeException("boom")
            return value
        }
        fun main() {
            runBlocking {
                val f: Flow<Int> = flowOf(1, 2, 3)
                val mapped = f.map { it * 2 }
                val filtered = f.filter { it > 1 }
                val taken = f.take(2)
                val caught = flow { emit(1); emit(2) }
                    .map(::failOnTwo)
                    .catch { _: Throwable -> println(-1) }
                val retried = flow { emit(1) }.retry(1)
                val retriedWhen = flow { emit(7) }
                    .map(::failOnTwo)
                    .retryWhen { _: Throwable, attempt: Long -> attempt < 1L }
                println(mapped.toList())
                println(filtered.toList())
                println(taken.toList())
                println(caught.toList())
                println(retried.toList())
                println(retriedWhen.toList())
                println(f.first())
                f.collect { println(it) }
            }
        }
        """
        _ = try semaContext(from: source, includeStdlib: true)
    }
}

/// KUU-2787: `val xs: List<Int> = ints.fold(emptyList()) { acc, x -> acc + x }`
/// fixed the accumulator `R` to the initial value's `List<Nothing>` and pinned
/// the lambda body's expected type to it, so `acc + x` failed with
/// KSWIFTK-TYPE-0001. With a class-typed expected type, an initial type with
/// uninferred (`Nothing`) arguments now widens to the lambda's result type, as
/// kotlinc's `R :> initial, R :> lambda result` constraint system does. kotlinc
/// still rejects the call when nothing constrains `R`, so that case must too.
@Suite
struct FoldUninferredAccumulatorInferenceTests {
    @Test func testFoldWithEmptyListInitialWidensToExpectedTypeAndLambdaResult() throws {
        let source = """
        fun openDoors(doors: List<Boolean>): List<Int> =
            doors.foldIndexed(emptyList()) { i, acc, door -> if (door) acc + (i + 1) else acc }

        fun main() {
            val expected: List<Int> = listOf(1, 2, 3).fold(emptyList()) { acc, x -> acc + x }
            val explicit = listOf(1, 2, 3).fold(emptyList<Int>()) { acc, x -> acc + x }
            val total: Int = expected.sum() + explicit.sum() + openDoors(listOf(true, false)).sum()
            println(total)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
            #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            var foldCount = 0
            var indexedCount = 0
            for index in ast.arena.exprs.indices {
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      ["fold", "foldIndexed"].contains(ctx.interner.resolve(name))
                else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
                #expect(selected.fqName == ["kotlin", "collections", ctx.interner.resolve(name)].map(ctx.interner.intern))
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                #expect(binding.parameterMapping == [0: 0, 1: 1])
                let resultType = try #require(sema.bindings.exprType(for: id))
                guard case let .classType(result) = sema.types.kind(of: resultType) else {
                    Issue.record("Expected the inferred fold result to be a List")
                    continue
                }
                #expect(sema.symbols.symbol(result.classSymbol)?.fqName == ["kotlin", "collections", "List"].map(ctx.interner.intern))
                #expect(result.args.first?.projectionComponents.type == sema.types.intType)
                if ctx.interner.resolve(name) == "foldIndexed" {
                    indexedCount += 1
                } else {
                    foldCount += 1
                }
            }
            #expect(foldCount == 2)
            #expect(indexedCount == 1)
        }
    }

    @Test func testFoldWithEmptyListInitialStillRejectsMismatchedExpectedType() throws {
        let source = """
        fun main() {
            val wrong: List<String> = listOf(1, 2, 3).fold(emptyList()) { acc, x -> acc + x }
            println(wrong)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "Expected List<Int> accumulator to be rejected for List<String>")
        }
    }

    @Test func testFoldWithEmptyListInitialWithoutExpectedTypeStaysRejectedLikeKotlinc() throws {
        let source = """
        fun main() {
            val unconstrained = listOf(1, 2, 3).fold(emptyList()) { acc, x -> acc + x }
            println(unconstrained)
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError, "kotlinc rejects fold(emptyList()) with no expected type")
        }
    }
}

@Suite
struct FilterIsInstanceToInferenceTests {
    @Test
    func explicitReifiedArgumentMustFitDestination() throws {
        let path = "/filter-is-instance-to/incompatible.kt"
        let source = """
        fun reject(mixed: Iterable<Any?>, destination: MutableList<Int>) {
            mixed.filterIsInstanceTo<String, MutableList<Int>>(destination = destination)
        }
        """
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)

        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" },
            "Expected String to be rejected by the Int-only destination: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func bareCollectionTypesDoNotInventTheExtension() throws {
        let path = "/filter-is-instance-to/unavailable.kt"
        let source = """
        fun broken(input: Iterable<Any?>, output: MutableList<Int>) {
            input.filterIsInstanceTo(output)
        }
        """
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)

        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
            "Expected an unresolved member diagnostic without a stdlib declaration: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func emptyDestinationWithoutTypeContextFailsInference() throws {
        let path = "/filter-is-instance-to/inference.kt"
        let source = """
        fun main() {
            val values = listOf(1, "a", 2)
            println(values.filterIsInstanceTo(mutableListOf()))
        }
        """
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))

        try runSema(ctx)

        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" },
            "Expected type inference to reject an untyped empty destination: \(ctx.diagnostics.diagnostics)"
        )
    }
}
#endif
