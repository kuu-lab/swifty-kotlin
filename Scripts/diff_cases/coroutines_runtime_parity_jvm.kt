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

class Choice(val number: UInt, val bytes: UByteArray)
class OwnedNullableArrayGate {
    var pending: Continuation<UIntArray?>? = null
    suspend fun await(): UIntArray? = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(null) }
}
data class Data(val values: UIntArray, val b: UByte, val s: Byte)
@JvmInline value class Values(val value: UIntArray)
suspend fun ownedNullableArrayForward(gate: OwnedNullableArrayGate): UIntArray? = gate.await()
suspend fun returnsNull(gate: OwnedNullableArrayGate): UIntArray? { gate.await(); return null }
const val MAX: UInt = 4294967295u
private fun caseOwnedM17NullableArrayTransportAndUnsignedConstructors() {
    val choice = Choice(4294967295u, ubyteArrayOf(255u)); println(choice.number); println(choice.bytes[0])
    val missing: UIntArray? = null; val erased: Any? = missing; println(erased == null)
    val list = listOf(missing); println(list[0] == null)
    val array = arrayOf<UIntArray?>(null); println(array[0] == null); array[0] = missing; println(array[0] == null)
    val gate = OwnedNullableArrayGate()
    val first: suspend () -> UIntArray? = { ownedNullableArrayForward(gate) }
    val second: suspend () -> UIntArray? = { returnsNull(gate) }
    val completion = object: Continuation<UIntArray?> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<UIntArray?>) { println(result.getOrThrow() == null) }
    }
    first.startCoroutine(completion); gate.release(); second.startCoroutine(completion); gate.release()
    val values = uintArrayOf(4294967295u, 1u)
    val data = Data(values, 255u, -1); println(data); println(data.hashCode())
    println(Values(values)); println(Values(values).hashCode())
    val small: UByte = 255u; println(small.hashCode()); println(MAX)
    try { missing!!; println("bad") } catch (e: NullPointerException) { println("null asserted") }
    val tiny: Byte? = -128; val medium: Short? = 32767; println(tiny); println(medium)
}

class OwnedM19StringGate {
    var pending: Continuation<String>? = null
    suspend fun await(): String = suspendCoroutine { pending = it }
    fun release(value: String) { pending!!.resume(value) }
}
class OwnedM19StringSink: Continuation<String> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<String>) { println(result.getOrThrow()) }
}
suspend fun work(gate: OwnedM19StringGate): String = buildString {
    "ab".forEach { append(it); append(gate.await()) }
}
inline fun shadow(action: StringBuilder.() -> Unit): String = buildString {
    if (true) { val action: StringBuilder.() -> Unit = { append("inner") }; this.action() }
    this.action()
}
fun ownedM19Early(): String {
    try { return buildString { "ab".filter { if (it == 'b') return "early"; true }; append("bad") } }
    finally { println("finally") }
}
private fun caseOwnedM19InlineCallbacksSuspendAndFinally() {
    println(shadow { append("outer") }); println(ownedM19Early()); val gate = OwnedM19StringGate(); val job: suspend () -> String = { work(gate) }
    job.startCoroutine(OwnedM19StringSink()); println("pause1"); gate.release("1"); println("pause2"); gate.release("2")
    val action: StringBuilder.() -> Unit = { append("captured") }; println(buildString(action))
    val mapper: (Char) -> Int = { it.code }; println("ab".map(mapper))
    println(buildString { "ab".forEachIndexed { i, c -> append(i); append(c) } })
}

class OwnedM20Gate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(value: Int) { pending!!.resume(value) }
}
class OwnedM20Sink: Continuation<Map<Int, String>> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Map<Int, String>>) { println(result.getOrThrow()) }
}
suspend fun work(gate: OwnedM20Gate): Map<Int, String> = listOf("a", "b").associate { gate.await() to it }
fun ownedM20Early(): Int { try { listOf(1, 2, 3).groupBy { if (it == 2) return 42; it }; return 0 } finally { println("finally") } }
fun terminal(): Int { sequenceOf(1, 2, 3).forEach { if (it == 2) return 43 }; return 0 }
fun arrayEarly(): Int { intArrayOf(1, 2).associate { if (it == 2) return 44; it to it }; return 0 }
private fun caseOwnedM20InlineControlFlowSuspensionAndCapture() {
    println(ownedM20Early()); println(terminal()); println(arrayEarly())
    val gate = OwnedM20Gate(); val job: suspend () -> Map<Int, String> = { work(gate) }
    job.startCoroutine(OwnedM20Sink()); println("pause1"); gate.release(7); println("pause2"); gate.release(8)
    var total = 0; val captured = sequenceOf(1, 2).map { total += it; total }
    println(total); println(captured.toList()); println(captured.toList()); println(total)
    val selector: (String) -> Int = { it.length }; println(listOf("a", "bb").groupBy(selector))
}

class OwnedFailureGate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(value: Int) { pending!!.resume(value) }
    fun reject() { pending!!.resumeWithException(IllegalStateException("failed")) }
}
class OwnedFailureIntSink : Continuation<Int> {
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
private fun caseOwnedSuspensionResumesLocalsLoopsAndExceptionHandlers() {
    val gate = OwnedFailureGate()
    val work: suspend () -> Int = {
        var sum = 0L
        var index = 0
        while (index < 2) { sum += gate.await(); index++ }
        try { gate.await() } catch (failure: IllegalStateException) {
            println(failure.message)
        } finally { println("finally") }
        sum.toInt()
    }
    work.startCoroutine(OwnedFailureIntSink())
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
suspend fun ownedSAMImmediate(value: Int): Int = suspendCoroutine { it.resume(value) }
class OwnedSAMUnitSink : Continuation<Unit> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) { result.getOrThrow(); println("complete") }
}
private fun caseOwnedSuspendSAMAndSynchronousSafeContinuation() {
    val empty: CoroutineContext = EmptyCoroutineContext
    println(empty === EmptyCoroutineContext)
    println(OwnedSAMUnitSink().context === empty)
    val earlyReturn: () -> Unit = done@ { return@done }
    val returned: Any = earlyReturn()
    println(returned === Unit)
    val operation = AsyncOp { ownedSAMImmediate(it * 2) }
    val callback: (Int) -> Int = { it * 2 }
    val adapted = AsyncOp(callback)
    val work: suspend () -> Unit = {
        println(operation.apply(21))
        println(adapted.apply(21))
        suspendCoroutine<Unit> { it.resume(Unit) }
    }
    work.startCoroutine(OwnedSAMUnitSink())
}

private interface AncestorContinuationProbe : Continuation<Int>
private class AncestorContinuationSink : AncestorContinuationProbe {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Int>) { println(result.getOrThrow()) }
}
private fun <T : AncestorContinuationProbe> resumeAncestorContinuation(sink: T, value: Int) {
    sink.resume(value)
}
private fun <T : AncestorContinuationProbe> resumeAncestorContinuationResult(sink: T, result: Result<Int>) {
    sink.resumeWith(result)
}
private fun caseInheritedContinuationReceiver() {
    val sink = AncestorContinuationSink()
    resumeAncestorContinuation(sink, 41)
    resumeAncestorContinuationResult(sink, Result.success(42))
}

fun main() {
    println("[inherited_continuation_receiver]")
    caseInheritedContinuationReceiver()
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
    println("[owned_m17_nullable_array_transport_and_unsigned_constructors]")
    caseOwnedM17NullableArrayTransportAndUnsignedConstructors()
    println("[owned_m19_inline_callbacks_suspend_and_finally]")
    caseOwnedM19InlineCallbacksSuspendAndFinally()
    println("[owned_m20_inline_control_flow_suspension_and_capture]")
    caseOwnedM20InlineControlFlowSuspensionAndCapture()
    println("[owned_suspension_resumes_locals_loops_and_exception_handlers]")
    caseOwnedSuspensionResumesLocalsLoopsAndExceptionHandlers()
    println("[owned_suspend_s_a_m_and_synchronous_safe_continuation]")
    caseOwnedSuspendSAMAndSynchronousSafeContinuation()
}
