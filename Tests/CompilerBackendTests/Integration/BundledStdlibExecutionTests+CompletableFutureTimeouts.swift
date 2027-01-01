#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCompletableFutureTimeoutsAndThrowingActions() throws {
        try compileAndRunKotlin(
            """
            import java.util.concurrent.CompletableFuture
            import java.util.concurrent.Executor
            import java.util.concurrent.TimeUnit
            import java.util.concurrent.TimeoutException
            import java.util.function.Supplier

            fun main() {
                val direct = Executor { command -> command.run() }
                val supplied = CompletableFuture.supplyAsync(Supplier<Int> { 41 }, direct)
                println(supplied.thenApply { it + 1 }.get())
                val thrown = supplied.thenApply<Int> { throw IllegalStateException("action") }
                println(thrown.isCompletedExceptionally())
                println(thrown.exceptionally { 7 }.get())
                val failed = supplied.thenAccept { throw IllegalArgumentException("consumer") }
                println(failed.isCompletedExceptionally())
                println(failed.handle { _, failure -> failure != null }.get())
                val fallback = CompletableFuture<Int>()
                println(fallback.completeOnTimeout(19, 0L, TimeUnit.MILLISECONDS) === fallback)
                println(fallback.get(10L, TimeUnit.SECONDS))
                val expired = CompletableFuture<Int>()
                val observed = expired.handle { _, failure -> failure is TimeoutException }
                println(expired.orTimeout(0L, TimeUnit.MILLISECONDS) === expired)
                println(observed.get(10L, TimeUnit.SECONDS))
                println(supplied.completeOnTimeout(-1, 0L, TimeUnit.MILLISECONDS).get())
            }
            """,
            expectedOutput: "42\ntrue\n7\ntrue\ntrue\ntrue\n19\ntrue\ntrue\n41\n"
        )
    }
}
#endif
