import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.single
import kotlinx.coroutines.flow.toList
import kotlinx.coroutines.flow.transform
import kotlinx.coroutines.runBlocking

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

fun main() = runBlocking {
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
