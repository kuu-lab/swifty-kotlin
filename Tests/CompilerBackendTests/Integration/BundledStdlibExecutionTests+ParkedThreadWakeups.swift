#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCyclicBarrierActionFailureBreaksBarrierForWaiters() throws {
        let result = try runKotlinExecutable(
            """
            import java.util.concurrent.*
            import kotlin.system.exitProcess

            fun awaitOutcome(barrier: CyclicBarrier, timeoutMillis: Long): String = try {
                val index = if (timeoutMillis < 0L) barrier.await() else barrier.await(timeoutMillis, TimeUnit.MILLISECONDS)
                "index=" + index
            } catch (e: BrokenBarrierException) {
                "broken"
            } catch (e: TimeoutException) {
                "timeout"
            } catch (e: IllegalStateException) {
                "action=" + e.message
            }

            fun scenario(name: String, waiterTimeoutMillis: Long, action: () -> Unit) {
                val barrier = CyclicBarrier(2) { action() }
                val finished = CountDownLatch(1)
                var waiterOutcome = "parked"
                val waiter = Thread {
                    waiterOutcome = awaitOutcome(barrier, waiterTimeoutMillis)
                    finished.countDown()
                }
                waiter.isDaemon = true
                waiter.start()
                while (barrier.numberWaiting < 1) Thread.sleep(10)
                val mainOutcome = awaitOutcome(barrier, -1L)
                val released = finished.await(5L, TimeUnit.SECONDS)
                println(name + " main=" + mainOutcome + " released=" + released + " waiter=" + waiterOutcome + " isBroken=" + barrier.isBroken)
            }

            fun resetScenario() {
                val barrier = CyclicBarrier(2)
                val finished = CountDownLatch(1)
                var waiterOutcome = "parked"
                val waiter = Thread {
                    waiterOutcome = awaitOutcome(barrier, -1L)
                    finished.countDown()
                }
                waiter.isDaemon = true
                waiter.start()
                while (barrier.numberWaiting < 1) Thread.sleep(10)
                barrier.reset()
                val released = finished.await(5L, TimeUnit.SECONDS)
                println("reset released=" + released + " waiter=" + waiterOutcome + " isBroken=" + barrier.isBroken)
            }

            fun main() {
                scenario("throws", -1L) { error("x") }
                scenario("slowThrows", 1500L) { Thread.sleep(2500); error("y") }
                scenario("slowSucceeds", 1500L) { Thread.sleep(2500) }
                resetScenario()
                exitProcess(0)
            }
            """,
            timeout: 60
        )
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == """
        throws main=action=x released=true waiter=broken isBroken=true
        slowThrows main=action=y released=true waiter=broken isBroken=true
        slowSucceeds main=index=0 released=true waiter=index=1 isBroken=false
        reset released=true waiter=broken isBroken=false

        """)
    }

    @Test
    func testFixedThreadPoolWakesAnIdleWorker() throws {
        let result = try runKotlinExecutable(
            """
            import java.util.concurrent.*
            import kotlin.system.exitProcess

            fun dependentPair(pool: ExecutorService): Boolean {
                val gate = CountDownLatch(1)
                val done = CountDownLatch(1)
                pool.execute(Runnable {
                    gate.await(10L, TimeUnit.SECONDS)
                    done.countDown()
                })
                Thread.sleep(100)
                pool.execute(Runnable { gate.countDown() })
                return done.await(3L, TimeUnit.SECONDS)
            }

            fun burst(pool: ExecutorService, producers: Int, jobs: Int): Boolean {
                val done = CountDownLatch(producers * jobs)
                repeat(producers) {
                    val producer = Thread {
                        repeat(jobs) { pool.execute(Runnable { done.countDown() }) }
                    }
                    producer.isDaemon = true
                    producer.start()
                }
                return done.await(10L, TimeUnit.SECONDS)
            }

            fun main() {
                val pool = Executors.newFixedThreadPool(2)
                pool.submit(Runnable {}).get()
                Thread.sleep(300)
                var dependent = 0
                while (dependent < 5 && dependentPair(pool)) dependent += 1
                println("dependent=" + dependent)
                println("burst=" + burst(pool, 4, 500))
                Thread.sleep(300)
                println("afterBurst=" + dependentPair(pool))
                pool.shutdown()
                println("terminated=" + pool.awaitTermination(5L, TimeUnit.SECONDS))

                val single = Executors.newSingleThreadExecutor()
                var sequential = 0
                while (sequential < 200) {
                    val step = CountDownLatch(1)
                    single.execute(Runnable { step.countDown() })
                    if (!step.await(3L, TimeUnit.SECONDS)) break
                    sequential += 1
                }
                println("sequential=" + sequential)
                single.shutdown()
                println("singleTerminated=" + single.awaitTermination(5L, TimeUnit.SECONDS))
                exitProcess(0)
            }
            """,
            timeout: 60
        )
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == """
        dependent=5
        burst=true
        afterBurst=true
        terminated=true
        sequential=200
        singleTerminated=true

        """)
    }
}
#endif
