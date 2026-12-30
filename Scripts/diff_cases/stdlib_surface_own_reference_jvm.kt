// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the self-hosted JVM stdlib surface with a separate stock-runtime oracle.
// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference

import java.nio.charset.Charset
import kotlin.text.Charsets
import kotlin.sequences.requireNoNulls as requireChecked
import kotlin.sequences.indexOf as findFirst
import kotlin.sequences.lastIndexOf as findLast
import kotlin.sequences.elementAtOrElse as indexed
import kotlin.coroutines.*
import kotlin.reflect.KParameter
import kotlin.reflect.KFunction
import kotlin.reflect.KProperty1
import kotlin.reflect.full.memberFunctions
import kotlin.reflect.full.memberProperties
import kotlin.reflect.*
import kotlin.math.*

private val observedStdlibOutput = mutableListOf<String>()

private fun observeStdlibOutput(value: Any?) {
    val text = value.toString()
    observedStdlibOutput.add(text)
    println(text)
}

private fun checkStdlibOutput(vararg expected: String) {
    check(observedStdlibOutput == expected.toList())
}

private fun caseOwnMathSurface() {
    println(max(3, 7) + min(3, 7) + abs(-5))
    println(sqrt(16.0))
    println(2.0.pow(10.0))
    println(floor(2.7) + ceil(2.1))
    println(round(2.5))
    println(truncate(2.9))
    println(sign(-3.5))
    println(hypot(3.0, 4.0))
    println(ln(E))
    println(log10(1000.0))
    println(PI)
    println((-4.5).absoluteValue)
    println((-3.5).sign)
    println((-9L).sign)
    println(2.5.roundToInt())
    println((-2.5).roundToLong())
    println(2.0.withSign(-1))
    println(2.0f.pow(3))
    println(sqrt(9.0f))
    println(atan2(1.0, 0.0) > 1.57)
    println(log2(8.0) == 3.0)
    println(expm1(0.0) == 0.0)
    println(ln1p(0.0) == 0.0)
    println(ln1p(0.5f))
    println(ln1p(-0.0f).toRawBits())
    println(sqrt(4.0f))
    println(sqrt(-0.0f).toRawBits())
    println(hypot(3.0f, 4.0f))
    println(hypot(3.0, 4.0))
    println(kotlin.time.Duration.parse("2s").inWholeMilliseconds)
    println(acosh(1.0) == 0.0)
    println(asinh(0.0) == 0.0)
    println(atanh(1.0).isInfinite())
    println(1.0.nextUp() > 1.0)
    println(1.0.nextDown() < 1.0)
    println(1.0.nextTowards(2.0) > 1.0)
    println(7.0.IEEErem(2.5) == -0.5)
    println(1.0.ulp > 0.0)
    println(min(1u, 2u) == 1u)
    println(max(1uL, 2uL) == 2uL)
}

private fun caseOwnStringCharsetCallable() {
    val encode: (String, Charset) -> ByteArray = String::toByteArray
    println(encode("é", Charsets.UTF_8).contentToString())
    println(encode("é", Charsets.ISO_8859_1).contentToString())
    println(encode("é", Charsets.UTF_16BE).contentToString())
    println(encode("az", Charsets.US_ASCII).contentToString())
    println("iı".uppercase())
    println("İΣ".lowercase())
}

private fun caseOwnCharProgressionStep() {
    try {
        val chars: CharRange = 'a'..'e'
        val open: OpenEndRange<Char> = chars
        println(open.start)
        println(('a'..'e' step 2).iterator().nextChar())
        println(('a'..'e' step 2).toList())
        println((CharProgression.fromClosedRange('f', 'a', -1) step 2).toList())
    } catch (e: Throwable) {
        println("ERR:" + (e.message ?: "<null>"))
    }
}

private fun caseOwnMaterializedLongRange() {
    val range = Long.MAX_VALUE - 1L..Long.MAX_VALUE
    for (value in range) println(value)
    val empty = Long.MAX_VALUE..0L
    for (value in empty) error("empty range yielded " + value)
}

private fun caseOwnPrimitiveRangeBounds() {
    println((-1).coerceAtLeast(1))
    println(3L.coerceAtMost(1L))
    println(4.toByte().coerceAtMost(2.toByte()))
    println((-4).toShort().coerceAtLeast((-2).toShort()))
    println(1.5f.coerceAtMost(1.0f))
    println(Double.NaN.coerceAtLeast(0.0).isNaN())
    println(1.0 / (-0.0).coerceAtLeast(0.0))
}

private fun caseBundledTriple() {
    observedStdlibOutput.clear()
    val triple = Triple(1, "a", 2.0)
    if (triple.third != 2.0) throw IllegalStateException("third")
    if (triple.toList().toString() != "[1, a, 2.0]") throw IllegalStateException("toList")
    if (triple.toString() != "(1, a, 2.0)") throw IllegalStateException("toString")
    if (triple.copy(third = 3.0).toString() != "(1, a, 3.0)") throw IllegalStateException("copy")
    observeStdlibOutput(triple)
    observeStdlibOutput(triple.third)
    observeStdlibOutput(triple.toList())
    observeStdlibOutput(Pair(1, "a").second)
    checkStdlibOutput(
        "(1, a, 2.0)", "2.0", "[1, a, 2.0]", "a"
    )
}

var ownAlsoCalls = 0
fun ownAlsoSource(): String { ownAlsoCalls++; return "value" }
fun ownAlsoReturned(): Int { 7.also { return it + 1 }; return 0 }
private fun caseOwnAlsoReceiverAndNonLocalReturn() {
    val value = ownAlsoSource().also { println(it) }.also { println(it.length) }
    println(value)
    println(ownAlsoCalls)
    val empty: String? = null
    println(empty.also { println(it == null) } == null)
    println(ownAlsoReturned())
    val callback: (Int) -> Unit = { println(it * 2) }
    println(9.also(callback))
}

private enum class ArrayQueryChannel { BLOG, VIDEO }
private fun caseOwnEnumArrayFirstOrNullAndLastIndex() {
    val channels = ArrayQueryChannel.values()
    println(channels.firstOrNull { it == ArrayQueryChannel.VIDEO })
    println(channels.firstOrNull { false })
    println(channels.lastIndex)
    println(emptyArray<ArrayQueryChannel>().lastIndex)
}

private fun casePutIfAbsentReflection() {
    observedStdlibOutput.clear()
    val map = linkedMapOf<String, String>()
    val reference = map::putIfAbsent
    observeStdlibOutput(reference.parameters.size)
    observeStdlibOutput(reference.callBy(mapOf(reference.parameters[0] to "key", reference.parameters[1] to "first")))
    observeStdlibOutput(reference.callBy(mapOf(reference.parameters[0] to "key", reference.parameters[1] to "replacement")))
    checkStdlibOutput(
        "2", "null", "first"
    )
}

class PutIfAbsentDelegatingMap(private val backing: MutableMap<String, String>) : MutableMap<String, String> by backing {
    override fun get(key: String): String? {
        println("get override")
        return backing.get(key)
    }
    override fun put(key: String, value: String): String? {
        println("put override")
        return backing.put(key, value)
    }
}
open class PutIfAbsentBaseMap : MutableMap<String, String> by mutableMapOf()
class PutIfAbsentChildMap : PutIfAbsentBaseMap() {
    fun addMissing() = super.putIfAbsent("super", "inserted")
}
open class PutIfAbsentQualifiedBaseMap(private val backing: MutableMap<String, String>) : MutableMap<String, String> by backing {
    override fun putIfAbsent(key: String, value: String): String? {
        println("qualified base putIfAbsent")
        return backing.putIfAbsent(key, value)
    }
}
class PutIfAbsentQualifiedChildMap : PutIfAbsentQualifiedBaseMap(mutableMapOf()), MutableMap<String, String> by mutableMapOf() {
    fun addMissing() = super<MutableMap>.putIfAbsent("qualified", "inserted")
}

private fun caseMutableMapPutIfAbsent() {
    val values = linkedMapOf<String, String?>("null" to null, "present" to "old")
    println(values.putIfAbsent("new", "first"))
    println(values.putIfAbsent("present", "replacement"))
    println(values.putIfAbsent("null", "filled"))
    println(values.entries.joinToString(",") { "${it.key}=${it.value}" })

    val typed: MutableMap<String, String?> = linkedMapOf("present" to "old")
    println(typed.putIfAbsent("present", "replacement"))
    println(typed.putIfAbsent("new", "first"))

    val delegated = PutIfAbsentDelegatingMap(mutableMapOf())
    println(delegated.putIfAbsent("key", "first"))
    println(delegated.putIfAbsent("key", "replacement"))

    println(PutIfAbsentChildMap().addMissing())
    val qualifiedChild = PutIfAbsentQualifiedChildMap()
    println(qualifiedChild.addMissing())
    println(qualifiedChild.get("qualified"))

    val referenceMap: MutableMap<String, String> = linkedMapOf()
    val reference: (String, String) -> String? = referenceMap::putIfAbsent
    println(reference("reference", "first"))
    println(reference("reference", "replacement"))
    val unitReference: (String, String) -> Unit = referenceMap::putIfAbsent
    unitReference("unit", "inserted")
    println(referenceMap.get("unit"))
}

class Checked { constructor(value: Int) { check(value == 11) } }
fun checked(value: String?): Int { check(value != null); return value.length }
fun checkedType(value: Any?): Int { check(value is String) { "type" }; return value.length }
fun recovered(value: String?): Int { val text = value ?: error("missing"); return text.length }
fun returned(): Int { check(false) { return 41 }; return 0 }
fun shorted(): Int { check(true) { return 99 }; return 7 }
fun finalized(): Int {
    try { check(false) { return 43 } }
    finally { observeStdlibOutput("finally") }
    return 0
}
class Fake {
    companion object {
        val MAX_VALUE: Int = 42
        val MIN_VALUE: Int = -7
    }
}
private fun caseOwnCollectionDestructuring() {
    val (a, b, c, d, e) = listOf(1, 2, 3, 4, 5)
    val entry = mapOf("a" to 1).entries.first()
    val (key, value) = entry
    println("$a$b$c$d$e$key$value")
}

data class Reminder(val id: String)
private fun caseOwnIterableMapToIdentity() {
    val reminders = listOf(Reminder("one"), Reminder("two"), Reminder("one"))
    val inferred = reminders.mapTo(mutableSetOf()) { it.id }
    println(inferred.joinToString())
    val destination = mutableListOf<CharSequence>("start")
    val returned = reminders.mapTo(destination) { it.id }
    println(returned === destination)
    println(returned.joinToString())
}

private fun caseOwnScalarCompanionConstants() {
    println(Int.MIN_VALUE)
    println(Int.MAX_VALUE)
    println(Long.MIN_VALUE)
    println(Long.MAX_VALUE)
    println(Byte.MIN_VALUE)
    println(Byte.MAX_VALUE)
    println(Short.MIN_VALUE)
    println(Short.MAX_VALUE)
    println(Char.MIN_VALUE.code)
    println(Char.MAX_VALUE.code)
    println(Char.MIN_HIGH_SURROGATE.code)
    println(Char.MAX_HIGH_SURROGATE.code)
    println(Char.MIN_LOW_SURROGATE.code)
    println(Char.MAX_LOW_SURROGATE.code)
    println(Char.MIN_SURROGATE.code)
    println(Char.MAX_SURROGATE.code)
    println(UInt.MIN_VALUE)
    println(UInt.MAX_VALUE)
    println(UByte.MIN_VALUE)
    println(UByte.MAX_VALUE)
    println(UShort.MIN_VALUE)
    println(UShort.MAX_VALUE)
    println(ULong.MIN_VALUE)
    println(ULong.MAX_VALUE)
    println(Int.SIZE_BITS)
    println(Int.SIZE_BYTES)
    println(Long.SIZE_BITS)
    println(Byte.SIZE_BITS)
    println(Char.SIZE_BYTES)
    println(Double.NaN)
    println(Double.POSITIVE_INFINITY)
    println(Double.NEGATIVE_INFINITY)
    println(Double.MIN_VALUE)
    println(Double.MAX_VALUE)
    println(Float.NaN)
    println(Float.POSITIVE_INFINITY)
    println(Float.NEGATIVE_INFINITY)
    println(Float.MIN_VALUE)
    println(Float.MAX_VALUE)
    println(Double.SIZE_BITS)
    println(Float.SIZE_BYTES)
    println(kotlin.Int.MAX_VALUE)
    println(Int.Companion.MIN_VALUE)
    println(java.lang.Math.PI)
    println(java.lang.Math.E)
    println(Fake.MAX_VALUE)
    println(Fake.MIN_VALUE)
}

private fun casePreconditionControlFlow() {
    observedStdlibOutput.clear()
    Checked(11)
    observeStdlibOutput(checked("abc"))
    observeStdlibOutput(checkedType("text"))
    observeStdlibOutput(recovered("ok"))
    try { recovered(null) }
    catch (failure: IllegalStateException) { observeStdlibOutput(failure.message) }
    observeStdlibOutput(returned())
    observeStdlibOutput(shorted())
    observeStdlibOutput(finalized())
    try { check(false) { return@check "local" } }
    catch (failure: IllegalStateException) { observeStdlibOutput(failure.message) }
    val failure: (Any) -> Nothing = ::error
    try { failure("reference") }
    catch (error: IllegalStateException) { observeStdlibOutput(error.message) }
    checkStdlibOutput(
        "3", "4", "2", "missing", "41", "7", "finally",
        "43", "local", "reference"
    )
}

private fun caseLongProgressionStep() {
    println((1L..10L step 4L).toList())
    println((Long.MAX_VALUE - 4L..Long.MAX_VALUE step 2L).toList())
    println((Long.MIN_VALUE..Long.MIN_VALUE + 4L step 2L).toList())
    println((3L..2L step 2L).toList())
    println((7L..7L step Long.MAX_VALUE).toList())
    try { (1L..3L step 0L).toList() }
    catch (failure: IllegalArgumentException) { println(failure.message) }
    try { (1L..3L step Long.MIN_VALUE).toList() }
    catch (failure: IllegalArgumentException) { println(failure.message) }
}

private fun caseOwnNumericRadixConversions() {
    println("ff".toInt(16))
    println(42.toString(16))
    println(255.toString(2))
    println("-ff".toLong(16))
    println("7f".toByte(16))
    println("7fff".toShort(16))
    println(255u.toString(16))
    println(255uL.toString(16))
    println(255u.toUByte().toString(2))
    println(255u.toUShort().toString(16))
    println('A'.toDouble())
    println('A'.toFloat())
}

private fun caseOwnCollectionNumericAggregates() {
    println(listOf(1, 2, 3).sum())
    println(listOf(1, 2, 3).average())
    println(emptyList<Int>().sum())
    println(emptyList<Int>().average().isNaN())
    println(listOf(2L, 4L, 6L).sum())
    println(listOf(2L, 4L, 6L).average())
    println(listOf(1.toByte(), 2.toByte()).sum())
    println(listOf(1.toShort(), 2.toShort()).sum())
    println(listOf(1.5f, 2.5f).sum())
    println(listOf(1.5f, 2.5f).average())
    println(listOf(1u, 2u, 3u).sum())
    println(listOf(1uL, 2uL, 3uL).sum())
    println(listOf(1u.toUByte(), 2u.toUByte()).sum())
    println(listOf(1u.toUShort(), 2u.toUShort()).sum())
    println(listOf(1.5, 2.5).first())
    println(listOf(1.5, 2.5).sum())
    val doubles: List<Double> = listOf(1.5, 2.5)
    val doubleSum: Double = doubles.sum()
    println(doubleSum)
    println(listOf(1.5, 2.5).average())
}

private fun caseOwnRepeat() { repeat(3) { print(it) }; println() }

private fun caseNullableScalarObjectMethods() {
    val x: Int? = null
    println(x.hashCode())
    println(x.toString())
    println(x == 5)
    println(x == null)
    val y: Int? = 5
    println(y.hashCode())
    println(y.toString())
    println(y == 5)
    val z: Long? = null
    println(z.hashCode())
    val c: Char? = null
    println(c.hashCode())
}

fun typed(range: IntRange, value: Int): Boolean = range.contains(value)

private fun caseInferredIntRangeReceiver() {
    val range = 0..10
    println(range.contains(5))
    println(5 in range)
    println(range.start)
    println(range.endInclusive)
    println(range is IntRange)
    println(typed(range, 7))
    var total = 0
    for (value in range) { total += value }
    println(total)
    println(range.toString())
}

private fun caseNullCastExceptionMessage() {
    val text: String? = null
    try {
        println(text as String)
    } catch (error: NullPointerException) {
        println(error.message)
    }
    val count: Int? = null
    try {
        println(count as Int)
    } catch (error: NullPointerException) {
        println(error.message)
    }
    val safe: String? = null
    println(safe as? String)
}

fun top(): Int = 7
fun sum(x: Int, y: String?): Int = x + (y?.length ?: 0)

class Counter(val base: Int) {
    fun add(value: Int): Int = base + value
}

fun String.measure(): Int = length
fun lengths(values: List<Int>): Int = values.size

private fun caseCallableReferenceToString() {
    println(::top)
    println((::sum).toString())
    val counter = Counter(10)
    println((counter::add).toString())
    println((Counter::add).toString())
    println((String::measure).toString())
    println(("abc"::measure).toString())
    println((::lengths).toString())
}

private fun caseStringFormattingAndCaseHelpers() {
    println("%d-%s".format(5, "x"))
    println("%,.1f".format(java.util.Locale.US, 1234.5))
    println("hello".capitalize())
    println("hello".replaceFirstChar { it.uppercaseChar() })
    println("hello".replaceFirstChar { "H" })
    var calls = 0
    println("".replaceFirstChar { calls++; it.uppercaseChar() }.isEmpty())
    println(calls)
}

private class TrimCharactersObserved(private val text: String): CharSequence {
    val trace = mutableListOf<String>()
    override val length: Int get() { trace.add("length"); return text.length }
    override fun get(index: Int): Char { trace.add("read:$index"); return text[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        trace.add("slice:$startIndex:$endIndex")
        return StringBuilder(text.substring(startIndex, endIndex))
    }
    override fun toString(): String = "not-content"
}

private fun showTrimCharacters(result: CharSequence, source: TrimCharactersObserved) {
    println("$result:${result is StringBuilder}:${source.trace}")
}

private fun caseCharSequenceTrimCharacters() {
    val a = TrimCharactersObserved("**ab##")
    showTrimCharacters(a.trim('*', '#'), a)
    val b = TrimCharactersObserved("**ab##")
    showTrimCharacters(b.trimStart('*', '#'), b)
    val c = TrimCharactersObserved("**ab##")
    showTrimCharacters(c.trimEnd('*', '#'), c)
    val d = TrimCharactersObserved("abc")
    showTrimCharacters(d.trim(*charArrayOf()), d)
    val e = TrimCharactersObserved("abc")
    showTrimCharacters(e.trimStart('z'), e)
    val f = TrimCharactersObserved("abc")
    showTrimCharacters(f.trimEnd('z'), f)
    val g = TrimCharactersObserved("***")
    showTrimCharacters(g.trim('*'), g)
    val h = TrimCharactersObserved("***")
    showTrimCharacters(h.trimStart('*'), h)
    val i = TrimCharactersObserved("***")
    showTrimCharacters(i.trimEnd('*'), i)
    val j = TrimCharactersObserved("")
    showTrimCharacters(j.trim('*'), j)
    val k = TrimCharactersObserved("")
    showTrimCharacters(k.trimStart('*'), k)
    val l = TrimCharactersObserved("")
    showTrimCharacters(l.trimEnd('*'), l)
    val surrogate: CharSequence = StringBuilder("x😀x")
    println(surrogate.trim('x'))
    val mutable = StringBuilder("xxabxx")
    val text: CharSequence = mutable
    val snapshot = text.trim('x')
    mutable.append('z')
    println("$snapshot:$mutable")
    val ordinary: String = "xxabxx".trim('x')
    val start: String = "xxabxx".trimStart('x')
    val end: String = "xxabxx".trimEnd('x')
    println("$ordinary:$start:$end")
}

private fun caseArrayListFactoryABI() {
    val values = arrayListOf("a", "b")
    values.add("c")
    println(values)
    println(values.removeAt(1))
    println(values[1])
    values[0] = "z"
    println(values[0])
    println(arrayListOf<String>().size)
    println(arrayListOf<String?>(null))
    val source = arrayOf("x", "y")
    val copy = arrayListOf(*source)
    source[0] = "changed"
    println(copy)
    println(mutableListOf(1, 2))
}

private fun caseIntArrayToList() {
    val source = intArrayOf(-2147483648, 0, 2147483647)
    val copy = source.toList()
    source[0] = 7
    println(copy)
    println(intArrayOf().toList())
    println(intArrayOf(1).toList())
    println(arrayOf("control").toList())
}

fun last(values: IntArray): Int = values.lastIndex
private fun caseIntArrayLastIndex() {
    println(intArrayOf().lastIndex)
    println(intArrayOf(7).lastIndex)
    println(last(intArrayOf(1, 2, 3)))
    val values = intArrayOf(8, 9)
    println(values[values.lastIndex])
    println(values.size)
}

private fun caseReferenceAndIntArrayIndices() {
    val strings = arrayOf("a", "b")
    for (index in strings.indices) println(strings[index])
    val ints = intArrayOf(7, 8)
    for (index in ints.indices) println(ints[index])
    val empty = emptyArray<String>().indices
    println(empty.first)
    println(empty.last)
    println(empty.isEmpty())
    for (index in emptyArray<String>().indices) println("unexpected")
    for (index in intArrayOf().indices) println("unexpected")
    println(strings.size)
    println(ints[1])
}

fun empty(values: Array<out Any?>): Boolean = values.isEmpty()
private fun caseReferenceArrayIsEmpty() {
    println(emptyArray<String>().isEmpty())
    println(arrayOf<String?>(null).isEmpty())
    println(empty(arrayOf("x")))
    println(empty(emptyArray<Any?>()))
    println(listOf(1).isEmpty())
}

private fun caseReferenceArrayToList() {
    val source = arrayOf<String?>("a", null, "b")
    val copy = source.toList()
    source[0] = "changed"
    println(copy)
    println(arrayOf("one").toList())
    println(emptyArray<String>().toList())
    println(arrayOf(arrayOf("nested")).toList()[0][0])
    println(listOf(1, 2).toList())
}

private fun caseIntRangeIteratorABI() {
    val range = kotlin.ranges.IntRange(1, 3)
    val erasedRange: Any = range
    println(erasedRange is MutableIterable<*>)
    val cursor = range.iterator()
    val erasedCursor: Any = cursor
    println(erasedCursor is MutableIterator<*>)
    println(cursor.nextInt())
    println(cursor.next())
    println(cursor.nextInt())
    println(cursor.hasNext())
    try { cursor.nextInt() } catch (e: NoSuchElementException) { println("exhausted") }
    val iterable: Iterable<Int> = range
    for (value in iterable) println(value)
    for (value in range) println(value)
    val empty = kotlin.ranges.IntRange(2, 1).iterator()
    println(empty.hasNext())
    try { empty.next() } catch (e: NoSuchElementException) { println("empty") }
    val edge = kotlin.ranges.IntRange(2147483647, 2147483647).iterator()
    println(edge.nextInt())
    println(edge.hasNext())
    for (value in 1..2) println(value)
}

// KUU-2756: read-only collection factories must expose the same runtime
// classes as kotlinc (concrete JDK types and bundled Empty* singletons),
// never Collections.unmodifiable* wrappers.
private fun caseCollectionFactoryJavaClass() {
    println(setOf(1, 7, 53).javaClass)
    println(listOf(1, 7, 53).javaClass)
    println(mapOf(1 to "one", 7 to "seven", 53 to "fifty-three").javaClass)
    println(setOf(1).javaClass)
    println(listOf(1).javaClass)
    println(mapOf(1 to "one").javaClass)
    println(emptyList<Int>().javaClass)
    println(emptySet<Int>().javaClass)
    println(emptyMap<Int, Int>().javaClass)
    println(listOf<Int>().javaClass)
    println(setOf<Int>().javaClass)
    println(mapOf<Int, Int>().javaClass)
    println(mutableListOf(1).javaClass)
    println(mutableSetOf(1).javaClass)
    println(mutableMapOf(1 to "a").javaClass)
    println(emptyList<Int>() === emptyList<Int>())
    println(emptyList<Int>().iterator().javaClass)
    println(emptyMap<Int, Int>().keys.javaClass)
    println(emptyMap<Int, Int>().values.javaClass)
    println(listOf(1, 7, 53))
    println(setOf(1, 7, 53))
    println(mapOf(1 to "one", 2 to "two"))
    println(listOf(1, 7, 53).size)
    println(setOf(1, 7, 53).contains(7))
    println(mapOf(1 to "one")[1])
}

class Strange {
    override fun equals(other: Any?): Boolean { println("equals"); return true }
}
private fun caseNullLiteralComparisonDoesNotCallUserEquals() {
    val strange = Strange()
    println(strange == null)
    println(null == strange)
    println(strange.equals(null))
}

private fun caseUnsignedFloatingPointBoundaries() {
    println(9223372036854776831uL.toDouble())
    println(9223372036854776832uL.toDouble())
    println(9223372036854776833uL.toDouble())
    println(18446744073709550591uL.toDouble())
    println(18446744073709550592uL.toDouble())
    println(18446744073709551615uL.toDouble())
    println(9223372036854776833uL.toFloat())
    println(4294967295u.toDouble())
}

data class OwnBooleanRow(val visible: Boolean)
class OwnBooleanCustom { fun not(): String = "custom" }
fun ownBooleanNegate(value: Boolean?): Boolean? = value?.not()
private fun caseOwnBooleanNotMemberMatchesUnaryNot() {
    println(OwnBooleanRow(false).visible.not())
    println(OwnBooleanRow(true).visible.not())
    println(ownBooleanNegate(true))
    println(ownBooleanNegate(null))
    println(OwnBooleanCustom().not())
}

private fun longDownToFirst(): Long { print("first "); return 9L }
private fun longDownToLast(): Long { println("last"); return 1L }
private class DownToBox(val number: Int)
private infix fun DownToBox.downTo(other: Int): String = "custom:" + (number - other)

private fun caseLongDownTo() {
    val selected: LongProgression = longDownToFirst() downTo longDownToLast()
    println(selected.toList())
    println(selected.first)
    println(selected.last)
    println(selected.step)
    println((7 downTo 4L step 2L).toList())
    println((7L downTo 4 step 2L).toList())
    println((Long.MAX_VALUE downTo Long.MAX_VALUE - 2L).toList())
    println((Long.MIN_VALUE + 2L downTo Long.MIN_VALUE).toList())
    println((1L downTo 3L).toList())
    println((5 downTo 2).toList())
    println(DownToBox(9) downTo 2)
    println(DownToBox(9).downTo(other = 2))
}

private fun <T : Any> checkedElements(source: Sequence<T?>): Sequence<T> =
    source.requireChecked()

private fun requireNoNullsIsLazy() {
    var pulls = 0
    val source = sequenceOf<Int?>(1, null, 3).map { pulls++; it }
    val checked: Sequence<Int> = checkedElements(source)
    val first = checked.iterator()
    println(pulls)
    println(first.hasNext())
    println(pulls)
    println(first.next())
    println(pulls)
    println(first.hasNext())
    println(pulls)
    try {
        println(first.next())
    } catch (_: IllegalArgumentException) {
        println("null rejected")
    }
    println(pulls)
    println(checked.iterator().next())
    println(pulls)
    println(checkedElements(emptySequence<String?>()).toList())

    val renderingTrace = mutableListOf<String>()
    val described = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            renderingTrace.add("iterator")
            val upstream = listOf<Int?>(1, null, 3).iterator()
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean {
                    renderingTrace.add("has")
                    return upstream.hasNext()
                }

                override fun next(): Int? {
                    val value = upstream.next()
                    renderingTrace.add("pull:$value")
                    return value
                }
            }
        }

        override fun toString(): String {
            renderingTrace.add("describe")
            return "described-source"
        }
    }
    val describedChecked = checkedElements(described)
    println(renderingTrace)
    val describedIterator = describedChecked.iterator()
    println(describedIterator.hasNext())
    println(describedIterator.next())
    println(renderingTrace)
    println(describedIterator.hasNext())
    try {
        describedIterator.next()
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(renderingTrace)
    println(describedIterator.next())
    println(renderingTrace)

    val throwingDescription = object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> = sequenceOf<Int?>(null).iterator()
        override fun toString(): String = throw IllegalStateException("describe")
    }
    try {
        checkedElements(throwingDescription).iterator().next()
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private fun caseSequenceIndependentIterators() {
    val distinct = sequenceOf(1, 1, 2, 3).distinct()
    println(distinct.toList()); println(distinct.toList())
    val a = distinct.iterator(); val b = distinct.iterator()
    println(a.next()); println(b.next()); println(a.next()); println(b.next())
    val by = sequenceOf(1, 3, 2, 4).distinctBy { it % 2 }
    println(by.toList()); println(by.toList())
    println(listOf(1, 2, 3, 4).windowed(3, 2, true))
    println(listOf(1, 2, 3, 4).chunked(3))
    println(listOf(1, 2, 3).sortedBy { -it })
    println("a::b:".split(":")); println("ab".split(""))
    println("\n  first\n    second\n".trimIndent())
    println("\n  |first\n  |second\n".trimMargin())
    requireNoNullsIsLazy()
}

private fun <T> firstIndex(sequence: Sequence<T>, element: T): Int =
    sequence.findFirst(element = element)

private fun <T> lastIndex(sequence: Sequence<T>, element: T): Int =
    sequence.findLast(element = element)

private class SearchKey(val id: Int, val isNeedle: Boolean = false) {
    override fun equals(other: Any?): Boolean = isNeedle && other is SearchKey && id == other.id
    override fun hashCode(): Int = id
}

private fun sequenceElementSearch() {
    var pulls = 0
    val source = sequenceOf<Int?>(null, 2, null, 2, 3).map { pulls++; it }
    println(firstIndex(source, 2))
    println(pulls)
    println(lastIndex(source, 2))
    println(pulls)
    println(firstIndex(source, null))
    println(lastIndex(source, null))
    println(firstIndex(emptySequence<String>(), "missing"))
    println(lastIndex(source, 9))
    val throwing = sequenceOf(1, 2).map { if (it == 2) throw IllegalArgumentException("upstream") else it }
    println(firstIndex(throwing, 1))
    try {
        println(lastIndex(throwing, 1))
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    val keys = sequenceOf(SearchKey(3), SearchKey(5), SearchKey(3))
    println(firstIndex(keys, SearchKey(3, isNeedle = true)))
    println(lastIndex(keys, SearchKey(3, isNeedle = true)))
}

var hashes = 0
class Key(val n: Int) {
    override fun equals(other: Any?): Boolean = other is Key && n == other.n
    override fun hashCode(): Int { hashes++; return n }
}
private fun caseSequenceDropWhileConsumption() {
    println(sequenceOf(Key(1), Key(1), Key(2)).distinct().count()); println(hashes)
    var reads = 0
    val dropped = sequenceOf(1, 2, 3).onEach { reads++ }.dropWhile { it < 2 }.iterator()
    println(dropped.next()); println(reads)
    println(dropped.hasNext()); println(reads); println(dropped.next()); println(reads)
    sequenceElementSearch()
}

private fun <T> lookup(sequence: Sequence<T>, index: Int, fallback: (Int) -> T): T =
    sequence.indexed(index = index, defaultValue = fallback)
private fun elementAtOrElseControls() {
    var pulls = 0
    var fallbacks = 0
    val seq = sequenceOf(10, 20, 30).map { pulls++; it }
    val fallback: (Int) -> Int = { fallbacks++; it * 100 }
    println(lookup(seq, -1, fallback))
    println("$pulls:$fallbacks")
    println(lookup(seq, 1, fallback))
    println("$pulls:$fallbacks")
    println(lookup(seq, 7, fallback))
    println("$pulls:$fallbacks")
    println(lookup(sequenceOf<String?>(null), 0) { "not null" })
    val upstream = sequenceOf(10, 20).map { if (it == 20) throw IllegalArgumentException("upstream") else it }
    println(lookup(upstream, 0, fallback))
    try {
        println(lookup(upstream, 1, fallback))
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    try {
        println(lookup(seq, -1) { throw IndexOutOfBoundsException("fallback") })
    } catch (failure: IndexOutOfBoundsException) {
        println(failure.message)
    }
    println(fallbacks)
}

private fun caseSequenceRuntimeBoundaries() {
    var drops = 0
    val dropped = sequenceOf(1, 2, 3).onEach { drops++ }.drop(1).iterator()
    println(dropped.hasNext()); println(drops); println(dropped.next()); println(drops)
    var reads = 0
    val windows = sequenceOf(1, 2, 3, 4).onEach { reads++ }.windowed(1, 3)
    val iterator = windows.iterator()
    println(reads); println(iterator.next()); println(reads)
    println(iterator.next()); println(reads); println(iterator.hasNext())
    var transforms = 0
    val chunks = sequenceOf(1, 2, 3).chunked(2) { transforms++; it.size }
    val chunkIterator = chunks.iterator()
    println(transforms); println(chunkIterator.hasNext()); println(transforms); println(chunkIterator.next())
    println(sequenceOf(1, 2).windowed(1) { null as String? }.toList())
    println(sequenceOf(1, 2, 3).zipWithNext { a, b -> null as String? }.toList())
    val text = StringBuilder("a,b,c")
    val parts = Regex(",").splitToSequence(text).iterator()
    text[0] = 'z'
    println(parts.next()); println(parts.next()); println(parts.next()); println(parts.hasNext())
    println(Regex("").splitToSequence("ab").toList())
    println(Regex(",").splitToSequence("a,b,c", 2).toList())
    elementAtOrElseControls()
}

private fun caseOwnCharSurrogatePredicates() {
    println('\uD7FF'.isHighSurrogate())
    println('\uD800'.isHighSurrogate())
    println('\uDBFF'.isHighSurrogate())
    println('\uDC00'.isHighSurrogate())
    println('\uDBFF'.isLowSurrogate())
    println('\uDC00'.isLowSurrogate())
    println('\uDFFF'.isLowSurrogate())
    println('\uE000'.isLowSurrogate())
}

private fun caseM22BundledArraySortByFunctionReferences() {
    val values = arrayOf(1, 2)
    val sort: ((Int) -> Int?) -> Unit = values::sortBy
    sort { -it }
    println(values.toList())

    val sorted: ((Int) -> Int?) -> List<Int> = arrayOf(2, 1)::sortedByDescending
    println(sorted { it })

    val nullable: ((String) -> Int?) -> List<String> = arrayOf("a", "bb", "c")::sortedByDescending
    println(nullable { if (it.length == 1) null else it.length })
}

fun (() -> Int).callBy(label: String): String = "custom:" + label
fun KFunction<String>.callBy(label: Int): String = "reflect:" + label
fun (() -> Int).withLabel(label: String): String = "control:" + label
fun (() -> String).callBy(args: Map<String, Any?>): String = "map:" + args.size
fun <T : String> label(): T = "generic" as T
fun value(): Int = 42
fun text(): String = "member"
private fun caseCallableReferenceCallByExtensionContracts() {
    val ref = ::value
    val control: String = ref.withLabel("x")
    val custom: String = ref.callBy("x")
    val generic: String = ref.callBy(label())
    val member: Int = ref.callBy(emptyMap())
    val explicit: Int = ref.callBy(emptyMap<KParameter, Any?>())
    val erased: Any? = (ref as KFunction<*>).callBy(emptyMap())
    println(control); println(custom); println(generic)
    println(member); println(explicit); println(erased)
    val strings = ::text
    val fromMap: String = strings.callBy(emptyMap<String, Any?>())
    val populated: String = strings.callBy(mapOf("label" to 1))
    val memberBeforeExtension: String = strings.callBy(emptyMap())
    println(fromMap); println(populated); println(memberBeforeExtension)
    println(ref.callBy(label = "named"))
    println(ref.callBy(args = emptyMap()))
    println(strings.callBy(7))
    val maybe = if (value() == 42) ::value else null
    println(maybe?.callBy("safe"))
}

class Outer { data class Nested(val value: Int) }
fun listResult(): List<Int> = listOf(1, 2)
fun mapResult(): Map<String, Int> = mapOf("x" to 3)
fun arrayResult(): Array<String> = arrayOf("a", "b")
fun primitiveResult(): IntArray = intArrayOf(4, 5)
fun nestedResult(): Outer.Nested = Outer.Nested(7)
val listProperty: List<Int> = listOf(6)
fun unitResult() {}
fun nullableUnitResult(): Unit? = null
private fun caseReflectionMappedTypes() {
    println(::unitResult.call()); println(::nullableUnitResult.call())
    println(::listResult.call()); println(::listResult.returnType.classifier)
    println(::mapResult.call()); println(::mapResult.returnType.classifier)
    println(::arrayResult.call().joinToString()); println(::arrayResult.returnType.classifier)
    println(::primitiveResult.call().joinToString()); println(::primitiveResult.returnType.classifier)
    println(::nestedResult.call()); println(::nestedResult.returnType.classifier)
    println(::listProperty.get()); println(::listProperty.returnType.classifier)
}

fun fail(): Int = throw IllegalStateException("failure")
val broken: Int get() = throw IllegalArgumentException("getter")
private fun caseReflectionInvocationFailures() {
    try { ::fail.call() } catch (e: Throwable) { println(e.javaClass.name) }
    val callback = ::fail
    try { callback() } catch (e: Throwable) { println(e.javaClass.name) }
    try { ::broken.call() } catch (e: Throwable) { println(e.javaClass.name) }
    try { ::broken.get() } catch (e: Throwable) { println(e.javaClass.name) }
}

fun read(c: Char, b: Byte, s: Short): Char { println(b); println(s); return c }
fun <T> same(x: T): T = x
private fun caseM17SignedNarrowTypesAndUnicode() {
    println(read('界', 127, -32768)); println('界'.code)
    println(255.toByte()); println(65535.toShort()); println(65535.toChar().code)
    val b: Byte = 100; val s: Short = 30000
    val number: Number = b; println(number.toByte()); println(number.toShort())
    println(b + b); println(s + s); println('Z' - 'A'); println('A' + 2)
    var byte: Byte = 127; byte++; println(byte); byte--; println(byte)
    var short: Short = 32767; short++; println(short)
    var char = '\uffff'; char++; println(char.code)
    val nullable: Char? = '界'; println(nullable); println(nullable!!.code)
    val empty: Char? = null; println(empty)
    val boxed: Any = b; println(boxed is Byte); println(same(s))
    for (c in 'x'..'z') { println(c) }
    val chars = charArrayOf('A', '\uffff'); chars[0] = '界'; println(chars[0]); println(chars[1].code)
    val bytes = ByteArray(2) { i -> (i + 127).toByte() }; println(bytes[1])
    val shorts = shortArrayOf(-32768, 32767); println(shorts[0]); println(shorts[1])
    println(Char(30028))
    try { Char(-1) } catch (e: IllegalArgumentException) { println(e.message) }
    try { Char(65536) } catch (e: IllegalArgumentException) { println(e.message) }
}

private fun caseM17UnsignedArithmeticConversionsAndBits() {
    val u = UInt.MAX_VALUE; val w = ULong.MAX_VALUE
    println(u); println(w); println(UByte.MAX_VALUE); println(UShort.MAX_VALUE)
    println(u + 1u); println(w + 1uL); println(u / 2u); println(u % 7u)
    println(w / 2uL); println(w % 7uL); println(u > 1u); println(w > 1uL)
    println(u.toLong()); println(u.toULong()); println((-1).toByte().toUInt()); println((-1).toLong().toULong())
    val b = 255u.toUByte(); val s = 65535u.toUShort()
    println(b.toInt()); println(s.toLong()); println(b + b); println(s * s)
    var n = b; n++; println(n); n--; println(n)
    println(u shr 1); println(w shr 63); println(1u shl 31); println(1uL shl 63)
    println(u and 255u); println(255u xor 15u); println(0u.inv())
    println((-1.0).toUInt()); println((0.0 / 0.0).toULong()); println((1.0 / 0.0).toUInt())
    println((1.0 / 0.0).toULong()); println(4294967296.0.toUInt()); println(42.9.toULong())
    println(u.toDouble()); println(w.toDouble()); println(b.hashCode()); println(s.hashCode())
    println(b.compareTo(1u.toUByte())); println(u.compareTo(1u)); println(w.compareTo(1uL))
    for (i in 4294967294u..4294967295u) { println(i) }
}

inline fun <reified T> matches(x: Any): Boolean = x is T
fun maybe(x: UInt?): UInt? = x
fun unsignedIdentity(x: UInt): UInt = x
fun arrayMaybe(x: UIntArray?): UIntArray? = x
private fun caseM17UnsignedArraysBoxingGenericsAndCapture() {
    val bytes = ubyteArrayOf(0u, 255u); bytes[0] = 254u; println(bytes[0]); println(bytes[1])
    val shorts = ushortArrayOf(65535u); println(shorts[0].toInt())
    val ints = UIntArray(2) { i -> i.toUInt() + 4294967294u }; println(ints[0]); println(ints[1])
    val longs = ulongArrayOf(18446744073709551615uL); println(longs[0] / 2uL)
    var total = 0u; for (item in bytes) { total += item }; println(total)
    println(ints.map { it.toLong() }); println(same(bytes)[1]); println(same(255u.toUByte()))
    val values = listOf(0u, 4294967295u); println(values); println(values[1] > values[0])
    println(maybe(null)); println(maybe(4294967295u)); println(maybe(2u)!! + 1u)
    println(arrayMaybe(null)); println(arrayMaybe(ints)!![1])
    val boxed: Any = 4294967295u; println(boxed is UInt); println(matches<UInt>(boxed)); println(matches<Int>(boxed))
    val c: Char = same('界'); val b: Byte = same(127.toByte()); println(c); println(b)
    var captured = 255u.toUByte(); val next = { captured++; captured }; println(next()); println(next())
    println(UInt::class.simpleName); println(Char::class.simpleName)
    val reference = ::unsignedIdentity; println(reference.name); println(reference(4294967295u))
}

private fun caseUnsignedArrayViewConversions() {
    val bytes = byteArrayOf(1, -1)
    val ubytes = bytes.asUByteArray()
    bytes[0] = -2
    println(ubytes[0].toInt())
    println(ubytes[1].toInt())
    val signedBytes = ubytes.asByteArray()
    println(signedBytes[0].toInt())
    signedBytes[1] = 3
    println(bytes[1].toInt())

    val shorts = shortArrayOf(1, -1)
    val ushorts = shorts.asUShortArray()
    shorts[0] = -2
    println(ushorts[0].toInt())
    println(ushorts[1].toInt())
    val signedShorts = ushorts.asShortArray()
    println(signedShorts[0].toInt())
    signedShorts[1] = 3
    println(shorts[1].toInt())

    val ints = intArrayOf(1, -1)
    val uints = ints.asUIntArray()
    ints[0] = -2
    println(uints[0].toString())
    println(uints[1].toString())
    val signedInts = uints.asIntArray()
    println(signedInts[0].toString())
    signedInts[1] = 3
    println(ints[1].toString())

    val longs = longArrayOf(1L, -1L)
    val ulongs = longs.asULongArray()
    longs[0] = -2L
    println(ulongs[0].toString())
    println(ulongs[1].toString())
    val signedLongs = ulongs.asLongArray()
    println(signedLongs[0].toString())
    signedLongs[1] = 3
    println(longs[1].toString())

    with(shortArrayOf(1, -1)) {
        val implicitUnsigned = asUShortArray()
        this[0] = -2
        println(implicitUnsigned.asShortArray()[0].toInt())
    }
}

enum class CollectionChoice { FIRST, SECOND }
var safeReceiverCalls = 0
var safeArgumentCalls = 0
var safeTouches = 0
class SafeCollectionTarget(val value: Int) {
    fun add(amount: Int): Int = value + amount
    fun touch() { safeTouches++ }
    inline fun inlineTouch(action: () -> Unit) { try { action() } finally { safeTouches++ } }
    inline suspend fun inlineSuspendTouch(action: () -> Unit) { try { action() } finally { println("inline-suspend-finally") } }
}
fun safeReceiver(present: Boolean): SafeCollectionTarget? {
    safeReceiverCalls++
    return if (present) SafeCollectionTarget(10) else null
}
fun safeArgument(): Int { safeArgumentCalls++; return 5 }

fun inlineEarly(present: Boolean): String {
    val target: SafeCollectionTarget? = if (present) SafeCollectionTarget(0) else null
    try {
        target?.inlineTouch { return "inline-early" }
        return "inline-null"
    } finally { println("inline-outer-finally") }
}
class SafeInlineGate {
    var pending: Continuation<Unit>? = null
    suspend fun await(): Unit = suspendCoroutine { pending = it }
    fun release() { pending!!.resume(Unit) }
}
class SafeInlineCompletion: Continuation<Unit> {
    override val context: CoroutineContext get() = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) { result.getOrThrow(); println("inline-complete") }
}

fun checkList(value: Any) {
    println(value is MutableList<*>)
    println(value as? MutableList<*> == null)
    try {
        val list = value as MutableList<Int>
        println("mutable")
    } catch (failure: ClassCastException) {
        println("readonly")
    }
}

private fun caseCollectionMutableTypeChecksAndRegexGroups() {
    checkList(CollectionChoice.entries)
    checkList(emptyList<Int>())
    checkList(mutableListOf(1))
    val set: Any = emptySet<Int>()
    val map: Any = emptyMap<Int, String>()
    println(set is MutableSet<*>)
    println(set as? MutableSet<*> == null)
    println(map is MutableMap<*, *>)
    println(map as? MutableMap<*, *> == null)
    println(mutableSetOf(1) is MutableSet<*>)
    println(mutableMapOf(1 to "one") is MutableMap<*, *>)
    val values = emptyMap<Int, String>()
    println(values.keys is MutableSet<*>)
    println(values.values is MutableCollection<*>)
    println(emptyList<Int>().iterator() is MutableIterator<*>)
    println(emptySet<Int>().iterator() is MutableIterator<*>)
    println(mutableListOf(1).iterator() is MutableIterator<*>)
    val absent: Any? = null
    println(absent is MutableList<*>?)
    println(absent as? MutableList<*> == null)
    val iterable: Any = mutableListOf(7)
    println(iterable is MutableIterable<*>)
    println((iterable as MutableIterable<Int>).iterator().next())
    println((iterable as? MutableIterable<Int>)?.iterator()?.next())
    println((absent as? MutableIterable<Int>)?.iterator()?.hasNext())
    println(absent as MutableList<Int>? == null)
    println(absent as MutableSet<Int>? == null)
    println(absent as MutableMap<Int, String>? == null)
    println(absent as MutableCollection<Int>? == null)
    println(absent as MutableIterator<Int>? == null)
    println(absent as MutableIterable<Int>? == null)
    try { println((absent as MutableList<Int>).size) } catch (failure: NullPointerException) { println("null list") }
    try { println((absent as MutableSet<Int>).size) } catch (failure: NullPointerException) { println("null set") }
    try { println((absent as MutableMap<Int, String>).size) } catch (failure: NullPointerException) { println("null map") }
    try { println((absent as MutableCollection<Int>).size) } catch (failure: NullPointerException) { println("null collection") }
    try { println((absent as MutableIterator<Int>).hasNext()) } catch (failure: NullPointerException) { println("null iterator") }
    try { println((absent as MutableIterable<Int>).iterator().hasNext()) } catch (failure: NullPointerException) { println("null iterable") }
    println(emptyList<Int>() == emptyList<Int>())
    println(emptySet<Int>().hashCode())
    println(emptyMap<Int, String>().hashCode())
    println(emptySet<Int>().equals(emptySet<Int>()))
    println(emptyMap<Int, String>().toString())
    val groups = Regex("(a)(b)?").find("a")!!.groups
    println(groups.toList())
    println(groups.toMutableList().size)
    println(groups.toSet().size)
    println(groups is MutableCollection<*>)
    println(groups.iterator() is MutableIterator<*>)
    println(safeReceiver(false)?.add(safeArgument()))
    println(safeReceiverCalls); println(safeArgumentCalls)
    println(safeReceiver(true)?.add(safeArgument()))
    println(safeReceiverCalls); println(safeArgumentCalls)
    println(safeReceiver(false)?.value)
    println(safeReceiver(true)?.value)
    println(safeReceiver(false)?.touch())
    println(safeReceiver(true)?.touch())
    println(safeReceiverCalls); println(safeTouches)
    safeReceiver(false)?.touch(); safeReceiver(true)?.touch()
    println(safeReceiverCalls); println(safeTouches)
    val number: Int? = 19
    val noNumber: Int? = null
    println(number?.toInt())
    println(noNumber?.toInt())
    println(number?.plus(2))
    println(noNumber?.plus(2))
    println(1?.plus(2))
    val builder: StringBuilder? = StringBuilder("abc")
    val absentBuilder: StringBuilder? = null
    println(builder?.setLength(0))
    println(builder?.length)
    println(absentBuilder?.setLength(safeArgument()))
    println(safeArgumentCalls)
    val inlinePresent: SafeCollectionTarget? = SafeCollectionTarget(0)
    val inlineAbsent: SafeCollectionTarget? = null
    println(inlinePresent?.inlineTouch { println("inline-called") })
    println(inlineAbsent?.inlineTouch { println("inline-never") })
    println(safeTouches)
    println(inlineEarly(true)); println(inlineEarly(false)); println(safeTouches)
    val gate = SafeInlineGate()
    val work: suspend () -> Unit = {
        println(inlinePresent?.inlineSuspendTouch { gate.await(); println("inline-resumed") })
        println(inlineAbsent?.inlineSuspendTouch { println("inline-never") })
    }
    work.startCoroutine(SafeInlineCompletion())
    println("inline-paused")
    gate.release()
}

fun pick(value: Int = 7): String = "i:$value"
fun pick(value: String = "s"): String = "s:$value"
fun String.suffix(value: Int = 9): String = "$this:$value"
fun primitiveBy(value: Int): Int = value + 1
fun unitBy(value: String = "unit-by") { println(value) }
class DefaultMethods {
    fun pick(value: Int = 8): String = "mi:$value"
    fun pick(value: String = "m"): String = "ms:$value"
}
class DefaultBox(val text: String, val marker: Boolean) {
    constructor(value: Int = 7): this("bi:$value", true)
    constructor(value: String = "s"): this("bs:$value", true)
}
open class Parent {
    open fun overridden(): CharSequence = "parent"
    fun inherited(value: Int): Int = value + 1
    open val text: CharSequence get() = "parent-property"
    val inheritedProperty: Int get() = 42
    private fun hidden(): Int = 0
}
interface Named { fun named(): String }
interface GenericValue<T> { fun generic(value: T): T }
class Child: Parent(), Named, GenericValue<String> {
    override fun overridden(): String = "child"
    override val text: String get() = "child-property"
    override fun named(): String = "named"
    override fun generic(value: String): String = value
}
class ParameterA { fun value(value: Int): Int = value }
class ParameterB { fun value(value: Int): Int = value }

fun namedFunction(functions: Collection<KFunction<*>>, name: String): KFunction<*> {
    var found: KFunction<*>? = null
    var count = 0
    for (function in functions) if (function.name == name) { found = function; count++ }
    if (count != 1) throw IllegalStateException("Expected one function: $name")
    return found!!
}
fun namedProperty(properties: Collection<KProperty1<Child, *>>, name: String): KProperty1<Child, *> {
    var found: KProperty1<Child, *>? = null
    var count = 0
    for (property in properties) if (property.name == name) { found = property; count++ }
    if (count != 1) throw IllegalStateException("Expected one property: $name")
    return found!!
}
fun memberCount(name: String): Int {
    var count = 0
    for (member in Child::class.members) if (member.name == name) count++
    return count
}

private fun caseReflectionOverloadedDefaultsAndInheritedContracts() {
    val intPick: (Int) -> String = ::pick
    val stringPick: (String) -> String = ::pick
    println((intPick as KFunction<*>).callBy(emptyMap<KParameter, Any?>()))
    println((stringPick as KFunction<*>).callBy(emptyMap<KParameter, Any?>()))
    val methods = DefaultMethods()
    val memberInt: (DefaultMethods, Int) -> String = DefaultMethods::pick
    val memberString: (String) -> String = methods::pick
    val member = memberInt as KFunction<*>
    println(member.callBy(mapOf(member.parameters[0] to methods)))
    println((memberString as KFunction<*>).callBy(emptyMap<KParameter, Any?>()))
    val suffix = "extension"::suffix
    println(suffix.callBy(emptyMap()))
    val intBox: (Int) -> DefaultBox = ::DefaultBox
    val stringBox: (String) -> DefaultBox = ::DefaultBox
    println(((intBox as KFunction<*>).callBy(emptyMap<KParameter, Any?>()) as DefaultBox).text)
    println(((stringBox as KFunction<*>).callBy(emptyMap<KParameter, Any?>()) as DefaultBox).text)
    println((intBox as KFunction<*>).returnType.classifier == DefaultBox::class)
    println((stringBox as KFunction<*>).returnType.isMarkedNullable)

    val child = Child()
    val functions = Child::class.memberFunctions
    println(namedFunction(functions, "inherited").call(child, 41))
    println(namedFunction(functions, "overridden").call(child))
    println(namedFunction(functions, "named").call(child))
    println(namedFunction(functions, "generic").call(child, "generic"))
    println(memberCount("hidden") != 0)
    val properties = Child::class.memberProperties
    println(namedProperty(properties, "inheritedProperty").get(child))
    println(namedProperty(properties, "text").get(child))
    println(memberCount("overridden"))
    println(memberCount("text"))
    println(memberCount("generic"))

    val a = ParameterA::value
    val b = ParameterB::value
    println(a.parameters[1] == b.parameters[1])
    println(a.parameters[1] == (ParameterA::value).parameters[1])
    try {
        a.callBy(mapOf(a.parameters[0] to ParameterA(), b.parameters[1] to 10))
    } catch (failure: IllegalArgumentException) { println("wrong parameter rejected") }
    println(a.callBy(mapOf(a.parameters[0] to ParameterA(), a.parameters[1] to 11)))
    val primitive = ::primitiveBy
    println(primitive.callBy(mapOf(primitive.parameters[0] to 11)))
    val unit = ::unitBy
    println(unit.callBy(emptyMap<KParameter, Any?>()) == Unit)
}

private fun caseIndexedValueSequencePlusAndSlice() {
    for ((i, v) in listOf("a", "b", "c").withIndex()) println("$i=$v")
    val indexed = listOf("x", "y").withIndex().iterator()
    while (indexed.hasNext()) { val iv = indexed.next(); println("${iv.index}=${iv.value}") }
    for (iv in listOf("p").withIndex()) println(iv)
    println((sequenceOf(1) + sequenceOf(2)).toList())
    println((sequenceOf(1) + 2).toList())
    println((sequenceOf(1) + listOf(2, 3)).toList())
    println((sequenceOf(1) + arrayOf(2, 3)).toList())
    println("abc".slice(1..2))
    println("hello".slice(listOf(0, 2, 4)))
    println("".slice(4..2))
}

private fun caseCharSequencePadding() {
    val b = StringBuilder("ab")
    val s: CharSequence = b
    val start = s.padStart(length = 5, padChar = 'x')
    val end = s.padEnd(length = 5)
    println("$start:${start is StringBuilder}")
    println("$end:${end is StringBuilder}")
    println(s.padStart(1)); println(s.padEnd(1)); println(s.padStart(2)); println(s.padEnd(2))
    b.append('c'); println(start); println(end); println(b)
    val empty: CharSequence = ""
    println(empty.padStart(2, '_')); println(empty.padEnd(2, '_')); println(empty.padStart(0))
    val emoji: CharSequence = "😀"
    println(emoji.padStart(3, 'x')); println(emoji.padEnd(3, 'x'))
    try { s.padStart(-1) } catch(e: IllegalArgumentException) { println(e.message) }
    try { s.padEnd(-1) } catch(e: IllegalArgumentException) { println(e.message) }
    val original = "a"
    val strStart: String = original.padStart(3)
    val strEnd: String = original.padEnd(3)
    println(strStart); println(strEnd); println(original.padStart(0) === original)
}

private class PaddingObserved(val text: String): CharSequence {
    var lengths = 0
    var reads = 0
    var slices = 0
    override val length: Int get() { lengths++; return text.length }
    override fun get(index: Int): Char { reads++; return text[index] }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        slices++
        val result = StringBuilder()
        var i = startIndex
        while (i < endIndex) { result.append(text[i]); i++ }
        return result.toString()
    }
    override fun toString(): String = "not-content"
}
private fun caseObservedCharSequencePadding() {
    val a = PaddingObserved("ab")
    val b = PaddingObserved("ab")
    val c = PaddingObserved("ab")
    val d = PaddingObserved("ab")
    val start = a.padStart(5, '_')
    val end = b.padEnd(5, '_')
    println(start); println(end)
    println("${a.lengths}:${a.reads}:${a.slices}"); println("${b.lengths}:${b.reads}:${b.slices}")
    println(c.padStart(1)); println(d.padEnd(2)); println("${c.lengths}:${c.reads}:${c.slices}"); println("${d.lengths}:${d.reads}:${d.slices}")
    if (start is StringBuilder) println(start.capacity())
    if (end is StringBuilder) println(end.capacity())
}

private fun flagPlainArray(values: Array<String>): Int = values.size
private fun flagTail(prefix: Int, vararg values: String): Int = prefix + values.size
private fun flagNonTail(vararg values: Int, suffix: String): Int = values.size + suffix.length
private fun String.flagExtension(vararg values: Int): Int = length + values.size
private class VarargFlagOwner(vararg val names: String) {
    var marker: String = "value"
    fun collect(prefix: Int, vararg values: Int): Int = prefix + values.size
}
private annotation class VarargFlagAnnotation(vararg val values: String)

private fun caseKParameterVarargMetadata() {
    fun flags(reference: KFunction<*>) = println(reference.parameters.map { it.isVararg })
    flags(::flagPlainArray)
    flags(::flagTail)
    flags(::flagNonTail)
    flags(::VarargFlagOwner)
    flags(VarargFlagOwner::collect)
    flags(VarargFlagOwner()::collect)
    flags(String::flagExtension)
    flags("x"::flagExtension)
    flags(VarargFlagOwner::marker.setter)
    flags(VarargFlagAnnotation::class.constructors.single())

    val javaCall: (ProcessBuilder, Array<out String>) -> ProcessBuilder = ProcessBuilder::command
    flags(javaCall as KFunction<*>)
}

fun main() {
    println("[char_sequence_padding]")
    caseCharSequencePadding()
    caseObservedCharSequencePadding()
    println("[m22_bundled_array_sort_by_function_references]")
    caseM22BundledArraySortByFunctionReferences()
    println("[own_char_surrogate_predicates]")
    caseOwnCharSurrogatePredicates()
    println("[own_boolean_not_member_matches_unary_not]")
    caseOwnBooleanNotMemberMatchesUnaryNot()
    println("[own_math_surface]")
    caseOwnMathSurface()
    println("[own_string_charset_callable]")
    caseOwnStringCharsetCallable()
    println("[own_char_progression_step]")
    caseOwnCharProgressionStep()
    println("[own_materialized_long_range]")
    caseOwnMaterializedLongRange()
    caseOwnLongRangeMembership()
    println("[own_primitive_range_bounds]")
    caseOwnPrimitiveRangeBounds()
    println("[bundled_triple]")
    caseBundledTriple()
    println("[own_also_receiver_and_non_local_return]")
    caseOwnAlsoReceiverAndNonLocalReturn()
    println("[own_enum_array_first_or_null_and_last_index]")
    caseOwnEnumArrayFirstOrNullAndLastIndex()
    println("[put_if_absent_reflection]")
    casePutIfAbsentReflection()
    println("[mutable_map_put_if_absent]")
    caseMutableMapPutIfAbsent()
    println("[own_collection_destructuring]")
    caseOwnCollectionDestructuring()
    println("[own_iterable_map_to_identity]")
    caseOwnIterableMapToIdentity()
    println("[own_scalar_companion_constants]")
    caseOwnScalarCompanionConstants()
    println("[precondition_control_flow]")
    casePreconditionControlFlow()
    println("[long_progression_step]")
    caseLongProgressionStep()
    println("[long_down_to]")
    caseLongDownTo()
    println("[nullable_scalar_object_methods]")
    caseNullableScalarObjectMethods()
    println("[inferred_int_range_receiver]")
    caseInferredIntRangeReceiver()
    println("[null_cast_exception_message]")
    caseNullCastExceptionMessage()
    println("[callable_reference_to_string]")
    caseCallableReferenceToString()
    println("[string_formatting_and_case_helpers]")
    caseStringFormattingAndCaseHelpers()
    println("[char_sequence_trim_characters]")
    caseCharSequenceTrimCharacters()
    println("[array_list_factory_a_b_i]")
    caseArrayListFactoryABI()
    println("[int_array_to_list]")
    caseIntArrayToList()
    println("[int_array_last_index]")
    caseIntArrayLastIndex()
    println("[reference_and_int_array_indices]")
    caseReferenceAndIntArrayIndices()
    println("[reference_array_is_empty]")
    caseReferenceArrayIsEmpty()
    println("[reference_array_to_list]")
    caseReferenceArrayToList()
    println("[int_range_iterator_a_b_i]")
    caseIntRangeIteratorABI()
    println("[collection_factory_java_class]")
    caseCollectionFactoryJavaClass()
    println("[null_literal_comparison_does_not_call_user_equals]")
    caseNullLiteralComparisonDoesNotCallUserEquals()
    println("[unsigned_floating_point_boundaries]")
    caseUnsignedFloatingPointBoundaries()
    println("[sequence_independent_iterators]")
    caseSequenceIndependentIterators()
    println("[sequence_drop_while_consumption]")
    caseSequenceDropWhileConsumption()
    println("[sequence_runtime_boundaries]")
    caseSequenceRuntimeBoundaries()
    println("[callable_reference_call_by_extension_contracts]")
    caseCallableReferenceCallByExtensionContracts()
    println("[kparameter_vararg_metadata]")
    caseKParameterVarargMetadata()
    println("[reflection_mapped_types]")
    caseReflectionMappedTypes()
    println("[reflection_invocation_failures]")
    caseReflectionInvocationFailures()
    println("[collection_mutable_type_checks_and_regex_groups]")
    caseCollectionMutableTypeChecksAndRegexGroups()
    println("[reflection_overloaded_defaults_and_inherited_contracts]")
    caseReflectionOverloadedDefaultsAndInheritedContracts()
    println("[indexed_value_sequence_plus_and_slice]")
    caseIndexedValueSequencePlusAndSlice()
    println("[own_numeric_radix_conversions]")
    caseOwnNumericRadixConversions()
    println("[own_collection_numeric_aggregates]")
    caseOwnCollectionNumericAggregates()
    println("[own_repeat]")
    caseOwnRepeat()
    println("[m17_signed_narrow_types_and_unicode]")
    caseM17SignedNarrowTypesAndUnicode()
    println("[m17_unsigned_arithmetic_conversions_and_bits]")
    caseM17UnsignedArithmeticConversionsAndBits()
    println("[m17_unsigned_arrays_boxing_generics_and_capture]")
    caseM17UnsignedArraysBoxingGenericsAndCapture()
    println("[unsigned_array_view_conversions]")
    caseUnsignedArrayViewConversions()
}

private fun ownedLongRangeOngoing(start: Long, end: Long, now: Long): Boolean = now in start..end
private fun caseOwnLongRangeMembership() {
    val start = 1518076800000L
    val end = start + 1L
    println(ownedLongRangeOngoing(start, end, start))
    println(ownedLongRangeOngoing(start, end, end))
    println(ownedLongRangeOngoing(start, end, end + 1L))
    println(ownedLongRangeOngoing(end, start, start))
}
