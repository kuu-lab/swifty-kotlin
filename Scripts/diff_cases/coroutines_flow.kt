// DIFF_EXPECT_STDERR_EMPTY
import kotlinx.coroutines.flow.collectLatest
import kotlin.reflect.KCallable
import kotlin.reflect.KFunction
import kotlin.reflect.KFunction1
import kotlin.reflect.KSuspendFunction0
import kotlin.reflect.KSuspendFunction1
import kotlin.reflect.KSuspendFunction2
import kotlinx.coroutines.Job
import kotlinx.coroutines.*
import kotlinx.coroutines.CompletionHandler
import kotlin.coroutines.suspendCoroutine
import kotlin.coroutines.startCoroutine
import kotlin.coroutines.resume
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.Continuation
import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.*
import kotlin.coroutines.intrinsics.*
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.intrinsics.COROUTINE_SUSPENDED
import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.produce
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.buffer
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.onSubscription
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collect
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.toCollection
import kotlinx.coroutines.flow.dropWhile
import kotlinx.coroutines.flow.takeWhile
import kotlinx.coroutines.flow.retry
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.asFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.emitAll
import kotlinx.coroutines.flow.filterNot
import kotlinx.coroutines.flow.onEmpty
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.DEFAULT_CONCURRENCY
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.combineTransform
import kotlinx.coroutines.flow.flatMapConcat
import kotlinx.coroutines.flow.flatMapMerge
import kotlinx.coroutines.flow.flattenConcat
import kotlinx.coroutines.flow.flattenMerge
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.receiveAsFlow
import kotlinx.coroutines.flow.single
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.flow.transform
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.isActive
import kotlinx.coroutines.job
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.yield
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.fold
import kotlinx.coroutines.flow.reduce

private fun caseCachedFlowOwnershipAcrossBranchCopiesAndAsyncCapture() = runBlocking {
    val stream = flowOf(1, 2)
    val alias = stream
    for (index in 0 until 2) {
        val selected = if (index == 0) alias else stream
        selected.collect { println(it) }
    }
    val captured = flowOf(3, 4)
    async { captured.collect { println(it) } }.await()
}

private interface CallbackSuspendProbeCallbacks<T> {
    fun visit(action: (T) -> Unit)
    fun nested(action: (List<T>) -> Unit)
    fun produce(action: () -> T): T
    fun receiver(action: T.() -> Unit)
    suspend fun suspended(action: suspend (T) -> Unit)
}

private class CallbackSuspendProbeIntCallbacks : CallbackSuspendProbeCallbacks<Int> {
    override fun visit(action: (Int) -> Unit) { action(1) }
    override fun nested(action: (List<Int>) -> Unit) { action(listOf(2, 3)) }
    override fun produce(action: () -> Int): Int = action()
    override fun receiver(action: Int.() -> Unit) { 5.action() }
    override suspend fun suspended(action: suspend (Int) -> Unit) { action(6) }
}

private interface CallbackSuspendProbeConcreteCallbacks {
    fun describe(action: (Int) -> String): String = action(7)
}

private interface CallbackSuspendProbeStringCallbacks : CallbackSuspendProbeConcreteCallbacks {
    fun describe(action: (String, String) -> String): String
}

private class CallbackSuspendProbeStringImpl : CallbackSuspendProbeStringCallbacks {
    override fun describe(action: (String, String) -> String): String = action("text", "!")
}

private fun caseGenericCallbackOverridesDispatchThroughInterfaces() = runBlocking {
    val callbacks: CallbackSuspendProbeCallbacks<Int> = CallbackSuspendProbeIntCallbacks()
    callbacks.visit { println(it) }
    callbacks.nested { println(it) }
    println(callbacks.produce { 4 })
    callbacks.receiver { println(this) }
    callbacks.suspended { println(it) }
    val concrete: CallbackSuspendProbeConcreteCallbacks = CallbackSuspendProbeStringImpl()
    println(concrete.describe { "base=$it" })
    val strings: CallbackSuspendProbeStringCallbacks = CallbackSuspendProbeStringImpl()
    println(strings.describe { a, b -> a + b })
}

@JvmInline
private value class CallbackSuspendProbeIC(val s: Int?)

private var CallbackSuspendProbec: Continuation<Any>? = null

private suspend fun <T> CallbackSuspendProbesuspendMe(): T = suspendCoroutine {
    @Suppress("UNCHECKED_CAST")
    CallbackSuspendProbec = it as Continuation<Any>
}

private interface CallbackSuspendProbeIBar {
    suspend fun bar(): CallbackSuspendProbeIC?
}

private fun Int?.CallbackSuspendProbetoResultString() =
    if (this == null) "OK" else "!!! ${'$'}this"

private class CallbackSuspendProbeTest : CallbackSuspendProbeIBar {
    override suspend fun bar(): CallbackSuspendProbeIC = CallbackSuspendProbesuspendMe()

    suspend fun test1(): String {
        val b: CallbackSuspendProbeIBar = this
        return b.bar()!!.s.CallbackSuspendProbetoResultString()
    }

    suspend fun test2(): String {
        return bar()!!.s.CallbackSuspendProbetoResultString()
    }
}

private fun CallbackSuspendProbebuilder(f: suspend () -> Unit) {
    f.startCoroutine(object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) {
            result.getOrThrow()
        }
    })
}

private fun caseNullAssertOnSuspendDeliveredValueClassChecksBox() {
    var result = "FAIL"
    CallbackSuspendProbebuilder { result = CallbackSuspendProbeTest().test1() }
    CallbackSuspendProbec?.resume(CallbackSuspendProbeIC(null))
    println(result)

    result = "FAIL2"
    CallbackSuspendProbebuilder { result = CallbackSuspendProbeTest().test2() }
    CallbackSuspendProbec?.resume(CallbackSuspendProbeIC(null))
    println(result)
}

private suspend fun caseFlowTransformOrder(): String {
    val events = mutableListOf<String>()
    flow {
        emit(1)
        emit(2)
    }.map { it * 2 }
        .onEach { events += "emit:$it" }
        .collect { events += "collect:$it" }
    return events.joinToString(",")
}

private suspend fun caseFlowExceptionRecovery(): String {
    val values = flow {
        emit("first")
        throw IllegalStateException("stop")
    }.catch { emit(it.javaClass.simpleName) }
        .toList()
    return values.joinToString("|")
}

private suspend fun caseReusableBuilderFlows(): String {
    val channel = channelFlow {
        send(7)
        send(8)
    }
    val channelRuns = listOf(channel.toList(), channel.toList())
        .joinToString("/") { it.joinToString(",") }

    val callback = callbackFlow {
        trySend(9)
        trySend(10)
        close()
    }
    val callbackRuns = listOf(callback.toList(), callback.toList())
        .joinToString("/") { it.joinToString(",") }
    return "$channelRuns|$callbackRuns"
}

private fun caseFlowOfOnStartPrependsBeforeUpstreamValues() = runBlocking {
    val f = flowOf(1, 2, 3)
    println(f.onStart { emit(0) }.toList())
}

private fun caseFlowOps2DistinctRecollectionAndNulls() = runBlocking {
    val distinct = flowOf(1, 1, 2, 2, 1).distinctUntilChanged()
    println(distinct.toList())
    println(distinct.toList())
    println(flowOf<Int?>(null, null, 1, 1, null).distinctUntilChanged().toList())
    println(flowOf(1, 3, 2, 4, 1).distinctUntilChanged { a, b -> a % 2 == b % 2 }.toList())
    println(flowOf("a", "b", "cc", "dd", "e").distinctUntilChangedBy { it.length }.toList())
    println(flowOf(1, 2, 3).distinctUntilChangedBy { null }.toList())
    println(emptyFlow<Int>().distinctUntilChanged().toList())
}

private fun caseFlowTransformSuspendReceiverAndElementArguments() = runBlocking {
    flowOf(1, 2).transform<Int, Int> { emit(it) }.collect { println(it) }
}

private fun caseFlowSingleStopsAtSecondValue() = runBlocking<Unit> {
    val upstream: Flow<Int> = flow {
        try {
            emit(1)
            emit(2)
            error("upstream continued after the second value")
        } finally {
            println("finally")
        }
    }
    try {
        upstream.single()
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    println(flowOf<String?>(null).single() == null)
    try {
        emptyFlow<Int>().single()
    } catch (failure: NoSuchElementException) {
        println(failure.message)
    }
    val failure = CancellationException("upstream cancelled")
    try {
        flow<Int> { emit(1); throw failure }.single()
    } catch (caught: CancellationException) {
        println(caught === failure)
    }
}

object LeftKey : CoroutineContext.Key<RoutedElement>
object RightKey : CoroutineContext.Key<RoutedElement>
object AliasKey : CoroutineContext.Key<RoutedElement>
object FailingKey : CoroutineContext.Key<RoutedElement>
object MissingKey : CoroutineContext.Key<RoutedElement>

class RoutedElement(
    ownKey: CoroutineContext.Key<RoutedElement>,
    private val failure: IllegalStateException?
) : AbstractCoroutineContextElement(ownKey) {
    @Suppress("UNCHECKED_CAST")
    override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? {
        if (key === FailingKey && failure != null) throw failure
        if (key === AliasKey) return this as E
        return super.get(key)
    }
}

// Former testDefaultFlowRetryUsesBundledSourceValidation output contract.
private fun caseLoweringFlowRetryValidation() {
    try {
        flowOf(1).retry(0)
    } catch (e: IllegalArgumentException) {
        println("zero retry")
    }
    try {
        flowOf(1).retry(-1)
    } catch (e: IllegalArgumentException) {
        println("negative retry")
    }
}

// Former testFlowOfVarargExecutablePrintsExpectedOutput output contract.
suspend fun flowParityRunFlowOf() {
    flowOf(1, 2, 3)
        .map { it * 10 }
        .filter { it > 10 }
        .collect { println(it) }
}

private fun caseLoweringFlowOfVararg() {
    runBlocking { flowParityRunFlowOf() }
    return
}

// KUU-4133 regression: Boolean elements sent through channelFlow/produce must
// keep their Any-erased BoolBox identity at the channel-receive element
// boundary. runtimeFlowMaybeUnbox previously collapsed BoolBox to a raw 0/1
// before the value reached the collector's erased list, so `send(true)`
// printed `[1]` instead of JVM's `[true]`. Operator arguments (take counts,
// predicate decisions) still collapse to scalars.
fun caseKuu4133FlowBoolErasedElements() = runBlocking {
    // channelFlow / callbackFlow producer sends
    println(channelFlow { send(true) }.toList())
    println(channelFlow { send(false) }.toList())
    println(channelFlow { send(true); send(false) }.toList())
    println(channelFlow { trySend(true) }.toList())
    println(callbackFlow { trySend(true); close() }.toList())
    println(channelFlow { send(true) }.toList() == listOf(true))

    // Other erased send element types were already preserved
    println(channelFlow { send(1) }.toList())
    println(channelFlow { send('y') }.toList())
    println(channelFlow { send(2.5) }.toList())

    // Elements keep their box through operator chains and typed collectors
    println(channelFlow { send(true); send(false) }.filter { it }.toList())
    println(channelFlow { send(true); send(false) }.take(2).toList())
    println(channelFlow { send(true); send(false) }.takeWhile { it }.toList())
    println(channelFlow { send(false); send(true) }.dropWhile { !it }.toList())
    println(channelFlow { send(true) }.map { !it }.toList())
    channelFlow { send(true) }.collect { println("collected:$it") }
    channelFlow { send(false) }.collect { println("collected:$it") }
    println(channelFlow { send(false) }.first())
    println(channelFlow { send(true) }.single())

    // Typed channel send/receive still round-trips through the box
    val produced = produce<Boolean> { send(true); close() }
    println(produced.receive())
    val channel = Channel<Boolean>(4)
    channel.send(false)
    println(channel.receiveCatching().getOrNull())

    // flow { } emit and flowOf were already correct (KUU-4123 path)
    println(flow { emit(true) }.toList())
    println(flowOf(true, false).toList())
    println(flow { emit(false) }.toList() == listOf(false))
}

// Former testEmptyFlowExecutableEmitsNothing output contract.
suspend fun flowParityRunEmptyFlow() {
    emptyFlow<Int>()
        .collect { println(it) }
    println("done")
}

private fun caseLoweringEmptyFlow() {
    runBlocking { flowParityRunEmptyFlow() }
    return
}

// Former testAsFlowCollectionExecutablePrintsExpectedOutput output contract.
suspend fun flowParityRunAsFlow() {
    listOf(4, 5, 6)
        .asFlow()
        .map { it + 100 }
        .collect { println(it) }
}

private fun caseLoweringAsFlow() {
    runBlocking { flowParityRunAsFlow() }
    return
}

// Former testFlowBuilderCapturesOuterValExecutable output contract.
suspend fun flowParityRunCapturingFlow() {
    val base = 1000
    flow {
        for (i in 1..3) {
            emit(base + i)
        }
    }.collect { println(it) }
}

private fun caseLoweringFlowCapture() {
    runBlocking { flowParityRunCapturingFlow() }
    return
}

// Former testSuspendFunctionValuesInFlowCallbacksPreserveClosureEnvironment output contract.
suspend fun flowParityRunFilter(pred: suspend (Int) -> Boolean) {
    flow { emit(1) }.collect { v ->
        try { pred(v) } catch (e: Throwable) { }
    }
    println("filter done")
}

suspend fun flowParityRunMultiStatementCollector() {
    val scale = 2
    val op = { value: Int -> println(value * scale) }
    var n = 0
    flow { emit(1) }.collect { v -> op(v); n += 1 }
    println(n)
}

suspend fun <T> Flow<T>.flowParityOnCompletionX(action: suspend (Throwable?) -> Unit): Flow<T> {
    return flow {
        this@flowParityOnCompletionX.collect { emit(it) }
        action(null)
    }
}

private fun caseLoweringSuspendFlowEnvironment() {
    runBlocking {
        flowParityRunFilter { println("predicate"); true }
        flowParityRunMultiStatementCollector()
        flow { emit(1) }.flowParityOnCompletionX { cause ->
            if (cause == null) println("completion")
        }.collect { }
    }
}

// Former testTransformLatestPreservesColdStreamingAndDownstreamFailures output contract.
private fun caseLoweringTransformLatestColdStreaming() = runBlocking {
    val transformed = flow<Int> {
        println("start")
        emit(1)
        println("unreachable")
        emit(2)
    }.transformLatest<Int, String> { value ->
        emit("value=$value")
        println("unreachable transform")
    }
    println("constructed")
    try {
        transformed.collect { value ->
            println(value)
            throw IllegalStateException("downstream")
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    try {
        transformed.collect { value ->
            println(value)
            throw IllegalStateException("downstream")
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

// Former testTransformLatestFailureDropsBufferedValues output contract.
private fun caseLoweringTransformLatestFailureDrop() = runBlocking {
    try {
        flowOf(1, 2, 3).transformLatest<Int, String> { value ->
            if (value == 2) throw IllegalStateException("transform blew up")
            emit("v$value")
        }.collect { println(it) }
    } catch (e: IllegalStateException) {
        println("caught:${e.message}")
    }
    try {
        flowOf(1, 2, 3).transformLatest<Int, String> { value ->
            if (value == 3) throw IllegalStateException("last blew up")
            emit("p$value")
        }.collect { println(it) }
    } catch (e: IllegalStateException) {
        println("caught:${e.message}")
    }
}

// Former testRunBlockingResolvesMaterializedSuspendCallable output contract.
fun flowParityRunCollect(source: Flow<Int>, collector: suspend (Int) -> Unit) = runBlocking {
    source.collect(collector)
}

private fun caseLoweringSuspendCallableLauncher() {
    flowParityRunCollect(flowOf(1, 2, 3)) { delay(1); println(it) }
}

// Former testSuspendCallableValuesPreserveCapturesResultsAndExceptions output contract.
suspend fun flowParityZero(block: suspend () -> String): String = block()
suspend fun flowParityOne(block: suspend (Int) -> Int): Int = block(4)
suspend fun flowParityTwo(block: suspend (Int, Int) -> Int): Int = block(4, 5)
suspend fun flowParityThree(block: suspend (Int, Int, Int) -> Int): Int = block(4, 5, 6)
suspend fun flowParityFour(block: suspend (Int, Int, Int, Int) -> Int): Int = block(4, 5, 6, 7)
suspend fun flowParityFive(block: suspend (Int, Int, Int, Int, Int) -> Int): Int = block(4, 5, 6, 7, 8)
suspend fun flowParityReceiver(block: suspend String.(Int) -> String): String = "value".block(6)
suspend fun flowParityReferenced(): String { delay(1); return "ref" }

fun flowParityMakeReceiver(prefix: String, suffix: String): suspend String.(Int) -> String = {
    delay(1)
    "$prefix$this:$it$suffix"
}

private fun caseLoweringSuspendCallableValues() {
    runBlocking {
        val prefix = "capture"
        println(flowParityZero { delay(1); prefix })
        println(flowParityOne { delay(1); it + 3 })
        println(flowParityTwo { a, b -> delay(1); a + b })
        println(flowParityThree { a, b, c -> delay(1); a + b + c })
        println(flowParityFour { a, b, c, d -> delay(1); a + b + c + d })
        println(flowParityFive { a, b, c, d, e -> delay(1); a + b + c + d + e })
        println(flowParityReceiver(flowParityMakeReceiver("[", "]")))
        try { flowParityZero { delay(1); throw IllegalStateException("delayed") } }
        catch (e: IllegalStateException) { println(e.message) }
        try { flowParityZero { throw IllegalStateException("immediate") } }
        catch (e: IllegalStateException) { println(e.message) }
        println(flowParityZero(::flowParityReferenced))
    }
}

// Former testSuspendBlocksPreserveCapturesInContextAndTimeout output contract.
private fun caseLoweringSuspendBlockCaptures() = runBlocking {
    val captured = 40
    println(withTimeout(1000) { delay(1); captured + 1 })
    println(withTimeoutOrNull(1000) { delay(1); captured + 2 })
    println(withContext(Dispatchers.Default) { delay(1); captured + 3 })
    println(withTimeout(1000.milliseconds) { delay(1.milliseconds); captured + 4 })
    println(withTimeoutOrNull(1000.milliseconds) { delay(1L); captured + 5 })
}

// Former testSuspendPredicatesPreserveBooleanResultsAndCallerContext output contract.
suspend fun flowParityPredicate(block: suspend (Int) -> Boolean): Boolean = block(2)

private fun caseLoweringSuspendPredicates() = runBlocking {
    val limit = 30
    println(flowParityPredicate { delay(1); it <= limit })
    println(flowParityPredicate { delay(1); it > limit })
    println(flowOf(1, 2, 3, 4).map { it * 10 }
        .takeWhile { delay(1); it <= limit }.dropWhile { delay(1); it < 20 }.toList())
    println(coroutineContext.job.isActive)
}

// Migrated cached Native onEmpty and cold suspend-predicate executable observations.
private fun caseFlowOnEmptyMixedEmissions() = runBlocking {
    println(emptyFlow<Int>().onEmpty {
        emit(7)
        emitAll(flowOf(8, 9))
    }.toList())
    println(emptyFlow<Int>().onEmpty {
        emitAll(flowOf(8, 9))
        emit(7)
    }.toList())
    println(emptyFlow<Int>().onEmpty {
        emit(7)
        emit(8)
        emitAll(flowOf(9))
    }.toList())
    var fallbackCalls = 0
    val fallback = emptyFlow<Int>().onEmpty {
        fallbackCalls += 1
        emit(1)
        emitAll(emptyFlow<Int>())
        emit(2)
        emitAll(flowOf(3, 4))
        emit(5)
        emitAll(flowOf(6))
        emit(7)
    }
    println("fallbackCalls:$fallbackCalls")
    println(fallback.toList())
    println(fallback.toList())
    println("fallbackCalls:$fallbackCalls")
    println(emptyFlow<Int?>().onEmpty {
        emit(null)
        emitAll(flowOf(8, null))
        emit(9)
    }.toList())
    var calls = 0
    println(flowOf(10).onEmpty {
        calls += 1
        emit(7)
        emitAll(flowOf(8, 9))
    }.toList())
    println("calls:$calls")
    println(emptyFlow<Int>().onEmpty { emit(10) }.toList())
    println(flow<Int> {
        emit(7)
        emitAll(flowOf(8, 9))
    }.toList())
    try {
        emptyFlow<Int>().onEmpty {
            emit(7)
            emitAll(flow<Int> { throw IllegalArgumentException("nested") })
            emit(8)
        }.collect { println("value:$it") }
    } catch (e: IllegalArgumentException) {
        println("failure:${e.message}")
    }
    Unit
}

private fun caseColdFlowSuspendPredicates() = runBlocking {
    val limit = 30
    println(flowOf(10, 20, 30, 40).filter { delay(1); it <= limit }.toList())
    println(flowOf(10, 20, 30, 40).filterNot { delay(1); it <= limit }.toList())
    println(flowOf(10, 20, 30, 40).dropWhile { delay(1); it < 20 }.toList())
    println(flowOf(10, 20, 30, 40).takeWhile { delay(1); it <= limit }.toList())
    try {
        flowOf(1, 2, 3).filter { delay(1); true }.collect {
            delay(1)
            println(it)
            if (it == 2) throw IllegalStateException("collector")
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    withContext(Dispatchers.Default) {
        println(flowOf(10, 20, 30).filter { delay(1); it <= 20 }.toList())
        println(flowOf(10, 20, 30).dropWhile { delay(1); it < 20 }.toList())
    }
}

// Former testSuspendReceiverCallableUnwindsBeforeJoin output contract.
suspend fun flowParityInvokeReceiver(block: suspend String.(Int) -> Unit) {
    "receiver".block(7)
}

private fun caseLoweringSuspendReceiverUnwind() {
    runBlocking {
        val job = launch(start = CoroutineStart.UNDISPATCHED) {
            flowParityInvokeReceiver {
                try {
                    println(this)
                    delay(1000)
                    println("not cancelled")
                } finally {
                    println("finally $it")
                }
            }
        }
        println("cancel")
        job.cancel()
        job.join()
        println("joined")
    }
}

// Former testSuspendSupervisorScopeKeepsHandledFailuresIsolated output contract.
private fun caseLoweringSuspendSupervisorScope() = runBlocking {
    supervisorScope {
        val child = async {
            delay(1)
            throw IllegalStateException("child")
        }
        try {
            child.await()
        } catch (error: IllegalStateException) {
            println(error.message)
        }
    }
    delay(1)
    println("finished")
}

// Former testFailedBlockingCoroutineDoesNotCancelLaterLaunches output contract.
private fun caseLoweringFailedBlockingCoroutine() {
    try {
        runBlocking {
            launch(start = CoroutineStart.UNDISPATCHED) {
                delay(1)
                throw IllegalStateException("child")
            }
        }
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    runBlocking {
        val child = launch(start = CoroutineStart.UNDISPATCHED) {
            println("next")
        }
        child.join()
    }
}

fun lookupName(context: CoroutineContext): CoroutineName? = context[CoroutineName]

fun caseKuu3700CoroutineNameErasedType() {
    val first = CoroutineName("first")
    val erased: Any = first
    println(erased is CoroutineName)
    println(erased is CoroutineContext.Element)
    println(erased is CoroutineContext)
    println(erased is String)
    println(lookupName(first)?.name)
    println(first[CoroutineName]?.name)
    println(lookupName(EmptyCoroutineContext)?.name)
    val combined: CoroutineContext = Dispatchers.Default + first
    println(lookupName(combined)?.name)
    println(lookupName(combined) === first)
}

private fun caseCoroutineContextGetQueriesRightmostElementFirst() {
    val failure = IllegalStateException("lookup failed")
    val left = RoutedElement(LeftKey, null)
    val right = RoutedElement(RightKey, failure)
    val mixed: CoroutineContext = CoroutineName("control") + left + right
    println(left[AliasKey] === left)
    println(mixed[AliasKey] === right)
    println(mixed[LeftKey] === left)
    println(mixed[RightKey] === right)
    println(mixed[CoroutineName]?.name)
    println(mixed[MissingKey] == null)
    try {
        println(mixed[FailingKey])
    } catch (caught: IllegalStateException) {
        println(caught === failure)
    }
}

suspend fun boom(): Int {
    throw RuntimeException("boom")
}

private suspend fun CoroutineScope.observeIndependentFailure(useCollection: Boolean) {
    val pending = CompletableDeferred<Int>()
    val problem = IllegalStateException("later")
    val failed = CompletableDeferred<Int>()
    failed.completeExceptionally(problem)
    val observed = async(start = CoroutineStart.UNDISPATCHED) {
        try {
            if (useCollection) listOf(pending, failed).awaitAll() else awaitAll(pending, failed)
            false
        } catch (ex: Throwable) {
            ex === problem
        }
    }
    // Complete the first input even on a slow path, so a regression cannot hang the case.
    println(observed.isCompleted)
    println(pending.isActive)
    pending.complete(7)
    println(observed.await())
}

private fun caseCollectionAwaitAllAndJoinAllResolveAndRun() = runBlocking {
    val ds = listOf(async { 1 }, async { 2 }, async { 3 })
    println(ds.awaitAll().sum())

    var counter = 0
    val js = listOf(launch { counter += 1 }, launch { counter += 10 })
    js.joinAll()
    println(counter)

    try {
        coroutineScope {
            listOf(async { 10 }, async { boom() }).awaitAll()
        }
    } catch (e: Throwable) {
        println(e.message)
    }
    observeIndependentFailure(false)
    observeIndependentFailure(true)
    val first = CompletableDeferred<Int>()
    val last = CompletableDeferred<Int>()
    last.complete(5)
    first.complete(9)
    println(awaitAll(first, last, first))
    println(listOf(first, last, first).awaitAll())
    println(awaitAll<Int>().size)
    println(emptyList<Deferred<Int>>().awaitAll().size)
    println("done")
}

class ContextOwner(val coroutineContext: String) {
    fun value(): String = coroutineContext
}

private fun caseCoroutineScopeAmbientContext() = runBlocking {
    println(ContextOwner("custom").value())
    println(coroutineContext.job.isActive)
    supervisorScope {
        println(coroutineContext.isActive)
    }
    launch {
        println(coroutineContext.job.isActive)
    }.join()
}

private fun caseFlowOps2LatestTransforms() = runBlocking {
    val mapped = flowOf(1, 2, 3).mapLatest { it * 10 }
    println(mapped.toList())
    println(mapped.toList())
    val transformed = flowOf(1, 2, 3).transformLatest<Int, Int> { value ->
        if (value != 2) {
            emit(value)
            emit(value * 10)
        }
    }
    println(transformed.toList())
    println(transformed.toList())
    println(flowOf(1).conflate().toList())
    println(flowOf(1, 2).flatMapLatest { flowOf(it, it * 10) }.toList())
}

fun runCollect(source: Flow<Int>, action: suspend (Int) -> Unit) = runBlocking {
    source.collect(action)
}

private fun caseFlowSuspendCollectorFailureReachesCatchOutsideRunBlockingHelper() {
    val failure: suspend (Int) -> Unit = { throw IllegalArgumentException("converted") }
    try { runCollect(flowOf(1), failure) }
    catch (e: IllegalArgumentException) { println("specific:${e.message}") }
    catch (e: Throwable) { println("other:${e.message}") }
}

private fun caseFlowOps2ChannelConsumption() = runBlocking {
    val channel = Channel<Int>(3)
    channel.send(1)
    channel.send(2)
    channel.close()
    val received = channel.receiveAsFlow()
    println(received.toList())
    println(received.toList())
    val consumed = Channel<String>(2)
    consumed.send("a")
    consumed.send("b")
    consumed.close()
    val once = consumed.consumeAsFlow()
    println(once.toList())
    try {
        once.toList()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private fun virtualYieldContinuationResult(): String {
    val first = gen().joinToString()
    val second = gen().joinToString()
    return "$first|$second"
}

private var was = false

private fun gen() = generate<Int> {
    if (was) {
        yield(-1)
        return@generate
    }
    for (i in 1..2) yield(i)
    was = true
}

private interface Generator<in T> {
    suspend fun yield(value: T)
}

private fun <T> generate(block: suspend Generator<T>.() -> Unit): Sequence<T> =
    GeneratedSequence(block)

private class GeneratedSequence<out T>(
    private val block: suspend Generator<T>.() -> Unit
) : Sequence<T> {
    override fun iterator(): Iterator<T> = GeneratedIterator(block)
}

private class GeneratedIterator<T>(
    block: suspend Generator<T>.() -> Unit
) : AbstractIterator<T>(), Generator<T> {
    private var nextStep: Continuation<Unit> = block.createCoroutine(
        this,
        object : Continuation<Unit> {
            override val context = EmptyCoroutineContext
            override fun resumeWith(data: Result<Unit>) {
                data.getOrThrow()
                done()
            }
        }
    )

    override fun computeNext() {
        nextStep.resume(Unit)
    }

    override suspend fun yield(value: T) =
        suspendCoroutineUninterceptedOrReturn<Unit> { continuation ->
            setNext(value)
            nextStep = continuation
            COROUTINE_SUSPENDED
        }
}

private fun caseVirtualYieldContinuation() {
    println(virtualYieldContinuationResult())
}

private interface AsyncGenerator<in T> {
    suspend fun yield(value: T)
}

private interface AsyncSequence<out T> {
    operator fun iterator(): AsyncIterator<T>
}

private interface AsyncIterator<out T> {
    suspend operator fun hasNext(): Boolean
    suspend operator fun next(): T
}

private fun <T> asyncGenerate(block: suspend AsyncGenerator<T>.() -> Unit): AsyncSequence<T> =
    object : AsyncSequence<T> {
        override fun iterator(): AsyncIterator<T> {
            val iterator = AsyncGeneratorIterator<T>()
            iterator.nextStep = block.createCoroutine(receiver = iterator, completion = iterator)
            return iterator
        }
    }

private class AsyncGeneratorIterator<T> : AsyncIterator<T>, AsyncGenerator<T>, Continuation<Unit> {
    var computedNext = false
    var nextValue: T? = null
    var nextStep: Continuation<Unit>? = null
    var computesNext = false
    var computeContinuation: Continuation<*>? = null

    override val context = EmptyCoroutineContext

    suspend fun computeHasNext(): Boolean =
        suspendCoroutineUninterceptedOrReturn { continuation ->
            computesNext = false
            computeContinuation = continuation
            nextStep!!.resume(Unit)
            COROUTINE_SUSPENDED
        }

    suspend fun computeNext(): T =
        suspendCoroutineUninterceptedOrReturn { continuation ->
            computesNext = true
            computeContinuation = continuation
            nextStep!!.resume(Unit)
            COROUTINE_SUSPENDED
        }

    @Suppress("UNCHECKED_CAST")
    fun resumeIterator(exception: Throwable?) {
        if (exception != null) {
            done()
            computeContinuation!!.resumeWithException(exception)
            return
        }
        if (computesNext) {
            computedNext = false
            (computeContinuation as Continuation<T>).resume(nextValue as T)
        } else {
            (computeContinuation as Continuation<Boolean>).resume(nextStep != null)
        }
    }

    override suspend fun hasNext(): Boolean {
        if (!computedNext) return computeHasNext()
        return nextStep != null
    }

    override suspend fun next(): T {
        if (!computedNext) return computeNext()
        computedNext = false
        return nextValue as T
    }

    private fun done() {
        computedNext = true
        nextStep = null
    }

    override fun resumeWith(result: Result<Unit>) {
        done()
        resumeIterator(result.exceptionOrNull())
    }

    override suspend fun yield(value: T): Unit =
        suspendCoroutineUninterceptedOrReturn { continuation ->
            computedNext = true
            nextValue = value
            nextStep = continuation
            resumeIterator(null)
            COROUTINE_SUSPENDED
        }
}

private class EmptyContinuation : Continuation<Unit> {
    override val context = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) {
        result.getOrThrow()
    }
}

private fun builder(block: suspend () -> Unit) {
    block.startCoroutine(EmptyContinuation())
}

private fun asyncIteratorStoredContinuationResult(): String {
    val sequence = asyncGenerate<String> {
        yield("O")
        yield("K")
    }
    var result = ""
    builder {
        for (item in sequence) result += item
    }
    return result
}

private fun caseAsyncIteratorStoredContinuation() {
    println(asyncIteratorStoredContinuationResult())
}

private fun caseCoroutineYieldFifoOrder() = runBlocking {
    launch { println("A1"); yield(); println("A2") }
    launch { println("B1"); yield(); println("B2") }
    println("M"); yield(); println("M2"); yield(); println("M3")
}

private fun caseAsyncWaitsForNestedChildren() = runBlocking {
    async {
        println("outer async first")
        launch {
            println("nested launch first")
            yield()
            println("nested launch second")
        }
        async {
            println("nested async first")
            yield()
            println("nested async second")
        }
        yield()
        println("outer async second")
    }
    launch {
        println("sibling launch first")
        yield()
        println("sibling launch second")
    }
    yield()
    println("nested parent")
}

private suspend fun rawContinuationTypeCheck(): Boolean = suspendCoroutineUninterceptedOrReturn { continuation ->
    val value: Any = continuation
    println(value is Continuation<*>)
    println(Continuation::class.isInstance(value))
    println(value is String)
    continuation.resume(value is Continuation<*>)
    COROUTINE_SUSPENDED
}

private suspend fun safeContinuationTypeCheck(): Boolean = suspendCoroutine { continuation ->
    val value: Any = continuation
    println(value is Continuation<*>)
    println(Continuation::class.isInstance(value))
    continuation.resume(value is Continuation<*>)
}

private fun caseContinuationTypeChecks() {
    val completion = object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
    }
    val block: suspend () -> Unit = { println(rawContinuationTypeCheck()); println(safeContinuationTypeCheck()) }
    block.startCoroutine(completion)
}

@JvmInline
private value class ErasedCoroutineValue(val s: String)

private interface ErasedSuspendBase<T> {
    suspend fun g(): T
}

private class ErasedSuspendDerived : ErasedSuspendBase<ErasedCoroutineValue> {
    override suspend fun g(): ErasedCoroutineValue = suspendCoroutine {
        it.resume(ErasedCoroutineValue("OK"))
    }
}

private fun caseErasedGenericInterfaceRestoresSuspendValueClassResult() {
    val base: ErasedSuspendBase<*> = ErasedSuspendDerived()
    val work: suspend () -> Unit = {
        println((base.g() as ErasedCoroutineValue).s)
    }
    work.startCoroutine(object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) {
            result.getOrThrow()
        }
    })
}

@JvmInline
private value class EntityIdResumeValue(val value: String)

private interface EntityBaseResumeValue<out ID> {
    suspend fun id(): ID
}

private interface EntityResumeValue : EntityBaseResumeValue<EntityIdResumeValue>

private var storedEntityContinuation: Continuation<EntityIdResumeValue>? = null

private class EntityStubResumeValue : EntityResumeValue {
    override suspend fun id(): EntityIdResumeValue = suspendCoroutine { storedEntityContinuation = it }
}

private suspend fun testResumeValue(): EntityIdResumeValue {
    val entity: EntityResumeValue = EntityStubResumeValue()
    return entity.id()
}

private fun builderResumeValue(block: suspend () -> Unit) {
    block.startCoroutine(Continuation(EmptyCoroutineContext) { it.getOrThrow() })
}

private fun caseResumeBoxesValueClassFromSupertypeTypeParameter() {
    var result = "FAIL"
    builderResumeValue { result = testResumeValue().value }
    storedEntityContinuation?.resume(EntityIdResumeValue("OK"))
    println(result)
}

@JvmInline
private value class EntityIdResumeFailure(val value: String)

private interface EntityBaseResumeFailure<out ID> {
    suspend fun id(): ID
}

private interface EntityResumeFailure : EntityBaseResumeFailure<EntityIdResumeFailure>

private var entityResumeFailureMessage = "FAIL"

private class EntityStubResumeFailure : EntityResumeFailure {
    override suspend fun id(): EntityIdResumeFailure = error("OK")
}

private suspend fun testResumeFailure(): EntityIdResumeFailure {
    val entity: EntityResumeFailure = EntityStubResumeFailure()
    return entity.id()
}

private fun builderResumeFailure(block: suspend () -> Unit) {
    block.startCoroutine(Continuation(EmptyCoroutineContext) {
        entityResumeFailureMessage = it.exceptionOrNull()!!.message!!
    })
}

private fun caseResumeWithExceptionPropagatesForValueClassFromSupertype() {
    builderResumeFailure { testResumeFailure().value }
    println(entityResumeFailureMessage)
}

private fun caseCoroutineStartUndispatched() = runBlocking {
    val job = launch(start = CoroutineStart.UNDISPATCHED) {
        println("undispatched1")
        yield()
        println("undispatched2")
    }
    println("after launch")
    job.join()
}

// KUU-4123 regression: enum elements crossing erased flow/channel storage must
// keep their enum identity. A suspend-builder `emit`/`send` previously arrived
// at `toList` as a raw ordinal, so the collected list printed `[0]` and failed
// `==` against `listOf(Color.RED)` while `flowOf` stayed correct.
enum class Color { RED, GREEN, BLUE }

fun caseKuu4123FlowEnumErasedElements() = runBlocking {
    // flow { } suspend-builder emission
    println(flow { emit(Color.RED) }.toList())
    println(flow { emit(Color.RED); emit(Color.GREEN) }.toList())
    println(flow { emit(Color.RED) }.toList() == listOf(Color.RED))
    println(flow { emit(Color.RED) }.toList() == flowOf(Color.RED).toList())

    // channelFlow / callbackFlow producer sends
    println(channelFlow { send(Color.GREEN) }.toList())
    println(channelFlow { send(Color.RED) }.toList() == listOf(Color.RED))
    println(channelFlow { trySend(Color.BLUE) }.toList())
    println(callbackFlow { trySend(Color.BLUE); close() }.toList())

    // Typed channel send/receive still round-trips through the box
    val produced = produce<Color> { send(Color.RED); close() }
    println(produced.receive())
    val channel = Channel<Color>(4)
    channel.send(Color.GREEN)
    println(channel.receiveCatching().getOrNull())

    // Unaffected paths stay correct
    println(flow { emit(Color.BLUE) }.first())
    val manual = mutableListOf<Color>()
    flow { emit(Color.GREEN) }.collect { manual.add(it) }
    println(manual == listOf(Color.GREEN))
    println(flow<Color?> { emit(null) }.toList())
    println(flow { emit(42) }.toList())
    println(flow { emit(Unit) }.toList())
}

private fun caseFlowFlattenAndMergeOperators() = runBlocking {
    println(flowOf(flowOf(1, 2), flowOf(3, 4)).flattenConcat().toList())
    println(flowOf(flowOf(1), emptyFlow<Int>(), flowOf(2)).flattenConcat().toList())
    println(emptyFlow<Flow<Int>>().flattenConcat().toList())
    println(merge(flowOf(1, 2), flowOf(3, 4)).toList().sorted())
    println(listOf(flowOf(1, 2), flowOf(3, 4)).merge().toList().sorted())
    println(flow<Int> { emit(4); emit(3); emit(2); emit(1) }.toList().sorted())
    println(listOf(flowOf(2, 1)).merge().toList().sorted())
    println(listOf(flowOf(1, 3, 2)).merge().toList().sortedDescending())
    println(emptyList<Flow<Int>>().merge().toList())
    println(flowOf(flowOf(1, 2), flowOf(3, 4)).flattenMerge().toList().sorted())
    println(flowOf(flowOf(1, 2), flowOf(3, 4)).flattenMerge(1).toList())
    try {
        flowOf(flowOf(1)).flattenMerge(0).toList()
    } catch (e: IllegalArgumentException) {
        println("flattenMerge(0)")
    }
    println(DEFAULT_CONCURRENCY > 0)
}

private fun caseFlowCombineTransformOperators() = runBlocking {
    // Use explicitly typed transform values because lambda literals
    // cannot yet be checked against a FlowCollector-receiver parameter at a call
    // site (KUU-1378 builder-inference gap).
    val pairSum: suspend FlowCollector<Int>.(Int, Int) -> Unit = { a, b -> emit(a + b) }
    println(flowOf(1).combineTransform(flowOf(2), pairSum).toList())
    val pairTwice: suspend FlowCollector<Int>.(Int, Int) -> Unit = { a, b -> emit(0); emit(a + b) }
    println(flowOf(1).combineTransform(flowOf(2), pairTwice).toList())
    val pairDash: suspend FlowCollector<String>.(Int, Int) -> Unit = { a, b -> emit("$a-$b") }
    val pairCombined = flowOf(1, 2).combineTransform(flowOf(3), pairDash).toList()
    println(pairCombined.last())
    val tripleSum: suspend FlowCollector<Int>.(Int, Int, Int) -> Unit =
        { a, b, c -> emit(a + b + c) }
    println(combineTransform(flowOf(1), flowOf(2), flowOf(3), tripleSum).toList())
    val quadSum: suspend FlowCollector<Int>.(Int, Int, Int, Int) -> Unit =
        { a, b, c, d -> emit(a + b + c + d) }
    println(
        combineTransform(flowOf(1), flowOf(2), flowOf(3), flowOf(4), quadSum).toList()
    )
    val quintSum: suspend FlowCollector<Int>.(Int, Int, Int, Int, Int) -> Unit =
        { a, b, c, d, e -> emit(a + b + c + d + e) }
    println(
        combineTransform(flowOf(1), flowOf(2), flowOf(3), flowOf(4), flowOf(5), quintSum).toList()
    )
    val arraySum: suspend FlowCollector<Int>.(Array<Int>) -> Unit =
        { values -> emit(values.sum()) }
    println(combineTransform(flowOf(1), flowOf(2), transform = arraySum).toList())
    val iterableCombined = combineTransform(listOf(flowOf(1, 2), flowOf(3, 4)), arraySum).toList()
    println(iterableCombined.last())
    // An empty input flow yields no emissions.
    println(combineTransform(listOf(flowOf(1), emptyFlow<Int>()), arraySum).toList())

    val leftReady = Channel<Unit>(0)
    val allowLeftUpdate = Channel<Unit>(0)
    val leftUpdated = Channel<Unit>(0)
    val liveLeft = flow {
        emit(1)
        leftReady.send(Unit)
        allowLeftUpdate.receive()
        emit(2)
        leftUpdated.send(Unit)
    }
    val liveRight = flow {
        leftReady.receive()
        emit(10)
        allowLeftUpdate.send(Unit)
        leftUpdated.receive()
        emit(20)
    }
    println(liveLeft.combineTransform(liveRight, pairDash).toList())
}

private fun makeColdFlattenedPipeline(source: Flow<Int>): Flow<String> {
    return source
        .flatMapConcat { v ->
            flow {
                emit("a-$v")
                emit("b-$v")
            }
        }
        .map { "mapped-$it" }
}

private fun caseFlowFlatMapOperators() = runBlocking {
    // 1. Cold semantics verification (KUU-1350):
    // Transform must not run at construction time (touched == 0).
    var touched = 0
    val coldFlow = flowOf(1, 2).flatMapConcat {
        touched++
        flowOf(it * 10)
    }
    println("touched before: $touched")
    println(coldFlow.toList())
    println("touched after: $touched")

    // 2. Non-suspend pipeline composition
    val pipeline = makeColdFlattenedPipeline(flowOf(1, 2))
    println(pipeline.toList())

    // 3. flatMapMerge with default concurrency and custom concurrency
    println(flowOf(1, 2).flatMapMerge { flowOf(it, it * 100) }.toList().sorted())
    println(flowOf(1, 2).flatMapMerge(2) { flowOf(it, it * 100) }.toList().sorted())
    println(flowOf(1, 2).flatMapMerge(1) { flowOf(it, it * 100) }.toList())
    try {
        flowOf(1).flatMapMerge(0) { flowOf(it) }.toList()
    } catch (e: IllegalArgumentException) {
        println("invalid concurrency")
    }

    // 4. flatMapLatest
    println(flowOf(1, 2).flatMapLatest { flowOf(it * 5) }.toList())
}

@OptIn(kotlinx.coroutines.InternalCoroutinesApi::class)
private fun coroutineStartIsLazy(start: CoroutineStart): Boolean = start.isLazy

private fun caseCoroutineStartIsLazy() {
    println(coroutineStartIsLazy(CoroutineStart.DEFAULT))
    println(coroutineStartIsLazy(CoroutineStart.LAZY))
    println(coroutineStartIsLazy(CoroutineStart.ATOMIC))
    println(coroutineStartIsLazy(CoroutineStart.UNDISPATCHED))
}

private fun caseCoroutineStartDefault() = runBlocking {
    val job = launch(start = CoroutineStart.DEFAULT) { println("default body") }
    println("after launch")
    yield()
    println("completed without join: ${job.isCompleted}")
    job.join()
}

private fun runFlowCases() = runBlocking {
    println("[flow_ops2_channel_consumption]")
    caseFlowOps2ChannelConsumption()
    println("[coroutine_context_get_queries_rightmost_element_first]")
    caseCoroutineContextGetQueriesRightmostElementFirst()
    println("[collection_await_all_and_join_all_resolve_and_run]")
    caseCollectionAwaitAllAndJoinAllResolveAndRun()
    println("[coroutine_scope_ambient_context]")
    caseCoroutineScopeAmbientContext()
    println("[flow_ops2_latest_transforms]")
    caseFlowOps2LatestTransforms()
    println("[flow_suspend_collector_failure_reaches_catch_outside_run_blocking_helper]")
    caseFlowSuspendCollectorFailureReachesCatchOutsideRunBlockingHelper()
    println("[flow_single_stops_at_second_value]")
    caseFlowSingleStopsAtSecondValue()
    println("[flow_of_on_start_prepends_before_upstream_values]")
    caseFlowOfOnStartPrependsBeforeUpstreamValues()
    println("[flow_ops2_distinct_recollection_and_nulls]")
    caseFlowOps2DistinctRecollectionAndNulls()
    println("[flow_transform_suspend_receiver_and_element_arguments]")
    caseFlowTransformSuspendReceiverAndElementArguments()
    println("[flow_transform_order] ${caseFlowTransformOrder()}")
    println("[flow_exception_recovery] ${caseFlowExceptionRecovery()}")
    println("[reusable_builder_flows] ${caseReusableBuilderFlows()}")
}

class BufferOwner {
    fun buffer(capacity: Int): String = "owner=$capacity"
}

fun userFlowBuffer(): String {
    fun Flow<Int>.buffer(capacity: Int): String = "user-flow=$capacity"
    return flowOf(1).buffer(-3)
}

private fun caseFlowBufferCapacityValidation() = runBlocking {
    val source = flowOf(1, 2)
    println("default=" + source.buffer().toList())
    println("zero=" + source.buffer(0).toList())
    println("two=" + source.buffer(2).toList())
    println("buffered=" + source.buffer(Channel.BUFFERED).toList())
    source.buffer(Channel.CONFLATED)
    println("conflated=accepted")
    source.buffer(0, BufferOverflow.DROP_LATEST)
    println("drop-latest=accepted")
    source.buffer(onBufferOverflow = BufferOverflow.DROP_OLDEST)
    println("default-overflow=accepted")
    try {
        source.buffer(-3)
        println("negative=accepted")
    } catch (e: IllegalArgumentException) {
        println("negative=rejected")
    }
    try {
        source.buffer(-3, BufferOverflow.DROP_LATEST)
        println("negative-overflow=accepted")
    } catch (e: IllegalArgumentException) {
        println("negative-overflow=rejected")
    }
    try {
        source.buffer(Channel.CONFLATED, BufferOverflow.DROP_OLDEST)
        println("conflated-overflow=accepted")
    } catch (e: IllegalArgumentException) {
        println("conflated-overflow=rejected")
    }
    println(BufferOwner().buffer(-3))
    println(userFlowBuffer())
}


fun caseKuu1295FlowMissingOperators() = runBlocking {
    val f = flowOf(1, 2, 3)
    val dropped = f.drop(1)
    println(dropped.toList())
    println(dropped.toList())
    println(f.drop(0).toList())
    println(f.drop(5).toList())
    println(emptyFlow<Int>().drop(1).toList())
    try {
        f.drop(-1)
    } catch (e: IllegalArgumentException) {
        println("negative drop")
    }

    val started = flow<Int> {
        println("upstream")
        emit(1)
    }.onStart {
        println("start")
        emit(0)
    }
    println("constructed")
    println(started.toList())
    println(started.toList())
    println(emptyFlow<Int>().onStart { emit(4) }.toList())
    try {
        f.onStart { throw IllegalStateException("start failed") }.toList()
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    println(f.buffer().toList())
    println(f.buffer(0).toList())
    println(f.buffer(2).toList())
    try {
        f.buffer(-3)
    } catch (e: IllegalArgumentException) {
        println("negative buffer")
    }

    println(f.first { it > 1 })
    println(flow<Int> {
        emit(1)
        emit(2)
        throw IllegalStateException("must not reach")
    }.first { it == 2 })
    println(flowOf<Int?>(1, null, 3).first { it == null })
    try {
        f.first { it > 3 }
    } catch (e: NoSuchElementException) {
        println("no match")
    }
    try {
        emptyFlow<Int>().first { true }
    } catch (e: NoSuchElementException) {
        println("empty")
    }
    try {
        f.first { throw IllegalStateException("predicate failed") }
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    println(f.toCollection(mutableListOf()))
    val destination = mutableListOf(9)
    println(f.toCollection(destination) === destination)
    println(destination)
    println(flowOf(1, 1, 2).toCollection(linkedSetOf(9)))
    println(emptyFlow<Int>().toCollection(destination) === destination)
    println(flowOf<Int?>(1, null).toCollection(mutableListOf<Int?>()))
}

private var genericUnitSaved: Continuation<*>? = null
private object GenericUnitDummy
private suspend fun <T> genericUnitTx(block: () -> T): T = suspendCoroutine { genericUnitSaved = it; block() }
private suspend fun genericUnitSuspect() { genericUnitTx { GenericUnitDummy } }

@Suppress("UNCHECKED_CAST")
private fun <T> genericUnitEvil(): T = 42 as T

private fun caseGenericUnitResultCoercion() {
    var result: Any? = null
    var done = false
    val completion = Continuation<Unit>(EmptyCoroutineContext) { value ->
        println("completion=" + (value.exceptionOrNull()?.toString() ?: "ok"))
    }
    (suspend { result = genericUnitSuspect(); done = true }).startCoroutine(completion)
    println("before=$done")
    (genericUnitSaved as? Continuation<GenericUnitDummy>)?.resume(GenericUnitDummy)
    println("result=$result done=$done")

    try { val value: Unit = genericUnitEvil<Unit>(); println("used=$value") }
    catch (e: ClassCastException) { println("used=cast") }
    try { genericUnitEvil<Unit>(); println("discarded=ok") }
    catch (e: ClassCastException) { println("discarded=cast") }
    try { val value: String = genericUnitEvil<String>(); println(value) }
    catch (e: ClassCastException) { println("string=cast") }
    try { println(genericUnitEvil<Any>() as Unit) }
    catch (e: ClassCastException) { println("explicit=cast") }
}

// KUU-3330: a resumed suspend function with an erased payload returns Unit.
private var continuation: Continuation<*>? = null

private suspend fun <T> tx(block: () -> T): T =
    suspendCoroutine { continuation = it; block() }

private object Dummy

private suspend fun suspect() {
    tx { Dummy }
}

private fun caseSuspendUnitAfterResume() {
    var result: Any? = null
    var done = false
    val completion = Continuation<Unit>(EmptyCoroutineContext) {}
    (suspend { result = suspect(); done = true }).startCoroutine(completion)
    (continuation as? Continuation<Dummy>)?.resume(Dummy)
    val output = "result=$result done=$done"
    check(output == "result=kotlin.Unit done=true") { output }
    println("[suspend_unit_after_resume] $output")
}

// KUU-3973: preserve the stored nullable CompletionHandler import and forwarding.
// Mirrors org.mobilenativefoundation.store.multicast5.Actor.actor: the
// handler travels as a nullable `CompletionHandler?` parameter and is
// registered on the launched job only when non-null.
private fun CoroutineScope.completionHandlerActor(
    onCompletion: CompletionHandler? = null,
    block: suspend CoroutineScope.() -> Unit,
): Job {
    val job = launch { block() }
    if (onCompletion != null) job.invokeOnCompletion(handler = onCompletion)
    return job
}

private fun registerMigratedJobCompletion(job: Job, handler: (Throwable?) -> Unit) = job.invokeOnCompletion(handler)

@OptIn(InternalCoroutinesApi::class)
private fun caseJobCompletionHandlersPreserveCapturedCells() = runBlocking {
    val job = launch {}
    var calls = 0
    job.invokeOnCompletion { calls++ }
    job.join()
    println(calls)

    val completed = Job()
    var total = 0
    val amount = 2
    val handler: (Throwable?) -> Unit = { total += amount }
    registerMigratedJobCompletion(completed, handler)
    completed.invokeOnCompletion { total += amount }
    val disposed = completed.invokeOnCompletion { total += 100 }
    disposed.dispose()
    completed.invokeOnCompletion { println(it == null) }
    completed.complete()
    println(total)
    completed.invokeOnCompletion(handler)
    println(total)
    completed.invokeOnCompletion(false, false) { total += 100 }
    println(total)
}

private fun caseJobHandlerExceptions() = runBlocking {
    println("[job_handler_exceptions]")
    val first = IllegalStateException("first handler")
    val second = IllegalArgumentException("second handler")
    val original = CancellationException("cancelled")
    val job = Job()
    var order = ""
    job.invokeOnCompletion { order += "1"; throw first }
    job.invokeOnCompletion { order += "2"; throw second }
    job.invokeOnCompletion { order += if (it === original) "3" else "bad" }
    try {
        job.cancel(original)
        println("missing cancellation failure")
    } catch (failure: Throwable) {
        println(failure::class.simpleName)
        println(failure.cause === first)
        println(failure.suppressedExceptions.single() === second)
    }
    println(order)
    println(job.isCancelled && job.isCompleted)
    try {
        job.invokeOnCompletion { throw second }
        println("missing immediate failure")
    } catch (failure: Throwable) {
        println(failure === second)
    }

    var reported: Throwable? = null
    var count = 0
    val handler = CoroutineExceptionHandler { _, failure ->
        reported = failure
        count++
    }
    val child = async(Dispatchers.Unconfined + handler, start = CoroutineStart.LAZY) { 23 }
    child.invokeOnCompletion { throw first }
    child.invokeOnCompletion { throw second }
    println(child.await())
    println(count)
    println(reported?.cause === first)
    println(reported?.suppressedExceptions?.single() === second)
}

private fun caseCompletionHandler() = runBlocking {
    println("[completion_handler]")
    // Stored handler fires once with a null cause on normal completion.
    var completed = ""
    val handler: CompletionHandler = { cause -> completed += if (cause == null) "ok" else "fail" }
    completionHandlerActor(handler) { delay(1) }.join()
    check("stored:$completed" == "stored:ok")
    println("stored:$completed")

    // A null handler skips registration; the actor body still runs.
    var calls = 0
    completionHandlerActor(null) { calls++ }.join()
    check("no-handler:$calls" == "no-handler:1")
    println("no-handler:$calls")

    // The typealias is transparent: values convert both ways with the raw
    // function type and a stored handler can be invoked directly.
    val raw: (cause: Throwable?) -> Unit = handler
    val aliased: CompletionHandler = raw
    aliased(null)
    check("invoked:$completed" == "invoked:okok")
    println("invoked:$completed")

    // Cancellation delivers a CancellationException cause to the handler.
    var cancelCause = ""
    val cancelled = completionHandlerActor(
        { cause -> cancelCause = if (cause is CancellationException) "cancelled" else "other" }
    ) { delay(1000) }
    cancelled.cancel()
    cancelled.join()
    check("cancelled:$cancelCause" == "cancelled:cancelled")
    println("cancelled:$cancelCause")
}

private class SuspendProbeSuccess : Throwable()
private var SuspendProbecounter = 0

private suspend fun SuspendProbesuspendThenThrow(): Nothing = throw SuspendProbeSuccess()
private suspend fun SuspendProbefoo(x: Int = 1): Nothing = SuspendProbesuspendThenThrow()

private fun caseSuspendLambdaCallsDefaultedSuspendFunctions() {
    val continuation = object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) {
            result.getOrThrow()
            println(SuspendProbecounter)
        }
    }

    suspend {
        try { SuspendProbefoo() } catch (e: SuspendProbeSuccess) { SuspendProbecounter++ }
        try {
            object {
                suspend fun SuspendProbefoo(x: Int = 1): Nothing = SuspendProbesuspendThenThrow()
            }.SuspendProbefoo()
        } catch (e: SuspendProbeSuccess) { SuspendProbecounter++ }
        Unit
    }.startCoroutine(continuation)
}

private val SuspendProbecompletion = object : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
}

private inline fun SuspendProbeinlinedLambda(block: () -> Unit) {
    block()
}

private suspend fun SuspendProbeuseInlined(): Boolean {
    SuspendProbeinlinedLambda { return coroutineContext === EmptyCoroutineContext }
    return false
}

private fun SuspendProbebuilder(block: suspend () -> Unit) {
    block.startCoroutine(SuspendProbecompletion)
}

// KUU-3403: reified class literals survive chained suspend inline calls through crossinline lambdas.

private class Controller {
    var result = ""
}

private object SuspendReifiedEmptyContinuation : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) {}
}

private fun suspendReifiedClassBuilder(block: suspend Controller.() -> Unit): String {
    val controller = Controller()
    block.startCoroutine(controller, SuspendReifiedEmptyContinuation)
    return controller.result
}

private inline fun <reified T : Any> nameOf(): String = T::class.simpleName!!

private inline fun nonSuspend(crossinline block: () -> String): String = block()
private inline fun <reified T : Any> nonSuspend(): String = nonSuspend { T::class.simpleName!! }

private inline suspend fun si(value: String): String =
    suspendCoroutineUninterceptedOrReturn { continuation ->
        continuation.resume(value)
        COROUTINE_SUSPENDED
    }

private inline suspend fun si(crossinline block: () -> String): String = si(block())
private inline suspend fun <reified T : Any> si(): String = si({ T::class.simpleName!! })

private class OK2

private fun caseSuspendInlineReifiedClassLiteral() {
    println(nameOf<OK2>())
    println(nonSuspend<OK2>())
    println(suspendReifiedClassBuilder { result = si<OK2>() })
}

private fun caseInlineSuspendLambdaOriginalCoroutineContext() {
    var result = "DIRECT FAIL"
    SuspendProbebuilder {
        if (coroutineContext === EmptyCoroutineContext) result = "DIRECT OK"
    }
    println(result)

    result = "FAIL 1"
    SuspendProbebuilder {
        if (SuspendProbeuseInlined()) result = "OK"
    }
    println(result)

    result = "FAIL 2"
    SuspendProbebuilder {
        SuspendProbeinlinedLambda {
            result = if (coroutineContext === EmptyCoroutineContext) "OK" else "FAIL 3"
        }
    }
    println(result)
}

private fun caseFlowFirstAndFirstOrNullStopAtTheMatchingElement() = runBlocking<Unit> {
    val nullable = flow<String?> {
        emit(null)
        error("collected past null")
    }
    println(nullable.first() == null)
    println(nullable.firstOrNull() == null)
    println(emptyFlow<String?>().firstOrNull() == null)
    val numbers = flow {
        emit(1)
        try {
            emit(2)
            error("collected past the match")
        } finally {
            println("finished")
        }
    }
    println(numbers.first { it == 2 })
    println(numbers.firstOrNull { it == 2 })
    println(flowOf(1, 2).firstOrNull { it == 3 } == null)
    try {
        emptyFlow<Int>().first()
    } catch (caught: NoSuchElementException) {
        println(caught.message)
    }
    try {
        flowOf(1, 2).first { it == 3 }
    } catch (caught: NoSuchElementException) {
        println(caught.message)
    }
    val cancellation = CancellationException("predicate cancelled")
    try {
        flowOf(1).first { throw cancellation }
    } catch (caught: CancellationException) {
        println(caught === cancellation)
    }
    try {
        flowOf(1).firstOrNull { throw cancellation }
    } catch (caught: CancellationException) {
        println(caught === cancellation)
    }
}

// KUU-1224: validate take eagerly and stop upstream at the requested element.
fun caseKuu1224FlowTakeFirstAbort() = runBlocking {
    for (count in listOf(0, -1)) {
        try {
            flowOf(1).take(count)
            println("invalid accepted")
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
    }
    val source = flow<Int> {
        try {
            println("start")
            emit(1)
            println("second")
            emit(2)
            throw IllegalStateException("unreachable")
        } finally {
            println("cleanup")
        }
    }
    val one = source.take(1)
    println(one.toList())
    println(one.toList())
    println(source.take(2).toList())
    println(source.first())
    println(source.take(2).take(1).toList())
    println(source.take(2).first())
    println(flowOf(1, 2).take(5).toList())
    println(emptyFlow<Int>().take(1).toList())
    println(flow<Int?> {
        emit(null)
        throw IllegalStateException("unreachable")
    }.first())
    try {
        emptyFlow<Int>().first()
    } catch (e: NoSuchElementException) {
        println("empty")
    }
    try {
        source.take(1).collect { throw IllegalArgumentException("downstream") }
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        flow<Int> { throw IllegalStateException("upstream") }.first()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    Unit
}

private suspend fun publicMergeWideProbe(iterable: Boolean): Boolean {
    val early = Channel<Unit>(16)
    val release = CompletableDeferred<Unit>()
    val inputs = mutableListOf<Flow<Int>>()
    for (index in 0 until 16) {
        inputs.add(flow {
            early.send(Unit)
            release.await()
            emit(index)
        })
    }
    inputs.add(flow {
        repeat(16) { early.receive() }
        release.complete(Unit)
        emit(16)
    })
    val result = withTimeoutOrNull(4000L) {
        if (iterable) inputs.merge().toList() else merge(*inputs.toTypedArray()).toList()
    }
    return result?.sorted() == (0..16).toList()
}

@OptIn(ExperimentalCoroutinesApi::class)
private fun casePublicMergeStartsAllSourcesWithoutFlattenMergeLimit() = runBlocking<Unit> {
    println(publicMergeWideProbe(false))
    println(publicMergeWideProbe(true))

    val ready = CompletableDeferred<Unit>()
    val cleaned = CompletableDeferred<Unit>()
    val failure = IllegalStateException("upstream")
    val parked = flow<Int> {
        try {
            ready.complete(Unit)
            awaitCancellation()
        } finally {
            cleaned.complete(Unit)
        }
    }
    val failing = flow<Int> {
        ready.await()
        throw failure
    }
    try {
        merge(parked, failing).collect { }
    } catch (caught: IllegalStateException) {
        println(caught === failure)
    }
    println(cleaned.isCompleted)

    println(flowOf(flowOf(0, 1), flowOf(10, 11)).flattenMerge(1).toList())
}

private fun interface ArtifactCoroutineProbeSuspendRunnable { suspend fun invoke() }

private fun caseFunInterfaceSuspendInvokeBoundReferenceStartsCoroutine() {
    var result = ""
    val runnable = ArtifactCoroutineProbeSuspendRunnable { result = "OK" }
    val direct: suspend () -> Unit = { runnable.invoke() }
    val completion = Continuation<Unit>(EmptyCoroutineContext) { it.getOrThrow() }

    direct.startCoroutine(completion)
    println(result)

    result = ""
    runnable::invoke.startCoroutine(completion)
    println(result)
}

private class ArtifactCoroutineProbeCountingInterceptor : ContinuationInterceptor {
    override val key: CoroutineContext.Key<*> = ContinuationInterceptor.Key
    var calls = 0
    override fun <T> interceptContinuation(continuation: Continuation<T>): Continuation<T> {
        calls++
        return continuation
    }
}

private suspend fun ArtifactCoroutineProbeimmediate(): Int = suspendCoroutine { it.resume(42) }

private fun caseSuspendFunctionReferenceStartCoroutineInterceptsOnce() {
    val interceptor = ArtifactCoroutineProbeCountingInterceptor()
    val completion = Continuation<Int>(interceptor) { result ->
        println(if (result.isSuccess) "value:${result.getOrThrow()}" else "failed")
    }
    (::ArtifactCoroutineProbeimmediate).startCoroutine(completion)
    println("intercepts:${interceptor.calls}")
}

private var ArtifactCoroutineProbeout = ""

private suspend fun ArtifactCoroutineProbeswr(value: Boolean): Boolean =
    suspendCoroutineUninterceptedOrReturn { continuation ->
        continuation.resume(value)
        COROUTINE_SUSPENDED
    }

private fun caseSuspendCallsInControlFlowConditionsResumeInline() {
    val job: suspend () -> Unit = {
        if (ArtifactCoroutineProbeswr(true)) ArtifactCoroutineProbeout = "if-true" else ArtifactCoroutineProbeout = "if-false"
        if (ArtifactCoroutineProbeswr(false)) ArtifactCoroutineProbeout += ":unexpected-if-true" else ArtifactCoroutineProbeout += ":if-false"

        var whileCount = 0
        while (ArtifactCoroutineProbeswr(whileCount++ < 2)) ArtifactCoroutineProbeout += ":while"

        var doWhileCount = 0
        do {
            ArtifactCoroutineProbeout += ":do"
            doWhileCount++
        } while (ArtifactCoroutineProbeswr(doWhileCount < 2))
    }
    val completion = Continuation<Unit>(EmptyCoroutineContext) { println(ArtifactCoroutineProbeout) }
    job.startCoroutine(completion)
}

private class ArtifactCoroutineProbeController {
    var result = ""

    suspend fun <T> suspendWithResult(value: T): T = suspendCoroutineUninterceptedOrReturn { continuation ->
        continuation.resume(value)
        COROUTINE_SUSPENDED
    }
}

private object ArtifactCoroutineProbeEmptyContinuation : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) {}
}

private fun ArtifactCoroutineProbebuilder(block: suspend ArtifactCoroutineProbeController.() -> Unit): String {
    val controller = ArtifactCoroutineProbeController()
    block.startCoroutine(controller, ArtifactCoroutineProbeEmptyContinuation)
    return controller.result
}

private fun caseSuspendCallsInForBodiesResumeInline() {
    val statement = ArtifactCoroutineProbebuilder {
        for (value in listOf("O", "K")) {
            result += suspendWithResult(value)
        }
        result += "."
    }
    val continued = ArtifactCoroutineProbebuilder {
        for (value in listOf("O", "$", "K")) {
            if (value == "$") continue
            result += suspendWithResult(value)
        }
        result += "."
    }
    val stepped = ArtifactCoroutineProbebuilder {
        for (value: Long in 20L..30L step 5L) {
            listOf("#").forEach {
                result += it + suspendWithResult(value).toString()
            }
        }
        result += "."
    }

    println("$statement|$continued|$stepped")
}

private class ArtifactCoroutineProbeProbe {
    var log = ""
    var count = 0

    suspend fun <T> pass(value: T): T =
        suspendCoroutineUninterceptedOrReturn { continuation ->
            continuation.resume(value)
            COROUTINE_SUSPENDED
        }
}

private class ArtifactCoroutineProbeEmptyCompletion : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) {}
}

private fun ArtifactCoroutineProbeevaluate(body: suspend ArtifactCoroutineProbeProbe.() -> Unit): String {
    val probe = ArtifactCoroutineProbeProbe()
    body.startCoroutine(probe, ArtifactCoroutineProbeEmptyCompletion())
    return probe.log
}

private fun caseSuspendCallsAcrossLoopBreakContinueResumeInline() {
    println(ArtifactCoroutineProbeevaluate {
        outer@ for (x in listOf("O", "K")) {
            log += pass(x)
            for (y in listOf("Q", "W")) {
                log += pass(y)
                if (y == "W") break@outer
            }
        }
        log += "."
    })
    println(ArtifactCoroutineProbeevaluate {
        try {
            outer@ for (x in listOf(1)) {
                try {
                    log += pass("a")
                    for (y in listOf(1)) {
                        try {
                            log += pass("b")
                            break@outer
                        } finally {
                            log += "i"
                        }
                    }
                } finally {
                    log += "o"
                }
            }
        } finally {
            log += "f"
        }
        log += "."
    })
    println(ArtifactCoroutineProbeevaluate {
        outer@ do {
            log += "o"
            count++
            inner@ do {
                log += pass(count.toString())
                if (count == 1) break@inner
                break@outer
            } while (false)
            log += "x"
        } while (true)
    })
    println(ArtifactCoroutineProbeevaluate {
        for (x in listOf("A", "skip", "B")) {
            if (x == "skip") {
                log += "s"
                continue
            }
            log += pass(x)
            if (x == "A") {
                log += "a"
                continue
            }
            log += "b"
        }
        log += "."
    })
}

private object ArtifactCoroutineProbeKey : CoroutineContext.Key<ArtifactCoroutineProbeItem>
private class ArtifactCoroutineProbeItem : CoroutineContext.Element {
    override val key: CoroutineContext.Key<*> get() = ArtifactCoroutineProbeKey
}

private open class ArtifactCoroutineProbeCustomContext(val item: ArtifactCoroutineProbeItem) : CoroutineContext {
    @Suppress("UNCHECKED_CAST")
    override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? = item as E
    override fun <R> fold(initial: R, operation: (R, CoroutineContext.Element) -> R): R =
        operation(operation(initial, item), item)
    override fun plus(context: CoroutineContext): CoroutineContext = this
    override fun minusKey(key: CoroutineContext.Key<*>): CoroutineContext = this
}

private class ArtifactCoroutineProbeThrowingContext(item: ArtifactCoroutineProbeItem) : ArtifactCoroutineProbeCustomContext(item) {
    override fun plus(context: CoroutineContext): CoroutineContext {
        throw IllegalArgumentException("plus override")
    }
}

private fun caseCoroutineContextOverrideDispatch() {
    val item = ArtifactCoroutineProbeItem()
    val empty: CoroutineContext = EmptyCoroutineContext
    println(empty.fold(0) { acc, _ -> acc + 1 })
    println(empty[ArtifactCoroutineProbeKey] == null)
    println(empty.minusKey(ArtifactCoroutineProbeKey) === empty)
    println(empty.plus(item) === item)
    println((empty + item) === item)

    val element: CoroutineContext = item
    val step = 3
    println(element.fold(10) { acc, e -> if (e === item) acc + step else -1 })
    println(element[ArtifactCoroutineProbeKey] === item)
    println(element.minusKey(ArtifactCoroutineProbeKey) === EmptyCoroutineContext)
    // Inherited plus entries must not recursively dispatch back into the bridge.
    element.plus(empty)
    element + empty
    println("inherited plus")

    val custom: CoroutineContext = ArtifactCoroutineProbeCustomContext(item)
    println(custom.fold(10) { acc, e -> if (e === item) acc + step else -1 })
    println(custom[ArtifactCoroutineProbeKey] === item)
    println(custom.minusKey(ArtifactCoroutineProbeKey) === custom)
    println(custom.plus(empty) === custom)
    println((custom + empty) === custom)
    println(custom.fold("start") { acc, _ -> acc + ":item" })
    try {
        custom.fold(0) { _, _ -> throw IllegalStateException("fold override") }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    val throwing: CoroutineContext = ArtifactCoroutineProbeThrowingContext(item)
    try {
        throwing.plus(empty)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        throwing + empty
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    var mutable: CoroutineContext = throwing
    try {
        mutable += empty
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(mutable === throwing)
}

private fun caseFlowAsFlowOverloads() = runBlocking {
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

@Suppress("CANNOT_CHECK_FOR_ERASED")
private fun caseSuspendFunctionTypeChecks() {
    val suspendedZero: suspend () -> Int = { 5 }
    val plainZero: () -> Int = { 6 }
    val suspendedOne: suspend (Int) -> Int = { it + 1 }
    val erasedSuspended: Any = suspendedZero
    val erasedPlain: Any = plainZero
    val erasedWrongArity: Any = suspendedOne

    println(erasedSuspended is suspend () -> Int)
    println(erasedPlain is suspend () -> Int)
    println(erasedWrongArity is suspend () -> Int)
    println((erasedSuspended as? suspend () -> Int) != null)
    println((erasedPlain as? suspend () -> Int) == null)
    println((erasedSuspended as? () -> Int) == null)
    println((erasedPlain as? () -> Int) != null)
    println((erasedSuspended as? Function1<*, *>) != null)

    try {
        val invalid: suspend () -> Int = erasedPlain as suspend () -> Int
        println("unexpected cast: " + invalid)
    } catch (error: ClassCastException) {
        println("caught cast")
    }
}

private suspend fun suspendClassifierFoo(x: Int): Int = x
private fun suspendClassifierBar(x: Int): Int = x * 2

private fun caseKSuspendFunctionClassifierChecks() {
    // KUU-3841: KFunctionN/KSuspendFunctionN have no distinct runtime
    // class on the JVM, so `is` checks erase to the KFunction
    // classifier — every callable reference answers true regardless
    // of arity or suspend-ness, while a plain lambda answers false.
    val f: suspend (Int) -> Int = ::suspendClassifierFoo
    println(f is KSuspendFunction1<*, *>)
    println(f is KSuspendFunction0<*>)
    println(f is KSuspendFunction2<*, *, *>)
    println(f is KFunction1<*, *>)
    println(f is KFunction<*>)
    println(f is KCallable<*>)

    val plain: (Int) -> Int = ::suspendClassifierBar
    println(plain is KFunction1<*, *>)
    println(plain is KSuspendFunction1<*, *>)

    val erased: Any = ::suspendClassifierFoo
    println(erased is KSuspendFunction1<*, *>)
    println(erased is KFunction1<*, *>)

    val lambda: suspend (Int) -> Int = { it }
    println(lambda is KSuspendFunction1<*, *>)
    println(lambda is KFunction1<*, *>)
}

private suspend fun foo(x: Int): Int = x + 1

private fun caseKSuspendFunctionCastsAndInvoke() {
    val g: KSuspendFunction1<Int, Int> = ::foo
    println(g.name)
    println(runBlocking { g(5) })

    val f: suspend (Int) -> Int = ::foo
    println((f as KSuspendFunction1<*, *>).name)
    println((f as? KFunction1<*, *>) != null)
    println((f as? KSuspendFunction1<*, *>) != null)
    val lambda: suspend (Int) -> Int = { it }
    try {
        lambda as KSuspendFunction1<*, *>
        println("unexpected cast")
    } catch (error: ClassCastException) {
        println("caught cast")
    }
}

suspend fun MigratedSuspendFinallyexcs() { throw Exception("!!!") }
suspend fun MigratedSuspendFinallyfff() {}

class MigratedSuspendFinallyController {
    var result = ""
    var count = 0

    suspend fun <T> suspendAndLog(value: T): T = suspendCoroutineUninterceptedOrReturn { continuation ->
        result += "suspend($value);"
        continuation.resume(value)
        COROUTINE_SUSPENDED
    }

    suspend fun suspendLogAndThrow(exception: Throwable): Any? = suspendCoroutineUninterceptedOrReturn { continuation ->
        result += "throw(${exception.message});"
        continuation.resumeWithException(exception)
        COROUTINE_SUSPENDED
    }

    fun expect(expected: Int) {
        if (++count != expected) throw Exception("EXPECTED $expected")
    }

    fun <T> log(value: T) {
        result += "$value"
    }
}

fun MigratedSuspendFinallybuilder(block: suspend MigratedSuspendFinallyController.() -> Unit): String {
    val controller = MigratedSuspendFinallyController()
    block.startCoroutine(controller, object : Continuation<Unit> {
        override val context = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) {
            val exception = result.exceptionOrNull() ?: return
            controller.result += "caught(${exception.message});"
        }
    })
    return controller.result
}

fun MigratedSuspendFinallybuilderValue(block: suspend MigratedSuspendFinallyController.() -> Int): String {
    val controller = MigratedSuspendFinallyController()
    block.startCoroutine(controller, object : Continuation<Int> {
        override val context = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) {
            val exception = result.exceptionOrNull()
            if (exception == null) {
                controller.result += "return(${result.getOrThrow()});"
            } else {
                controller.result += "throw(${exception.message});"
            }
        }
    })
    return controller.result
}

suspend fun MigratedSuspendFinallybars(): String {
    var i = 0
    var text = ""
    while (i < 3) {
        ++i
        text += "FAIL$i;"
        try {
            try {
                MigratedSuspendFinallyfff()
                return text
            } finally {
                MigratedSuspendFinallyexcs()
            }
        } catch (exception: Exception) {
            continue
        }
    }
    return "OK"
}

suspend fun MigratedSuspendFinallyController.makeException(index: Int): Throwable? {
    expect(index)
    return Error("CHECK")
}

suspend fun MigratedSuspendFinallyController.rethrowException(index: Int, exception: Throwable?) {
    expect(index)
    exception?.let { throw it }
}

suspend fun MigratedSuspendFinallyController.throwFromFinally() {
    var exception: Throwable? = null
    expect(1)
    try {
        exception = makeException(2)
        log("try(t);")
    } finally {
        rethrowException(3, exception)
        log("FAIL2")
        exception?.let { throw it }
    }
    log("FAIL3")
}

private fun caseMigratedSuspendTryFinally() {
    val finallyCatch = MigratedSuspendFinallybuilder { result = MigratedSuspendFinallybars() }
    val throwFromCatch = MigratedSuspendFinallybuilder {
        try {
            try {
                suspendAndLog("1")
                suspendLogAndThrow(RuntimeException("exception"))
            } catch (exception: RuntimeException) {
                suspendAndLog("caught")
                suspendLogAndThrow(RuntimeException("fromCatch"))
            }
        } finally {
            suspendAndLog("finally")
        }
        suspendAndLog("ignore")
    }
    val throwInTry = MigratedSuspendFinallybuilder {
        try {
            suspendAndLog("before")
            throw RuntimeException("foo")
        } catch (exception: RuntimeException) {
            result += "caught(${exception.message});"
        }
        suspendAndLog("after")
    }
    val returnFromFinally = MigratedSuspendFinallybuilderValue {
        expect(1)
        log("log(1);")
        try {
            expect(2)
            suspendAndLog(2)
        } finally {
            expect(3)
            log("log(3);")
            return@MigratedSuspendFinallybuilderValue 4
        }
        log("FAIL")
        -1
    }
    val throwFromFinally = MigratedSuspendFinallybuilder {
        try {
            log("try;")
            throwFromFinally()
        } catch (exception: Error) {
            log("catch;")
        }
    }

    println("finallyCatch=$finallyCatch")
    println("throwFromCatch=$throwFromCatch")
    println("throwInTry=$throwInTry")
    println("returnFromFinally=$returnFromFinally")
    println("throwFromFinally=$throwFromFinally")
}

suspend inline fun Long.longArgs(a: Long, b: Long, c: Long) =
    suspendCoroutineUninterceptedOrReturn<Long> {
        it.resume(this + a + b + c)
        COROUTINE_SUSPENDED
    }

@OptIn(ExperimentalVersionOverloading::class)
private class SuspendVersionedHolder {
    suspend fun member(
        value: String = "O",
        @IntroducedAt("1") suffix: String = "K",
    ): String = value + suffix
}

@OptIn(ExperimentalVersionOverloading::class)
private suspend fun String.suspendExtension(
    @IntroducedAt("1") suffix: String = "K",
): String = this + suffix

private fun <T> runSuspendVersioned(block: suspend () -> T): T {
    var result: Result<T>? = null
    block.startCoroutine(Continuation(EmptyCoroutineContext) { result = it })
    return result!!.getOrThrow()
}

@OptIn(ExperimentalVersionOverloading::class)
private fun caseIntroducedAtSuspendMemberReferences() {
    val holder = SuspendVersionedHolder()
    println(runSuspendVersioned { holder.member() })
    println(runSuspendVersioned { with(holder) { "A".suspendExtension() } })

    val memberReference: suspend (SuspendVersionedHolder, String, String) -> String =
        SuspendVersionedHolder::member
    println(runSuspendVersioned { memberReference(holder, "O", "K") })

    val boundMemberReference: suspend (String, String) -> String = holder::member
    println(runSuspendVersioned { boundMemberReference("O", "K") })

    val extensionReference: suspend (String, String) -> String = String::suspendExtension
    println(runSuspendVersioned { extensionReference("O", "K") })
}

private fun caseMigratedBoundSuspendInlineReference() {
    println(runBlocking {
        val ref = 1L::longArgs
        ref(1L, 1L, 1L)
    })
}

// KUU-3900: a `suspend` interface method implemented through `by` delegation
// delivered null instead of the delegate's result. The synthesized forwarding
// body's shared result temp carried a `.null` literal expression kind, so
// codegen's flat-string argument marshalling (isZeroConstant ->
// buildNullStringAggregate) substituted a null aggregate at the coroutine
// merge point and kk_coroutine_state_exit observed null. Covers both a
// delegate that actually suspends/resumes and one that completes
// synchronously.

object MigratedDelegationEmptyContinuation : Continuation<Unit> {
    override val context: CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: kotlin.Result<Unit>) { result.getOrThrow() }
}
fun MigratedDelegationbuilder(c: suspend () -> Unit) { c.startCoroutine(MigratedDelegationEmptyContinuation) }

var MigratedDelegationsaved: Continuation<Any>? = null

suspend fun <T> MigratedDelegationsuspendMe(): T = suspendCoroutine {
    @Suppress("UNCHECKED_CAST")
    MigratedDelegationsaved = it as Continuation<Any>
}

interface MigratedDelegationI { suspend fun foo(s: String): String }
class MigratedDelegationD : MigratedDelegationI {
    override suspend fun foo(s: String): String = MigratedDelegationsuspendMe()
}
class MigratedDelegationC(val d: MigratedDelegationI) : MigratedDelegationI by d

interface MigratedDelegationJ { suspend fun bar(): String }
class MigratedDelegationE : MigratedDelegationJ {
    override suspend fun bar(): String = "SYNC"
}
class MigratedDelegationF(val e: MigratedDelegationJ) : MigratedDelegationJ by e

private fun caseMigratedSuspendDelegation() {
    val d = MigratedDelegationD()
    MigratedDelegationbuilder {
        val x: Any? = MigratedDelegationC(d).foo("IGNORE ME")
        println("foo delivered: ${x == null} $x")
    }
    MigratedDelegationsaved?.resume("OK")
    MigratedDelegationbuilder {
        val y: Any? = MigratedDelegationF(MigratedDelegationE()).bar()
        println("bar delivered: ${y == null} $y")
    }
}

private fun caseFixtureCoroutinesFlowKsp499() = runBlocking {
    val source = flow {
        emit(1)
        emit(2)
        emit(3)
    }
    println(source.map { it * 2 }.toList())
    println(source.filter { it % 2 == 1 }.first())
    println(source.fold(0) { acc, value -> acc + value })
    println(source.reduce { acc, value -> acc + value })
}

private fun caseFlowSubscriptionActionsAndCounters() = runBlocking {
    val shared = MutableSharedFlow<Int>(replay = 1)
    val sharedCount = shared.subscriptionCount
    shared.tryEmit(3)
    val decorated = shared.onSubscription { emit(1) }.onSubscription { emit(2) }
    println(decorated.take(3).toList())
    println(shared.subscriptionCount === sharedCount)
    println(sharedCount.value)

    val state = MutableStateFlow(5)
    val stateCount = state.subscriptionCount
    println(state.onSubscription { emit(4) }.take(2).toList())
    println(state.subscriptionCount === stateCount)
    println(stateCount.value)
}

@OptIn(ExperimentalCoroutinesApi::class)
private fun caseCombineWaitsForOtherSourcesAfterAnEmptySourceCompletes() = runBlocking<Unit> {
    val started = CompletableDeferred<Unit>()
    val release = CompletableDeferred<Unit>()
    val emitted = CompletableDeferred<Unit>()
    val cleanup = CompletableDeferred<Unit>()
    val idle = flow {
        try {
            started.complete(Unit)
            release.await()
            emit(31)
            emitted.complete(Unit)
        } finally {
            cleanup.complete(Unit)
        }
    }
    val empty = flow<Int> {
        started.await()
    }
    val combined = async {
        combine(empty, idle) { _, _ -> error("an empty source cannot provide a value") }.toList()
    }
    started.await()
    println(withTimeoutOrNull(2000L) { combined.await() } == null)
    release.complete(Unit)
    println(withTimeout(8000L) { combined.await() }.isEmpty())
    println(emitted.isCompleted)
    println(cleanup.isCompleted)

    val leftSent = CompletableDeferred<Unit>()
    val firstPair = CompletableDeferred<Unit>()
    val left = flow {
        emit(1)
        leftSent.complete(Unit)
    }
    val right = flow {
        leftSent.await()
        check(!firstPair.isCompleted)
        emit(2)
        firstPair.await()
        emit(3)
    }
    println(withTimeout(8000L) {
        combine(left, right) { a, b -> a + b }.onEach { firstPair.complete(Unit) }.toList()
    })

    val seenPair = CompletableDeferred<Unit>()
    val failureCleanup = CompletableDeferred<Unit>()
    val failure = IllegalStateException("upstream")
    val live = flow {
        try {
            emit(10)
            awaitCancellation()
        } finally {
            failureCleanup.complete(Unit)
        }
    }
    val fails = flow {
        emit(7)
        seenPair.await()
        throw failure
    }
    try {
        withTimeout(8000L) {
            combine(live, fails) { a, b -> a + b }.collect {
                println(it)
                seenPair.complete(Unit)
            }
        }
    } catch (caught: IllegalStateException) {
        println(caught === failure)
    }
    println(failureCleanup.isCompleted)
}

@OptIn(ExperimentalCoroutinesApi::class)
private fun caseTestFlowLatestCancelsPreviousSuspendingWork() = runBlocking {
    val collected = mutableListOf<Int>()
    flowOf(1, 2, 3).collectLatest { value ->
        if (value < 3) delay(50)
        collected.add(value)
    }
    println(collected)

    val mappedSideEffects = mutableListOf<Int>()
    val mapped = flowOf(1, 2, 3).mapLatest { value ->
        if (value < 3) delay(50)
        mappedSideEffects.add(value)
        value
    }
    println(mapped.toList())
    println(mappedSideEffects)
}

// KUU-967: collect callbacks must dispatch lexical emit members and forward
// to an enclosing Flow builder without reentering the source collector.

class EmitSink {
    val items = mutableListOf<Int>()

    fun emit(value: Int) { items.add(value) }

    suspend fun collectValues() {
        flowOf(1, 2).collect { emit(it) }
    }
}

suspend fun FlowCollector<Int>.collectValues() {
    flowOf(5, 6).collect {
        delay(1)
        emit(it)
    }
}

fun caseFlowCollectLexicalEmit() = runBlocking {
    val sink = EmitSink()
    sink.collectValues()
    println(sink.items)
    with(sink) { flowOf(3, 4).collect { emit(it) } }
    println(sink.items)

    val collector = object : FlowCollector<Int> {
        override suspend fun emit(value: Int) { sink.emit(value) }
    }
    collector.collectValues()
    println(sink.items)

    val forwarded = flow<Int> {
        flowOf(7, 8).collect {
            delay(1)
            emit(it)
        }
    }
    println(forwarded.toList())
    println(forwarded.toList())
}

@Suppress("UNCHECKED_CAST")
private fun caseFlowErasedNominalType() {
    val value: Any = flowOf(1)
    println(value is Flow<*>)
    println((value as Flow<Int>) is Flow<*>)
    val other: Any = "not a flow"
    println(other is Flow<*>)
    try {
        other as Flow<Int>
        println("bad cast")
    } catch (e: ClassCastException) {
        println("wrong type")
    }
}

fun main() {
    println("[flow_collect_lexical_emit]")
    caseFlowCollectLexicalEmit()
    println("[flow_erased_nominal_type]")
    caseFlowErasedNominalType()
    println("[flow_ownership_branch_async_capture]")
    caseCachedFlowOwnershipAcrossBranchCopiesAndAsyncCapture()
    println("[coroutines_flow_ksp499]")
    caseFixtureCoroutinesFlowKsp499()
    println("[migrated_bound_suspend_inline_reference]")
    caseMigratedBoundSuspendInlineReference()
    println("[introduced_at_suspend_member_references]")
    caseIntroducedAtSuspendMemberReferences()
    println("[migrated_suspend_delegation]")
    caseMigratedSuspendDelegation()

    println("[migrated_suspend_try_finally]")
    caseMigratedSuspendTryFinally()

    println("[flow_subscription_actions_and_counters]")
    caseFlowSubscriptionActionsAndCounters()
    println("[flow_combine_empty_source_completion]")
    caseCombineWaitsForOtherSourcesAfterAnEmptySourceCompletes()
    println("[flow_latest_cancels_previous_suspending_work]")
    caseTestFlowLatestCancelsPreviousSuspendingWork()

    println("[suspend_function_type_checks]")
    caseSuspendFunctionTypeChecks()
    println("[suspend_function_classifier_checks]")
    caseKSuspendFunctionClassifierChecks()
    println("[suspend_function_casts_and_invoke]")
    caseKSuspendFunctionCastsAndInvoke()
    println("[flow_as_flow_overloads]")
    caseFlowAsFlowOverloads()
    println("[virtual_yield_continuation]")
    caseVirtualYieldContinuation()
    println("[async_iterator_stored_continuation]")
    caseAsyncIteratorStoredContinuation()
    println("[kuu3700_coroutine_name_erased_type]")
    caseKuu3700CoroutineNameErasedType()
    runFlowCases()
    println("[lowering_flow_retry_validation]")
    caseLoweringFlowRetryValidation()
    println("[lowering_flow_of_vararg]")
    caseLoweringFlowOfVararg()
    println("[kuu4133_flow_bool_erased_elements]")
    caseKuu4133FlowBoolErasedElements()
    println("[lowering_empty_flow]")
    caseLoweringEmptyFlow()
    println("[lowering_as_flow]")
    caseLoweringAsFlow()
    println("[lowering_flow_capture]")
    caseLoweringFlowCapture()
    println("[lowering_suspend_flow_environment]")
    caseLoweringSuspendFlowEnvironment()
    println("[lowering_transform_latest_cold_streaming]")
    caseLoweringTransformLatestColdStreaming()
    println("[lowering_transform_latest_failure_drop]")
    caseLoweringTransformLatestFailureDrop()
    println("[lowering_suspend_callable_launcher]")
    caseLoweringSuspendCallableLauncher()
    println("[lowering_suspend_callable_values]")
    caseLoweringSuspendCallableValues()
    println("[lowering_suspend_block_captures]")
    caseLoweringSuspendBlockCaptures()
    println("[lowering_suspend_predicates]")
    caseLoweringSuspendPredicates()
    println("[flow_onempty_emit_all]")
    caseFlowOnEmptyMixedEmissions()
    println("[flow_suspend_predicates_cold]")
    caseColdFlowSuspendPredicates()
    println("[lowering_suspend_receiver_unwind]")
    caseLoweringSuspendReceiverUnwind()
    println("[lowering_suspend_supervisor_scope]")
    caseLoweringSuspendSupervisorScope()
    println("[lowering_failed_blocking_coroutine]")
    caseLoweringFailedBlockingCoroutine()
    println("[coroutine_yield_fifo_order]")
    caseCoroutineYieldFifoOrder()
    println("[async_waits_for_nested_children]")
    caseAsyncWaitsForNestedChildren()
    println("[continuation_type_checks]")
    caseContinuationTypeChecks()
    println("[erased_generic_interface_restores_suspend_value_class_result]")
    caseErasedGenericInterfaceRestoresSuspendValueClassResult()
    println("[resume_boxes_value_class_from_supertype_type_parameter]")
    caseResumeBoxesValueClassFromSupertypeTypeParameter()
    println("[resume_with_exception_propagates_for_value_class_from_supertype]")
    caseResumeWithExceptionPropagatesForValueClassFromSupertype()
    println("[coroutine_start_undispatched]")
    caseCoroutineStartUndispatched()
    println("[generic_callback_interface_dispatch]")
    caseGenericCallbackOverridesDispatchThroughInterfaces()
    println("[suspend_delivered_value_class_null_assert]")
    caseNullAssertOnSuspendDeliveredValueClassChecksBox()
    println("[kuu4123_flow_enum_erased_elements]")
    caseKuu4123FlowEnumErasedElements()
    println("[flow_flatten_and_merge_operators]")
    caseFlowFlattenAndMergeOperators()
    println("[flow_combine_transform_operators]")
    caseFlowCombineTransformOperators()
    println("[flow_first_terminal_controls]")
    caseFlowFirstAndFirstOrNullStopAtTheMatchingElement()
    println("[kuu1224_flow_take_first_abort]")
    caseKuu1224FlowTakeFirstAbort()
    println("[public_merge_starts_all_sources]")
    casePublicMergeStartsAllSourcesWithoutFlattenMergeLimit()
    println("[flow_flat_map_operators]")
    caseFlowFlatMapOperators()
    println("[artifact_suspend_fun_interface_reference]")
    caseFunInterfaceSuspendInvokeBoundReferenceStartsCoroutine()
    println("[artifact_suspend_reference_intercept_once]")
    caseSuspendFunctionReferenceStartCoroutineInterceptsOnce()
    println("[artifact_suspend_control_flow_conditions]")
    caseSuspendCallsInControlFlowConditionsResumeInline()
    println("[artifact_suspend_for_body]")
    caseSuspendCallsInForBodiesResumeInline()
    println("[artifact_suspend_break_continue]")
    caseSuspendCallsAcrossLoopBreakContinueResumeInline()
    println("[artifact_coroutine_context_override]")
    caseCoroutineContextOverrideDispatch()
    println("[coroutine_start_default]")
    caseCoroutineStartDefault()
    println("[coroutine_start_is_lazy]")
    caseCoroutineStartIsLazy()
    caseSuspendUnitAfterResume()
    println("[generic_unit_result_coercion]")
    caseGenericUnitResultCoercion()
    println("[kuu1295_flow_missing_operators]")
    caseKuu1295FlowMissingOperators()
    println("[flow_buffer_capacity_validation]")
    caseFlowBufferCapacityValidation()
    caseCompletionHandler()
    println("[job_completion_captured_cells]")
    caseJobCompletionHandlersPreserveCapturedCells()
    caseJobHandlerExceptions()
    println("[suspend_lambda_defaulted_suspend_functions]")
    caseSuspendLambdaCallsDefaultedSuspendFunctions()
    println("[inline_suspend_context_identity]")
    caseInlineSuspendLambdaOriginalCoroutineContext()
    println("[suspend_inline_reified_class_literal]")
    caseSuspendInlineReifiedClassLiteral()
}
