// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.coroutines.*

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
    fun release(v: Text) { pending!!.resume(v) }
    fun reject() { pending!!.resumeWithException(IllegalStateException("failed")) }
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

fun main() {
    println("[m14ReferenceSuspendResultsAndDelayedResume]")
    officialCoroutineResults.clear()
    caseM14ReferenceSuspendResultsAndDelayedResume()
    check(officialCoroutineResults == listOf(
        "Text(value=sync)", "Text(value=reference)", "Text(value=made)", "Text(value=number)", "null", "Text(value=some)",
        "Maybe(value=null)", "Maybe(value=null)", "ArrayValue(value=[1, 2])", "Box(value=42)", "Box(value=null)", "paused",
        "22", "Text(value=resumed)", "paused again", "failed", "finally", "Text(value=done)"
    ))
}
