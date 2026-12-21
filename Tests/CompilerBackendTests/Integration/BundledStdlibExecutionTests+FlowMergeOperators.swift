import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testFlowMergeOperatorsCollectConcurrentlyAndLimitConcurrency() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.Channel
            import kotlinx.coroutines.channels.tryReceive
            import kotlinx.coroutines.flow.*

            fun gated(value: Int, started: Channel<Unit>, proceed: Channel<Unit>): Flow<Int> = flow {
                emit(value)
                started.send(Unit)
                proceed.receive()
                emit(value + 10)
            }

            suspend fun verifyConcurrent(
                factory: (Channel<Unit>, Channel<Unit>) -> Flow<Int>
            ): String = coroutineScope {
                val started = Channel<Unit>(0)
                val proceed = Channel<Unit>(0)
                val release = launch {
                    started.receive()
                    started.receive()
                    proceed.send(Unit)
                    proceed.send(Unit)
                }
                val values = withTimeout(2_000) { factory(started, proceed).toList() }
                release.join()
                var checksum = 0
                for (value in values) checksum += value
                "${values.size}:$checksum"
            }

            fun main() = runBlocking {
                println(verifyConcurrent { started, proceed ->
                    flowOf(gated(1, started, proceed), gated(2, started, proceed)).flattenMerge(2)
                })
                println(verifyConcurrent { started, proceed ->
                    flowOf(1, 2).flatMapMerge(2) { value -> gated(value, started, proceed) }
                })
                println(verifyConcurrent { started, proceed ->
                    listOf(gated(1, started, proceed), gated(2, started, proceed)).merge()
                })
                println(verifyConcurrent { started, proceed ->
                    merge(gated(1, started, proceed), gated(2, started, proceed))
                })

                val starts = Channel<Int>(Channel.UNLIMITED)
                val proceed = Channel<Unit>(Channel.UNLIMITED)
                var exceededLimit = false
                val limited = flowOf(1, 2, 3).flatMapMerge(2) { value ->
                    flow {
                        starts.send(value)
                        proceed.receive()
                        emit(value)
                    }
                }
                val controller = launch {
                    starts.receive()
                    starts.receive()
                    exceededLimit = starts.tryReceive().isSuccess
                    proceed.send(Unit)
                    starts.receive()
                    proceed.send(Unit)
                    proceed.send(Unit)
                }
                val limitedValues = withTimeout(2_000) { limited.toList() }
                controller.join()
                var limitedSum = 0
                for (value in limitedValues) limitedSum += value
                println("$exceededLimit:${limitedValues.size}:$limitedSum")

                val entered = Channel<Unit>(0)
                val never = Channel<Unit>(0)
                val cancelled = Channel<Unit>(Channel.UNLIMITED)
                val failing = flowOf(1, 2).flatMapMerge(2) { value ->
                    if (value == 1) {
                        flow {
                            try {
                                entered.send(Unit)
                                never.receive()
                            } finally {
                                cancelled.trySend(Unit)
                            }
                        }
                    } else {
                        flow {
                            entered.receive()
                            throw IllegalStateException("inner failed")
                        }
                    }
                }
                var failureMessage = "none"
                try {
                    withTimeout(2_000) { failing.toList() }
                } catch (failure: IllegalStateException) {
                    failureMessage = failure.message ?: "missing message"
                }
                println("$failureMessage:${cancelled.tryReceive().isSuccess}")
            }
            """,
            expectedOutput: """
            4:26
            4:26
            4:26
            4:26
            false:3:6
            inner failed:true

            """,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testFlowCombineAndZipCancellation() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.runBlocking
            import kotlinx.coroutines.flow.*

            fun main() = runBlocking {
                var infinitePeerCancelled = false
                val infiniteFlow = flow<Int> {
                    try {
                        while (true) emit(1)
                    } finally {
                        infinitePeerCancelled = true
                    }
                }

                println(infiniteFlow.zip(flowOf(10, 20)) { left, right -> left + right }.toList())
                println(infinitePeerCancelled)
                infinitePeerCancelled = false
                println(flowOf(100, 200).zip(infiniteFlow) { left, right -> left + right }.toList())
                println(infinitePeerCancelled)
                infinitePeerCancelled = false
                println(infiniteFlow.combine(flowOf(10)) { left, right -> left + right }.take(3).toList())
                println(infinitePeerCancelled)
                infinitePeerCancelled = false
                println(infiniteFlow.combine(emptyFlow<Int>()) { left, right -> left + right }.toList())
                println(infinitePeerCancelled)

                infinitePeerCancelled = false
                try {
                    infiniteFlow.combine(flowOf(10)) { _, _ ->
                        throw IllegalStateException("transform")
                    }.toList()
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                println(infinitePeerCancelled)

                infinitePeerCancelled = false
                try {
                    flowOf(1, 2).zip(infiniteFlow) { _, _ ->
                        throw IllegalStateException("zip transform")
                    }.toList()
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                println(infinitePeerCancelled)
            }
            """,
            expectedOutput: "[11, 21]\ntrue\n[101, 201]\ntrue\n[11, 11, 11]\ntrue\n[]\ntrue\ntransform\ntrue\nzip transform\ntrue\n",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testFlowChunkedWindowedOperators() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.runBlocking
            import kotlinx.coroutines.flow.*

            fun main() = runBlocking {
                println(flowOf(1, 2, 3, 4, 5).chunked(2).toList())
                println(flowOf(1, 2).chunked(5).toList())
                println(emptyFlow<Int>().chunked(2).toList())
                try {
                    flowOf(1).chunked(0).toList()
                } catch (e: IllegalArgumentException) {
                    println("chunked(0)")
                }
                // KSwiftK-only compat surface (not a real upstream Flow operator):
                // semantics match kotlin.collections.Iterable.windowed.
                println(flowOf(1, 2, 3).windowed(2).toList())
                println(flowOf(1, 2, 3, 4, 5).windowed(3, step = 2, partialWindows = true).toList())
                // partialWindows defaults to false: the trailing partial window
                // [5] is dropped, matching kotlin.collections.Iterable.windowed.
                println(flowOf(1, 2, 3, 4, 5).windowed(3, step = 2) { it.sum() }.toList())
            }
            """,
            expectedOutput: """
            [[1, 2], [3, 4], [5]]
            [[1, 2]]
            []
            chunked(0)
            [[1, 2], [2, 3]]
            [[1, 2, 3], [3, 4, 5], [5]]
            [6, 12]

            """,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testFlowTimeoutAndFlowWith() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.runBlocking
            import kotlinx.coroutines.TimeoutCancellationException
            import kotlinx.coroutines.delay
            import kotlinx.coroutines.flow.*
            import kotlin.time.Duration
            import kotlin.time.Duration.Companion.milliseconds
            import kotlin.time.Duration.Companion.seconds

            fun main() = runBlocking {
                println(flowOf(1, 2).timeout(10.seconds).toList())
                try {
                    flow<Int> {
                        emit(1)
                        delay(200)
                        emit(2)
                    }.timeout(50.milliseconds).toList()
                } catch (e: TimeoutCancellationException) {
                    println("timed out")
                }
                try {
                    flowOf(1).timeout(Duration.ZERO).toList()
                } catch (e: TimeoutCancellationException) {
                    println("immediate")
                }
                // Compat pass-through: flowWith was removed upstream; in the
                // sequential cold-flow model it reduces to flowOn/this.
                println(flowOf(7).flowWith(coroutineContext).toList())
            }
            """,
            expectedOutput: """
            [1, 2]
            timed out
            immediate
            [7]

            """,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testFlowAsFlowOverloads() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.runBlocking
            import kotlinx.coroutines.flow.*

            fun main() = runBlocking {
                println(intArrayOf(1, 2).asFlow().toList())
                println(intArrayOf(1, 2).asFlow().map { it * 10 }.toList())
                println(longArrayOf(3L, 4L).asFlow().toList())
                println(arrayOf(5, 6).asFlow().toList())
                println(listOf(7, 8).iterator().asFlow().toList())
                println(sequenceOf(9).asFlow().toList())
                println(listOf(10, 11).asFlow().toList())
                val makeInt: () -> Int = { 12 }
                println(makeInt.asFlow().toList())
                val fetchInt: suspend () -> Int = { 13 }
                println(fetchInt.asFlow().toList())
            }
            """,
            expectedOutput: """
            [1, 2]
            [10, 20]
            [3, 4]
            [5, 6]
            [7, 8]
            [9]
            [10, 11]
            [12]
            [13]

            """,
            allowDefaultStdlibLibrary: true
        )
    }

}
