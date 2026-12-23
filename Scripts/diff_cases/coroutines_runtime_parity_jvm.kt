// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve normal-main JVM continuation/class runtime parity.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.coroutines.*

@JvmInline value class Text(val value: String)
@JvmInline value class Maybe(val value: String?)
@JvmInline value class ArrayValue(val value: IntArray)
@JvmInline value class Box<T>(val value: T)
class Gate {
    var pending: Continuation<Text>? = null
    suspend fun await(v: Text = Text("default")): Text = suspendCoroutine { pending = it }
    fun release(v: Text) { pending!!.resume(v) }
    fun reject() { pending!!.resumeWithException(IllegalStateException("failed")) }
}
class Sink: Continuation<Text> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Text>) { println(result.getOrThrow()) }
}
suspend fun immediate(v: Text): Text = suspendCoroutine { it.resume(v) }
suspend fun make(): Text = Text("made")
suspend fun fromInt(n: Int = 1): Text = Text("number")
suspend fun optional(v: Text? = null): Text? = v
suspend fun maybe(v: Maybe = Maybe(null)): Maybe = v
suspend fun array(v: ArrayValue = ArrayValue(intArrayOf(1, 2))): ArrayValue = v
suspend fun boxed(v: Maybe?): Maybe? = v
suspend fun <T> generic(v: Box<T>): Box<T> = v
private fun caseOwnedM14ReferenceSuspendResultsAndDelayedResume() {
    val gate = Gate()
    val work: suspend () -> Text = {
        var n = 20L
        val first = immediate(Text("sync")); println(first)
        val ref: suspend (Text) -> Text = ::immediate; println(ref(Text("reference")))
        println(make()); println(fromInt())
        println(optional()); println(optional(Text("some"))); println(maybe()); println(boxed(Maybe(null))); println(array())
        println(generic(Box(42))); println(generic(Box<String?>(null)))
        val deferred: suspend (Text) -> Text = gate::await
        val value = deferred(Text("ignored")); n += 2L; println(n); println(value)
        try { gate.await(Text("failure")) } catch (e: IllegalStateException) { println(e.message) }
        finally { println("finally") }
        Text("done")
    }
    work.startCoroutine(Sink()); println("paused"); gate.release(Text("resumed")); println("paused again"); gate.reject()
}

class OwnedIntGate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(n: Int) { pending!!.resume(n) }
}
class OwnedIntSink: Continuation<Int> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
}
inline suspend fun guarded(block: () -> Int): Int { try { return block() } finally { println("guard") } }
inline suspend fun <reified T> check(value: Any?, block: () -> Int): Int {
    val result = block(); return if (value is T) result else 0
}
suspend fun early(): Int { guarded { return 7 }; return 0 }
private fun caseOwnedM15InlineSuspendResumesAndReifies() {
    val gate = OwnedIntGate()
    val work: suspend () -> Int = { println(early()); check<String>("yes") { guarded { gate.await() } } }
    work.startCoroutine(OwnedIntSink()); println("paused"); gate.release(42)
}

inline suspend fun <reified T> checked(v: T, gate: OwnedIntGate): Boolean { gate.await(); return v is T }
inline fun <reified U> reference(): suspend (U, OwnedIntGate) -> Boolean = ::checked
interface Probe { suspend fun test(v: Any?, gate: OwnedIntGate): Boolean }
inline fun <reified T> probe(): Probe = object: Probe {
    override suspend fun test(v: Any?, gate: OwnedIntGate): Boolean { gate.await(); return v is T }
}
private fun caseOwnedM16SuspendReferencesAndObjectsResumeWithTypeCaptures() {
    val gate = OwnedIntGate()
    val work: suspend () -> Boolean = {
        val f: suspend (String, OwnedIntGate) -> Boolean = ::checked
        println(f("yes", gate)); println(reference<String?>()(null, gate))
        probe<Int>().test(1, gate)
    }
    work.startCoroutine(object: Continuation<Boolean> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Boolean>) { println(result.getOrThrow()) }
    })
    println("paused"); gate.release(1); gate.release(2); gate.release(3)
}

inline fun <reified T> identity(v: T): T = v
inline suspend fun <reified T> suspended(v: T): T = v
private fun caseOwnedM16AdaptedReferencesAndSuspendValueResults() {
    val f: suspend (Int) -> Int = ::identity
    println(f is kotlin.reflect.KFunction<*>)
    val g: suspend (Text) -> Text = ::suspended
    val work: suspend () -> Int = { println(g(Text("value")).value); f(42) }
    work.startCoroutine(object: Continuation<Int> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
    })
}

@JvmInline value class Token(val bits: UInt)
class OwnedUIntArrayGate {
    var pending: Continuation<UIntArray>? = null
    suspend fun await(): UIntArray = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(uintArrayOf(4294967295u)) }
}
suspend fun byte(x: Byte): Byte = x
suspend fun char(x: Char): Char = x
suspend fun scalar(x: UInt = 4294967295u): UInt = x
suspend fun ownedUIntArray(x: UIntArray): UIntArray = x
suspend fun nullableArray(x: UIntArray?): UIntArray? = x
inline suspend fun forward(x: UInt, action: suspend (UInt) -> UInt): UInt = action(x)
inline suspend fun forwardArray(x: UIntArray?): UIntArray? = nullableArray(x)
private fun caseOwnedM17SuspendInlineAndValueClassCarriers() {
    val gate = OwnedUIntArrayGate()
    val work: suspend () -> UInt = {
        println(byte(-128)); println(char('界')); println(scalar()); println(forward(4294967295u) { it / 2u })
        println(ownedUIntArray(uintArrayOf(4294967295u))[0]); println(forwardArray(null)); println(forwardArray(uintArrayOf(3u))!![0])
        println(Token(4294967295u)); println(Token(4294967295u).hashCode())
        val result = gate.await(); println(result[0]); result[0]
    }
    work.startCoroutine(object: Continuation<UInt> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<UInt>) { println(result.getOrThrow()) }
    })
    println("paused"); gate.release()
}

fun main() {
    println("[owned_m14_reference_suspend_results_and_delayed_resume]")
    caseOwnedM14ReferenceSuspendResultsAndDelayedResume()
    println("[owned_m15_inline_suspend_resumes_and_reifies]")
    caseOwnedM15InlineSuspendResumesAndReifies()
    println("[owned_m16_suspend_references_and_objects_resume_with_type_captures]")
    caseOwnedM16SuspendReferencesAndObjectsResumeWithTypeCaptures()
    println("[owned_m16_adapted_references_and_suspend_value_results]")
    caseOwnedM16AdaptedReferencesAndSuspendValueResults()
    println("[owned_m17_suspend_inline_and_value_class_carriers]")
    caseOwnedM17SuspendInlineAndValueClassCarriers()
}
