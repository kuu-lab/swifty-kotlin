import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func publicMergeStartsAllSourcesWithoutFlattenMergeLimit(artifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.Channel
            import kotlinx.coroutines.flow.*

            suspend fun wideMerge(iterable: Boolean): Boolean {
                val early = Channel<Unit>(16)
                val release = CompletableDeferred<Unit>()
                val inputs = mutableListOf<Flow<Int>>()
                for (index in 0 until 16) {
                    inputs.add(flow {
                        early.send(Unit)
                        release.await()
                        emit(index)
                    })
                }
                inputs.add(flow {
                    repeat(16) { early.receive() }
                    release.complete(Unit)
                    emit(16)
                })
                val result = withTimeoutOrNull(4000L) {
                    if (iterable) inputs.merge().toList() else merge(*inputs.toTypedArray()).toList()
                }
                return result?.sorted() == (0..16).toList()
            }

            @OptIn(ExperimentalCoroutinesApi::class)
            fun main() = runBlocking<Unit> {
                println(wideMerge(false))
                println(wideMerge(true))

                val ready = CompletableDeferred<Unit>()
                val cleaned = CompletableDeferred<Unit>()
                val failure = IllegalStateException("upstream")
                val parked = flow<Int> {
                    try {
                        ready.complete(Unit)
                        awaitCancellation()
                    } finally {
                        cleaned.complete(Unit)
                    }
                }
                val failing = flow<Int> {
                    ready.await()
                    throw failure
                }
                try {
                    merge(parked, failing).collect { }
                } catch (caught: IllegalStateException) {
                    println(caught === failure)
                }
                println(cleaned.isCompleted)

                println(flowOf(flowOf(0, 1), flowOf(10, 11)).flattenMerge(1).toList())
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\n[0, 1, 10, 11]\n",
            moduleName: "UnboundedFlowMerge",
            allowDefaultStdlibLibrary: artifact
        )
    }
}
