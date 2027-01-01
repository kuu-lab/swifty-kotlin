#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testExecutorTaskFailuresStayInTheWorker() throws {
        let result = try runKotlinExecutable(
            """
            import java.util.concurrent.*

            fun exercise(pool: ExecutorService, name: String) {
                val started = CountDownLatch(1)
                pool.execute(Runnable {
                    started.countDown()
                    error("execute-" + name)
                })
                println(name + " started=" + started.await(5L, TimeUnit.SECONDS))
                val done = CountDownLatch(1)
                pool.execute(Runnable { done.countDown() })
                println(name + " next=" + done.await(5L, TimeUnit.SECONDS))
                val future = pool.submit(Runnable { error("submitted-" + name) })
                try {
                    future.get(5L, TimeUnit.SECONDS)
                    println("missing failure")
                } catch (failure: ExecutionException) {
                    println(name + " future=" + failure.cause?.message)
                }
                pool.shutdown()
                println(name + " terminated=" + pool.awaitTermination(5L, TimeUnit.SECONDS))
            }

            fun main() {
                exercise(Executors.newFixedThreadPool(1), "fixed")
                exercise(Executors.newSingleThreadExecutor(), "single")
                exercise(Executors.newCachedThreadPool(), "cached")
            }
            """,
            timeout: 90
        )
        try #require(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == """
        fixed started=true
        fixed next=true
        fixed future=submitted-fixed
        fixed terminated=true
        single started=true
        single next=true
        single future=submitted-single
        single terminated=true
        cached started=true
        cached next=true
        cached future=submitted-cached
        cached terminated=true

        """)
        let reports = result.stderr.split(separator: "\n").filter { $0.hasPrefix("Exception in thread ") }
        #expect(reports.count == 3)
        for pool in ["fixed", "single", "cached"] {
            #expect(reports.filter { $0.contains("execute-" + pool) }.count == 1)
        }
        #expect(!result.stderr.contains("submitted-"))
    }
}
#endif
