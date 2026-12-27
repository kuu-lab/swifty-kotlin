// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

import kotlin.coroutines.*
import kotlin.coroutines.resume
import kotlin.coroutines.resume as completePending
import kotlin.coroutines.resumeWithException as failPending

private val officialControlResults = mutableListOf<String>()

private fun <T> observeControlOfficial(actual: T) {
    val text = actual.toString()
    officialControlResults.add(text)
    println(text)
}

private fun caseLabeledDestructuringLoopsHandleBreakContinueAndFinally() {
    var sum = 0
    var finalized = 0
    outer@ for ((index, value) in listOf(10, 20, 30).withIndex()) {
        for (j in 1..2) {
            try {
                if (index == 0) continue@outer
                if (index == 2) break@outer
                sum += value + j
            } finally {
                finalized += 1
            }
        }
    }
    observeControlOfficial(sum)
    observeControlOfficial(finalized)

    var mapValue = 0
    entries@ for ((key, value) in mapOf(4 to 5, 6 to 7)) {
        for (j in 1..2) {
            if (key == 4) continue@entries
            mapValue += value
            break@entries
        }
    }
    observeControlOfficial(mapValue)

    val nullableValues = linkedMapOf<String, Int?>("a" to 1, "b" to null)
    for (entry in nullableValues) {
        println(entry.key)
        println(entry.value)
    }
    for ((key, value) in emptyMap<Int, String>()) println("$key:$value")

    var arraySum = 0
    numbers@ for ((index, value) in arrayOf(0 to 10, 1 to 20, 2 to 30)) {
        if (index == 0) continue@numbers
        if (index == 2) break@numbers
        arraySum += value
    }
    observeControlOfficial(arraySum)
}

fun apply(value: Int, operation: (Int) -> Int): Int = operation(value)
fun counter(start: Int): () -> Int { var current = start; return { current += 1; current } }
fun shared(): List<() -> Int> {
    var current = 0
    val next = { current += 1; current }
    val read = { current }
    return listOf(next, read)
}
private fun caseLambdasClosuresHigherOrderAndSharedMutation() {
    val scale = 3
    observeControlOfficial(apply(14) { it * scale })
    val next = counter(8)
    observeControlOfficial(next())
    observeControlOfficial(next.invoke())
    val callbacks = shared()
    observeControlOfficial(callbacks[0]())
    observeControlOfficial(callbacks[1]())
    observeControlOfficial(callbacks[0]())
    observeControlOfficial(callbacks[1]())
    var outside = 10
    val change: (Int) -> Int = { n -> outside += n; outside }
    outside = 20
    observeControlOfficial(change(22))
    observeControlOfficial(outside)
    val nested: (Int) -> () -> Int = { x -> { x + scale } }
    observeControlOfficial(nested(4)())
    val wide: (Long, Double) -> Double = { a, b -> a.toDouble() + b }
    observeControlOfficial(wide(10L, 0.5))
}

class Owner {
    fun String.ext(): Int = length
    fun inlineReceiver(): Int = with("abc") { ext() }
    fun closureReceiver(): Int {
        val measure: String.() -> Int = { ext() }
        return "abcdefg".measure()
    }
}
private fun caseImplicitMemberExtensionCallUsesTheLambdaReceiver() {
    observeControlOfficial(Owner().inlineReceiver())
    observeControlOfficial(Owner().closureReceiver())
}

open class Base {
    open fun compute(value: Int): Int = value + 1
}
class Derived : Base() {
    override fun compute(value: Int): Int = transaction { super@Derived.compute(value) }
    fun transaction(block: () -> Int): Int = block()
}
private fun caseLabeledSuperCallInsideLambdaInvokesSuperclass() {
    observeControlOfficial(Derived().compute(41))
}

fun savePages(): Int = 3

private fun caseTryFinallyExpressionsChainIntoPostfixCalls() {
    var itemsSaved = 0
    val itemsTotal = 3
    try {
        savePages()
    } finally {
        if (itemsTotal > 0) {
            observeControlOfficial("paused-check itemsTotal=$itemsTotal")
        } else {
            observeControlOfficial("paused-check none")
        }
    }.also { itemsSaved = it }
    observeControlOfficial("itemsSaved=$itemsSaved")

    val recovered = try {
        throw IllegalStateException("boom")
    } catch (e: IllegalStateException) {
        40
    } finally {
        observeControlOfficial("cleanup")
    }.let { it + 2 }
    observeControlOfficial("recovered=$recovered")

    try {
        observeControlOfficial("plain")
    } finally {
        observeControlOfficial("plain-finally")
    }
}

fun blockThenElse(x: Int): String = when (x) {
    1 -> {
        "one"
    } else -> {
        "other"
    }
}
fun booleanThenElse(flag: Boolean): Boolean = when (flag) {
    true -> {
        true
    } else -> false
}
fun expressionThenElse(x: Int): String = when (x) {
    1 -> "one" else -> "other"
}
fun expressionIfThenElse(x: Int): Int = when (x) {
    1 -> if (x > 0) 10 else 20 else -> 30
}
fun ifBodyThenElse(x: Int) {
    when (x) {
        1 -> if (x > 0) {
            observeControlOfficial("positive")
        }
        else -> {
            observeControlOfficial("fallback")
        }
    }
}
fun assignmentBodies() {
    var result = 0
    when (2) {
        1 -> result = 10 else -> result = 20
    }
    observeControlOfficial(result)
    when (2) {
        1 -> result = 10 2 -> result = 30 else -> result = 40
    }
    observeControlOfficial(result)
    var compound = 0
    when (2) {
        1 -> compound += 10 2 -> compound += 20 else -> compound += 30
    }
    observeControlOfficial(compound)
    var ifValue = 0
    when (1) {
        1 -> ifValue = if (1 > 0) 10 else 20 else -> ifValue = 40
    }
    observeControlOfficial(ifValue)
    when (2) {
        1 -> ifValue = if (1 > 0) 10 else 20 else -> ifValue = 40
    }
    observeControlOfficial(ifValue)
}
fun expressionBeforeAssignmentEntry() {
    var x = 0
    var y = 0
    when (2) {
        1 -> x 2 -> y = 30 else -> y = 40
    }
    observeControlOfficial(x)
    observeControlOfficial(y)
}
fun parenthesizedAssignment() {
    var x = 0
    when (1) {
        1 -> x = 1
        else -> x = (20)
    }
    observeControlOfficial(x)
    when (2) {
        1 -> x = 1
        else -> x = (20)
    }
    observeControlOfficial(x)
}
fun mixedAssignmentOperators() {
    var x = 0
    when (1) {
        1 -> x = 10 else -> x += 20
    }
    observeControlOfficial(x)
    var y = 0
    when (2) {
        1 -> y = 10 else -> y += 20
    }
    observeControlOfficial(y)
    var z = 0
    when (1) {
        1 -> z += 10 else -> z = 20
    }
    observeControlOfficial(z)
}
fun castAssignment() {
    val a: Any = 5
    var y = 0
    when (1) {
        1 -> y = (a as Int) else -> y = 2
    }
    observeControlOfficial(y)
    when (2) {
        1 -> y = (a as Int) else -> y = 3
    }
    observeControlOfficial(y)
}
private fun caseM11WhenEntriesMayBeAdjacentToElse() {
    observeControlOfficial(blockThenElse(1))
    observeControlOfficial(blockThenElse(2))
    observeControlOfficial(booleanThenElse(true))
    observeControlOfficial(booleanThenElse(false))
    observeControlOfficial(expressionThenElse(1))
    observeControlOfficial(expressionThenElse(2))
    observeControlOfficial(expressionIfThenElse(1))
    observeControlOfficial(expressionIfThenElse(2))
    ifBodyThenElse(1)
    ifBodyThenElse(2)
    assignmentBodies()
    expressionBeforeAssignmentEntry()
    parenthesizedAssignment()
    mixedAssignmentOperators()
    castAssignment()
}

var trace = ""
fun guardLength(length: Int): Boolean {
    trace += "guard:$length;"
    return length > 1
}
fun markBody(label: String): String {
    trace += "body:$label;"
    return label
}
fun choose(value: Any): String = when (value) {
    is String if guardLength(value.length) -> markBody("long")
    is String -> markBody("short")
    else -> markBody("other")
}
fun guardedElse(value: Any): String = when (value) {
    is Int -> "int"
    else if value is String -> "string"
    else -> "other"
}
private fun caseM11WhenGuardsNarrowTypesAndFallThroughInOrder() {
    observeControlOfficial("${choose("abc")}:$trace")
    trace = ""
    observeControlOfficial("${choose("a")}:$trace")
    trace = ""
    observeControlOfficial("${choose(1)}:$trace")
    observeControlOfficial(guardedElse("x"))
    observeControlOfficial(guardedElse(1))
    observeControlOfficial(guardedElse(1.5))
}

private val freshAnnotatedSourcePreservesOperandsTypesAndControlFlowRows = mutableListOf<String>()
private fun <T> observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(value: T) {
    val text = value.toString()
    freshAnnotatedSourcePreservesOperandsTypesAndControlFlowRows.add(text)
    println(text)
}

class Value<T>(val item: @UnsafeVariance T)
fun chooseAnnotatedGrammar(flag: Boolean): Int = if (flag) @Suppress("UNUSED") { 3 } else @Suppress("UNUSED") { 4 }
fun choosePlain(flag: Boolean): Int = if (flag) { 3 } else { 4 }
fun unary(): Int = @kotlin.Suppress("UNUSED") -7 + 9
fun failure(): Int = @Suppress("UNUSED") throw IllegalArgumentException("annotated")
private fun caseAnnotatedSourcePreservesOperandsTypesAndControlFlow() {
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(chooseAnnotatedGrammar(true)); observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(chooseAnnotatedGrammar(false))
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(choosePlain(true)); observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(choosePlain(false))
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(unary())
    var value = 1
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(++@Suppress("UNUSED") value)
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(@Suppress("UNUSED") ++value)
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(-@Suppress("UNUSED") value)
    @Suppress("UNUSED") val local = Value("type")
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(local.item)
    val obj = object { @Suppress("UNUSED") val item: Int = 5 }
    observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(obj.item)
    try { failure() } catch (e: IllegalArgumentException) { observeFreshAnnotatedSourcePreservesOperandsTypesAndControlFlow(e.message) }
}

private val freshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceiversRows = mutableListOf<String>()
private fun <T> observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(value: T) {
    val text = value.toString()
    freshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceiversRows.add(text)
    println(text)
}

inline fun consume(block: (Int) -> Int): Int { block(1); return 99 }
fun outer(): Int {
    val result = consume(fun(x: Int): Int { return x + 1 })
    return result
}
private fun caseAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers() {
    val triple = fun(x: Int): Int { if (x < 0) return 0; return x * 3 }
    observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(triple(2)); observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(triple(-2))
    val offset = 10
    val capture = fun(x: Int): Int = x + offset
    observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(capture(5))
    val receiver = fun Int.(): String { return "OK" }
    observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(1.receiver())
    observeFreshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers(outer())
}

private val freshGenericTrailingLambdasPreserveArgumentsAndReturnsRows = mutableListOf<String>()
private fun <T> observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(value: T) {
    val text = value.toString()
    freshGenericTrailingLambdasPreserveArgumentsAndReturnsRows.add(text)
    println(text)
}

inline fun <T> evaluate(block: () -> T): T = block()
fun <K, V> result(block: () -> V): V = block()
class Receiver { fun <T> member(block: () -> T): T = block() }
fun nonLocal(): Int {
    evaluate<Int> { return 11 }
    return -1
}
private fun caseGenericTrailingLambdasPreserveArgumentsAndReturns() {
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(evaluate<Int> { 7 })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(result<Int, String> { "two" })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(Receiver().member<Int> { 9 })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(evaluate<Int> marked@ { return@marked 12 })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(evaluate<Int>() marked@ { return@marked 13 })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(evaluate<Int> { return@evaluate 14 })
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(nonLocal())
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(1 < 2)
    observeFreshGenericTrailingLambdasPreserveArgumentsAndReturns(3 > 2)
}

private val freshBundledJvmRequireAndTodoAreAvailableAndCatchableRows = mutableListOf<String>()
private fun <T> observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(value: T) {
    val text = value.toString()
    freshBundledJvmRequireAndTodoAreAvailableAndCatchableRows.add(text)
    println(text)
}

fun checked(value: String?): Int {
    requireNotNull(value)
    return value.length
}
private fun caseBundledJvmRequireAndTodoAreAvailableAndCatchable() {
    require(true)
    observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(checked("ok"))
    try { require(false) }
    catch (failure: IllegalArgumentException) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(failure.message) }
    try { require(false) { "lazy requirement" } }
    catch (failure: IllegalArgumentException) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(failure.message) }
    try { requireNotNull(null as String?) }
    catch (failure: IllegalArgumentException) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(failure.message) }
    try { requireNotNull(null as String?) { "lazy null requirement" } }
    catch (failure: IllegalArgumentException) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(failure.message) }
    try { TODO() }
    catch (failure: NotImplementedError) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable("caught") }
    try { TODO("later") }
    catch (failure: Error) { observeFreshBundledJvmRequireAndTodoAreAvailableAndCatchable(failure.message) }
}

fun subject(): Int {
    observeControlOfficial("subject")
    return 3
}
private fun caseM11WhenSubjectRangeMembershipBranches() {
    observeControlOfficial(when (val x = subject()) { in 1..5 -> "in"; else -> "out" })
    observeControlOfficial(when (6) { !in 1..5 -> "outside"; else -> "inside" })
    observeControlOfficial(when (3) { !in 1..5 -> "outside"; else -> "inside" })
}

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

val directMaterializedTopRange = 1..3
class DirectMaterializedRangeValue(val d: Int) { operator fun rangeTo(o: DirectMaterializedRangeValue) = d..o.d }
private fun caseUserDefinedRangeToMaterializesIntRange() {
    val r = DirectMaterializedRangeValue(1)..DirectMaterializedRangeValue(3)
    for (i in r) observeControlOfficial(i)
    for (i in DirectMaterializedRangeValue(4)..DirectMaterializedRangeValue(5)) observeControlOfficial(i)
    observeControlOfficial(r)
    observeControlOfficial(r.first)
    observeControlOfficial(2 in DirectMaterializedRangeValue(1)..DirectMaterializedRangeValue(5))
    observeControlOfficial(9 in DirectMaterializedRangeValue(1)..DirectMaterializedRangeValue(5))
    observeControlOfficial(directMaterializedTopRange)
}

class M19CallbackGate {
    var pending: Continuation<String>? = null
    suspend fun await(): String = suspendCoroutine { pending = it }
    fun release(value: String) { pending!!.resume(value) }
}
class M19CallbackSink: Continuation<String> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<String>) { observeControlOfficial(result.getOrThrow()) }
}
suspend fun m19Work(gate: M19CallbackGate): String = buildString {
    "ab".forEach { append(it); append(gate.await()) }
}
inline fun m19Shadow(action: StringBuilder.() -> Unit): String = buildString {
    if (true) { val action: StringBuilder.() -> Unit = { append("inner") }; this.action() }
    this.action()
}
fun m19Early(): String {
    try { return buildString { "ab".filter { if (it == 'b') return "early"; true }; append("bad") } }
    finally { observeControlOfficial("finally") }
}
private fun caseM19InlineCallbacksSuspendAndFinally() {
    observeControlOfficial(m19Shadow { append("outer") }); observeControlOfficial(m19Early()); val gate = M19CallbackGate(); val job: suspend () -> String = { m19Work(gate) }
    job.startCoroutine(M19CallbackSink()); observeControlOfficial("pause1"); gate.release("1"); observeControlOfficial("pause2"); gate.release("2")
    val action: StringBuilder.() -> Unit = { append("captured") }; observeControlOfficial(buildString(action))
    val mapper: (Char) -> Int = { it.code }; observeControlOfficial("ab".map(mapper))
    observeControlOfficial(buildString { "ab".forEachIndexed { i, c -> append(i); append(c) } })
}

class M20AssociationGate {
    var pending: Continuation<Int>? = null
    suspend fun await(): Int = suspendCoroutine { pending = it }
    fun release(value: Int) { pending!!.resume(value) }
}
class M20AssociationSink: Continuation<Map<Int, String>> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Map<Int, String>>) { observeControlOfficial(result.getOrThrow()) }
}
suspend fun m20Work(gate: M20AssociationGate): Map<Int, String> = listOf("a", "b").associate { gate.await() to it }
fun m20Early(): Int { try { listOf(1, 2, 3).groupBy { if (it == 2) return 42; it }; return 0 } finally { observeControlOfficial("finally") } }
fun m20Terminal(): Int { sequenceOf(1, 2, 3).forEach { if (it == 2) return 43 }; return 0 }
fun m20ArrayEarly(): Int { intArrayOf(1, 2).associate { if (it == 2) return 44; it to it }; return 0 }
private fun caseM20InlineControlFlowSuspensionAndCapture() {
    observeControlOfficial(m20Early()); observeControlOfficial(m20Terminal()); observeControlOfficial(m20ArrayEarly())
    val gate = M20AssociationGate(); val job: suspend () -> Map<Int, String> = { m20Work(gate) }
    job.startCoroutine(M20AssociationSink()); observeControlOfficial("pause1"); gate.release(7); observeControlOfficial("pause2"); gate.release(8)
    var total = 0; val captured = sequenceOf(1, 2).map { total += it; total }
    observeControlOfficial(total); observeControlOfficial(captured.toList()); observeControlOfficial(captured.toList()); observeControlOfficial(total)
    val selector: (String) -> Int = { it.length }; observeControlOfficial(listOf("a", "bb").groupBy(selector))
}

private fun m9PrintNamed(message: Int) {
    officialControlResults.add(message.toString())
    println(message = message)
}
fun m9Mark(n: Int): Int { observeControlOfficial(n); return n }
fun m9Initializer(): (Int) -> Int { observeControlOfficial("init"); return { it + 1 } }
fun m9Operation(): (Int, Int) -> Int { observeControlOfficial("operation"); return { a, b -> a + b } }
private fun caseM9NamedArrayAndHigherOrderArguments() {
    val values = IntArray(init = m9Initializer(), size = m9Mark(3))
    m9PrintNamed(message = values.fold(operation = m9Operation(), initial = m9Mark(10)))
    observeControlOfficial(values.map(transform = { it * 2 })[2])
}

private fun caseLabeledBreakAndContinueTargetOuterLoops() {
    loop@ for (i in 1..3) {
        for (j in 1..3) { if (i * j == 4) break@loop }
    }
    observeControlOfficial("done")

    var visits = 0
    outer@ for (i in 1..3) {
        for (j in 1..3) {
            visits += 1
            if (j == 1) continue@outer
        }
    }
    observeControlOfficial(visits)
}

fun kuu4529Parse(input: String): String =
    input.takeIf { it.isNotEmpty() }
        ?: "empty"

fun kuu4529ParseOrThrow(input: String): String = try {
    input.takeIf { it.isNotEmpty() }
        ?: error("empty")
} catch (@Suppress("UNUSED_PARAMETER") failure: IllegalStateException) {
    "caught"
}

private fun caseKuu4529ElvisNewlineTakeIfAndAnnotatedCatch() {
    observeControlOfficial(kuu4529Parse("x"))
    observeControlOfficial(kuu4529Parse(""))
    observeControlOfficial(kuu4529ParseOrThrow("y"))
    observeControlOfficial(kuu4529ParseOrThrow(""))
}

class ResolvedIteratorValues {
    var iteratorCalls = 0
    operator fun iterator(): Iterator<Int> {
        iteratorCalls += 1
        return listOf(1, 2, 3).iterator()
    }
}

class ResolvedIteratorCursor(private val values: List<Int>) {
    private var index = 0
    operator fun hasNext(): Boolean = index < values.size
    operator fun next(): Int = values[index++]
}

class ResolvedIteratorCursorValues {
    var iteratorCalls = 0
    operator fun iterator(): ResolvedIteratorCursor {
        iteratorCalls += 1
        return ResolvedIteratorCursor(listOf(2, 3, 4))
    }
}

class ResolvedIteratorEmptyValues {
    var iteratorCalls = 0
    operator fun iterator(): Iterator<Int> {
        iteratorCalls += 1
        return emptyList<Int>().iterator()
    }
}

class ResolvedIteratorCountingIterable : Iterable<Int> {
    var iteratorCalls = 0
    override fun iterator(): Iterator<Int> {
        iteratorCalls += 1
        return listOf(4, 5).iterator()
    }
}

fun ResolvedIteratorSum(values: ResolvedIteratorValues): Int {
    var total = 0
    for (value in values) total += value
    return total
}

fun ResolvedIteratorSumEmpty(values: ResolvedIteratorEmptyValues): Int {
    var total = 0
    for (value in values) total += value
    return total
}

fun ResolvedIteratorSumCursor(values: ResolvedIteratorCursorValues): Int {
    var total = 0
    for (value in values) total += value
    return total
}

private fun caseResolvedIteratorExecution() {
    val values = ResolvedIteratorValues()
    println(ResolvedIteratorSum(values))
    println(values.iteratorCalls)

    val cursorValues = ResolvedIteratorCursorValues()
    println(ResolvedIteratorSumCursor(cursorValues))
    println(cursorValues.iteratorCalls)

    val empty = ResolvedIteratorEmptyValues()
    println(ResolvedIteratorSumEmpty(empty))
    println(empty.iteratorCalls)

    val iterable = ResolvedIteratorCountingIterable()
    var iterableTotal = 0
    for (value in iterable) iterableTotal += value
    println(iterableTotal)
    println(iterable.iteratorCalls)

    var arrayTotal = 0
    for (value in intArrayOf(6, 7, 8)) arrayTotal += value
    println(arrayTotal)
}

var MultiIndexEvents = ""
var MultiIndexReceiverCount = 0

class MultiIndexGrid {
    var total = 0

    operator fun get(row: Int, column: Int): Int {
        MultiIndexEvents = MultiIndexEvents + "G"
        return row * 10 + column
    }

    operator fun get(index: Int): Int {
        MultiIndexEvents = MultiIndexEvents + "g"
        return index + 100
    }

    operator fun set(row: Int, column: Int, value: Int) {
        MultiIndexEvents = MultiIndexEvents + "S"
        total = row + column + value
    }

    operator fun set(index: Int, value: Int) {
        MultiIndexEvents = MultiIndexEvents + "s"
        total = index + value
    }
}

val MultiIndexSharedGrid = MultiIndexGrid()

fun multiIndexGridReceiver(): MultiIndexGrid {
    MultiIndexReceiverCount += 1
    MultiIndexEvents = MultiIndexEvents + "R"
    return MultiIndexSharedGrid
}

fun MultiIndexRowIndex(): Int {
    MultiIndexEvents = MultiIndexEvents + "1"
    return 1
}

fun MultiIndexColumnIndex(): Int {
    MultiIndexEvents = MultiIndexEvents + "2"
    return 2
}

fun MultiIndexAssignedValue(): Int {
    MultiIndexEvents = MultiIndexEvents + "V"
    return 3
}

private fun caseMultiIndexExecution() {
    MultiIndexEvents = ""
    MultiIndexReceiverCount = 0
    println(multiIndexGridReceiver()[MultiIndexRowIndex(), MultiIndexColumnIndex()])
    println(MultiIndexEvents)
    println(MultiIndexReceiverCount)

    MultiIndexEvents = ""
    MultiIndexReceiverCount = 0
    multiIndexGridReceiver()[MultiIndexRowIndex(), MultiIndexColumnIndex()] = MultiIndexAssignedValue()
    println(MultiIndexEvents)
    println(MultiIndexReceiverCount)
    println(MultiIndexSharedGrid.total)

    MultiIndexEvents = ""
    MultiIndexReceiverCount = 0
    println(multiIndexGridReceiver()[MultiIndexRowIndex()])
    println(MultiIndexEvents)
    println(MultiIndexReceiverCount)

    MultiIndexEvents = ""
    MultiIndexReceiverCount = 0
    multiIndexGridReceiver()[MultiIndexRowIndex()] = MultiIndexAssignedValue()
    println(MultiIndexEvents)
    println(MultiIndexReceiverCount)
    println(MultiIndexSharedGrid.total)
}

fun main() {
    caseMutableCallableStorage()
    println("[labeledDestructuringLoopsHandleBreakContinueAndFinally]")
    officialControlResults.clear()
    caseLabeledDestructuringLoopsHandleBreakContinueAndFinally()
    check(officialControlResults == listOf(
        "43",
        "4",
        "7",
        "20"
    ))
    println("[lambdasClosuresHigherOrderAndSharedMutation]")
    officialControlResults.clear()
    caseLambdasClosuresHigherOrderAndSharedMutation()
    check(officialControlResults == listOf(
        "42",
        "9",
        "10",
        "1",
        "1",
        "2",
        "2",
        "42",
        "42",
        "7",
        "10.5"
    ))
    println("[implicitMemberExtensionCallUsesTheLambdaReceiver]")
    officialControlResults.clear()
    caseImplicitMemberExtensionCallUsesTheLambdaReceiver()
    check(officialControlResults == listOf(
        "3",
        "7"
    ))
    println("[labeledSuperCallInsideLambdaInvokesSuperclass]")
    officialControlResults.clear()
    caseLabeledSuperCallInsideLambdaInvokesSuperclass()
    check(officialControlResults == listOf(
        "42"
    ))
    println("[tryFinallyExpressionsChainIntoPostfixCalls]")
    officialControlResults.clear()
    caseTryFinallyExpressionsChainIntoPostfixCalls()
    check(officialControlResults == listOf(
        "paused-check itemsTotal=3",
        "itemsSaved=3",
        "cleanup",
        "recovered=42",
        "plain",
        "plain-finally"
    ))
    println("[m11WhenEntriesMayBeAdjacentToElse]")
    officialControlResults.clear()
    caseM11WhenEntriesMayBeAdjacentToElse()
    check(officialControlResults == listOf(
        "one",
        "other",
        "true",
        "false",
        "one",
        "other",
        "10",
        "30",
        "positive",
        "fallback",
        "20",
        "30",
        "20",
        "10",
        "40",
        "0",
        "30",
        "1",
        "20",
        "10",
        "20",
        "10",
        "5",
        "3"
    ))
    println("[m11WhenGuardsNarrowTypesAndFallThroughInOrder]")
    officialControlResults.clear()
    caseM11WhenGuardsNarrowTypesAndFallThroughInOrder()
    check(officialControlResults == listOf(
        "long:guard:3;body:long;",
        "short:guard:1;body:short;",
        "other:body:other;",
        "string",
        "int",
        "other"
    ))
    println("[annotatedSourcePreservesOperandsTypesAndControlFlow]")
    freshAnnotatedSourcePreservesOperandsTypesAndControlFlowRows.clear()
    caseAnnotatedSourcePreservesOperandsTypesAndControlFlow()
    check(freshAnnotatedSourcePreservesOperandsTypesAndControlFlowRows == listOf("3", "4", "3", "4", "2", "2", "3", "-3", "type", "5", "annotated"))
    println("[anonymousFunctionsPreserveLocalReturnsCapturesAndReceivers]")
    freshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceiversRows.clear()
    caseAnonymousFunctionsPreserveLocalReturnsCapturesAndReceivers()
    check(freshAnonymousFunctionsPreserveLocalReturnsCapturesAndReceiversRows == listOf("6", "0", "15", "OK", "99"))
    println("[genericTrailingLambdasPreserveArgumentsAndReturns]")
    freshGenericTrailingLambdasPreserveArgumentsAndReturnsRows.clear()
    caseGenericTrailingLambdasPreserveArgumentsAndReturns()
    check(freshGenericTrailingLambdasPreserveArgumentsAndReturnsRows == listOf("7", "two", "9", "12", "13", "14", "11", "true", "true"))
    println("[bundledJvmRequireAndTodoAreAvailableAndCatchable]")
    freshBundledJvmRequireAndTodoAreAvailableAndCatchableRows.clear()
    caseBundledJvmRequireAndTodoAreAvailableAndCatchable()
    check(freshBundledJvmRequireAndTodoAreAvailableAndCatchableRows == listOf("2", "Failed requirement.", "lazy requirement", "Required value was null.", "lazy null requirement", "caught", "An operation is not implemented: later"))
    println("[multiline_postfix_preserves_statement_boundary]")
    caseOutputRegressionMultilinePostfix()
    println("[when_subject_retains_null_and_type_narrowing]")
    caseOutputRegressionWhenSubjectNarrowing()
    println("[m11_when_subject_range_membership_branches]")
    officialControlResults.clear()
    caseM11WhenSubjectRangeMembershipBranches()
    check(officialControlResults == listOf("subject", "in", "outside", "inside"))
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
    println("[user_defined_range_to_materializes_int_range]")
    officialControlResults.clear()
    caseUserDefinedRangeToMaterializesIntRange()
    check(officialControlResults == listOf("1", "2", "3", "4", "5", "1..3", "1", "true", "false", "1..3"))
    println("[m19InlineCallbacksSuspendAndFinally]")
    officialControlResults.clear()
    caseM19InlineCallbacksSuspendAndFinally()
    check(officialControlResults == listOf(
        "innerouter", "finally", "early", "pause1", "pause2", "a1b2", "captured", "[97, 98]", "0a1b"
    ))
    println("[m20InlineControlFlowSuspensionAndCapture]")
    officialControlResults.clear()
    caseM20InlineControlFlowSuspensionAndCapture()
    check(officialControlResults == listOf(
        "finally", "42", "43", "44", "pause1", "pause2", "{7=a, 8=b}", "0", "[1, 3]", "[4, 6]", "6", "{1=[a], 2=[bb]}"
    ))
    println("[m9NamedArrayAndHigherOrderArguments]")
    officialControlResults.clear()
    caseM9NamedArrayAndHigherOrderArguments()
    check(officialControlResults == listOf(
        "init", "3", "operation", "10", "16", "6"
    ))
    println("[labeledBreakAndContinueTargetOuterLoops]")
    officialControlResults.clear()
    caseLabeledBreakAndContinueTargetOuterLoops()
    check(officialControlResults == listOf(
        "done", "3"
    ))
    println("[kuu4529ElvisNewlineTakeIfAndAnnotatedCatch]")
    officialControlResults.clear()
    caseKuu4529ElvisNewlineTakeIfAndAnnotatedCatch()
    check(officialControlResults == listOf(
        "x", "empty", "y", "caught"
    ))
    println("[CustomIteratorForLoop]")
    caseResolvedIteratorExecution()
    println("[MultiIndexOperators]")
    caseMultiIndexExecution()
}

class OutputRegressionBox(var value: Int)

private fun caseOutputRegressionMultilinePostfix() {
    val box: Any = OutputRegressionBox(1)
    println("before")
    (box as OutputRegressionBox).value = 3
    val value = when (box.value) {
        3 -> "matched"
        else -> "different"
    }.uppercase()
    println(value)
    println(box.value == 3
        && value == "MATCHED")
    println(box.value)
}

interface OutputRegressionProblem { val message: String }
class OutputRegressionFirst : OutputRegressionProblem { override val message: String = "first" }
class OutputRegressionSecond : OutputRegressionProblem { override val message: String = "second" }

fun outputRegressionDescribe(value: Int?): String = when (val count = value) {
    null -> "missing"
    in -3..0 -> "negative"
    else -> "other"
}

fun outputRegressionMessage(problem: OutputRegressionProblem?): String = when (problem) {
    is OutputRegressionFirst, is OutputRegressionSecond -> problem.message
    else -> "none"
}

private fun caseOutputRegressionWhenSubjectNarrowing() {
    println(outputRegressionDescribe(null))
    println(outputRegressionDescribe(-1))
    println(outputRegressionDescribe(4))
    println(outputRegressionMessage(OutputRegressionFirst()))
    println(outputRegressionMessage(OutputRegressionSecond()))
    println(outputRegressionMessage(null))
}

fun storageCallableZero(): Int = 42
fun storageCallableAdd(value: Int): Int = value + 1
fun storageCallableSubtract(value: Int): Int = value - 1
class StorageCallableCounter(val seed: Int) { fun storageCallableAdd(value: Int): Int = seed + value }
private fun caseMutableCallableStorage() {
    var same = ::storageCallableZero
    same = ::storageCallableZero
    println(same())
    var changing = ::storageCallableAdd
    val original = changing
    changing = ::storageCallableSubtract
    println(changing.invoke(7))
    println(changing(7))
    println(original(7))
    var captured = ::storageCallableAdd
    val change = { captured = ::storageCallableSubtract }
    change()
    println(captured(7))
    var bound = StorageCallableCounter(1)::storageCallableAdd
    bound = StorageCallableCounter(2)::storageCallableAdd
    println(bound(7))
    var typed: (Int) -> Int = ::storageCallableAdd
    typed = ::storageCallableSubtract
    println(typed(7))
    var lambda = { value: Int -> value + 1 }
    lambda = { value: Int -> value - 1 }
    println(lambda(7))
    val branch = if (true) ::storageCallableAdd else ::storageCallableSubtract
    println(branch(7))
}
