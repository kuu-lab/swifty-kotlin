import kotlinx.coroutines.*
import kotlinx.coroutines.channels.*
import kotlinx.coroutines.flow.*

fun filled(): Channel<Int> {
    val channel = Channel<Int>(Channel.UNLIMITED)
    channel.trySend(1)
    channel.trySend(2)
    channel.trySend(3)
    return channel
}

fun main() = runBlocking {
    val first = filled()
    println(first.consumeAsFlow().first())
    println(first.tryReceive().getOrNull())
    println(first.isClosedForReceive)

    val twice = filled()
    val flow = twice.consumeAsFlow()
    println(flow.first())
    try {
        flow.first()
        println("no error")
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    val thrown = filled()
    try {
        thrown.consumeAsFlow().collect { throw IllegalArgumentException("boom $it") }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(thrown.tryReceive().getOrNull())
    println(thrown.isClosedForReceive)

    val cancelled = filled()
    val job = launch {
        cancelled.consumeAsFlow().collect {
            println("got $it")
            awaitCancellation()
        }
    }
    yield()
    job.cancelAndJoin()
    println(cancelled.tryReceive().getOrNull())
    println(cancelled.isClosedForReceive)
}
