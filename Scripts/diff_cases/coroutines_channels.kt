import kotlin.coroutines.ExperimentalStdlibCoroutineSupportApi
import kotlin.coroutines.debug.StackTraceRecoverable
import kotlin.time.DurationUnit
import kotlin.time.toDuration
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.channels.produce
import kotlinx.coroutines.channels.actor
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
import kotlinx.coroutines.channels.ChannelResult
import kotlinx.coroutines.channels.ticker
import kotlinx.coroutines.ObsoleteCoroutinesApi
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.atomic.AtomicInteger
import kotlin.coroutines.*
import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
import kotlinx.coroutines.channels.*
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.yield

import java.lang.Runnable
import java.util.concurrent.Executor
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext as Context
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
import kotlin.coroutines.intrinsics.createCoroutineUnintercepted
import kotlin.coroutines.intrinsics.intercepted
import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.asExecutor
import kotlinx.coroutines.selects.*

private fun caseSelectReadyClausesPreserveRegistrationOrder() = runBlocking {
    val first = Channel<Int>(2)
    val second = Channel<Int>(2)
    first.send(10)
    second.send(20)
    println(select<String> {
        first.onReceive { "first:$it" }
        second.onReceive { "second:$it" }
    })
    println(second.receive())
    println(select<String> {
        first.onReceive { "unexpected:$it" }
        onTimeout(0L) { "timeout" }
    })
    println(select<String> {
        first.onSend(30) { "sent" }
        onTimeout(0L) { "unexpected" }
    })
    println(first.receive())
    first.close()
    println(select<String> {
        first.onReceiveCatching { if (it.isClosed) "closed" else "unexpected" }
    })
    println("done")
}

private fun caseNonpositiveDurationTimeout() = runBlocking {
    println("[nonpositive_duration_timeout]")
    var negDurationRan = false
    val negDuration = withTimeoutOrNull((-1).milliseconds) { negDurationRan = true; "unreachable" }
    println(negDuration)
    println(negDurationRan)

    var zeroDurationRan = false
    val zeroDuration = withTimeoutOrNull(0.milliseconds) { zeroDurationRan = true; "unreachable" }
    println(zeroDuration)
    println(zeroDurationRan)

    var negLongRan = false
    val negLong = withTimeoutOrNull(-1L) { negLongRan = true; "unreachable" }
    println(negLong)
    println(negLongRan)

    var positiveRan = false
    val positive = withTimeoutOrNull(1000.milliseconds) { positiveRan = true; 42 }
    println(positive)
    println(positiveRan)

    var withTimeoutRan = false
    var withTimeoutMessage = ""
    var withTimeoutThrew = false
    try {
        withTimeout((-1).milliseconds) { withTimeoutRan = true; "unreachable" }
    } catch (e: TimeoutCancellationException) {
        withTimeoutThrew = true
        withTimeoutMessage = e.message ?: ""
    }
    println(withTimeoutThrew)
    println(withTimeoutMessage)
    println(withTimeoutRan)
}

private fun caseStoredSuspendReceiverTimeout() = runBlocking {
    println("[stored_suspend_receiver_timeout]")
    val bonus = 42
    val block: suspend CoroutineScope.() -> Int = { bonus }
    println(withTimeout(1000L, block))
}
private val completion = object : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) {}
}

private fun builder(block: suspend String.() -> Unit) {
    block.startCoroutine("OK", completion)
}

private fun <T> builder(receiver: T, block: suspend T.() -> Unit) {
    block.startCoroutine(receiver, completion)
}

private interface Holder {
    var result: String
    fun test(): String {
        builder { result = this }
        return result
    }
}

private interface GenericHolder<T> {
    var result: T
    fun test(receiver: T): T {
        builder(receiver) { result = this }
        return result
    }
}

private fun caseInterfaceDefaultMethodAssignsThroughCapturedReceiverFromSuspendLambda() {
    println(object : Holder { override var result = "Fail" }.test())
    println(object : GenericHolder<String> { override var result = "Fail" }.test("OK"))
}

fun caseKuu1343ChannelSendChannelSubtype() {
    val channel = Channel<Int>()
    val sink: SendChannel<Int> = channel
    println(sink.isClosedForSend)
    channel.close()
    println(sink.isClosedForSend)

    runBlocking {
        val buffered = Channel<Int>(2)
        val sender: SendChannel<Int> = buffered
        sender.send(7)
        println(sender.trySend(9).isSuccess)
        println(buffered.receive())
        println(buffered.receive())
        println(sender.close())
        println(sender.trySend(11).isClosed)

        val broad = Channel<Any>(1)
        val narrow: SendChannel<String> = broad
        println(narrow.trySend("value").isSuccess)
        println(broad.receive())
        println(narrow.close(null))
    }
}

private fun caseDeepRecursiveTrampolineKeepsStoredCapturedEntry() {
    val step = 3
    val body: suspend DeepRecursiveScope<Int, Int>.(Int) -> Int = { n ->
        if (n <= 0) 0 else callRecursive(n - step) + 1
    }
    val countDown = DeepRecursiveFunction<Int, Int>(body)
    println(countDown(9))
}

private suspend fun invokeBody(receiver: String, body: suspend String.() -> Unit) {
    body(receiver)
}

private suspend fun invokeValue(receiver: Int, body: suspend Int.(Int) -> String): String {
    return body(receiver, 3)
}

private fun caseStoredReceiverValueRetainsCapturesThroughSuspendParameter() {
    val label = "v"
    val body: suspend String.() -> Unit = {
        println("$label:$this")
        delay(1)
        println("$label:$this")
    }
    val number = 7
    val value: suspend Int.(Int) -> String = { extra ->
        delay(1)
        "$label:$number:${this + extra}"
    }
    runBlocking {
        body("direct")
        invokeBody("forwarded", body)
        println(invokeValue(10, value))
    }
    println("done")
}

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

@OptIn(ObsoleteCoroutinesApi::class)
private fun caseFirstChannelTickerValue() = runBlocking {
    val t = ticker(10, 0)
    t.receive()
    t.cancel()
    println("ticker-ok")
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

// NOTE: Requires kotlinx-coroutines on classpath.
// KUU-971: terminal channel exceptions accept nullable messages.
fun caseKuu971ChannelExceptionsNullableMessage() {
    val send: IllegalStateException = ClosedSendChannelException("send closed")
    val receive: NoSuchElementException = ClosedReceiveChannelException("receive closed")
    println(send.message)
    println(receive.message)
    println(send.cause == null)
    println(receive.cause == null)

    val message: String? = null
    val nullSend: IllegalStateException = ClosedSendChannelException(message)
    val nullReceive: NoSuchElementException = ClosedReceiveChannelException(null)
    println(nullSend.message == null)
    println(nullReceive.message == null)
    println(nullSend.cause == null)
    println(nullReceive.cause == null)
}

private fun caseSemaphoreConstructorPermitValidation() {
    for (permits in listOf(0, -1)) {
        try {
            println("accepted:" + Semaphore(permits).availablePermits)
        } catch (e: IllegalArgumentException) {
            println("invalid:" + permits)
        }
    }
    println(Semaphore(2).availablePermits)
    println(Semaphore(2, 1).availablePermits)
    try {
        Semaphore(2, 3)
        println("accepted")
    } catch (e: IllegalArgumentException) {
        println("invalid-acquired")
    }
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

private fun caseBundledMutexWithLock() = runBlocking {
    println("[bundled_mutex_with_lock]")
    val m = Mutex()
    var counter = 0
    m.withLock { counter++ }
    m.withLock { counter++ }
    val label: String = m.withLock { "done" }
    println(counter)
    println(label)
}

private fun caseBundledSynchronized() {
    println("[bundled_synchronized]")
    val lock = object {}
    var counter = 0
    val result = synchronized(lock) {
        counter += 1
        val nested = synchronized(lock) { counter + 40 }
        nested + 1
    }
    println(result)
    println(counter)
    val text: String = synchronized(lock) { "hello" }
    println(text)
    try {
        synchronized(lock) { throw IllegalStateException("boom") }
    } catch (e: Throwable) {
        println(e.message ?: "missing")
    }
}

fun synchronizedFind(data: IntArray): Int {
    synchronized(data) {
        return 42
    }
}

fun synchronizedFindLocal(data: IntArray): Int = synchronized(data) {
    return@synchronized 5
}

private fun caseBundledSynchronizedReturn() {
    println("[bundled_synchronized_return]")
    println(synchronizedFind(intArrayOf(1)))
    println(synchronizedFindLocal(intArrayOf(1)))
}

private fun caseBundledSemaphoreWithPermit() = runBlocking {
    println("[bundled_semaphore_with_permit]")
    val s = Semaphore(2)
    var n = 0
    s.withPermit { n += 10 }
    s.withPermit { n += 5 }
    println(n)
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

private class Element : AbstractCoroutineContextElement(Key) {
    companion object Key : CoroutineContext.Key<Element> {}
}

private class Alternate : AbstractCoroutineContextElement(Element.Key) {
    companion object Key : Context.Key<Alternate> {}
    override val key: CoroutineContext.Key<*> get() = Alternate.Key
}

fun caseKuu690AbstractContextElementKey() {
    val concrete = Element()
    val base: AbstractCoroutineContextElement = concrete
    println(concrete.key === Element.Key)
    println(base.key === Element.Key)
    val alternate: AbstractCoroutineContextElement = Alternate()
    println(alternate.key === Alternate.Key)
    println(alternate.key === Element.Key)
}

class MyKey(val v: String) : AbstractCoroutineContextElement(Key) {
    companion object Key : CoroutineContext.Key<MyKey>
}
class DirectElement : CoroutineContext.Element {
    companion object Key : CoroutineContext.Key<DirectElement>
    override val key: CoroutineContext.Key<*> get() = Key
}
object SingletonElement : CoroutineContext.Element {
    object Key : CoroutineContext.Key<SingletonElement>
    override val key: CoroutineContext.Key<*> = Key
}

fun checkIdentity(context: CoroutineContext) {
    val empty: CoroutineContext = EmptyCoroutineContext
    println((context + empty) === context)
    println(context.plus(empty) === context)
    println((empty + context) === context)
    println(empty.plus(context) === context)
}

// KUU-1980: runtime-backed key singletons retain their type after Any erasure.

@OptIn(ExperimentalStdlibApi::class)
private fun caseInterceptorKeyTypeChecks() {
    val elementKey: Any = Dispatchers.Default.key
    println(elementKey is CoroutineContext.Key<*>)
    println(elementKey is ContinuationInterceptor.Key)
    val interceptorKey = ContinuationInterceptor.Key
    val dispatcherKey = CoroutineDispatcher.Key
    println(interceptorKey is CoroutineContext.Key<*>)
    println(dispatcherKey is CoroutineContext.Key<*>)

    val erasedInterceptor: Any = interceptorKey
    val erasedDispatcher: Any = dispatcherKey
    println(erasedInterceptor is CoroutineContext.Key<*>)
    println(erasedDispatcher is CoroutineContext.Key<*>)
    println(erasedInterceptor is ContinuationInterceptor.Key)
    println(erasedDispatcher is CoroutineDispatcher.Key)
    println(erasedInterceptor is CoroutineDispatcher.Key)
    println(erasedDispatcher is ContinuationInterceptor.Key)
    println(erasedInterceptor is CoroutineContext.Element)
    println(erasedDispatcher is ContinuationInterceptor)
    println((erasedInterceptor as? CoroutineContext.Key<*>) === interceptorKey)
    println((erasedDispatcher as? CoroutineContext.Key<*>) === dispatcherKey)
    println((erasedInterceptor as CoroutineContext.Key<*>) === interceptorKey)
    println((erasedDispatcher as CoroutineContext.Key<*>) === dispatcherKey)
    println(ContinuationInterceptor === interceptorKey)
    println(CoroutineDispatcher === dispatcherKey)
    println(erasedInterceptor === erasedDispatcher)
    println((Dispatchers.Default.key as Any) is CoroutineContext.Key<*>)
    println(Dispatchers.Default.key === interceptorKey)
}

private fun caseCoroutineContextEmptyIdentity() {
    println("[coroutine_context_empty_identity]")
    println(EmptyCoroutineContext.get(MyKey))
    println(EmptyCoroutineContext[MyKey])
    val ctx = EmptyCoroutineContext + MyKey("hello")
    println(ctx.get(MyKey)?.v)
    println(ctx[MyKey]?.v)
    println(ctx.minusKey(MyKey)[MyKey])
    println(ctx.fold("") { acc, _ -> acc })

    val preserved: CoroutineContext = ctx + EmptyCoroutineContext
    println(preserved.get(MyKey)?.v)
    println(preserved[MyKey]?.v)
    println(preserved.fold("") { acc, element -> acc + (element as MyKey).v })
    println(preserved.minusKey(MyKey)[MyKey])
    println(preserved.minusKey(DirectElement.Key) === ctx)

    checkIdentity(ctx)
    checkIdentity(DirectElement())
    checkIdentity(SingletonElement)
    checkIdentity(EmptyCoroutineContext)
}


private fun caseCallbackFlowAwaitCloseLaunch() = runBlocking {
    println("[callback_flow_await_close_launch]")
    val values = mutableListOf<Int>()
    callbackFlow<Int> {
        val producer = this
        launch {
            trySend(1)
            delay(10)
            producer.close()
        }
        awaitClose { }
    }.collect { values.add(it) }
    channelFlow<Int> {
        val producer = this
        launch {
            trySend(2)
            producer.close()
        }
        awaitClose { }
    }.collect { values.add(it) }
    println(values)
    println("done")
}

private fun caseProduceConsumeEachAndCasts() = runBlocking {
    println("[produce_consume_each_and_casts]")
    val p = produce<Int> { send(1); send(2) }
    p.consumeEach { println(it) }
    val p2 = produce<Int> { send(5) }
    val a: Any? = p2
    println(a is Channel<*>)
    println(a is SendChannel<*>)
    println(a is ReceiveChannel<*>)
    (a as Channel<*>).cancel()
    println("done")
}

private fun caseCoroutineProduceNestedLambda() = runBlocking {
    val source = flowOf(4, 5, 6)
    val v = "outer"
    val ch = produce {
        source.collect { v -> send(v) }
    }
    println(ch.receive())
    println(ch.receive())
    println(ch.receive())
    println(v)

    val offset = 10
    val implicit = produce {
        source.collect { send(it + offset) }
    }
    println(implicit.receive())
    println(implicit.receive())
    println(implicit.receive())
    println("done")
}

fun <T> Flow<T>.myLaunchIn(scope: CoroutineScope): Job {
    val source = this
    return scope.launch { source.collect { println(it) } }
}

fun String.probeScope() = runBlocking {
    val scope: CoroutineScope = this
    println(this@probeScope)
    listOf(9).forEach {
        flowOf(it).myLaunchIn(this@runBlocking).join()
    }
    flowOf(10).myLaunchIn(scope).join()
}

private fun caseCoroutineRunBlockingThis() {
    runBlocking {
        flowOf(7, 8).myLaunchIn(this).join()
        delay(1)
        flowOf(11).myLaunchIn(this).join()
        println("done")
    }
    "outer".probeScope()
}

// KUU-4072: `Channel<E>` is an interface upstream
// (`interface Channel<E> : SendChannel<E>, ReceiveChannel<E>`), so
// Turbine-style wrappers can delegate to it and override its members.

private class TurbineChannel<T>(private val channel: Channel<T>) : Channel<T> by channel {
    override fun tryReceive(): ChannelResult<T> =
        channel.tryReceive()

    override suspend fun receiveCatching(): ChannelResult<T> =
        channel.receiveCatching()
}

private fun caseCoroutineChannelInterfaceDelegation() {
    runBlocking {
        val ch = Channel<Int>(Channel.UNLIMITED)
        ch.trySend(41)
        val wrapped = TurbineChannel(ch)
        println(wrapped.tryReceive().getOrNull())
        ch.trySend(1)
        println(wrapped.receiveCatching().getOrNull())
        println(ch.isClosedForSend)
        println(ch.isEmpty)
        ch.close()
        println(ch.isClosedForReceive)
        println(wrapped.isClosedForSend)
    }
}

private fun caseProduceRetainsCapturedFlow() = runBlocking {
    val source = flowOf(4)
    val channel = produce<Int> { source.collect { send(it) } }
    println(channel.receive())
}

private fun caseProduceLaunchInsideBlock() = runBlocking {
    println("[produce_launch_inside_block]")
    val ch = produce<Int> {
        launch {
            send(3)
            close()
        }.join()
    }
    println(ch.receive())
    println("done")
}

private fun caseProducerFlowFromSuspendStateMachine() = runBlocking {
    println("[producer_flow_from_suspend_state_machine]")
    val values = mutableListOf<Int>()
    channelFlow { send(7); send(9) }.collect { values.add(it) }
    callbackFlow<Int> { trySend(11); close() }.collect { values.add(it) }
    println(values)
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

// KUU-1133: the Channel and SendChannel extensions must coexist without
// shadowing ProducerScope's explicit or implicit receiver in bundled stdlib.
fun caseKuu1133ProducerScopeClosedForSend() = runBlocking {
    val channel = Channel<Int>()
    println("channel open: ${channel.isClosedForSend}")
    channel.close()
    println("channel closed: ${channel.isClosedForSend}")

    callbackFlow<Int> {
        val sink: SendChannel<Int> = this
        println("callbackFlow open: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
        this.close()
        println("callbackFlow closed: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
    }.collect { }

    channelFlow<Int> {
        val sink: SendChannel<Int> = this
        println("channelFlow open: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
        this.close()
        println("channelFlow closed: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
    }.collect { }

    val produced = produce<Int> {
        val sink: SendChannel<Int> = this
        println("produce open: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
        this.close()
        println("produce closed: ${this.isClosedForSend},${isClosedForSend},${sink.isClosedForSend}")
    }
    for (value in produced) { }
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
    println("[first_channel_ticker_value]")
    caseFirstChannelTickerValue()
    println("[mutex_contention] ${caseMutexContention()}")
    println("[semaphore_limit] ${caseSemaphoreLimit()}")
    caseBundledMutexWithLock()
    caseBundledSynchronized()
    caseBundledSynchronizedReturn()
    caseBundledSemaphoreWithPermit()
    println("[captured_launches] ${caseCapturedLaunches()}")
}

private fun caseLaunchThisIsCoroutineScope() = runBlocking {
    println("[launch_this_is_coroutine_scope]")
    launch {
        println(this is CoroutineScope)
        val s: CoroutineScope? = this as? CoroutineScope
        println(s != null)
        println(this.isActive)
    }.join()
}

private fun caseCoroutineThisSurvivesSuspension() = runBlocking {
    println("[coroutine_this_survives_suspension]")
    println(this is CoroutineScope)
    launch {
        delay(1)
        println(this is CoroutineScope)
        listOf(1).forEach {
            println(this is CoroutineScope)
        }
    }.join()
    println(async { this is CoroutineScope }.await())

    fun describeAwait(value: Any): String = "any:" + value.toString()
    fun describeAwait(value: Long): String = "long:" + value.toString()
    val widened: Deferred<Any> = async { 1L }
    println(describeAwait(widened.await()))
    val inferred = async { 2L }
    println(describeAwait(inferred.await()))
    coroutineScope {
        println(this is CoroutineScope)
    }
    supervisorScope {
        println(this is CoroutineScope)
    }
    withContext(Dispatchers.Default) {
        println(this is CoroutineScope)
    }
    println("done")
}

private fun <T> Flow<T>.receiverScopedLaunchIn(scope: CoroutineScope): Job {
    val source = this
    return scope.launch { source.collect { println(it) } }
}

suspend fun throughCoroutine(block: suspend CoroutineScope.() -> Int): Any =
    coroutineScope(block = block)

suspend fun throughSupervisor(block: suspend CoroutineScope.() -> Int): Any =
    supervisorScope(block)

private fun caseScopeBuilderReceiverFunctionValues() = runBlocking {
    val block: suspend CoroutineScope.() -> Int = { 23 }
    println(coroutineScope(block = block))
    println(supervisorScope(block = block))
    val nullable: suspend CoroutineScope.() -> Int? = { null }
    println(coroutineScope(block = nullable))
    println(supervisorScope(block = nullable))

    val label = "captured"
    val increment = 4
    val offset = 19
    var state = 3
    val captured: suspend CoroutineScope.() -> Int = {
        delay(1)
        println(label)
        this.ensureActive()
        println(this.coroutineContext.job === currentCoroutineContext().job)
        state += increment
        state + offset
    }
    println(throughCoroutine(captured))
    println(throughSupervisor(captured))
    println(state)

    println(coroutineScope {
        val scope: CoroutineScope = this
        scope.async { delay(1); 7 }.await()
    })
    println(supervisorScope {
        val scope: CoroutineScope = this
        scope.async { delay(1); 11 }.await()
    })

    val throwing: suspend CoroutineScope.() -> Int = {
        delay(1)
        throw IllegalArgumentException(label)
    }
    try {
        throughCoroutine(throwing)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        throughSupervisor(throwing)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    Unit
}

private fun caseCoroutineScopeMemberLaunchCollects() = runBlocking {
    println("[coroutine_scope_member_launch_collects]")
    flowOf(7).receiverScopedLaunchIn(this).join()
}

// Former testSuspendProducerAndActorCallablesPreserveReceiverAndCaptures output contract.
private fun caseLoweringSuspendProducerActor() = runBlocking {
    val base = 7
    val producer = produce {
        delay(1)
        send(base + 1)
        send(base * 10)
    }
    for (value in producer) println(value)
    val offset = 100
    val done = Channel<Int>(1)
    val worker = actor<Int> {
        for (value in channel) {
            delay(1)
            done.send(value + offset)
        }
    }
    worker.send(2)
    worker.close()
    println(done.receive())
}

private fun caseNestedDispatcherResults() {
    runBlocking {
        println(withContext(Dispatchers.Default) {
            withContext(Dispatchers.IO) { "nested" }
        })
        val prefix = "captured"
        val value = 40
        println(withContext(Dispatchers.Default) {
            withContext(Dispatchers.IO) {
                delay(1)
                "$prefix:${value + 2}"
            }
        })
        println("resumed")
    }
}

private class RecordingExecutor : Executor {
    var executions: Int = 0
    override fun execute(command: Runnable) {
        executions += 1
        command.run()
    }
}

private class RecordingDispatcher : CoroutineDispatcher() {
    override fun dispatch(context: CoroutineContext, block: Runnable) {
        println("dispatcher dispatched")
        block.run()
    }
}

private fun caseCoroutineExecutorAdapters() {
    val executor = RecordingExecutor()
    val dispatcher = executor.asCoroutineDispatcher()
    runBlocking {
        println(withContext(dispatcher) { "executor dispatched" })
    }
    println(executor.executions > 0)

    RecordingDispatcher().asExecutor().execute(Runnable {
        println("adapter ran")
    })
}


private suspend fun artifactSetterSuspendHere(): String = suspendCoroutineUninterceptedOrReturn { continuation ->
    continuation.resume("OK")
    COROUTINE_SUSPENDED
}

private fun artifactSetterBuilder(block: suspend () -> Unit) {
    block.startCoroutine(Continuation(EmptyCoroutineContext) {})
}

private var artifactSetterCalls = 0
private var artifactSetterProperty: String = ""
    set(value) {
        artifactSetterCalls++
        field = value
    }

// KUU-1345: Result callbacks inline into their enclosing coroutine.

suspend fun value(): Int { yield(); return 7 }
suspend fun fail(): Int { yield(); throw IllegalStateException("suspended") }

class Ch {
    suspend fun flush() { yield(); println("flush") }
    suspend fun flushAndClose() { runCatching { flush() }.getOrThrow() }
}

fun nonLocalReturn(): Int {
    runCatching { return 9 }
    return -1
}

fun caseKuu1345ResultInlineSuspend() = runBlocking {
    val channel = Ch()
    runCatching { channel.flushAndClose() }.getOrThrow()
    channel.runCatching { flush() }.getOrThrow()
    val success = runCatching { value() }
    val failure = runCatching { fail() }
    println(success.getOrThrow())
    println(failure.exceptionOrNull()?.message)
    println(failure.getOrElse { value() })
    println(success.map { value() + it }.getOrThrow())
    println(failure.map { value() }.exceptionOrNull() === failure.exceptionOrNull())
    println(success.mapCatching { fail() }.exceptionOrNull()?.message)
    println(success.fold({ value() + it }, { fail() }))
    println(failure.fold({ fail() }, { value() }))
    success.onSuccess { println(value() + it) }.onFailure { fail() }
    failure.onFailure { println(value()) }.onSuccess { fail() }
    println(failure.recover { value() }.getOrThrow())
    println(success.recover { fail() }.getOrThrow())
    println(failure.recoverCatching { value() }.getOrThrow())
    println(failure.recoverCatching { fail() }.exceptionOrNull()?.message)
    println(runCatching { failure.recover { fail() } }.exceptionOrNull()?.message)
    println(nonLocalReturn())
    val interrupted = runCatching { fail(); println("unreachable"); value() }
    println(interrupted.exceptionOrNull()?.message)
    println(runCatching {
        try { fail() } catch (exception: IllegalStateException) { value() }
        finally { println("finally") }
    }.getOrThrow())
}

private fun caseArtifactFinalSuspendLambdaSetter() {
    artifactSetterBuilder {
        if (artifactSetterSuspendHere() != "OK") println("fail5")
        artifactSetterProperty = "OK"
    }
    println("$artifactSetterProperty:$artifactSetterCalls")
}

private fun caseMigratedDurationFactoryTimeout() = runBlocking {
    println(1.milliseconds.inWholeNanoseconds)
    println(1L.milliseconds.inWholeNanoseconds)
    println(1.0.milliseconds.inWholeNanoseconds)
    println(0.milliseconds.inWholeNanoseconds)
    println((-1).milliseconds.inWholeNanoseconds)
    println(1.toDuration(DurationUnit.MILLISECONDS).inWholeNanoseconds)
    println(1L.toDuration(DurationUnit.MILLISECONDS).inWholeNanoseconds)
    println(1.0.toDuration(DurationUnit.MILLISECONDS).inWholeNanoseconds)
    println(withTimeoutOrNull(1.milliseconds) { delay(5000); 42 })
    println(withTimeoutOrNull(1L.milliseconds) { delay(5000); 42 })
    println(withTimeoutOrNull(1.0.milliseconds) { delay(5000); 42 })
    println(withTimeoutOrNull(1000.milliseconds) { 42 })
}

private class GeneratedInterceptionRecorder(private val wrap: Boolean) : ContinuationInterceptor {
    override val key: CoroutineContext.Key<*> = ContinuationInterceptor.Key
    var calls = 0
    var releases = 0
    var resumes = 0
    var last: Continuation<*>? = null
    override fun <T> interceptContinuation(continuation: Continuation<T>): Continuation<T> {
        calls++
        if (!wrap) return continuation
        val wrapper = object : Continuation<T> {
            override val context: CoroutineContext = continuation.context
            override fun resumeWith(result: Result<T>) {
                resumes++
                continuation.resumeWith(result)
            }
        }
        last = wrapper
        return wrapper
    }
    override fun releaseInterceptedContinuation(continuation: Continuation<*>) {
        println("release-identity=${continuation === last}")
        releases++
    }
}

private suspend fun generatedInterceptionAnswer(): Int = 42
private suspend fun generatedInterceptionFail(): Int = throw IllegalStateException("body failure")
private var generatedInterceptionPending: Continuation<Int>? = null
private suspend fun generatedInterceptionDelayed(): Int = suspendCoroutineUninterceptedOrReturn { continuation ->
    generatedInterceptionPending = continuation
    COROUTINE_SUSPENDED
}

private fun probeGeneratedInterception(block: suspend () -> Int, wrap: Boolean, failStart: Boolean) {
    val interceptor = GeneratedInterceptionRecorder(wrap)
    val completion = Continuation<Int>(interceptor) { result ->
        println("completed-releases=${interceptor.releases}")
        val failure = result.exceptionOrNull()
        if (failure == null) println(result.getOrThrow()) else println(failure.message)
    }
    val coroutine = block.createCoroutineUnintercepted(completion)
    println(coroutine.context === interceptor)
    val first = coroutine.intercepted()
    println(first === coroutine.intercepted())
    println(first === coroutine)
    println(first.intercepted() === first)
    println("calls=${interceptor.calls}")
    if (failStart) first.resumeWithException(IllegalStateException("start failure")) else first.resume(Unit)
    println("resumes=${interceptor.resumes},releases=${interceptor.releases}")
}

private fun caseGeneratedCoroutineInterception() {
    // The original identity-returning reproducer must intercept exactly once.
    probeGeneratedInterception(::generatedInterceptionAnswer, false, false)
    probeGeneratedInterception(::generatedInterceptionAnswer, true, false)
    probeGeneratedInterception(::generatedInterceptionFail, true, false)
    probeGeneratedInterception(::generatedInterceptionAnswer, true, true)

    val interceptor = GeneratedInterceptionRecorder(true)
    var completed = false
    val completion = Continuation<Int>(interceptor) { result ->
        println("delayed=${result.getOrThrow()},releases=${interceptor.releases}")
        completed = true
    }
    val coroutine = (::generatedInterceptionDelayed).createCoroutineUnintercepted(completion)
    val first = coroutine.intercepted()
    first.resume(Unit)
    println("suspended-releases=${interceptor.releases}")
    println(first === coroutine.intercepted())
    generatedInterceptionPending!!.resume(73)
    runBlocking {
        while (!completed) delay(1)
    }

    val ordinary = Continuation<Int>(interceptor) {}
    println(ordinary.intercepted() === ordinary)
    println("ordinary-calls=${interceptor.calls}")
}

private class InterceptedSourceBodyProbe : Continuation<String> {
    override val context: CoroutineContext
        get() = throw IllegalStateException("context must not be read")
    override fun resumeWith(result: Result<String>) {
        println(result.getOrThrow())
    }
}

private suspend fun interceptedSourceBodyValue(): Int = 42

private fun caseInterceptedSourceBodyIdentity() {
    val source: Continuation<String> = InterceptedSourceBodyProbe()
    println(source.intercepted() === source)
    source.intercepted().resume("ok")
    val completion = Continuation<Int>(EmptyCoroutineContext) { result ->
        println(result.getOrThrow())
    }
    println(completion.intercepted() === completion)
    val pending = (::interceptedSourceBodyValue).createCoroutineUnintercepted(completion)
    println(pending.intercepted() === pending)
    println(pending.intercepted() === pending.intercepted())
    pending.intercepted().resume(Unit)
}

@OptIn(ExperimentalStdlibCoroutineSupportApi::class)
private class CodedException(val code: Int) : Exception(), StackTraceRecoverable<CodedException> {
    override fun copyForStackTraceRecovery(): CodedException = CodedException(code)
}

@OptIn(ExperimentalStdlibCoroutineSupportApi::class)
private class UncopyableException : Exception(), StackTraceRecoverable<UncopyableException> {
    override fun copyForStackTraceRecovery(): UncopyableException? = null
}

@OptIn(ExperimentalStdlibCoroutineSupportApi::class)
private fun <T> copy(exception: StackTraceRecoverable<T>): T?
    where T : Throwable, T : StackTraceRecoverable<T> =
    exception.copyForStackTraceRecovery()

@OptIn(ExperimentalStdlibCoroutineSupportApi::class)
private fun caseCoroutineStackTraceRecoverable() {
    val copied: CodedException? = copy(CodedException(42))
    val declined: UncopyableException? = copy(UncopyableException())
    println(copied?.code)
    println(declined)
}

private suspend fun deferredIntSum(values: List<Deferred<Int>>): Int = values.map { it.await() }.sum()
private suspend fun deferredLongSum(values: List<Deferred<Long>>): Long = values.map { it.await() }.sum()
private suspend fun deferredFloatSum(values: List<Deferred<Float>>): Float = values.map { it.await() }.sum()
private suspend fun deferredDoubleSum(values: List<Deferred<Double>>): Double = values.map { it.await() }.sum()

private fun caseDeferredNumericSumTypes() = runBlocking {
    val ints = mutableListOf<Deferred<Int>>()
    ints.add(async { 3 })
    ints.add(async { 4 })
    val longs = mutableListOf<Deferred<Long>>()
    longs.add(async { 4294967297L })
    longs.add(async { 9L })
    val floats = mutableListOf<Deferred<Float>>()
    floats.add(async { 1.5f })
    floats.add(async { 2.25f })
    val doubles = mutableListOf<Deferred<Double>>()
    doubles.add(async { 1.5 })
    doubles.add(async { 2.25 })
    println(deferredIntSum(ints))
    println(deferredLongSum(longs))
    println(deferredFloatSum(floats))
    println(deferredDoubleSum(doubles))
}

fun main() {
    println("[coroutine_stack_trace_recoverable]")
    caseCoroutineStackTraceRecoverable()
    println("[intercepted_source_body_identity]")
    caseInterceptedSourceBodyIdentity()
    println("[generated_coroutine_interception]")
    caseGeneratedCoroutineInterception()
    println("[migrated_duration_factory_timeout]")
    caseMigratedDurationFactoryTimeout()

    println("[kuu1345_result_inline_suspend]")
    caseKuu1345ResultInlineSuspend()
    println("[artifact_final_suspend_lambda_setter]")
    caseArtifactFinalSuspendLambdaSetter()
    println("[select_ready_clauses_preserve_registration_order]")
    caseSelectReadyClausesPreserveRegistrationOrder()

    println("[nested_dispatcher_results]")
    caseNestedDispatcherResults()
    println("[coroutine_executor_adapters]")
    caseCoroutineExecutorAdapters()
    caseLaunchThisIsCoroutineScope()
    caseCoroutineThisSurvivesSuspension()
    caseCoroutineScopeMemberLaunchCollects()
    println("[coroutine_scope_receiver_function_values]")
    caseScopeBuilderReceiverFunctionValues()
    caseCallbackFlowProducerIsActive()
    println("[kuu1133_producer_scope_closed_for_send]")
    caseKuu1133ProducerScopeClosedForSend()
    caseChannelFlowAndProduceProducerIsActive()
    caseCallbackFlowAwaitCloseLaunch()
    caseProduceConsumeEachAndCasts()
    caseProduceLaunchInsideBlock()
    println("[produce_retains_captured_flow]")
    caseProduceRetainsCapturedFlow()
    println("[coroutine_produce_nested_lambda]")
    caseCoroutineProduceNestedLambda()
    println("[coroutine_run_blocking_this]")
    caseCoroutineRunBlockingThis()
    println("[coroutine_channel_interface_delegation]")
    caseCoroutineChannelInterfaceDelegation()
    println("[lowering_suspend_producer_actor]")
    caseLoweringSuspendProducerActor()
    caseProducerFlowFromSuspendStateMachine()
    caseStoredSuspendReceiverTimeout()
    println("[interface_default_method_assigns_through_captured_receiver_from_suspend_lambda]")
    caseInterfaceDefaultMethodAssignsThroughCapturedReceiverFromSuspendLambda()
    println("[kuu1343_channel_send_channel_subtype]")
    caseKuu1343ChannelSendChannelSubtype()
    println("[deep_recursive_trampoline_keeps_stored_captured_entry]")
    caseDeepRecursiveTrampolineKeepsStoredCapturedEntry()
    println("[stored_receiver_value_retains_captures_through_suspend_parameter]")
    caseStoredReceiverValueRetainsCapturesThroughSuspendParameter()
    caseNonpositiveDurationTimeout()
    println("[kuu690_abstract_context_element_key]")
    caseKuu690AbstractContextElementKey()
    caseCoroutineContextEmptyIdentity()
    println("[coroutine_interceptor_key_type_checks]")
    caseInterceptorKeyTypeChecks()
    runChannelCases()
    println("[migrated_mutex_unlock_on_unlocked_mutex_is_catchable_illegal_state_exception]")
    caseMigratedMutexUnlockOnUnlockedMutexIsCatchableIllegalStateException()
    println("[migrated_semaphore_release_beyond_permits_is_catchable_illegal_state_exception]")
    caseMigratedSemaphoreReleaseBeyondPermitsIsCatchableIllegalStateException()
    println("[kuu971_channel_exceptions_nullable_message]")
    caseKuu971ChannelExceptionsNullableMessage()
    println("[semaphore_constructor_permit_validation]")
    caseSemaphoreConstructorPermitValidation()
    println("[llvm_boxed_channel_close_callback]")
    caseLLVMBoxedChannelCloseCallback()
    println("[kuu3641_channel_receive_element_type]")
    caseKuu3641ChannelReceiveElementType()
    println("[llvm_channel_receive_pointer]")
    caseLLVMChannelReceivePointer()
    caseSelectedSafeContextCancellation()
    println("[deferred_numeric_sum_types]")
    caseDeferredNumericSumTypes()
    println("[kuu1353_failed_deferred_job_state]")
    case_kuu1353_failed_deferred_job_state()
}


private fun caseLLVMBoxedChannelCloseCallback() {
    val channel = Channel<Int>(1)
    var calls = 0
    val callback: (Throwable?) -> Unit = { cause ->
        calls++
        println(cause == null)
    }
    channel.invokeOnClose(callback)
    println(channel.close())
    println(calls)
}

// KUU-3641: explicit Channel.receive() retains the element type, projections,
// nullable elements, safe-call nullability, and the existing runtime behavior.
suspend fun get(ch: Channel<Int>): Int = ch.receive()
suspend fun nullable(ch: Channel<String?>): String? = ch.receive()
suspend fun outProjected(ch: Channel<out String?>): String? = ch.receive()
suspend fun inProjected(ch: Channel<in String>): Any? = ch.receive()
suspend fun starProjected(ch: Channel<*>): Any? = ch.receive()
suspend fun safeNullable(ch: Channel<String?>?): String? = ch?.receive()
suspend fun safeNonNull(ch: Channel<Int>?): Int? = ch?.receive()

fun caseKuu3641ChannelReceiveElementType() = runBlocking {
    val intChannel = Channel<Int>(1)
    intChannel.send(42)
    println(get(intChannel))

    val nullableChannel = Channel<String?>(1)
    nullableChannel.send(null)
    println(nullable(nullableChannel) == null)

    val outChannel = Channel<String?>(1)
    outChannel.send("out")
    println(outProjected(outChannel))

    val inChannel = Channel<Any?>(1)
    inChannel.send(9)
    println(inProjected(inChannel))

    val starChannel = Channel<Int>(1)
    starChannel.send(11)
    println(starProjected(starChannel))

    println(safeNullable(null))
    println(safeNonNull(null))

    val rendezvousChannel = Channel<Int>(0)
    val sender = launch { rendezvousChannel.send(13) }
    println(get(rendezvousChannel))
    sender.join()

    val closedChannel = Channel<Int>(1)
    closedChannel.close()
    try {
        closedChannel.receive()
        println("missing")
    } catch (_: ClosedReceiveChannelException) {
        println("closed")
    }
}

private fun caseLLVMChannelReceivePointer() = runBlocking {
    val channel = Channel<Int>()
    launch {
        channel.send(42)
        channel.close()
    }
    println(channel.receive())
}

private fun caseSelectedSafeContextCancellation() {
    println("[selected_safe_context_cancellation]")
    val job = Job()
    val standard: CoroutineContext? = job
    standard?.cancel()
    println(job.isCancelled)

    fun CoroutineContext.cancel(): String = "custom-cancel"
    fun CoroutineContext.cancel(reason: String): String = "custom:$reason"
    fun probe(ctx: CoroutineContext?) {
        println(ctx?.cancel())
        println(ctx?.cancel("reason"))
        var count = 0
        println(ctx?.cancel(run { count++; "arg" }))
        println(count)
    }
    probe(EmptyCoroutineContext)
    probe(null)
}

// KUU-1353: a failed async/Deferred must reach terminal job state —
// isCompleted=true, isCancelled=true, getCompleted() rethrows the failure
// exception, getCompletionExceptionOrNull() returns it. The state machine
// used to leave the deferred "not completed" after await() surfaced the
// exception, so every Job state accessor lied and getCompleted() /
// getCompletionExceptionOrNull() threw "This job has not completed yet".
@OptIn(ExperimentalCoroutinesApi::class)
private fun case_kuu1353_failed_deferred_job_state() {
    try {
        runBlocking {
            // Successful deferred: terminal-completed, not cancelled.
            val ok = async { 7 }
            println("ok.await=" + ok.await())
            println("ok.isCompleted=" + ok.isCompleted)
            println("ok.isActive=" + ok.isActive)
            println("ok.isCancelled=" + ok.isCancelled)
            println("ok.getCompleted=" + ok.getCompleted())
            println("ok.ex=" + ok.getCompletionExceptionOrNull())

            // Explicitly cancelled deferred: terminal-cancelled; join() is a
            // no-op because the *caller* is still healthy. CancellationException
            // messages differ from kotlinx ("DeferredCoroutine was cancelled"),
            // so only the exception type is asserted.
            val c = async { 1 }
            c.cancel()
            try { c.await() } catch (e: Throwable) { println("c.await threw isCE=" + (e is CancellationException)) }
            println("c.isCompleted=" + c.isCompleted)
            println("c.isActive=" + c.isActive)
            println("c.isCancelled=" + c.isCancelled)
            try { c.getCompleted(); println("c.gc-ok") } catch (e: Throwable) { println("c.gc threw isCE=" + (e is CancellationException)) }
            println("c.ex isCE=" + (c.getCompletionExceptionOrNull() is CancellationException))
            try { c.join(); println("c.join-ok") } catch (e: Throwable) { println("c.join threw") }

            // Failed deferred: await surfaces the failure, and afterwards the
            // job must still report terminal state. join() throws because the
            // failure propagated upward and cancelled the caller — the kotlinx
            // message ("BlockingCoroutine is cancelling") differs, so assert
            // the type only. The scope rethrows the child failure at the end.
            val f = async { throw IllegalStateException("x") }
            try { f.await() } catch (e: Throwable) { println("f.await threw ise=" + (e is IllegalStateException) + " msg=" + e.message) }
            println("f.isCompleted=" + f.isCompleted)
            println("f.isActive=" + f.isActive)
            println("f.isCancelled=" + f.isCancelled)
            try { f.getCompleted(); println("f.gc-ok") } catch (e: Throwable) { println("f.gc threw ise=" + (e is IllegalStateException) + " msg=" + e.message) }
            val fex = f.getCompletionExceptionOrNull()
            println("f.ex ise=" + (fex is IllegalStateException) + " msg=" + fex?.message)
            try { f.join(); println("f.join-ok") } catch (e: Throwable) { println("f.join threw isCE=" + (e is CancellationException)) }
            println("done")
        }
    } catch (e: IllegalStateException) { println("scope rethrew " + e.message) }
}
