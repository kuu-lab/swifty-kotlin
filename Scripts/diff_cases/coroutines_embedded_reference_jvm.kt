// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM embedded-reference launch of runM7Coroutine.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference

import kotlin.coroutines.*

private object ProbeKey : CoroutineContext.Key<CoroutineContext.Element>
class MyContext : CoroutineContext {
    override fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E? = null
    override fun <R> fold(initial: R, operation: (R, CoroutineContext.Element) -> R): R = initial
    override fun minusKey(key: CoroutineContext.Key<*>): CoroutineContext = this
}
private fun caseUserDefinedCoroutineContextDispatchesThroughInterface() {
    val context: CoroutineContext = MyContext()
    println(context[ProbeKey] == null)
    println(context.fold(3) { result, _ -> result + 1 })
    println(context.minusKey(ProbeKey) === context)
}

class Gate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(value: Int) { pending!!.resume(value) }
    fun reject() { pending!!.resumeWithException(IllegalStateException("failed")) }
}
class Sink : Continuation<Int> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
}
class FailureSink : Continuation<Int> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Int>) {
        println(result.isSuccess)
        println(result.isFailure)
        println(result.exceptionOrNull()!!.message)
    }
}
private fun caseSuspensionResumesLocalsLoopsAndExceptionHandlers() {
    val gate = Gate()
    val work: suspend () -> Int = {
        var sum = 0L
        var index = 0
        while (index < 2) { sum += gate.await(); index++ }
        try { gate.await() } catch (failure: IllegalStateException) {
            println(failure.message)
        } finally { println("finally") }
        sum.toInt()
    }
    work.startCoroutine(Sink())
    println("paused")
    gate.release(20)
    println("paused again")
    gate.release(22)
    println("awaiting failure")
    gate.reject()
    val fail: suspend () -> Int = { gate.await() }
    fail.startCoroutine(FailureSink())
    gate.reject()
}

fun interface AsyncOp { suspend fun apply(value: Int): Int }
suspend fun immediate(value: Int): Int = suspendCoroutine { it.resume(value) }
class SamCompletionSink : Continuation<Unit> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) { result.getOrThrow(); println("complete") }
}
private fun caseSuspendSAMAndSynchronousSafeContinuation() {
    val operation = AsyncOp { immediate(it * 2) }
    val callback: (Int) -> Int = { it * 2 }
    val adapted = AsyncOp(callback)
    val work: suspend () -> Unit = {
        println(operation.apply(21))
        println(adapted.apply(21))
        suspendCoroutine<Unit> { it.resume(Unit) }
    }
    work.startCoroutine(SamCompletionSink())
}

fun main() {
    println("[user_defined_context_dispatch]")
    caseUserDefinedCoroutineContextDispatchesThroughInterface()
    println("[suspension_resumes_locals_loops_and_handlers]")
    caseSuspensionResumesLocalsLoopsAndExceptionHandlers()
    println("[suspend_sam_and_synchronous_continuation]")
    caseSuspendSAMAndSynchronousSafeContinuation()
    println("[coroutine_member_evaluation_order]")
    caseCoroutineMemberEvaluationOrder()
}

fun <T> Result<T>.isSuccess(): Boolean {
    println("shadow-body")
    return false
}

fun <T> Result<T>.fallbackValue(): String = "fallback"

fun mark(value: String): String {
    println(value)
    return value
}

fun completion(label: String): Continuation<String> {
    println(label)
    return object : Continuation<String> {
        override val context: CoroutineContext get() = EmptyCoroutineContext
        override fun resumeWith(result: Result<String>) {
            val failure = result.exceptionOrNull()
            println(label)
            if (failure == null) println(result.getOrThrow()) else println(failure.message)
        }
    }
}

fun operation(label: String): suspend () -> String {
    println(label)
    return {
        mark("body")
        "done"
    }
}

fun scopedOperation(label: String): suspend String.() -> String {
    println(label)
    return {
        mark("scoped-body")
        this + "!"
    }
}

fun <T> continuation(label: String, value: Continuation<T>): Continuation<T> {
    println(label)
    return value
}

fun unitValue(label: String): Unit {
    println(label)
    return Unit
}

fun throwable(label: String): Throwable {
    println(label)
    return IllegalStateException(label)
}

fun successful(label: String): Result<String> {
    println(label)
    return Result.success("ok")
}

fun failed(label: String): Result<String> {
    println(label)
    return Result.failure<String>(IllegalStateException("bad"))
}

private fun caseCoroutineMemberEvaluationOrder() {
    operation("start-receiver").startCoroutine(completion("start-completion"))

    val coroutine = scopedOperation("create-receiver").createCoroutine(
        mark("create-dispatch"),
        completion("create-completion")
    )
    println("created")
    continuation("resume-receiver", coroutine).resume(unitValue("resume-argument"))

    println("context:" + (completion("context-owner").context === EmptyCoroutineContext))

    val rejecting = completion("reject-completion")
    continuation("reject-receiver", rejecting).resumeWithException(throwable("reject-argument"))

    println(successful("success-receiver").isSuccess)
    println(successful("shadow-receiver").isSuccess())
    println(successful("fallback-receiver").fallbackValue())
    println(failed("failure-receiver").isFailure)
    println(failed("failure-receiver-2").exceptionOrNull()?.message)
    println(successful("throw-receiver").getOrThrow())
}
