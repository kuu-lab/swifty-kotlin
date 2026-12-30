#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite(.serialized)
struct FlowSemaTests {

    // MARK: - Shared Sema contexts

    private static let cleanSources: [String] = [
        """
        package sample0
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.map
        fun main() {
            runBlocking {
                flow {
                    emit(1)
                    emit(2)
                }.map { it * 2 }
                    .collect { println(it) }
            }
        }
        """,
        """
        package sample1
        fun main() {
            runBlocking {
                println(1)
            }
        }
        """,
        """
        package sample2
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.map
        fun twice(x: Int): Int = x * 2

        fun main() {
            runBlocking {
                flow {
                    emit(1)
                    emit(2)
                }.map(::twice)
                    .collect { println(it) }
            }
        }
        """,
        """
        package sample3
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.map
        fun main() {
            runBlocking {
                val stream = flow {
                    emit(1)
                    emit(2)
                }.map { it * 2 }
                stream.collect { println(it) }
                stream.collect { println(it) }
            }
        }
        """,
        """
        package sample4
        fun flow(block: () -> Int): Int = block()

        fun main() {
            val x: Int = flow { 1 }
            println(x)
        }
        """,
        """
        package sample5
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        fun main() {
            runBlocking {
                val f = flow { emit(1) }
                f.collect { println(it) }
            }
        }
        """,
        """
        package sample6
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.map
        fun main() {
            runBlocking {
                val mapped = flow { emit(1) }.map { it * 2 }
                mapped.collect { println(it) }
            }
        }
        """,
        """
        package sample7
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.filter
        fun main() {
            runBlocking {
                val f = flow { emit(1); emit(2) }.filter { it > 1 }
                f.collect { println(it) }
            }
        }
        """,
        """
        package sample8
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.take
        fun main() {
            runBlocking {
                val taken = flow { emit(1); emit(2); emit(3) }.take(2)
                taken.collect { println(it) }
            }
        }
        """,
        """
        package sample9
        import kotlinx.coroutines.*
        import kotlinx.coroutines.flow.*

        fun main() {
            runBlocking {
                flowOf(1, 2, 3).collect { println(it) }
                emptyFlow<Int>().collect { println(it) }
                listOf(1, 2, 3).asFlow().collect { println(it) }
            }
        }
        """,
        """
        package sample10
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.map
        import kotlinx.coroutines.flow.catch
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.retry
        import kotlinx.coroutines.flow.retryWhen
        import kotlinx.coroutines.flow.toList
        fun failOnTwo(value: Int): Int {
            if (value == 2) throw RuntimeException("boom")
            return value
        }

        fun failAlways(value: Int): Int {
            throw RuntimeException("retry")
        }

        fun main() {
            runBlocking {
                flow {
                    emit(1)
                    emit(2)
                }.map(::failOnTwo)
                    .catch { _: Throwable -> println(-1) }
                    .collect { value: Int -> println(value) }

                val retried = flow {
                    emit(10)
                    emit(20)
                }.map(::failOnTwo)
                    .retry(1)
                println(retried.toList())

                val retriedWhen = flow {
                    emit(7)
                }.map(::failAlways)
                    .retryWhen { _: Throwable, attempt: Long -> attempt < 1L }
                println(retriedWhen.toList())
            }
        }
        """,
        """
        package sample11
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.collect
        fun main() {
            runBlocking {
                flow {
                    val emit = { x: Int -> x + 1 }
                    val y: Int = emit(1)
                    println(y)
                }.collect { println(it) }
            }
        }
        """,
        """
        package sample12
        import kotlinx.coroutines.runBlocking
        import kotlinx.coroutines.flow.flow
        import kotlinx.coroutines.flow.filter
        import kotlinx.coroutines.flow.first
        import kotlinx.coroutines.flow.map
        import kotlinx.coroutines.flow.fold
        import kotlinx.coroutines.flow.reduce
        import kotlinx.coroutines.flow.take
        import kotlinx.coroutines.flow.toList

        fun main() {
            runBlocking {
                val source = flow { emit(1); emit(2) }
                source.map { it + 1 }
                    .filter { it > 1 }
                    .take(1)
                    .toList()
                source.first()
                source.fold(0) { acc, value -> acc + value }
                source.reduce { acc, value -> acc + value }
            }
        }
        """
    ]

    private static let errorSources: [String] = [
        """
        package sample0
        fun main() {
            val value: Any = 1
            value.map { it }
        }
        """
    ]

    private static nonisolated(unsafe) var _cleanCtx: CompilationContext?
    private static nonisolated(unsafe) var _errorCtx: CompilationContext?

    private func cleanCtx() throws -> CompilationContext {
        if let cached = Self._cleanCtx { return cached }
        let ctx = try semaContext(from: Self.cleanSources, includeStdlib: true)
        Self._cleanCtx = ctx
        return ctx
    }

    private func errorCtx() throws -> CompilationContext {
        if let cached = Self._errorCtx { return cached }
        let ctx = try semaContext(from: Self.errorSources, expecting: [.error(atLeast: true)], includeStdlib: true)
        Self._errorCtx = ctx
        return ctx
    }

    @Test func testFlowStoredInLocalVariableKeepsFlowReceiverTyping() throws {
        let ctx = try cleanCtx()

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0023", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }

    @Test func testFlowFallbackDoesNotApplyToArbitraryAnyReceiver() throws {
        let ctx = try errorCtx()

        let hasExpectedDiagnostic = ctx.diagnostics.diagnostics.contains(where: {
            ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024"].contains($0.code)
        })
        #expect(
            hasExpectedDiagnostic,
            "Expected unresolved member diagnostic for non-flow Any receiver. Got: \(ctx.diagnostics.diagnostics.map(\.code))"
        )
    }

    // MARK: - TYPE-113: Flow<T> type preservation tests

    @Test func testFlowBuilderExprTypeIsFlowClassType() throws {
        let ctx = try cleanCtx()
        let sema = try #require(ctx.sema)

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

        // Find the flow expression and verify its type is Flow<...> (a classType),
        // not Any.
        let flowExprs = sema.bindings.flowExprIDs
        #expect(!flowExprs.isEmpty, "Should have at least one flow expression")

        for flowExpr in flowExprs {
            guard let exprType = sema.bindings.exprType(for: flowExpr) else { continue }
            // The expression type should NOT be anyType or nullableAnyType
            #expect(exprType != sema.types.anyType,
                "Flow expression type should not be erased to Any")
            #expect(exprType != sema.types.nullableAnyType,
                "Flow expression type should not be erased to Any?")
            // It should be a classType (Flow<...>)
            if case .classType(let classType) = sema.types.kind(of: exprType) {
                let symbol = sema.symbols.symbol(classType.classSymbol)
                let name = symbol.map { ctx.interner.resolve($0.name) }
                #expect(name == "Flow", "Flow expression should have Flow class type")
                #expect(!classType.args.isEmpty, "Flow type should have type arguments")
            }
        }
    }

    @Test func testFlowMapResultTypeIsFlowClassType() throws {
        let ctx = try cleanCtx()
        let sema = try #require(ctx.sema)

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

        // The map result should also be a flow expression with a non-Any type
        let flowExprs = sema.bindings.flowExprIDs
        #expect(flowExprs.count >= 2,
            "Should have flow builder + map as flow expressions")

        for flowExpr in flowExprs {
            guard let exprType = sema.bindings.exprType(for: flowExpr) else { continue }
            #expect(exprType != sema.types.anyType,
                "Flow chain result should not be erased to Any")
        }
    }

    @Test func testFlowFilterPreservesElementType() throws {
        let ctx = try cleanCtx()

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

        let sema = try #require(ctx.sema)
        let flowExprs = sema.bindings.flowExprIDs
        #expect(flowExprs.count >= 2,
            "Should have flow builder + filter as flow expressions")
        // At least one flow expression (the filter result) should track element type
        let exprsWithElementType = flowExprs.filter { sema.bindings.flowElementType(forExpr: $0) != nil }
        #expect(!exprsWithElementType.isEmpty,
            "At least one flow expression should track element type after filter")
    }

    @Test func testFlowTakeResultTypeIsFlowClassType() throws {
        let ctx = try cleanCtx()
        let sema = try #require(ctx.sema)

        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

        let flowExprs = sema.bindings.flowExprIDs
        for flowExpr in flowExprs {
            guard let exprType = sema.bindings.exprType(for: flowExpr) else { continue }
            #expect(exprType != sema.types.anyType,
                "Flow.take() result should not be erased to Any")
        }
    }

    @Test func testBundledFlowOperatorsWinOverIntrinsicFallback() throws {
        let ctx = try cleanCtx()
        let sema = try #require(ctx.sema)
        let migratedOperators: Set = ["map", "filter", "take", "toList", "first", "fold", "reduce"]

        let chosenCallees = sema.bindings.callBindings.values.compactMap(\.chosenCallee).filter { callee in
            guard let symbol = sema.symbols.symbol(callee) else { return false }
            let fqName = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            return migratedOperators.contains(ctx.interner.resolve(symbol.name))
                && fqName.hasPrefix("kotlinx.coroutines.flow.")
        }
        let chosenNames = Set(chosenCallees.compactMap { callee in
            sema.symbols.symbol(callee).map { ctx.interner.resolve($0.name) }
        })
        #expect(migratedOperators.isSubset(of: chosenNames),
            "Expected every migrated Flow operator to be bound to bundled Kotlin")
        for callee in chosenCallees {
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(CallLowerer.isSourceBackedLinkName(sema.symbols.externalLinkName(for: callee)))
        }
    }

    @Test func testFlowErrorHandlingMembersTypeCheck() throws {
        let ctx = try cleanCtx()

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test func testProduceNestedLambdaParameterTypesInsideRunBlocking() throws {
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.channels.*
        import kotlinx.coroutines.flow.*

        fun main() = runBlocking {
            val source = flowOf(4, 5, 6)
            val v = "outer"
            val it = "outer implicit"
            val ch = produce { source.collect { v -> send(v) } }
            val implicit = produce { source.collect { send(it) } }
            val scoped = produce {
                val v = 7
                if (v > 0) send(v) else send(0)
                for (i in 1..2) send(i)
            }
        }
        """,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let produceCalls = ast.arena.exprs.enumerated().compactMap { index, expr -> ExprID? in
            guard case let .call(callee, _, _, range) = expr,
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == KnownCompilerNames(interner: ctx.interner).produce
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(produceCalls.count == 3)
        for call in produceCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.substitutedTypeArguments == [sema.types.intType])
            let resultType = try #require(sema.bindings.exprType(for: call))
            guard case let .classType(channelType) = sema.types.kind(of: resultType) else {
                Issue.record("Expected the inferred produce result to be a channel")
                continue
            }
            #expect(channelType.args == [.invariant(sema.types.intType)])
        }
    }

    // KUU-4045: the bundled `suspend fun Flow<*>.collect()` terminal must
    // resolve for `Flow<T>` and `Flow<*>` receivers alike, and the inline
    // multi-emit `flow { }` builder chain must keep its inferred element type.
    @Test func testFlowNoArgCollectTerminalResolves() throws {
        let ctx = try semaContext(
            from: [
            """
            package flow_noarg_collect
            import kotlinx.coroutines.*
            import kotlinx.coroutines.flow.*

            suspend fun drainStar(stream: Flow<*>) {
                stream.collect()
            }

            fun main() {
                runBlocking {
                    flow { emit(1); emit(2) }.collect()
                    flowOf(1).onEach { println(it) }.collect()
                    flow { emit(1); emit(2) }.collect { println(it) }
                    drainStar(flowOf("x"))
                }
            }
            """
        ],
            includeStdlib: true
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)

        // Both no-arg calls must bind the source-backed bundled declaration,
        // not be left unbound for lowering to synthesize a phantom callee.
        let sema = try #require(ctx.sema)
        let bundledCollects = sema.bindings.callBindings.values.compactMap(\.chosenCallee).filter { callee in
            guard let symbol = sema.symbols.symbol(callee) else { return false }
            return ctx.interner.resolve(symbol.name) == "collect"
                && sema.symbols.isSourceBackedSymbol(callee)
        }
        #expect(bundledCollects.count >= 3,
            "Expected no-arg collect calls to bind the bundled Flow.collect declaration")
    }

    @Test func testChannelFlowAndCallbackFlowTypeCheckWithProducerScope() throws {
        let ctx = try semaContext(
            from: [
            """
            package flow_builders
            import kotlinx.coroutines.*
            import kotlinx.coroutines.flow.*

            fun main() {
                runBlocking {
                    channelFlow<Int> { send(1) }.collect { println(it) }
                    callbackFlow<Int> { trySend(1); close() }.collect { println(it) }
                }
            }
            """
        ],
            includeStdlib: true
        )
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0023", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
    }

    @Test func testIsCheckResolvesSourceInternalChannelFlowOverBundledStdlibClass() throws {
        // KUU-4256: the bundled stdlib used to declare `internal class
        // ChannelFlow` in `kotlinx.coroutines.flow`. An unqualified
        // `ChannelFlow` inside `package kotlinx.coroutines.flow` then bound
        // to that inaccessible bundled class instead of the source-declared
        // `kotlinx.coroutines.flow.internal.ChannelFlow` reached through a
        // star import, so `this is ChannelFlow` produced no usable smart
        // cast (kotlinx-coroutines Share.kt `configureSharing`).
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let sources = [
            """
            package kotlinx.coroutines.flow.internal
            import kotlinx.coroutines.flow.Flow
            class ChannelFlow<T> : Flow<T> {
                fun dropChannelOperators(): Flow<T>? = null
            }
            """,
            """
            package kotlinx.coroutines.flow
            import kotlinx.coroutines.flow.internal.*
            fun <T> Flow<T>.probeSharing(): Flow<T>? {
                if (this is ChannelFlow) {
                    return dropChannelOperators()
                }
                return null
            }
            """
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    /// KUU-4255: a generic expected Flow result must select the imported
    /// `unsafeFlow as flow` builder over a same-package `flow` declaration.
    @Test(arguments: [false, true])
    func testGenericFlowBuilderAliasDoesNotAmbiguateFlattenConcat(includeStdlib: Bool) throws {
        let sources = [
            """
            package model

            class Flow<T>
            class Collector<T>
            fun <T> unsafeFlow(block: suspend Collector<T>.() -> Unit): Flow<T> = Flow()
            """,
            """
            package repro
            import model.Flow
            import model.Collector
            import model.unsafeFlow as flow

            fun <T> flow(block: suspend Collector<T>.() -> Unit): Flow<T> = Flow()

            fun <T> Flow<Flow<T>>.flattenConcat(): Flow<T> = flow { }
            """
        ]
        let ctx = try semaContext(from: sources, includeStdlib: includeStdlib)

        let sourceDiagnostics = diagnosticsForPath(ctx.inputPath(1), in: ctx)
        #expect(
            sourceDiagnostics.allSatisfy { $0.severity != .error },
            "\(sourceDiagnostics.filter { $0.severity == .error }.map(\.code))"
        )
        #expect(!sourceDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0003" })
        let sema = try #require(ctx.sema)
        let unsafeFlow = try #require(ctx.symbol("model.unsafeFlow"))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == unsafeFlow })
    }
}
#endif
