import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func combineWaitsForOtherSourcesAfterAnEmptySourceCompletes(artifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.flow.*

            fun main() = runBlocking<Unit> {
                val started = CompletableDeferred<Unit>()
                val release = CompletableDeferred<Unit>()
                val emitted = CompletableDeferred<Unit>()
                val cleanup = CompletableDeferred<Unit>()
                val idle = flow {
                    try {
                        started.complete(Unit)
                        release.await()
                        emit(31)
                        emitted.complete(Unit)
                    } finally {
                        cleanup.complete(Unit)
                    }
                }
                val empty = flow<Int> {
                    started.await()
                }
                val combined = async {
                    combine(empty, idle) { _, _ -> error("an empty source cannot provide a value") }.toList()
                }
                started.await()
                println(withTimeoutOrNull(2000L) { combined.await() } == null)
                release.complete(Unit)
                println(withTimeout(8000L) { combined.await() }.isEmpty())
                println(emitted.isCompleted)
                println(cleanup.isCompleted)

                val leftSent = CompletableDeferred<Unit>()
                val firstPair = CompletableDeferred<Unit>()
                val left = flow {
                    emit(1)
                    leftSent.complete(Unit)
                }
                val right = flow {
                    leftSent.await()
                    check(!firstPair.isCompleted)
                    emit(2)
                    firstPair.await()
                    emit(3)
                }
                println(withTimeout(8000L) {
                    combine(left, right) { a, b -> a + b }.onEach { firstPair.complete(Unit) }.toList()
                })

                val seenPair = CompletableDeferred<Unit>()
                val failureCleanup = CompletableDeferred<Unit>()
                val failure = IllegalStateException("upstream")
                val live = flow {
                    try {
                        emit(10)
                        awaitCancellation()
                    } finally {
                        failureCleanup.complete(Unit)
                    }
                }
                val fails = flow {
                    emit(7)
                    seenPair.await()
                    throw failure
                }
                try {
                    withTimeout(8000L) {
                        combine(live, fails) { a, b -> a + b }.collect {
                            println(it)
                            seenPair.complete(Unit)
                        }
                    }
                } catch (caught: IllegalStateException) {
                    println(caught === failure)
                }
                println(failureCleanup.isCompleted)
            }
            """,
            expectedOutput: "true\ntrue\ntrue\ntrue\n[3, 4]\n17\ntrue\ntrue\n",
            moduleName: "FlowCombineEmptySourceCompletion",
            allowDefaultStdlibLibrary: artifact
        )
    }
}
