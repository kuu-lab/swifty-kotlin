// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.coroutines.*
import kotlin.coroutines.resume
import kotlin.coroutines.resume as completePending
import kotlin.coroutines.resumeWithException as failPending

private val officialCoroutineResults = mutableListOf<String>()

private fun <T> observeCoroutineOfficial(actual: T) {
    val text = actual.toString()
    officialCoroutineResults.add(text)
    println(text)
}

@JvmInline value class Text(val value: String)
@JvmInline value class Maybe(val value: String?)
@JvmInline value class ArrayValue(val value: IntArray)
@JvmInline value class Box<T>(val value: T)
class Gate {
    var pending: Continuation<Text>? = null
    suspend fun await(v: Text = Text("default")): Text = suspendCoroutine { pending = it }
    fun release(v: Text) { pending!!.completePending(value = v) }
    fun reject() { pending!!.failPending(exception = IllegalStateException("failed")) }
}
class Sink: Continuation<Text> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Text>) { observeCoroutineOfficial(result.getOrThrow()) }
}
suspend fun immediate(v: Text): Text = suspendCoroutine { it.resume(v) }
suspend fun make(): Text = Text("made")
suspend fun fromInt(n: Int = 1): Text = Text("number")
suspend fun optional(v: Text? = null): Text? = v
suspend fun maybe(v: Maybe = Maybe(null)): Maybe = v
suspend fun array(v: ArrayValue = ArrayValue(intArrayOf(1, 2))): ArrayValue = v
suspend fun boxed(v: Maybe?): Maybe? = v
suspend fun <T> generic(v: Box<T>): Box<T> = v
private fun caseM14ReferenceSuspendResultsAndDelayedResume() {
    val gate = Gate()
    val work: suspend () -> Text = {
        var n = 20L
        val first = immediate(Text("sync")); observeCoroutineOfficial(first)
        val ref: suspend (Text) -> Text = ::immediate; observeCoroutineOfficial(ref(Text("reference")))
        observeCoroutineOfficial(make()); observeCoroutineOfficial(fromInt())
        observeCoroutineOfficial(optional()); observeCoroutineOfficial(optional(Text("some"))); observeCoroutineOfficial(maybe()); observeCoroutineOfficial(boxed(Maybe(null))); observeCoroutineOfficial(array())
        observeCoroutineOfficial(generic(Box(42))); observeCoroutineOfficial(generic(Box<String?>(null)))
        val deferred: suspend (Text) -> Text = gate::await
        val value = deferred(Text("ignored")); n += 2L; observeCoroutineOfficial(n); observeCoroutineOfficial(value)
        try { gate.await(Text("failure")) } catch (e: IllegalStateException) { observeCoroutineOfficial(e.message) }
        finally { observeCoroutineOfficial("finally") }
        Text("done")
    }
    work.startCoroutine(Sink()); observeCoroutineOfficial("paused"); gate.release(Text("resumed")); observeCoroutineOfficial("paused again"); gate.reject()
}

class M15ResumeGate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(n: Int) { pending!!.resume(n) }
}
class M15ResumeSink: Continuation<Int> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Int>) { observeCoroutineOfficial(result.getOrThrow()) }
}
private inline suspend fun m15Guarded(block: () -> Int): Int { try { return block() } finally { observeCoroutineOfficial("guard") } }
inline suspend fun <reified T> m15Check(value: Any?, block: () -> Int): Int {
    val result = block(); return if (value is T) result else 0
}
suspend fun m15Early(): Int { m15Guarded { return 7 }; return 0 }
private fun caseM15InlineSuspendResumesAndReifies() {
    val gate = M15ResumeGate()
    val work: suspend () -> Int = { observeCoroutineOfficial(m15Early()); m15Check<String>("yes") { m15Guarded { gate.await() } } }
    work.startCoroutine(M15ResumeSink()); observeCoroutineOfficial("paused"); gate.release(42)
}

class M16ResumeGate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(n: Int) { pending!!.resume(n) }
}
inline suspend fun <reified T> m16Checked(v: T, gate: M16ResumeGate): Boolean { gate.await(); return v is T }
inline fun <reified U> m16Reference(): suspend (U, M16ResumeGate) -> Boolean = ::m16Checked
interface M16ResumeProbe { suspend fun test(v: Any?, gate: M16ResumeGate): Boolean }
inline fun <reified T> m16Probe(): M16ResumeProbe = object: M16ResumeProbe {
    override suspend fun test(v: Any?, gate: M16ResumeGate): Boolean { gate.await(); return v is T }
}
private fun caseM16SuspendReferencesAndObjectsResumeWithTypeCaptures() {
    val gate = M16ResumeGate()
    val work: suspend () -> Boolean = {
        val f: suspend (String, M16ResumeGate) -> Boolean = ::m16Checked
        observeCoroutineOfficial(f("yes", gate)); observeCoroutineOfficial(m16Reference<String?>()(null, gate))
        m16Probe<Int>().test(1, gate)
    }
    work.startCoroutine(object: Continuation<Boolean> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Boolean>) { observeCoroutineOfficial(result.getOrThrow()) }
    })
    observeCoroutineOfficial("paused"); gate.release(1); gate.release(2); gate.release(3)
}

inline fun <reified T> m16AdaptedIdentity(v: T): T = v
inline suspend fun <reified T> m16AdaptedSuspended(v: T): T = v
private fun caseM16AdaptedReferencesAndSuspendValueResults() {
    val f: suspend (Int) -> Int = ::m16AdaptedIdentity
    observeCoroutineOfficial(f is kotlin.reflect.KFunction<*>)
    val g: suspend (Text) -> Text = ::m16AdaptedSuspended
    val work: suspend () -> Int = { observeCoroutineOfficial(g(Text("value")).value); f(42) }
    work.startCoroutine(object: Continuation<Int> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<Int>) { observeCoroutineOfficial(result.getOrThrow()) }
    })
}

@JvmInline value class Token(val bits: UInt)
class M17ResumeGate {
    var pending: Continuation<UIntArray>? = null
    suspend fun await(): UIntArray = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(uintArrayOf(4294967295u)) }
}
suspend fun m17Byte(x: Byte): Byte = x
suspend fun m17Char(x: Char): Char = x
suspend fun m17Scalar(x: UInt = 4294967295u): UInt = x
suspend fun m17Array(x: UIntArray): UIntArray = x
suspend fun m17NullableArray(x: UIntArray?): UIntArray? = x
inline suspend fun m17Forward(x: UInt, action: suspend (UInt) -> UInt): UInt = action(x)
inline suspend fun m17ForwardArray(x: UIntArray?): UIntArray? = m17NullableArray(x)
private fun caseM17SuspendInlineAndValueClassCarriers() {
    val gate = M17ResumeGate()
    val work: suspend () -> UInt = {
        observeCoroutineOfficial(m17Byte(-128)); observeCoroutineOfficial(m17Char('界')); observeCoroutineOfficial(m17Scalar()); observeCoroutineOfficial(m17Forward(4294967295u) { it / 2u })
        observeCoroutineOfficial(m17Array(uintArrayOf(4294967295u))[0]); observeCoroutineOfficial(m17ForwardArray(null)); observeCoroutineOfficial(m17ForwardArray(uintArrayOf(3u))!![0])
        observeCoroutineOfficial(Token(4294967295u)); observeCoroutineOfficial(Token(4294967295u).hashCode())
        val result = gate.await(); observeCoroutineOfficial(result[0]); result[0]
    }
    work.startCoroutine(object: Continuation<UInt> {
        override val context: CoroutineContext = EmptyCoroutineContext
        override fun resumeWith(result: Result<UInt>) { observeCoroutineOfficial(result.getOrThrow()) }
    })
    observeCoroutineOfficial("paused"); gate.release()
}

fun main() {
    println("[m14ReferenceSuspendResultsAndDelayedResume]")
    officialCoroutineResults.clear()
    caseM14ReferenceSuspendResultsAndDelayedResume()
    check(officialCoroutineResults == listOf(
        "Text(value=sync)", "Text(value=reference)", "Text(value=made)", "Text(value=number)", "null", "Text(value=some)",
        "Maybe(value=null)", "Maybe(value=null)", "ArrayValue(value=[1, 2])", "Box(value=42)", "Box(value=null)", "paused",
        "22", "Text(value=resumed)", "paused again", "failed", "finally", "Text(value=done)"
    ))
    println("[m15InlineSuspendResumesAndReifies]")
    officialCoroutineResults.clear()
    caseM15InlineSuspendResumesAndReifies()
    check(officialCoroutineResults == listOf(
        "guard", "7", "paused", "guard", "42"
    ))
    println("[m16SuspendReferencesAndObjectsResumeWithTypeCaptures]")
    officialCoroutineResults.clear()
    caseM16SuspendReferencesAndObjectsResumeWithTypeCaptures()
    check(officialCoroutineResults == listOf(
        "paused", "true", "true", "true"
    ))
    println("[m16AdaptedReferencesAndSuspendValueResults]")
    officialCoroutineResults.clear()
    caseM16AdaptedReferencesAndSuspendValueResults()
    check(officialCoroutineResults == listOf(
        "false", "value", "42"
    ))
    println("[m17SuspendInlineAndValueClassCarriers]")
    officialCoroutineResults.clear()
    caseM17SuspendInlineAndValueClassCarriers()
    check(officialCoroutineResults == listOf(
        "-128", "界", "4294967295", "2147483647", "4294967295", "null", "3", "Token(bits=4294967295)", "-1", "paused", "4294967295", "4294967295"
    ))
}
