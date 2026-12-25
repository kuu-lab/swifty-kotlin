#if canImport(Testing)
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testCompletableFutureCoroutineInterop() throws {
        try compileAndRunKotlin(
            """
            import java.util.concurrent.CompletableFuture
            import kotlinx.coroutines.*
            import kotlinx.coroutines.future.*

            fun main() = runBlocking {
                var observed = "none"
                val chained = CompletableFuture.completedFuture(5)
                    .thenApply { it * 2 }
                    .thenCompose { CompletableFuture.completedFuture("value=$it") }
                    .whenComplete { value, failure -> observed = "$value:${failure == null}" }
                println(chained.await())
                println(observed)

                val pending = CompletableFuture<Int>()
                val pendingCompleter = future { pending.complete(41); Unit }
                println(pending.await())
                pendingCompleter.await()

                val all = CompletableFuture.allOf(
                    CompletableFuture.completedFuture(1),
                    CompletableFuture.completedFuture(2)
                )
                all.await()
                println(all.isDone)
                println(CompletableFuture.anyOf(CompletableFuture.completedFuture("first")).await())

                val deferred = CompletableDeferred<Int>()
                val deferredFuture = deferred.asCompletableFuture()
                val deferredCompleter = future { deferred.complete(7); Unit }
                println(deferredFuture.await())
                deferredCompleter.await()
                println(deferredFuture.get())
                println(CompletableFuture.completedFuture(9).asDeferred().await())

                val failedStage = CompletableFuture.failedFuture<Int>(IllegalStateException("stage-boom"))
                try {
                    failedStage.asDeferred().await()
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                val cancelledStage = CompletableFuture<Int>()
                cancelledStage.cancel(false)
                println(cancelledStage.asDeferred().isCancelled)

                val failedDeferred = CompletableDeferred<Int>()
                val failedFuture = failedDeferred.asCompletableFuture()
                val failureCompleter = future {
                    failedDeferred.completeExceptionally(IllegalStateException("boom")); Unit
                }
                try {
                    failedFuture.await()
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                failureCompleter.await()

                val cancelledDeferred = CompletableDeferred<Int>()
                val cancelledFuture = cancelledDeferred.asCompletableFuture()
                cancelledDeferred.cancel()
                println(cancelledFuture.isCancelled)

                val job = CompletableJob()
                val jobFuture = job.asCompletableFuture()
                val jobCompleter = future { job.complete(); Unit }
                jobFuture.await()
                jobCompleter.await()
                println(jobFuture.isDone)

                val failedJob = CompletableJob()
                failedJob.completeExceptionally(IllegalStateException("job-boom"))
                try {
                    failedJob.asCompletableFuture().await()
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                val cancelledJob = CompletableJob()
                val cancelledJobFuture = cancelledJob.asCompletableFuture()
                cancelledJob.cancel()
                println(cancelledJobFuture.isCancelled)

                println(future { 20 + 22 }.await())
                println("done")
            }
            """,
            expectedOutput: "value=10\nvalue=10:true\n41\ntrue\nfirst\n7\n7\n9\nstage-boom\ntrue\nboom\ntrue\ntrue\njob-boom\ntrue\n42\ndone\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCompletableJobWrapperLifecycle() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*

            fun main() = runBlocking {
                val completable = CompletableJob()
                val job: Job = completable
                var completions = 0
                job.invokeOnCompletion { cause ->
                    println(cause == null)
                    completions++
                }
                println(job.isActive)
                println(completable.complete())
                println(completable.complete())
                job.join()
                println(job.isCompleted)
                println(completions)

                val cancelled = CompletableJob()
                cancelled.cancel()
                println(cancelled.isCancelled)
                println(cancelled.isCompleted)
                println(cancelled.complete())
                println(cancelled.getCancellationException() is CancellationException)

                val parent = CompletableJob()
                val child = CompletableJob(parent)
                parent.cancel()
                println(child.isCancelled)
                println(child.isCompleted)

                val failed = CompletableJob()
                failed.invokeOnCompletion { cause -> println(cause?.message) }
                println(failed.completeExceptionally(IllegalStateException("failure")))
                println(failed.complete())
                println(failed.isCancelled)
                println("done")
            }
            """,
            expectedOutput: "true\ntrue\ntrue\nfalse\ntrue\n1\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\nfailure\ntrue\nfalse\ntrue\ndone\n"
        )
    }

    @Test
    func testCompletableDeferredSourceAwait() throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*

            suspend fun read(deferred: Deferred<String>): String = deferred.await()

            fun main() = runBlocking {
                val deferred = CompletableDeferred<String>()
                launch { deferred.complete("completed") }
                println(read(deferred))
                println(deferred.getCompleted())
                println(deferred.getCompletionExceptionOrNull() == null)
                println("done")
            }
            """,
            expectedOutput: "completed\ncompleted\ntrue\ndone\n",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
