import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.channels.produce
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.isActive
import kotlinx.coroutines.Job
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.atomic.AtomicInteger

private suspend fun <T> doWork(action: () -> T): T = action()

private suspend fun caseChannelAndStructuredConcurrency(): String = coroutineScope {
    val channel = Channel<Int>()
    val producer = launch {
        channel.send(2)
        channel.send(5)
        channel.close()
    }
    val values = mutableListOf<Int>()
    for (value in channel) {
        values += value
    }
    producer.join()
    values.joinToString(",")
}

private suspend fun caseMutexContention(): String = coroutineScope {
    val mutex = Mutex()
    var value = 0
    val workers = (1..3).map { increment ->
        launch {
            repeat(increment) {
                mutex.withLock { value += increment }
            }
        }
    }
    workers.forEach { it.join() }
    value.toString()
}

private suspend fun caseSemaphoreLimit(): String = coroutineScope {
    val semaphore = Semaphore(3)
    val current = AtomicInteger(0)
    val maximum = AtomicInteger(0)
    val workers = (1..12).map {
        launch(Dispatchers.Default) {
            semaphore.withPermit {
                val active = current.incrementAndGet()
                maximum.updateAndGet { value -> maxOf(value, active) }
                delay(1)
                current.decrementAndGet()
            }
        }
    }
    workers.forEach { it.join() }
    (maximum.get() <= 3).toString()
}

private suspend fun caseCapturedLaunches(): String = coroutineScope {
    var bare = 0
    launch { doWork { bare++ } }.join()

    var dispatched = 0
    launch(Dispatchers.Default) { doWork { dispatched++ } }.join()

    val scope = CoroutineScope(Dispatchers.Default)
    var scoped = 0
    scope.launch { doWork { scoped++ } }.join()

    var first = 3
    val second = 4
    scope.launch { doWork { first += second } }.join()
    "$bare|$dispatched|$scoped|$first"
}

private fun caseCallbackFlowProducerIsActive() = runBlocking {
    println("[callback_flow_producer_is_active]")
    callbackFlow<Int> {
        println(isActive)
        println(coroutineContext[Job]?.isActive)
        val producer = this
        launch { producer.close() }
        awaitClose { }
    }.collect { }
    println("done")
}

private fun caseChannelFlowAndProduceProducerIsActive() = runBlocking {
    println("[channel_flow_and_produce_producer_is_active]")
    channelFlow<Int> {
        println(isActive)
        println(coroutineContext[Job]?.isActive)
        send(1)
        close()
    }.collect { println(it) }
    val produced = produce<Int> {
        println(isActive)
        println(coroutineContext[Job]?.isActive)
        send(2)
        close()
    }
    for (value in produced) { println(value) }
    println("done")
}

private fun caseMigratedMutexUnlockOnUnlockedMutexIsCatchableIllegalStateException() {
    try {
        Mutex().unlock()
        println("unreachable")
    } catch (e: IllegalStateException) {
        println(e.message ?: "missing")
    }
}

private fun caseMigratedSemaphoreReleaseBeyondPermitsIsCatchableIllegalStateException() {
    try {
        Semaphore(1).release()
        println("unreachable")
    } catch (e: IllegalStateException) {
        println(e.message ?: "missing")
    }
}

private fun runChannelCases() = runBlocking {
    println("[channel_structured_concurrency] ${caseChannelAndStructuredConcurrency()}")
    println("[mutex_contention] ${caseMutexContention()}")
    println("[semaphore_limit] ${caseSemaphoreLimit()}")
    println("[captured_launches] ${caseCapturedLaunches()}")
}

fun main() {
    caseCallbackFlowProducerIsActive()
    caseChannelFlowAndProduceProducerIsActive()
    runChannelCases()
    println("[migrated_mutex_unlock_on_unlocked_mutex_is_catchable_illegal_state_exception]")
    caseMigratedMutexUnlockOnUnlockedMutexIsCatchableIllegalStateException()
    println("[migrated_semaphore_release_beyond_permits_is_catchable_illegal_state_exception]")
    caseMigratedSemaphoreReleaseBeyondPermitsIsCatchableIllegalStateException()
}
