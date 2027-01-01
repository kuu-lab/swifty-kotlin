// DIFF_EXPECT_STDERR_EMPTY
import kotlin.coroutines.cancellation.CancellationException
import java.util.ArrayDeque
import java.io.SequenceInputStream
import java.io.IOException
import java.util.LinkedList
import java.util.PriorityQueue
import java.util.Queue
import java.util.concurrent.ConcurrentLinkedQueue
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ConcurrentMap
import java.util.TreeMap
import java.util.TreeSet
import java.util.Properties

// KUU-3869: bundled java.util Queue/Deque-family shims declare `E?` where the
// JVM signature is an unannotated `E`. Kotlin/JVM resolves the result as the
// flexible platform type `E!`, so bare member calls and non-null targets are
// legal while empty results still surface a real null (and a runtime NPE on
// unchecked non-null use). The same `T?` -> `T!` contract covers the sorted
// navigable views, the concurrent-map conditional updates, and Properties.

fun takeInt(value: Int) { println("take:$value") }

private fun case_kuu3869_queue_deque_platform_returns() {
    // KUU-3869 minimal reproducer (Graph.kt pattern)
    val queue = LinkedList<Int>()
    queue.add(3)
    queue.add(7)
    val head = queue.pollFirst()
    println(head + 1)
    println(queue.isEmpty())

    // LinkedList poll/peek family — bare member ops on platform returns
    val list = LinkedList<String>()
    list.add("a")
    list.add("b")
    println(list.peek() + "x")
    println(list.peekFirst() + "y")
    println(list.peekLast() + "z")
    println(list.poll() + "p")
    println(list.pollFirst() + "q")
    println(list.pollLast() + "r")

    // Empty results are still a genuine null: `?.`, `== null`, nullable
    // bindings keep working, unchecked non-null use raises NPE.
    val emptyList = LinkedList<Int>()
    println("empty-poll:${emptyList.pollFirst() == null}:${emptyList.pollLast()}:${emptyList.peek()}")
    val nullable: Int? = emptyList.pollFirst()
    println("nullable-bind:$nullable")
    println("safe-chain:${emptyList.pollFirst()?.plus(1)}")
    try {
        val v: Int = emptyList.pollFirst()
        println("unexpected:$v")
    } catch (e: NullPointerException) {
        println("npe:pollFirst")
    }
    try {
        println(emptyList.pollFirst() + 1)
    } catch (e: NullPointerException) {
        println("npe:unbox")
    }

    // java.util.ArrayDeque
    val deque = ArrayDeque<Int>()
    deque.add(1)
    deque.add(2)
    deque.add(3)
    println("deque:${deque.peek()}:${deque.peekFirst() + 10}:${deque.peekLast() + 20}")
    println("deque-poll:${deque.poll() + 1}:${deque.pollFirst() + 1}:${deque.pollLast() + 1}:${deque.size}")
    val emptyDeque = ArrayDeque<Int>()
    println("deque-empty:${emptyDeque.pollFirst() == null}:${emptyDeque.peekLast()}")

    // PriorityQueue.peek joins poll() from KUU-3373.
    val pq = PriorityQueue<Int>()
    pq.add(9)
    println("pq:${pq.peek() + 1}:${pq.poll() + 1}")
    println("pq-empty:${pq.peek() == null}:${pq.poll() == null}")

    // Queue interface receiver
    val q2: Queue<Int> = ConcurrentLinkedQueue<Int>()
    q2.add(5)
    println("queue-iface:${q2.poll() + 1}:${q2.peek() == null}")
    val clq = ConcurrentLinkedQueue<Int>()
    clq.add(4)
    println("clq:${clq.poll() + 1}:${clq.peek() == null}")

    // NavigableSet members through the concrete TreeSet receiver
    val ts = TreeSet<Int>()
    ts.add(10)
    ts.add(20)
    ts.add(30)
    println("navset:${ts.lower(20) + 1}:${ts.floor(21)}:${ts.ceiling(19) + 1}:${ts.higher(10)}")
    println("navset-miss:${ts.lower(10) == null}:${ts.higher(30) == null}")
    println("navset-poll:${ts.pollFirst() + 1}:${ts.pollLast() + 1}")

    // NavigableMap key and entry lookups; platform `MutableEntry` exposes
    // bare `.key`/`.value` like the JVM contract.
    val tm = TreeMap<Int, String>()
    tm[1] = "one"
    tm[2] = "two"
    println("navmap:${tm.lowerKey(2) + 1}:${tm.floorKey(3)}:${tm.ceilingKey(0)}:${tm.higherKey(1) == null}")
    println("navmap-entry:${tm.firstEntry().key}:${tm.firstEntry().value}:${tm.lastEntry().value}")
    println("navmap-poll:${tm.pollFirstEntry().key}:${tm.pollLastEntry().value}:${tm.size}")
    println("navmap-empty:${tm.firstEntry() == null}:${tm.pollFirstEntry() == null}")

    // ConcurrentMap conditional-update returns through the interface and
    // the concrete ConcurrentHashMap.
    val chm = ConcurrentHashMap<Int, String>()
    chm[1] = "a"
    println("chm:${chm.putIfAbsent(1, "x")}:${chm.putIfAbsent(2, "b") == null}:${chm.replace(1, "a", "z")}")
    println("chm-replace:${chm.replace(1, "y") + "!"}:${chm.replace(9, "q") == null}")
    val cm: ConcurrentMap<Int, String> = chm
    println("cm:${cm.putIfAbsent(1, "w")}:${cm.putIfAbsent(3, "c") == null}:${cm.replace(3, "d") == null}")
    println("chm-compute:${chm.computeIfAbsent(4) { k -> "v$k" }}:${chm.computeIfAbsent(4) { "w" }}")

    // Properties.getProperty is a platform String on the JVM signature.
    val props = Properties()
    props.setProperty("k", "v")
    println("props:${props.getProperty("k") + "!"}:${props.getProperty("absent") == null}")

    takeInt(LinkedList<Int>().apply { add(1) }.pollFirst())
}

private class ConcurrentMapValueLookupKey(val value: Int) {
    var calls = 0
    override fun hashCode(): Int = value
    override fun equals(other: Any?): Boolean {
        calls++
        return other is ConcurrentMapValueLookupKey && value == other.value
    }
}

private fun caseConcurrentMapContainsValueEqualityReceiver() {
    for (needleValue in listOf(2, 3)) {
        for (kind in listOf("concurrentHash", "concurrentSkip")) {
            val first = ConcurrentMapValueLookupKey(1)
            val second = ConcurrentMapValueLookupKey(2)
            val duplicate = ConcurrentMapValueLookupKey(2)
            val needle = ConcurrentMapValueLookupKey(needleValue)
            val seed = linkedMapOf(1 to first, 2 to second, 3 to duplicate)
            fun resetCalls() {
                first.calls = 0
                second.calls = 0
                duplicate.calls = 0
                needle.calls = 0
            }
            // Use each concrete authored member, not a generic Map-only call.
            val found = when (kind) {
                "concurrentHash" -> java.util.concurrent.ConcurrentHashMap(seed).also { resetCalls() }.containsValue(needle)
                else -> java.util.concurrent.ConcurrentSkipListMap(seed).also { resetCalls() }.containsValue(needle)
            }
            println("$kind|$needleValue|$found|${needle.calls},${first.calls},${second.calls},${duplicate.calls}")
        }
    }
    val skip = java.util.concurrent.ConcurrentSkipListMap<Int, ConcurrentMapValueLookupKey?>()
    try {
        skip.containsValue(null)
        println("unexpected")
    } catch (e: NullPointerException) {
        println("null rejected")
    }
}

private class ReadTextFailAfterRead : java.io.Reader() {
    var calls = 0
    var closed = false
    override fun read(cbuf: CharArray, off: Int, len: Int): Int {
        calls++
        if (calls == 1) { cbuf[off] = 'x'; return 1 }
        throw IOException("Reader failure")
    }
    override fun close() { closed = true }
}
private fun caseReaderReadTextChecked() {
    val reader = java.io.StringReader("hello")
    println(reader.readText())
    println(reader.readText() == "")
    reader.close()
    try { reader.readText(); println("closed-accepted") } catch (e: IOException) { println("closed") }
    val wrapped = java.io.BufferedReader(java.io.StringReader("α😀β"))
    println(wrapped.readText())
    wrapped.close()
    try { wrapped.readText(); println("closed-accepted") } catch (e: IOException) { println("closed") }
    val failure = ReadTextFailAfterRead()
    try { failure.readText(); println("failure-accepted") } catch (e: IOException) { println(e.message) }
    println(failure.calls)
    println(failure.closed)
}

private class CatchIdentityScope {
    class Throwable : kotlin.Exception("shadow")
}
private typealias CatchIdentityBuiltin = kotlin.Throwable

private fun caseNominalThrowableCatchIdentity() {
    fun select(own: Boolean): String = try {
        if (own) throw CatchIdentityScope.Throwable()
        throw IllegalStateException("other")
    } catch (error: CatchIdentityScope.Throwable) {
        "shadow"
    } catch (error: CatchIdentityBuiltin) {
        "builtin"
    }
    println(select(true))
    println(select(false))
}

fun caseCaughtExceptionClass(): String = try {
    throw IllegalArgumentException("bad input")
} catch (failure: IllegalArgumentException) {
    failure.javaClass.simpleName
}

// KUU-2915: A normally returning generic Nothing call must throw a catchable exception.
fun <T> something(): T = Any() as T

fun <T> Any.decodeIn(typeFrom: Any?): T = something()

fun <T> Any?.decodeOut(typeFrom: Any?): T =
    this?.decodeIn(typeFrom) ?: throw AssertionError()

private fun caseKuu2915NothingValueExceptionCatch() {
    try {
        "s".decodeOut<Nothing>(null)
    } catch (e: Exception) {
        println(e::class.simpleName)
    }
}

private inline fun <R> withReturningTryAndCleanup(block: () -> R, finish: (Throwable?) -> Unit): R {
    var primary: Throwable? = null
    try { return block() }
    catch (failure: Throwable) { primary = failure; throw failure }
    finally { finish(primary) }
}
private class InlineCleanupFailure(val failure: Throwable) {
    fun close() { throw failure }
}
private fun closeDuringInlineCleanup(marker: InlineCleanupFailure, primary: Throwable?) {
    if (primary != null) {
        try { marker.close() }
        catch (_: Throwable) {}
        return
    }
    marker.close()
}
private fun caseThrowFromInlineReturnCleanup() {
    val failure = Throwable("close")
    val marker = InlineCleanupFailure(failure)
    try { withReturningTryAndCleanup({ "body" }) { closeDuringInlineCleanup(marker, it) } }
    catch (caught: Throwable) { println(if (caught === failure) "caught" else "bad") }
}

fun caseKuu696CancellationConstructors() {
    val noArg = CancellationException()
    val message = CancellationException("message")
    val cause = CancellationException(IllegalArgumentException("cause"))
    val messageAndCause = CancellationException("both", IllegalArgumentException("root"))

    println(CancellationException(null as Throwable?).message)
    println(CancellationException(null, null).cause)
    println(noArg.message ?: "null")
    println(message.message ?: "null")
    println(cause.message ?: "null")
    println(cause.cause?.message ?: "null")
    println(messageAndCause.message ?: "null")
    println(messageAndCause.cause?.message ?: "null")
    println(messageAndCause is IllegalStateException)
    println(messageAndCause is Exception)
    println(messageAndCause is Throwable)
}

private class CancellationCatchScope {
    class CancellationException : kotlin.Exception("shadow")
}
private typealias BuiltinCancellationCatch = kotlin.coroutines.cancellation.CancellationException

private fun caseNominalCancellationCatchIdentity() {
    fun select(own: Boolean): String = try {
        if (own) throw CancellationCatchScope.CancellationException()
        throw BuiltinCancellationCatch("cancel")
    } catch (error: CancellationCatchScope.CancellationException) {
        "shadow"
    } catch (error: BuiltinCancellationCatch) {
        "builtin"
    } catch (error: kotlin.Throwable) {
        "other"
    }
    println(select(true))
    println(select(false))
}

private fun caseMigratedPlatformCallResultsCarryJvmCheckNotNullMessage() {
    val dq = ArrayDeque<Int>()
    try {
        println(dq.poll())
    } catch (e: NullPointerException) {
        println("poll:${e.message}")
    }
    try {
        println(dq.peek())
    } catch (e: NullPointerException) {
        println("peek:${e.message}")
    }
    try {
        val v: Int = dq.pollFirst()
        println(v)
    } catch (e: NullPointerException) {
        println("pollFirst:${e.message}")
    }
}

private fun caseMigratedPlatformLocalAndBangKeepPlainNpe() {
    val dq = ArrayDeque<Int>()
    val parked = dq.pollFirst()
    try {
        val v: Int = parked
        println(v)
    } catch (e: NullPointerException) {
        println("parked:${e.message}")
    }
    val bare: Int? = null
    try {
        println(bare!!)
    } catch (e: NullPointerException) {
        println("bang:${e.message}")
    }
}

private fun caseMigratedPollAndPeekLeaveDequeThrowingNoSuchElement() {
    val dq = ArrayDeque<Int>()
    dq.poll()
    try {
        println(dq.element())
    } catch (e: Throwable) {
        println("element:${e::class.simpleName}")
    }
    dq.peek()
    try {
        println(dq.removeFirst())
    } catch (e: Throwable) {
        println("removeFirst:${e::class.simpleName}")
    }
    try {
        println(dq.remove())
    } catch (e: Throwable) {
        println("remove:${e::class.simpleName}")
    }
    try {
        println(dq.pop())
    } catch (e: Throwable) {
        println("pop:${e::class.simpleName}")
    }
    val strings = ArrayDeque<String>()
    println("str-poll:${strings.poll()}")
    try {
        println(strings.element())
    } catch (e: Throwable) {
        println("str-element:${e::class.simpleName}")
    }
}

private fun caseMigratedStreamIOFailureIsCaughtAsExceptionAndIOException() {
    try {
        val stream = SequenceInputStream("a".byteInputStream(), "b".byteInputStream())
        stream.mark(1)
        stream.reset()
        println("not caught")
    } catch (e: Exception) {
        println("caught Exception")
    } catch (e: Throwable) {
        println("wrong Throwable")
    }

    try {
        val stream = SequenceInputStream("a".byteInputStream(), "b".byteInputStream())
        stream.mark(1)
        stream.reset()
        println("not caught")
    } catch (e: IOException) {
        println("caught IOException")
    } catch (e: Exception) {
        println("caught Exception instead")
    } catch (e: Throwable) {
        println("wrong Throwable")
    }
}

class UnitHolder(val values: LinkedList<Unit>) {
    val stored: Unit = values.peekLast()
    val explicit: Unit get() = values.peekLast()
    val block: Unit get() { return values.peekLast() }
}

private fun caseMigratedPropertyReadsPreserveNullFromJavaPlatformUnit() {
    val holder = UnitHolder(LinkedList<Unit>())
    println(holder?.stored)
    println(holder?.explicit)
    println(holder?.block)
}

private fun caseCatchSiblingDiscriminationBasic() {
    try {
        try {
            throw IllegalStateException("unrelated boom")
        } catch (e: NumberFormatException) {
            println("WRONGLY caught IllegalStateException as NumberFormatException")
        }
    } catch (e: IllegalStateException) {
        println("correctly propagated to outer IllegalStateException catch: ${e.message}")
    }
}

private fun caseCatchSiblingDiscriminationMultiClause() {
    try {
        throw NoSuchElementException("empty")
    } catch (e: UnsupportedOperationException) {
        println("wrong: caught as UnsupportedOperationException")
    } catch (e: NoSuchElementException) {
        println("correct: caught as NoSuchElementException: ${e.message}")
    } catch (e: Throwable) {
        println("wrong: fell through to Throwable catch-all")
    }

    try {
        throw IndexOutOfBoundsException("index 5")
    } catch (e: IllegalArgumentException) {
        println("wrong: caught as IllegalArgumentException")
    } catch (e: IndexOutOfBoundsException) {
        println("correct: caught as IndexOutOfBoundsException: ${e.message}")
    }
}

private fun caseMigratedCodegenCatchesConcurrentModificationException() {
    try {
        throw ConcurrentModificationException("modified")
    } catch (e: ConcurrentModificationException) {
        println("concurrent")
    }

    try {
        throw ConcurrentModificationException()
    } catch (e: RuntimeException) {
        println("runtime")
    }
}

private fun caseIsOperatorSiblingDiscrimination() {
    val e: Throwable = IllegalStateException("x")
    println(e is NumberFormatException)
    println(e is IllegalStateException)
    println(e is RuntimeException)
    println(e is Exception)
    println(e is Throwable)
}

open class ClassCastSiblingDiscriminationAnimal
class ClassCastSiblingDiscriminationDog : ClassCastSiblingDiscriminationAnimal()
class ClassCastSiblingDiscriminationCat : ClassCastSiblingDiscriminationAnimal()

object ObjectAccessors {
    var value: Int = 0
        get() {
            require(false) { "object getter" }
            return field
        }
        set(value) {
            require(false) { "object setter" }
            field = value
        }
}
class ClassAccessors {
    var value: Int = 0
        get() {
            require(false) { "class getter" }
            return field
        }
        set(value) {
            require(false) { "class setter" }
            field = value
        }
}
private fun casePropertyAccessorExceptions() {
    println("[property_accessor_exceptions]")
    try { ObjectAccessors.value = 1 }
    catch (error: IllegalArgumentException) { println(error.message) }
    try { ObjectAccessors.value }
    catch (error: IllegalArgumentException) { println(error.message) }

    val instance = ClassAccessors()
    try { instance.value = 1 }
    catch (error: IllegalArgumentException) { println(error.message) }
    try { instance.value }
    catch (error: IllegalArgumentException) { println(error.message) }
}

private fun caseClassCastSiblingDiscrimination() {
    val animal: ClassCastSiblingDiscriminationAnimal = ClassCastSiblingDiscriminationDog()
    try {
        val cat = animal as ClassCastSiblingDiscriminationCat
        println("wrong: cast succeeded: ${cat}")
    } catch (e: NumberFormatException) {
        println("wrong: ClassCastException wrongly caught as NumberFormatException")
    } catch (e: ClassCastException) {
        println("correct: caught as ClassCastException")
    }
}

inline fun <reified T> reifiedInlineCastCaughtRuntimeReifiedCast(value: Any?): T {
    return value as T
}

private inline fun <reified T> exceptionCaseReifiedCastOrNull(value: Any?): T? {
    return try {
        value as T
    } catch (e: ClassCastException) {
        val message = e.message ?: ""
        val describesFailedCast = message.contains("cannot be cast") &&
            message.contains("Int") && message.contains("String")
        println("logged: $describesFailedCast")
        null
    }
}

private fun caseInlineReifiedCastTypedCatch() {
    println(exceptionCaseReifiedCastOrNull<String>(42))
    println(exceptionCaseReifiedCastOrNull<String>("ok"))
}

private fun caseCapturedRequirementMessage() {
    val suffix = "value"
    try {
        require(false) { suffix }
    } catch (e: Throwable) {
        println(e)
    }
}

private fun caseReifiedInlineCastCaughtRuntime() {
    try {
        reifiedInlineCastCaughtRuntimeReifiedCast<String>(42)
    } catch (e: ClassCastException) {
        println("caught")
    }
}

private fun caseMigratedCatchNoWhenBranchMatchedException() {
    try {
        throw NoWhenBranchMatchedException("missing")
    } catch (e: NoWhenBranchMatchedException) {
        println("no-when")
    }

    try {
        throw NoWhenBranchMatchedException()
    } catch (e: RuntimeException) {
        println("runtime")
    }
}

inline fun <reified T> reifiedInlineCastSuccessRuntimeReifiedCast(value: Any?): T {
    return value as T
}

private fun caseReifiedInlineCastSuccessRuntime() {
    try {
        println(reifiedInlineCastSuccessRuntimeReifiedCast<String>("hello"))
    } catch (e: Exception) {
        println("unexpected: ${e.message}")
    }
}

inline fun <T> inlineLambdaCastCaughtRuntimeRunIt(block: () -> T): T {
    return block()
}

private fun caseInlineLambdaCastCaughtRuntime() {
    try {
        inlineLambdaCastCaughtRuntimeRunIt<String> {
            val x: Any? = 42
            x as String
        }
    } catch (e: ClassCastException) {
        println("caught")
    }
}

inline fun inlineFunctionTryCatchExpandedLambdaTryOrInt(default: Int, block: () -> Int): Int =
    try { block() } catch (e: Exception) { default }

@Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
private fun caseKuu4545ErasedCreateFailureToString() {
    println("[kuu4545_erased_create_failure_to_string]")
    val marker: Any = kotlin.createFailure(RuntimeException("boom"))
    println(marker.toString().length > 0)
}

private inline fun invokeThrowableCallback(callback: (String) -> Unit) {
    callback("value")
}

class Return(val value:Int):RuntimeException(null,null,false,false)
class KotloxReturn(val value: Any?) : RuntimeException(null, null, false, false)
class DisabledSuppression(message: String?, cause: Throwable?) :
    RuntimeException(message, cause, false, true)
class DisabledStackTrace(message: String?, cause: Throwable?) :
    RuntimeException(message, cause, true, false)
class EnabledOptions(message: String?, cause: Throwable?) :
    RuntimeException(message, cause, true, true)
class CauseOnly(cause: Throwable?) : RuntimeException(cause)
class TwoArgument(message: String?, cause: Throwable?) : RuntimeException(message, cause)

private fun caseRuntimeExceptionConstructorOptions() {
    try {
        throw Return(3)
    } catch (e: Return) {
        println(e.value)
        println(e.message)
    }

    try {
        throw KotloxReturn(3)
    } catch (e: KotloxReturn) {
        println(e.value)
        println(e.message)
    }

    val cause = IllegalArgumentException("root cause")
    val disabledSuppression = DisabledSuppression("disabled", cause)
    disabledSuppression.addSuppressed(IllegalStateException("ignored"))
    println(disabledSuppression.message)
    println(disabledSuppression.cause === cause)
    println(disabledSuppression.getSuppressed().size)
    println(disabledSuppression.getStackTrace().size > 0)

    val disabledStackTrace = DisabledStackTrace("no stack", cause)
    disabledStackTrace.addSuppressed(IllegalStateException("kept"))
    println(disabledStackTrace.message)
    println(disabledStackTrace.cause === cause)
    println(disabledStackTrace.getSuppressed().size)
    println(disabledStackTrace.getStackTrace().size)

    val enabledOptions = EnabledOptions("enabled", cause)
    enabledOptions.addSuppressed(IllegalStateException("kept"))
    println(enabledOptions.message)
    println(enabledOptions.getSuppressed().size)
    println(enabledOptions.getStackTrace().size > 0)

    val causeOnly = CauseOnly(cause)
    println(causeOnly.message == cause.toString())
    println(causeOnly.cause === cause)

    val twoArgument = TwoArgument("two argument", cause)
    println(twoArgument.message)
    println(twoArgument.cause === cause)
}

// KUU-1040: constructor properties may override Throwable.message and cause
// through IllegalArgumentException, including a non-null String message.
class ParseException(
    override val message: String,
    override val cause: Throwable? = null
) : IllegalArgumentException(message, cause)

private fun caseKuu1040ThrowableConstructorPropertyOverrides() {
    val root = IllegalStateException("root")
    val parsed = ParseException("invalid input", root)
    println(parsed.message)
    println(parsed.cause === root)

    val exception: Exception = parsed
    println(exception.message)
    println(exception.cause?.message)

    val throwable: Throwable = parsed
    println(throwable.message)
    println(throwable.cause === root)

    val withoutCause = ParseException("missing field")
    println(withoutCause.message)
    println(withoutCause.cause == null)

    try {
        throw parsed
    } catch (e: IllegalArgumentException) {
        println(e.message)
        println(e.cause?.message)
    }
}

private fun caseThrowableMessageAndCauseVirtualDispatch() {
    println("[throwable_message_and_cause_virtual_dispatch]")
    try {
        throw IllegalStateException("outer", IllegalStateException("inner"))
    } catch (error: IllegalStateException) {
        println(error.message)
        println(error.cause?.message)
    }

    try {
        invokeThrowableCallback { throw IllegalStateException("from callback") }
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

private fun caseInlineFunctionTryCatchExpandedLambda() {
    println(inlineFunctionTryCatchExpandedLambdaTryOrInt(-4) { "x".toInt() })
    println(inlineFunctionTryCatchExpandedLambdaTryOrInt(-4) { "12".toInt() })
}

inline fun <T> inlineFunctionInternalCatchLambdaExceptionRunIt(block: () -> T): T {
    return try {
        block()
    } catch (e: Exception) {
        println("caught: ${e.message}")
        throw e
    }
}

private fun caseInlineFunctionInternalCatchLambdaException() {
    try {
        inlineFunctionInternalCatchLambdaExceptionRunIt {
            "x".toInt()
        }
    } catch (e: Exception) {
        println("outer: ${e.message}")
    }
}

fun kuu995RequireString(value: String?): String = value!!
fun kuu995RequireInt(value: Int?): Int = value!!

private fun caseKuu995NonNullAssertionCatch() {
    try {
        val x: String? = null
        x!!
        println("unreachable String")
    } catch (e: NullPointerException) {
        println("NPE caught")
    }

    try {
        val x: Int? = null
        println(x!!)
        println("unreachable Int")
    } catch (e: Exception) {
        println("E caught: " + (e is NullPointerException))
    } catch (t: Throwable) {
        println("wrong fallback")
    }

    try {
        val x: Int? = null
        println(x!!)
    } catch (t: Throwable) {
        println("T caught: " + (t is NullPointerException))
    }

    try {
        val x: Int? = null
        x!!
        println("unreachable standalone Int")
    } catch (e: IllegalArgumentException) {
        println("wrong sibling")
    } catch (e: NullPointerException) {
        println("Int NPE caught")
    } catch (e: Exception) {
        println("wrong superclass")
    }

    try {
        println(kuu995RequireString(null))
    } catch (e: NullPointerException) {
        println("String function caught")
    }

    try {
        println(kuu995RequireInt(null))
    } catch (e: NullPointerException) {
        println("Int function caught")
    }

    try {
        try {
            val x: Int? = null
            x!!
            println("unreachable nested")
        } catch (e: IllegalArgumentException) {
            println("wrong nested sibling")
        } finally {
            println("inner finally")
        }
    } catch (e: NullPointerException) {
        println("outer NPE caught")
    } finally {
        println("outer finally")
    }

    val text: String? = "ok"
    val number: Int? = 42
    println(text!!)
    println(number!!)
    println("end")
}

fun caseCatchAndFinallyOrder(): String {
    val events = mutableListOf<String>()
    val result = try {
        events += "try"
        throw IllegalStateException("stop")
    } catch (failure: IllegalStateException) {
        events += failure.javaClass.simpleName
        "caught"
    } finally {
        events += "finally"
    }
    return "$result|${events.joinToString(",")}"
}

private fun caseNestedTryFinallyInnerBeforeOuterCatch() {
    try {
        try {
            val any: Any = 42
            val s = any as String
            println(s)
        } finally {
            println("inner finally")
        }
    } catch (e: ClassCastException) {
        println("outer caught")
    }
    println("done")
}

private class ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom : Exception("boom")

private fun caseThrowingCallInCatchBodyRunsFinallyBeforeOuterCatch() {
    try {
        try {
            throw ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom()
        } catch (e: ThrowingCallInCatchBodyRunsFinallyBeforeOuterCatchBoom) {
            val any: Any = 7
            val s = any as String
            println(s)
        } finally {
            println("inner finally")
        }
    } catch (e: ClassCastException) {
        println("outer caught")
    }
    println("done")
}

private fun <R> useThroughCallback(resource: java.io.Closeable, block: (java.io.Closeable) -> R): R =
    resource.use(block)

private fun caseCloseableCallbackSuppression() {
    val primary = Throwable("callback")
    val close = Throwable("close")
    val resource = object : java.io.Closeable {
        override fun close() { throw close }
    }
    try {
        useThroughCallback(resource) { throw primary }
    } catch (caught: Throwable) {
        val suppressed = caught.suppressed
        println(if (caught === primary) "primary" else "wrong failure")
        println(if (suppressed.size == 1 && suppressed[0] === close) "close suppressed" else "missing suppression")
    }
}

private fun caseAutoCloseableFactory() {
    var closed = 0
    val resource: AutoCloseable = AutoCloseable {
        closed = closed + 1
        println("closed:" + closed)
    }
    resource.close()
    println("after-close:" + closed)
    AutoCloseable {
        println("use-close")
    }.use {
        println("use-body")
    }
}

private fun caseNullableAutoCloseableUse() {
    var closed = 0
    val missing: AutoCloseable? = null
    val missingResult = missing.use { resource ->
        if (resource == null) "missing" else "bad"
    }
    println(missingResult)
    println(missing?.use { "unexpected safe block" } ?: "safe skipped")
    println("closed:" + closed)

    val present: AutoCloseable? = AutoCloseable {
        closed = closed + 1
        println("closed:" + closed)
    }
    val presentResult = present.use { resource ->
        if (resource == null) "bad" else "present"
    }
    println(presentResult)
    println("after:" + closed)
}

private fun caseBufferedReaderAutoCloseableUse(): String? {
    return "buffered\n".byteInputStream().bufferedReader().use { it.readLine() }
}

private class ThrowingResource(private val throwOnClose: Boolean) : AutoCloseable {
    override fun close() {
        if (throwOnClose) throw IllegalStateException("close")
    }
}

private fun caseAutoCloseableCloseFinallyExceptions() {
    try {
        ThrowingResource(false).use {
            throw IllegalStateException("primary-only")
        }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
    }

    try {
        ThrowingResource(true).use {
            throw IllegalStateException("primary")
        }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
        println(e.suppressedExceptions[0].message)
    }

    try {
        ThrowingResource(true).use { "body" }
    } catch (e: Throwable) {
        println(e.message)
        println(e.suppressedExceptions.size)
    }
}

private class LocalUseResource : AutoCloseable {
    var closed = false
    override fun close() { closed = true }
}

private fun LocalUseResource.use(action: (LocalUseResource) -> String): String =
    "local:" + action(this)

private fun caseLocalUseExtension() {
    val resource = LocalUseResource()
    println(resource.use(action = { if (it.closed) "closed" else "open" }))
    println(if (resource.closed) "automatically closed" else "left open")
}

private class NamedThrowable(message: String?) : Throwable(message)
private class NoArgThrowable : Throwable()
private class MessageCauseThrowable(message: String?, cause: Throwable?) : Throwable(message, cause)
private class OverridingThrowable : Throwable("base") {
    override fun toString(): String = "override"
}

class CodedException(val code: Int) : Exception() {
    override val message: String get() = "code=$code"
}

private class ErasedThrowingString(val failure: IllegalStateException) {
    var calls = 0
    override fun toString(): String {
        calls++
        throw failure
    }
}

private fun erasedObjectString(value: Any): String = value.toString()
private fun <T : Any> genericObjectString(value: T): String = value.toString()
private fun nullableObjectString(value: Any?): String? = value?.toString()
private fun <T> genericNullableObjectString(value: T): String? = value?.toString()

private fun caseErasedStringificationThrows() {
    val failure = IllegalStateException("original toString")
    val obj = ErasedThrowingString(failure)
    try {
        println(erasedObjectString(obj))
    } catch (caught: IllegalStateException) {
        println("erased:${caught === failure}:${obj.calls}")
    }
    try {
        println(genericObjectString(obj))
    } catch (caught: IllegalStateException) {
        println("generic:${caught === failure}:${obj.calls}")
    }
    try {
        println(nullableObjectString(obj))
    } catch (caught: IllegalStateException) {
        println("safe:${caught === failure}:${obj.calls}")
    }
    try {
        println(genericNullableObjectString(obj))
    } catch (caught: IllegalStateException) {
        println("generic-safe:${caught === failure}:${obj.calls}")
    }
    println(nullableObjectString(null))
    println(genericNullableObjectString(null))
    println(erasedObjectString(42))
    println(genericObjectString("ok"))
    val runtimeThrowable: Any = IllegalStateException("message")
    println(erasedObjectString(runtimeThrowable))
    println(genericObjectString(runtimeThrowable))
}

private fun caseArtifactThrowableSubclassToString() {
    val cause = Throwable("cause")
    val messageCause = MessageCauseThrowable("message", cause)
    val noArgAny: Any = NoArgThrowable()
    val messageCauseAny: Any = messageCause
    val overridden: Throwable = OverridingThrowable()
    val overriddenAny: Any = OverridingThrowable()

    println(NamedThrowable("subclass").toString())
    val codedAsAny: Any = CodedException(4)
    println(codedAsAny.toString())
    val codedAsThrowable: Throwable = CodedException(5)
    println(codedAsThrowable.toString())
    println(noArgAny.toString())
    println(noArgAny is Throwable)
    println(messageCause.toString())
    println(messageCauseAny.toString())
    println(messageCauseAny is Throwable)
    println(messageCause.cause === cause)
    println(overridden.toString())
    println(overriddenAny.toString())
    println(codedAsThrowable.message?.length)
    println(overriddenAny.toString().length)
    val sink: Appendable = StringBuilder()
    sink.append(overriddenAny.toString())
    println(sink.toString())
}

inline fun fixtureCapturedInvokeBlock(block: () -> Int): Int = block()
inline fun fixtureCapturedNested(block: () -> Int): Int = fixtureCapturedInvokeBlock(block)

fun fixtureCapturedCapturedResult(): Int {
    val captured = 5
    try {
        return fixtureCapturedNested { captured + 2 }
    } finally {
        println("finally")
    }
}

fun fixtureCapturedCaughtResult(): Int {
    try {
        return fixtureCapturedNested { throw IllegalStateException("boom") }
    } catch (e: IllegalStateException) {
        println("caught")
        return -1
    } finally {
        println("finally")
    }
}

private fun caseFixtureInlineCapturedTryFinally() {
    println(fixtureCapturedCapturedResult())
    println(fixtureCapturedCaughtResult())
}

// KUU-564: A Nothing-valued runCatching result must infer the fallback type.
private fun caseResultNothingFallback() {
    println(runCatching { error("boom") }.getOrElse { -2 })
    println(runCatching { error("boom") }.onFailure { println("onf " + it.message) }.getOrElse { -4 })
}

private class ComparableFinallyValue(val marker: Int) : Comparable<ComparableFinallyValue> {
    override fun compareTo(other: ComparableFinallyValue): Int = marker.compareTo(other.marker)
}

private fun <T : Comparable<T>> castBeforeFinally(initial: T, replacement: T, mutate: Boolean): Comparable<T> {
    var value = initial
    try {
        return value as Comparable<T>
    } finally {
        if (mutate) value = replacement
    }
}

private fun caseComparableCastReturnFinally() {
    val initial = ComparableFinallyValue(10)
    val replacement = ComparableFinallyValue(20)
    println(castBeforeFinally(initial, replacement, true) === initial)
    println(castBeforeFinally(initial, replacement, true) === replacement)
    println(castBeforeFinally(initial, replacement, false) === initial)
}

fun main() {
    caseComparableCastReturnFinally()
    println("[result_nothing_get_or_else]")
    caseResultNothingFallback()
    caseCapturedCallbackExceptions()
    println("[inline_captured_try_finally]")
    caseFixtureInlineCapturedTryFinally()
    println("[throw_from_inline_return_cleanup]")
    caseThrowFromInlineReturnCleanup()
    println("[kuu696_cancellation_constructors]")
    caseKuu696CancellationConstructors()
    println("[nominal_cancellation_catch_identity]")
    caseNominalCancellationCatchIdentity()
    println("[artifact_throwable_subclass_to_string]")
    caseArtifactThrowableSubclassToString()
    println("[erased_stringification_throws]")
    caseErasedStringificationThrows()
    println("[catch_sibling_discrimination_basic]")
    caseCatchSiblingDiscriminationBasic()
    println("[migrated_platform_call_results_carry_jvm_check_not_null_message]")
    caseMigratedPlatformCallResultsCarryJvmCheckNotNullMessage()
    println("[migrated_platform_local_and_bang_keep_plain_npe]")
    caseMigratedPlatformLocalAndBangKeepPlainNpe()
    println("[migrated_poll_and_peek_leave_deque_throwing_no_such_element]")
    caseMigratedPollAndPeekLeaveDequeThrowingNoSuchElement()
    println("[kuu3869_queue_deque_platform_returns]")
    case_kuu3869_queue_deque_platform_returns()
    println("[concurrent_map_contains_value_equality_receiver]")
    caseConcurrentMapContainsValueEqualityReceiver()
    println("[migrated_stream_i_o_failure_is_caught_as_exception_and_i_o_exception]")
    caseMigratedStreamIOFailureIsCaughtAsExceptionAndIOException()
    println("[migrated_property_reads_preserve_null_from_java_platform_unit]")
    caseMigratedPropertyReadsPreserveNullFromJavaPlatformUnit()
    println("[catch_sibling_discrimination_multi_clause]")
    caseCatchSiblingDiscriminationMultiClause()
    println("[is_operator_sibling_discrimination]")
    caseIsOperatorSiblingDiscrimination()
    println("[migrated_codegen_catches_concurrent_modification_exception]")
    caseMigratedCodegenCatchesConcurrentModificationException()
    println("[class_cast_sibling_discrimination]")
    caseClassCastSiblingDiscrimination()
    casePropertyAccessorExceptions()
    println("[reified_inline_cast_caught_runtime]")
    caseReifiedInlineCastCaughtRuntime()
    println("[migrated_catch_no_when_branch_matched_exception]")
    caseMigratedCatchNoWhenBranchMatchedException()
    println("[reified_inline_cast_success_runtime]")
    caseReifiedInlineCastSuccessRuntime()
    println("[inline_lambda_cast_caught_runtime]")
    caseInlineLambdaCastCaughtRuntime()
    println("[inline_function_try_catch_expanded_lambda]")
    caseInlineFunctionTryCatchExpandedLambda()
    println("[inline_reified_cast_typed_catch]")
    caseInlineReifiedCastTypedCatch()
    println("[captured_requirement_message]")
    caseCapturedRequirementMessage()
    caseKuu4545ErasedCreateFailureToString()
    println("[throwable_constructor_property_override]")
    caseKuu1040ThrowableConstructorPropertyOverrides()
    caseThrowableMessageAndCauseVirtualDispatch()
    println("[runtime_exception_constructor_options]")
    caseRuntimeExceptionConstructorOptions()
    println("[inline_function_internal_catch_lambda_exception]")
    caseInlineFunctionInternalCatchLambdaException()
    println("[kuu995_non_null_assertion_catch]")
    caseKuu995NonNullAssertionCatch()
    println("[caught_exception_class] ${caseCaughtExceptionClass()}")
    println("[nominal_throwable_catch_identity]")
    caseNominalThrowableCatchIdentity()
    println("[kuu2915_nothing_value_exception_catch]")
    caseKuu2915NothingValueExceptionCatch()
    println("[inline_function_try_catch_with_sequential_catch_body_calls_runs_all_statements]")
    caseInlineFunctionTryCatchWithSequentialCatchBodyCallsRunsAllStatements()
    println("[catch_finally_order] ${caseCatchAndFinallyOrder()}")
    println("[nested_try_finally_inner_before_outer_catch]")
    caseNestedTryFinallyInnerBeforeOuterCatch()
    println("[throwing_call_in_catch_body_runs_finally_before_outer_catch]")
    caseThrowingCallInCatchBodyRunsFinallyBeforeOuterCatch()
    println("[closeable_callback_suppression]")
    caseCloseableCallbackSuppression()
    println("[auto_closeable_factory]")
    caseAutoCloseableFactory()
    println("[nullable_auto_closeable_use]")
    caseNullableAutoCloseableUse()
    println("[buffered_reader_auto_closeable_use] ${caseBufferedReaderAutoCloseableUse()}")
    println("[reader_read_text_checked]")
    caseReaderReadTextChecked()
    println("[auto_closeable_close_finally_exceptions]")
    caseAutoCloseableCloseFinallyExceptions()
    println("[local_use_extension]")
    caseLocalUseExtension()
}

private inline fun <reified T> castOrNullLogged(value: Any?): T? {
    return try {
        value as T
    } catch (e: Exception) {
        println("a")
        println("b")
        null
    }
}

private fun caseInlineFunctionTryCatchWithSequentialCatchBodyCallsRunsAllStatements() {
    println(castOrNullLogged<String>(42))
}

private class CapturedExceptionCaseBuilder {
    private val names: MutableSet<String> = HashSet()
    var count: Int = 0
    fun element(name: String, suffix: String = "") {
        require(names.add(name + suffix)) { "duplicate:$name$suffix" }
        count += 1
    }
    fun fail(message: String = "method") { throw IllegalArgumentException(message) }
}
private fun capturedExceptionCaseBuild(vararg values: Int, action: CapturedExceptionCaseBuilder.() -> Unit = {}): Int {
    val builder = CapturedExceptionCaseBuilder()
    builder.action()
    return builder.count
}
private fun capturedExceptionCaseInvokePlain(action: () -> Int): Int = action()
private fun capturedExceptionCaseInvokeUnary(value: Int, action: (Int) -> Int): Int = action(value)
private fun capturedExceptionCaseInvokeReceiver(action: CapturedExceptionCaseBuilder.() -> Int): Int = CapturedExceptionCaseBuilder().action()
private fun caseCapturedCallbackExceptions() {
    val captured = "x"
    var finalized = false
    try { capturedExceptionCaseBuild(1) { element(captured); element(captured) }; error("accepted duplicate") }
    catch (e: IllegalArgumentException) { println("captured:source:default:require"); println(e.message) }
    finally { finalized = true }
    println(finalized)
    try { capturedExceptionCaseBuild { element(captured); element(captured) }; error("accepted empty vararg duplicate") }
    catch (e: IllegalArgumentException) { println("captured:empty-vararg"); println(e.message) }
    try { capturedExceptionCaseBuild(1) { fail(captured) }; error("accepted throwing method") }
    catch (e: IllegalArgumentException) { println("captured:explicit-method"); println(e.message) }
    try { capturedExceptionCaseBuild(1) { element("plain"); element("plain") }; error("accepted noncaptured duplicate") }
    catch (e: IllegalArgumentException) { println("noncaptured:source:require"); println(e.message) }
    try { capturedExceptionCaseInvokePlain { error(captured) }; error("accepted throwing plain lambda") }
    catch (e: IllegalStateException) { println("captured:plain"); println(e.message) }
    try { capturedExceptionCaseInvokeUnary(1) { CapturedExceptionCaseBuilder().fail(captured); it }; error("accepted throwing unary lambda") }
    catch (e: IllegalArgumentException) { println("captured:unary:source"); println(e.message) }
    try { listOf(1).map { CapturedExceptionCaseBuilder().fail(captured); it }; error("accepted throwing collection lambda") }
    catch (e: IllegalArgumentException) { println("captured:collection:source"); println(e.message) }
    println(capturedExceptionCaseBuild(1, 2, 3) { element(captured); element("second") })
    val seed = 7
    println(capturedExceptionCaseInvokePlain { seed + 2 })
    println(capturedExceptionCaseInvokeUnary(3) { it + seed })
    println(capturedExceptionCaseInvokeReceiver { seed + 2 })
    println(listOf(1, 2).map { it + seed }.joinToString())
    println("normal:captured:side-effects:collections")
}
