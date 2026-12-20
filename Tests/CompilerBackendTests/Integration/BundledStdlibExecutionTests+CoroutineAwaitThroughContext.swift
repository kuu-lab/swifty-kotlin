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

#endif
