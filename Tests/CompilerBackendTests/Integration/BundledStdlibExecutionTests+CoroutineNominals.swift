import Testing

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
