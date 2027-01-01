#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testExecutorSubmissionAndWaiterTimeouts() throws {
        try compileAndRunKotlin(
            """
            import java.lang.Runnable
            import java.util.concurrent.Callable
            import java.util.concurrent.CountDownLatch
            import java.util.concurrent.CyclicBarrier
            import java.util.concurrent.ExecutorService
            import java.util.concurrent.Executors
            import java.util.concurrent.FutureTask
            import java.util.concurrent.TimeUnit
            import java.util.concurrent.TimeoutException

            fun exercise(pool: ExecutorService) {
                try {
                    println(pool.awaitTermination(0L, TimeUnit.NANOSECONDS))
                    val tasks = listOf(Callable { 11 }, Callable { 12 })
                    val all = pool.invokeAll(tasks)
                    println(all[0].get() + all[1].get())
                    println(pool.invokeAny(listOf(Callable { 42 })))
                    println(pool.submit(Runnable { }, "done").get(10L, TimeUnit.SECONDS))
                } finally {
                    pool.shutdown()
                }
                println(pool.awaitTermination(10L, TimeUnit.SECONDS))
            }

            fun main() {
                val latch = CountDownLatch(1)
                println(latch.await(0L, TimeUnit.NANOSECONDS))
                latch.countDown()
                println(latch.await(0L, TimeUnit.NANOSECONDS))
                val future = FutureTask(Callable { 9 })
                try {
                    future.get(0L, TimeUnit.NANOSECONDS)
                } catch (e: TimeoutException) {
                    println("pending")
                }
                future.run()
                println(future.get(0L, TimeUnit.NANOSECONDS))
                val barrier = CyclicBarrier(2)
                try {
                    barrier.await(0L, TimeUnit.NANOSECONDS)
                } catch (e: TimeoutException) {
                    println(barrier.isBroken)
                }
                barrier.reset()
                println(barrier.isBroken)
                println(barrier.numberWaiting)
                exercise(Executors.newSingleThreadExecutor())
                exercise(Executors.newCachedThreadPool())
            }
            """,
            expectedOutput: "false\ntrue\npending\n9\ntrue\nfalse\n0\nfalse\n23\n42\ndone\ntrue\nfalse\n23\n42\ndone\ntrue\n"
        )
    }
}
#endif
