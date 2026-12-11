import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.channelFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.toList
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

fun main() = runBlocking {
    println("[flow_transform_order] ${caseFlowTransformOrder()}")
    println("[flow_exception_recovery] ${caseFlowExceptionRecovery()}")
    println("[reusable_builder_flows] ${caseReusableBuilderFlows()}")
}
