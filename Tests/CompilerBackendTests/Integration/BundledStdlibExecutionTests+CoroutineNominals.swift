import Testing
import Foundation
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport

extension BundledStdlibExecutionTests {
    @Test(arguments: [true])
    func testNativeDispatcherGetUsesSourceDefault(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.*
            import kotlinx.coroutines.*
            object MissingKey : CoroutineContext.Key<CoroutineContext.Element>
            @OptIn(ExperimentalStdlibApi::class)
            object DispatcherKey : AbstractCoroutineContextKey<ContinuationInterceptor, ContinuationInterceptor>(
                ContinuationInterceptor.Key, { element: CoroutineContext.Element -> if (element === Dispatchers.Default) Dispatchers.Default else null }
            )
            class CustomInterceptor : ContinuationInterceptor {
                override val key: CoroutineContext.Key<*> get() = ContinuationInterceptor.Key
                override fun <T> interceptContinuation(c: Continuation<T>): Continuation<T> = c
                override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? {
                    println("override")
                    return null
                }
            }
            class CustomDispatcher : CoroutineDispatcher() {
                override fun <T> interceptContinuation(c: Continuation<T>): Continuation<T> = c
                override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? {
                    println("dispatcher override")
                    return null
                }
            }
            @OptIn(ExperimentalStdlibApi::class)
            fun main() {
                println(Dispatchers.Default[MissingKey] == null)
                println(Dispatchers.Main[MissingKey] == null)
                val interceptor: ContinuationInterceptor = Dispatchers.Default
                println(interceptor[ContinuationInterceptor.Key] === interceptor)
                println(Dispatchers.Default[DispatcherKey] === Dispatchers.Default)
                println(interceptor.minusKey(DispatcherKey) === EmptyCoroutineContext)
                val custom: ContinuationInterceptor = CustomInterceptor()
                println(custom[MissingKey] == null)
                val customDispatcher: CoroutineDispatcher = CustomDispatcher()
                println(customDispatcher[MissingKey] == null)
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\ntrue\noverride\ntrue\ndispatcher override\ntrue\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func testScopeBuilderReceiverFunctionValues() throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_scope_receiver_function_values.kt", file: #filePath),
            expectedOutput: "23\n23\nnull\nnull\ncaptured\ntrue\n26\ncaptured\ntrue\n30\n11\n7\n11\ncaptured\ncaptured\n"
        )
    }

    @Test
    func testRunTestExecutesBodyAndReturnsToCallerForKUU4425() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.ExperimentalCoroutinesApi
            import kotlinx.coroutines.test.*

            @OptIn(ExperimentalCoroutinesApi::class)
            fun main() {
                runTest { println("in test") }
                println("after")
            }
            """,
            expectedOutput: "in test\nafter\n"
        )
    }

    @Test
    func testRunTestChildDelayUsesVirtualTime() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.test.*

            @OptIn(ExperimentalCoroutinesApi::class)
            fun main() {
                runTest {
                    println("in-test")
                    println(currentTime)
                    launch { delay(10000); println("delayed") }
                    advanceTimeBy(5000)
                    println("t=$currentTime")
                    advanceUntilIdle()
                    println("idle t=$currentTime")
                }
                runTest {
                    val testScope = this
                    launch { delay(10000); println("auto t=${testScope.currentTime}") }
                }
                runTest {
                    launch {
                        println("boundary start")
                        delay(10)
                        println("boundary endpoint")
                        delay(5)
                        println("boundary later")
                    }
                    runCurrent()
                    println("boundary before $currentTime")
                    advanceTimeBy(10)
                    println("boundary at $currentTime")
                    advanceTimeBy(0)
                    println("boundary zero $currentTime")
                    runCurrent()
                    println("boundary after runCurrent $currentTime")
                    advanceTimeBy(5)
                    println("boundary later wait $currentTime")
                    advanceUntilIdle()
                    println("boundary idle $currentTime")
                }
                println("done")
            }
            """,
            expectedOutput: """
            in-test
            0
            t=5000
            delayed
            idle t=10000
            auto t=10000
            boundary start
            boundary before 0
            boundary at 10
            boundary zero 10
            boundary endpoint
            boundary after runCurrent 10
            boundary later wait 15
            boundary later
            boundary idle 15
            done

            """,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testRunTestTimeoutEnforced() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.test.*
            import kotlin.time.Duration
            import kotlin.time.Duration.Companion.milliseconds
            import kotlin.time.Duration.Companion.seconds

            @OptIn(ExperimentalCoroutinesApi::class)
            fun main() {
                // Body suspended forever: watchdog cancels it and reports
                // the timeout as an AssertionError-family failure.
                try {
                    runTest(timeout = 50.milliseconds) { awaitCancellation() }
                    println("FAIL-1")
                } catch (e: AssertionError) {
                    println("timeout-1")
                    println(e.message?.startsWith("After waiting for 50ms, the test body") == true)
                }
                // A child still active at fire time is listed in the
                // diagnostic (the @hex identity is not stable to compare).
                try {
                    runTest(timeout = 50.milliseconds) {
                        launch { awaitCancellation() }
                    }
                    println("FAIL-2")
                } catch (e: AssertionError) {
                    println("timeout-2")
                    println(e.message?.contains("active child jobs") == true)
                    println(e.message?.contains("StandaloneCoroutine") == true)
                }
                // Virtual-time delay completes far under the real budget.
                runTest(timeout = 500.milliseconds) {
                    delay(10000)
                    println("virtual-done")
                }
                // Non-positive timeout: upstream never enforces it either.
                runTest(timeout = 0.milliseconds) { println("zero-done") }
                // Duration.INFINITE disables the watchdog.
                runTest(timeout = Duration.INFINITE) {
                    delay(5)
                    println("inf-done")
                }
                // A body failure surfacing before any expiry is preserved.
                try {
                    runTest(timeout = 10.seconds) { throw IllegalStateException("boom") }
                    println("FAIL-3")
                } catch (e: IllegalStateException) {
                    println("body-fail " + e.message)
                }
                println("done")
            }
            """,
            expectedOutput: "timeout-1\ntrue\ntimeout-2\ntrue\ntrue\nvirtual-done\nzero-done\ninf-done\nbody-fail boom\ndone\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [true])
    func testTestSchedulerLongClockABI(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.ExperimentalCoroutinesApi
            import kotlinx.coroutines.test.TestScope
            import kotlinx.coroutines.test.TestCoroutineScheduler
            import kotlinx.coroutines.test.advanceTimeBy
            import kotlinx.coroutines.test.currentTime
            import kotlinx.coroutines.test.currentTime as clock

            @OptIn(ExperimentalCoroutinesApi::class)
            fun TestScope.implicitClock(): Long = clock
            @OptIn(ExperimentalCoroutinesApi::class)
            fun TestScope.captureClock(): () -> Long = { clock }
            @OptIn(ExperimentalCoroutinesApi::class)
            fun safeClock(scope: TestScope?): Long? = scope?.clock
            @OptIn(ExperimentalCoroutinesApi::class)
            fun readScheduler(scheduler: TestCoroutineScheduler): Long = scheduler.currentTime
            @OptIn(ExperimentalCoroutinesApi::class)
            fun safeScheduler(scheduler: TestCoroutineScheduler?): Long? = scheduler?.currentTime
            @OptIn(ExperimentalCoroutinesApi::class)
            fun schedulerClock(): (TestCoroutineScheduler) -> Long = TestCoroutineScheduler::currentTime

            @OptIn(ExperimentalCoroutinesApi::class)
            fun main() {
                val scope = TestScope()
                val captured = scope.captureClock()
                println(scope.currentTime)
                println(scope.clock)
                scope.testScheduler.advanceTimeBy(4294967296L)
                println(readScheduler(scope.testScheduler))
                println(scope.currentTime)
                println(scope.implicitClock())
                println(captured())
                println(safeClock(scope))
                println(safeClock(null))
                println(safeScheduler(scope.testScheduler))
                println(safeScheduler(null))
                println(schedulerClock()(scope.testScheduler))
            }
            """,
            expectedOutput: "0\n0\n4294967296\n4294967296\n4294967296\n4294967296\n4294967296\nnull\n4294967296\nnull\n4294967296\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test
    func testMainDispatcherNominalAndImmediate() throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.*
            import kotlinx.coroutines.*

            class CustomDispatcher : MainCoroutineDispatcher() {
                override val immediate: MainCoroutineDispatcher
                    get() { println("custom immediate"); return this }
                override fun <T> interceptContinuation(c: Continuation<T>): Continuation<T> = c
            }
            class ThrowingDispatcher : MainCoroutineDispatcher() {
                override val immediate: MainCoroutineDispatcher
                    get() = throw IllegalArgumentException("getter failure")
                override fun <T> interceptContinuation(c: Continuation<T>): Continuation<T> = c
            }
            fun main() {
                val main: MainCoroutineDispatcher = Dispatchers.Main
                println(main.immediate === main)
                println(main.limitedParallelism(1) === main)
                try { main.limitedParallelism(0) } catch (e: IllegalArgumentException) { println("invalid parallelism") }
                val custom: MainCoroutineDispatcher = CustomDispatcher()
                println(custom.immediate === custom)
                val throwing: MainCoroutineDispatcher = ThrowingDispatcher()
                try { throwing.immediate } catch (e: IllegalArgumentException) { println("caught getter") }
            }
            """,
            expectedOutput: "false\ntrue\ninvalid parallelism\ncustom immediate\ntrue\ncaught getter\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [true])
    func testCoroutineNominalsPreserveJobBridges(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*

            fun main() = runBlocking {
                val job: CompletableJob = Job()
                println(job.isActive)
                println(job.complete())
                job.join()
                println(job.isCompleted)
                println(job.complete())
                val failed: CompletableJob = Job()
                println(failed.completeExceptionally(Exception("failed")))
                println(failed.isCancelled)
                val supervisor: CompletableJob = SupervisorJob()
                supervisor.cancel()
                println(supervisor.isCancelled)
                val deferred = async { 42 }
                println(deferred.await())
                val child: Job = deferred
                child.join()
                println(child.isCompleted)
                val local = JobImpl()
                println(local.isActive)
                println(local.complete())
                println(local.isCompleted)
                val handle: ChildHandle = NonDisposableHandle
                println(handle.parent == null)
                println(handle.childCancelled(Exception("child")))
                handle.dispose()
            }
            """,
            expectedOutput: "true\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\n42\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}


@Suite
struct DeferredContextualProjectionTests {
    @Test(arguments: [false, true])
    func expectedElementPreservesProjectionAndAbsentCases(imported: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("DeferredProvider.kklib")
        let providerPath = "/virtual/deferred-provider.kt"
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: [providerPath],
                moduleName: "DeferredProvider", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: providerPath, contents: Data("""
                package probe
                import kotlinx.coroutines.Deferred
                fun echo(value:Deferred<Int>):Deferred<Int> = value
                """.utf8))
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError)
            try CodegenPhase().run(producer)
            try #require(!producer.diagnostics.hasError)
        }
        let source = """
            package probe
            import kotlinx.coroutines.Deferred
            import kotlinx.coroutines.async
            fun direct() = async { 1 }
            fun contextual():Deferred<String> = async { "x" }
            fun projected():Deferred<out String> = async { "x" }
            fun nullable():Deferred<String?> = async { null }
            """
        let path = "/virtual/deferred-consumer.kt"
        let ctx = CompilerTestSupport.makeCompilationContext(inputs: [path],
            searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let types = sema.types
        let interner = ctx.interner
        let deferred = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "Deferred"].map(interner.intern)))
        let channel = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "channels", "Channel"].map(interner.intern)))
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        let rows: [(TypeArg, TypeID?)] = [
            (.invariant(types.intType), types.intType),
            (.out(types.stringType), types.stringType),
            (.in(types.nullableAnyType), types.nullableAnyType),
            (.star, nil), (.invariant(types.nothingType), types.nothingType),
            (.invariant(types.errorType), types.errorType),
        ]
        for (argument, element) in rows {
            for nullability: Nullability in [.nonNull, .nullable] {
                let expected = types.make(.classType(ClassType(classSymbol: deferred, args: [argument], nullability: nullability)))
                #expect(driver.callChecker.deferredExpectedElementType(expected, sema: sema, interner: interner) == element)
            }
        }
        for absent: TypeID? in [nil, types.stringType, types.errorType,
                types.make(.classType(ClassType(classSymbol: channel, args: [.invariant(types.intType)], nullability: .nonNull))),
                types.make(.classType(ClassType(classSymbol: deferred, args: [], nullability: .nonNull)))] {
            #expect(driver.callChecker.deferredExpectedElementType(absent, sema: sema, interner: interner) == nil)
        }
        let calls = sema.bindings.callBindings.filter { _, binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == ["kotlinx", "coroutines", "async"].map(interner.intern)
        }
        #expect(calls.count == 4)
        let arguments = calls.compactMap { expr, _ -> TypeArg? in
            guard let result = sema.bindings.exprType(for: expr),
                  case let .classType(nominal) = types.kind(of: result), nominal.classSymbol == deferred
            else { return nil }
            return nominal.args.first
        }
        #expect(arguments.filter { $0 == .out(types.intType) }.count == 1)
        #expect(arguments.filter { $0 == .out(types.stringType) }.count == 2)
        #expect(arguments.filter { $0 == .out(types.nullableNothingType) }.count == 1)
    }
}
