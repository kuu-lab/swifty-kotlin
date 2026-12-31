@file:OptIn(InternalCoroutinesApi::class, ExperimentalForInheritanceCoroutinesApi::class)

import kotlinx.coroutines.*

class Recorder : Job by Job() {
    var seen: CancellationException? = null
    override fun cancel(cause: CancellationException?) {
        seen = cause
    }
}

class LocalJob {
    fun cancel(cause: Int): Int = cause
}

fun main() {
    val first: Job = Job()
    first.cancel("ordinary")
    println(first.getCancellationException().message)

    val second: CompletableJob = Job()
    second.cancel(message = "named")
    println(second.getCancellationException().message)

    val byName: Job = Job()
    byName.cancel(message = "named-job")
    println(byName.getCancellationException().message)

    val positional: CompletableJob = Job()
    positional.cancel("completable")
    println(positional.getCancellationException().message)

    val failure = IllegalArgumentException("cause")
    val nested: Job = Job()
    nested.cancel("outer", failure)
    println(nested.getCancellationException().message)
    println(nested.getCancellationException().cause === failure)

    val typed = CancellationException("typed")
    val third: Job = Job()
    third.cancel(typed)
    println(third.getCancellationException() === typed)

    val fourth: CompletableJob = Job()
    fourth.cancel(cause = null)
    println(fourth.isCancelled)
    val omitted: Job = Job()
    omitted.cancel()
    println(omitted.isCancelled)

    val recorder = Recorder()
    val custom: Job = recorder
    custom.cancel(typed)
    println(recorder.seen === typed)
    custom.cancel("through-extension", failure)
    println(recorder.seen?.message)
    println(recorder.seen?.cause === failure)
    custom.cancel()
    println(recorder.seen == null)
    println(LocalJob().cancel(42))

    runBlocking {
        val task = launch(start = CoroutineStart.LAZY) {}
        task.cancel()
        println(task.isCancelled)
        val named = launch(start = CoroutineStart.LAZY) {}
        val original = IllegalStateException("raw")
        named.cancel("task", original)
        println(named.getCancellationException().message)
        println(named.getCancellationException().cause === original)
    }
}
