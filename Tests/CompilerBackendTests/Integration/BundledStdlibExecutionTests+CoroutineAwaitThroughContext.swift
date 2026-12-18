#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    /// The trailing `println("done")` is load-bearing, not decoration (the
    /// same reason every coroutine case in Tests/SharedFixtures/Kotlin ends with one):
    /// `coroutineScope` returns `Any` here, so without it the `try`/`catch`
    /// would be the block's value and `main` would return `Any` instead of
    /// `Unit`. kswiftc then uses that value as the process exit code -- for a
    /// boxed value the low pointer byte, which varies per run. That is a
    /// separate pre-existing defect (it reproduces with plain `a.await()` and
    /// no `awaitAll` at all), so this test deliberately keeps `main`
    /// `Unit`-valued rather than depending on it.
    @Test
    func testCollectionAwaitAllAndJoinAllResolveAndRun() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*

            suspend fun boom(): Int {
                throw RuntimeException("boom")
            }

            fun main() = runBlocking {
                val ds = listOf(async { 1 }, async { 2 }, async { 3 })
                println(ds.awaitAll().sum())

                var counter = 0
                val js = listOf(launch { counter += 1 }, launch { counter += 10 })
                js.joinAll()
                println(counter)

                try {
                    coroutineScope {
                        listOf(async { 10 }, async { boom() }).awaitAll()
                    }
                } catch (e: Throwable) {
                    println(e.message)
                }
                println("done")
            }
            """,
            expectedOutput: "6\n11\nboom\ndone\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCoroutineCancellationMessagesMatchKotlin() throws {
        try compileAndRunKotlin(
            diffCaseSource("kuu1425_coroutine_cancellation_messages.kt", file: #filePath),
            expectedOutput: "DeferredCoroutine was cancelled\nDeferredCoroutine was cancelled\nBlockingCoroutine is cancelling\n",
            moduleName: "KUU1425CoroutineCancellationMessages",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func coroutineContextGetQueriesRightmostElementFirst() throws {
        try compileAndRunKotlin(
            """
            import kotlin.coroutines.*
            import kotlinx.coroutines.CoroutineName

            object LeftKey : CoroutineContext.Key<RoutedElement>
            object RightKey : CoroutineContext.Key<RoutedElement>
            object AliasKey : CoroutineContext.Key<RoutedElement>
            object FailingKey : CoroutineContext.Key<RoutedElement>
            object MissingKey : CoroutineContext.Key<RoutedElement>

            class RoutedElement(
                ownKey: CoroutineContext.Key<RoutedElement>,
                private val failure: IllegalStateException?
            ) : AbstractCoroutineContextElement(ownKey) {
                @Suppress("UNCHECKED_CAST")
                override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? {
                    if (key === FailingKey && failure != null) throw failure
                    if (key === AliasKey) return this as E
                    return super.get(key)
                }
            }

            fun main() {
                val failure = IllegalStateException("lookup failed")
                val left = RoutedElement(LeftKey, null)
                val right = RoutedElement(RightKey, failure)
                val mixed: CoroutineContext = CoroutineName("control") + left + right
                println(left[AliasKey] === left)
                println(mixed[AliasKey] === right)
                println(mixed[LeftKey] === left)
                println(mixed[RightKey] === right)
                println(mixed[CoroutineName]?.name)
                println(mixed[MissingKey] == null)
                try {
                    println(mixed[FailingKey])
                } catch (caught: IllegalStateException) {
                    println(caught === failure)
                }
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\ncontrol\ntrue\ntrue\n",
            moduleName: "CoroutineContextOrderedAliasLookup",
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
