// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the suspend JVM entrypoint and embedded-reference launch.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference

import kotlin.coroutines.*

interface Source<T> { suspend fun get(value: T): T }
open class Base : Source<Int> { override suspend fun get(value: Int): Int = value + 1 }
class Derived : Base() { override suspend fun get(value: Int): Int = super.get(value) + 1 }
fun main(value: Int): Int = value
suspend fun twice(value: Int): Int = value * 2
suspend fun main() {
    println("[suspend_main_receiver_lambdas_and_bridges]")
    val source: Source<Int> = Derived()
    println(source.get(40))
    val operation: suspend Int.(Int) -> Int = { other -> twice(this) + other }
    println(operation(20, 2))
    val callback: suspend () -> Int = { twice(21) }
    println(callback())
    println(main(7))
    println("[constructor_arguments_suspend_in_source_order]")
    caseConstructorArgumentsCanSuspendAndResumeInSourceOrder()
    println("[suspend_default_continuation_before_masks]")
    caseM9SuspendDefaultCallsUseContinuationBeforeMasks()
    println("[labeled_super_suspend_lambda]")
    caseLabeledSuperCallInsideSuspendLambda()
}

class Box(val value: Int)
class OrderedBox(val first: Int, val second: Int, val third: Int)
class Gate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(value: Int) { pending!!.resume(value) }
}
fun mark(label: String, value: Int): Int { println(label); return value }
suspend fun number(): Int = 42
private suspend fun caseConstructorArgumentsCanSuspendAndResumeInSourceOrder() {
    println(Box(number()).value)
    println(StringBuilder(number().toString()).toString())

    val synchronous = OrderedBox(
        mark("sync-first", 1),
        mark("sync-second", 2),
        mark("sync-third", 3)
    )
    println(synchronous.first + synchronous.second + synchronous.third)

    val gate = Gate()
    val work: suspend () -> Unit = {
        val delayed = OrderedBox(
            mark("before-suspend", 10),
            gate.await(),
            mark("after-resume", 30)
        )
        println(delayed.first + delayed.second + delayed.third)
    }
    work.startCoroutine(object : Continuation<Unit> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Unit>) { result.getOrThrow(); println("complete") }
    })
    println("paused")
    gate.release(20)
}

interface Value { suspend fun result(n: Int = 21): Int }
class Impl: Value { override suspend fun result(n: Int): Int = n * 2 }
suspend fun suspended(a: Int = 20, b: Int = a + 2): Int = suspendCoroutine<Int> { it.resume(a + b) }
suspend fun Int.add(n: Int = 2): Int = suspended(a = this, b = n)
private suspend fun caseM9SuspendDefaultCallsUseContinuationBeforeMasks() {
    println(suspended()); println(suspended(b = 22)); println(40.add())
    val v: Value = Impl(); println(v.result())
}

interface Dao {
    suspend fun upsert(value: Int): Int = value + 1
}
class LabeledSuperImplementation : Dao {
    override suspend fun upsert(value: Int): Int = transaction { super@LabeledSuperImplementation.upsert(value) }
    suspend fun transaction(block: suspend () -> Int): Int = block()
}
private suspend fun caseLabeledSuperCallInsideSuspendLambda() {
    println(LabeledSuperImplementation().upsert(41))
}
