import kotlin.coroutines.AbstractCoroutineContextElement
import kotlin.coroutines.CoroutineContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.consumeAsFlow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.DEFAULT_CONCURRENCY
import kotlinx.coroutines.flow.FlowCollector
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

private fun caseCoroutineStartUndispatched() = runBlocking {
    val job = launch(start = CoroutineStart.UNDISPATCHED) {
        println("undispatched1")
        yield()
        println("undispatched2")
    }
    println("after launch")
    job.join()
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

fun main() {
    runFlowCases()
    println("[coroutine_yield_fifo_order]")
    caseCoroutineYieldFifoOrder()
    println("[async_waits_for_nested_children]")
    caseAsyncWaitsForNestedChildren()
    println("[coroutine_start_undispatched]")
    caseCoroutineStartUndispatched()
    println("[flow_flatten_and_merge_operators]")
    caseFlowFlattenAndMergeOperators()
    println("[flow_combine_transform_operators]")
    caseFlowCombineTransformOperators()
    println("[flow_flat_map_operators]")
    caseFlowFlatMapOperators()
    println("[coroutine_start_default]")
    caseCoroutineStartDefault()
}
