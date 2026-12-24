import Testing

extension BundledStdlibExecutionTests {

    @Test
    func testSharedFlowCollectThroughErasedFlow() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.runBlocking
            import kotlinx.coroutines.flow.*

            class ProbeShared : SharedFlow<Int> {
                override val replayCache: List<Int> get() = listOf(4)
                override suspend fun collect(collector: suspend (Int) -> Unit) {
                    collector(4)
                }
            }

            fun main() = runBlocking {
                val erased: Flow<Int> = ProbeShared()
                erased.collect { println(it) }
                erased.collect { println(it) }
                val shared = MutableSharedFlow<Int>(2)
                shared.tryEmit(1)
                val subscribed: Flow<Int> = shared.onSubscription { emit(0) }
                subscribed.take(2).collect { println(it) }
                subscribed.take(2).collect { println(it) }
            }
            """,
            expectedOutput: "4\n4\n0\n1\n0\n1\n",
            allowDefaultStdlibLibrary: true
        )
    }
}
