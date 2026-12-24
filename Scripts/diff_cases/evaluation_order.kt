// DIFF_EXPECT_STDERR_EMPTY
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.isDistantFuture
import kotlin.time.isDistantPast
import kotlin.experimental.and as bitAnd
import kotlin.experimental.or as bitOr
import kotlin.experimental.xor as bitXor
import kotlin.experimental.inv as bitInv

private fun caseBitwiseOperatorCallDerivedOperand() {
    val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    val value = alphabet.indexOf('Z') // 25, only knowable at runtime

    println(0 or value)
    println(value or 0)
    println(63 and value)
    println(value and 63)
    println(0 xor value)
    println(value xor 0)
    println(1 shl (value and 4))
    println(1024 shr (value and 4))
    println(-1 ushr (value and 4))

    val valueL = value.toLong()
    println(0L or valueL)
    println(valueL or 0L)
    println(63L and valueL)
    println(valueL and 63L)
    println(0L xor valueL)
    println(valueL xor 0L)
}

private infix fun Byte.and(other: Byte): Byte = 42
private infix fun Byte.or(other: Byte): Byte = 43
private infix fun Byte.xor(other: Byte): Byte = 44
private fun Byte.inv(): Byte = 45
private infix fun Short.and(other: Short): String = "short and"
private infix fun Short.or(other: Short): String = "short or"
private infix fun Short.xor(other: Short): String = "short xor"
private fun Short.inv(): String = "short inv"

private fun caseScopedByteShortBitwiseExtensions() {
    val b: Byte = 0x5A
    val mask: Byte = 0x0F
    val s: Short = 0x1234
    val wideMask: Short = 0xFF
    println(b and mask)
    println(b.or(mask))
    println(b.xor(mask))
    println(b.inv())
    println(s and wideMask)
    println(s.or(wideMask))
    println(s.xor(wideMask))
    println(s.inv())
    println(b bitAnd mask)
    println(b.bitOr(mask))
    println(b.bitXor(mask))
    println(b.bitInv())
    println(s bitAnd wideMask)
    println(s.bitOr(wideMask))
    println(s.bitXor(wideMask))
    println(s.bitInv())

    val nb: Byte? = b
    val ns: Short? = s
    println(nb?.and(mask))
    println(nb?.or(mask))
    println(nb?.xor(mask))
    println(nb?.inv())
    println(ns?.and(wideMask))
    println(ns?.or(wideMask))
    println(ns?.xor(wideMask))
    println(ns?.inv())
    println(nb?.bitAnd(mask))
    println(nb?.bitInv())
    println(ns?.bitOr(wideMask))
    println(ns?.bitInv())

    var calls: Int = 0
    fun operand(): Byte { calls += 1; return mask }
    val absent: Byte? = null
    println(absent?.and(operand()))
    println(absent?.bitAnd(operand()))
    println(absent?.inv())
    println(absent?.bitInv())
    println(calls)
}

private fun caseBitwiseOrAccumulatorLoop() {
    val alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    val source = "SGVsbG8="
    var buffer = 0
    var bitsCollected = 0
    var i = 0
    while (i < source.length) {
        val c = source[i]
        if (c == '=') {
            i += 1
            continue
        }
        val value = alphabet.indexOf(c)
        buffer = (buffer shl 6) or value
        bitsCollected += 6
        if (bitsCollected >= 8) {
            bitsCollected -= 8
            println((buffer shr bitsCollected) and 0xFF)
        }
        i += 1
    }
}

private class EvaluationBox(initial: Int) {
    val events = mutableListOf<String>()
    var value = initial
        get() {
            events += "get"
            return field
        }
        set(newValue) {
            events += "set:$newValue"
            field = newValue
        }
}

private class Fahrenheit(initial: Double) {
    var celsius = initial
    var value: Double
        get() = celsius * 9 / 5 + 32
        set(newValue) {
            celsius = (newValue - 32) * 5 / 9
        }
}

fun caseCompoundAssignmentEvaluationOrder(): String {
    val box = EvaluationBox(2)
    var receiverCalls = 0
    fun receiver(): EvaluationBox {
        receiverCalls += 1
        box.events += "receiver"
        return box
    }

    receiver().value += run {
        box.events += "rhs"
        box.value = 10
        3
    }
    val value = box.value
    return "$receiverCalls|$value|${box.events.joinToString(",")}"
}

fun caseCustomGetterSetterRead(): String {
    val temperature = Fahrenheit(37.0)
    val before = temperature.value
    temperature.value = 212.0
    return "$before|${temperature.celsius}|${temperature.value}"
}

fun caseElvisFallbackShortCircuit(): String {
    var fallbackCalls = 0
    fun fallback(): String {
        fallbackCalls++
        return "fallback"
    }
    val present: String? = "value"
    val absent: String? = null
    val first = present ?: fallback()
    val second = absent ?: fallback()
    return "$first|$second|$fallbackCalls"
}

private fun caseIndexedCompoundMixedFloating() {
    val doubles = doubleArrayOf(2.5)
    val floats = arrayOf(2.5f)
    val count = 3
    doubles[0] += count
    floats[0] *= count.toLong()
    println(doubles[0])
    println(floats[0])
    doubles[0]++
    println(doubles[0])
}

var holder = ""

var globalA: A = A(-1)
    get(): A {
        holder += "getA"
        return field
    }

class A(val p: Int) {
    var prop = this

    operator fun inc(): A {
        return A(p + 1)
    }
}

fun box(): String {
    var a = A(1)
    ++a
    if (a.p != 2) return "fail 1: ${a.p} $holder"

    globalA = A(1)
    ++(globalA.prop)

    val holderValue = holder
    if (globalA.p != 1 || globalA.prop.p != 2 || holderValue != "getA") {
        return "fail 2: ${globalA.p} ${globalA.prop.p} $holderValue"
    }
    return "OK"
}

private fun caseMeasureNanoTimeReturnsNonNegativeLong() {
    val elapsed = kotlin.system.measureNanoTime {
        var sum = 0L
        for (i in 1..100) sum += i
    }
    println(elapsed >= 0)
}

private fun caseMeasureNanoTimeBlockBodyExecutes() {
    var executed = false
    val elapsed = kotlin.system.measureNanoTime {
        executed = true
    }
    println(executed)
    println(elapsed >= 0)
}

private fun caseMeasureNanoTimeSideEffectsAreVisible() {
    var counter = 0
    kotlin.system.measureNanoTime {
        counter += 1
        counter += 1
        counter += 1
    }
    println(counter)
}

private fun caseMeasureNanoTimeNestedCalls() {
    val outer = kotlin.system.measureNanoTime {
        val inner = kotlin.system.measureNanoTime {
            var x = 0
            for (i in 1..10) x += i
        }
        println(inner >= 0)
    }
    println(outer >= 0)
}

private fun caseTypedBlockGetterIncrement() {
    println("[typed_block_getter_increment]")
    println(box())
}

val allDone get(): Boolean { return true }

fun pass(value: Boolean): Boolean = value

private fun caseBlockGetterIndependentType() {
    println("[block_getter_independent_type]")
    if (allDone) println("if")
    println(allDone)
    val inferred = allDone
    println(inferred)
    println(pass(allDone))
    println(!allDone)
    println(allDone.toString())
    println(allDone as Boolean)
    println(allDone as Any)
}

private fun caseMeasureTimeMillisBlockBodyExecutes() {
    var executed = false
    val elapsed = kotlin.system.measureTimeMillis {
        executed = true
    }
    println(executed)
    println(elapsed >= 0)
}

private fun caseMeasureTimeMillisNestedCalls() {
    val outer = kotlin.system.measureTimeMillis {
        val inner = kotlin.system.measureTimeMillis {
            var x = 0
            for (i in 1..10) x += i
        }
        println(inner >= 0)
    }
    println(outer >= 0)
}

private fun throwMeasureTimeMillisFixture() {
    throw IllegalStateException("boom")
}

private fun caseMeasureTimeMillisPropagatesExceptionFromBlock() {
    try {
        kotlin.system.measureTimeMillis(::throwMeasureTimeMillisFixture)
        println("not reached")
    } catch (e: IllegalStateException) {
        println("caught " + e.message)
    }
    try {
        kotlin.system.measureTimeMillis { throw IllegalStateException("lambda") }
    } catch (e: IllegalStateException) {
        println("caught " + e.message)
    }
}

private fun caseMeasureTimeMillisReturnsNonNegativeLong() {
    val elapsed = kotlin.system.measureTimeMillis {
        var sum = 0L
        for (i in 1..100) sum += i
    }
    println(elapsed >= 0)
}

private fun caseMeasureTimeMillisSideEffectsAreVisible() {
    var counter = 0
    kotlin.system.measureTimeMillis {
        counter += 1
        counter += 1
        counter += 1
    }
    println(counter)
}

fun combine(a: Int, b: Int): String = "$a,$b"

fun returnBeforeFinally(): Int {
    var n = 10
    try {
        return +n
    } finally {
        n = 20
    }
}

private fun caseUnaryPlusLocalSnapshot() {
    println("[unary_plus_local_snapshot]")
    var n = 10
    val saved = +n
    n = 20
    println(saved)

    n = 10
    println(+n + n++)

    println(returnBeforeFinally())

    val m = 10
    var mutableSaved = +m
    mutableSaved = 20
    println(m)

    var p = 10
    println(combine(+p, p++))
}

// KUU-2307 regression, based on the Kotlin compiler ObjectReceiverProbebox fixture below.
// Upstream: https://github.com/JetBrains/kotlin/blob/679366a83f99851b42f64795f10ed803ff011c73/compiler/testData/codegen/ObjectReceiverProbebox/jvmStatic/propertyAccess.kt
// Upstream SHA-256: fa5008060ba54bde3b72baa5b0f6192520cd530bda7c1cb4bc1aabb92488672d

private var ObjectReceiverProbetouches = 0
private object ObjectReceiverProbeC { val x = 42 }
private fun receiver(): ObjectReceiverProbeC { ObjectReceiverProbetouches += 1; return ObjectReceiverProbeC }
private fun ObjectReceiverProbereceiverRead(): String {
    val value = receiver().x
    return "$value:$ObjectReceiverProbetouches"
}
private fun ObjectReceiverProbereceiverReadControl(): String {
    receiver()
    val value = ObjectReceiverProbeC.x
    return "$value:$ObjectReceiverProbetouches"
}

private var ObjectReceiverProbeholder = ""

private fun getA(): ObjectReceiverProbeA {
    ObjectReceiverProbeholder += "getA()"
    return ObjectReceiverProbeA
}

private object ObjectReceiverProbeA {
    val bare = 7
    fun readBare(): Int = bare

    @JvmStatic var a: Int = 1

    var b: Int = 1
        @JvmStatic get

    var c: Int = 1
        @JvmStatic set
}

private fun ObjectReceiverProbebox(): String {
    if (ObjectReceiverProbereceiverRead() != "42:1") return "fail stored receiver: $ObjectReceiverProbetouches"
    ObjectReceiverProbetouches = 0
    if (ObjectReceiverProbereceiverReadControl() != "42:1") return "fail stored receiver control: $ObjectReceiverProbetouches"
    if (ObjectReceiverProbeA.readBare() != 7) return "fail bare property read"

    if (getA().a != 1 || ObjectReceiverProbeholder != "getA()") return "fail 1: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""

    if (getA().b != 1 || ObjectReceiverProbeholder != "getA()") return "fail 2: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""
    if (getA().c != 1 || ObjectReceiverProbeholder != "getA()") return "fail 3: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""

    getA().a = 2
    if (getA().a != 2 || ObjectReceiverProbeholder != "getA()getA()") return "fail 1: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""

    getA().b = 2
    if (getA().b != 2 || ObjectReceiverProbeholder != "getA()getA()") return "fail 2: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""

    getA().c = 2
    if (getA().c != 2 || ObjectReceiverProbeholder != "getA()getA()") return "fail 3: $ObjectReceiverProbeholder"
    ObjectReceiverProbeholder = ""

    return "OK"
}

private fun caseObjectPropertyReceiver() { print(ObjectReceiverProbebox()) }

// KUU-2934: qualified compound assignments must invoke the selected operator.
private var assignmentProbeLog = ""

private class AssignmentProbeA(p: String) {
    var pp = p

    init {
        assignmentProbeLog += "init($p);"
    }
}

private operator fun AssignmentProbeA.plusAssign(s: String) {
    pp += s
    assignmentProbeLog += "pp = $pp;"
}

private class AssignmentProbeD {
    val a = AssignmentProbeA("D")
}

private object AssignmentProbeE {
    val t = AssignmentProbeA("E")
}

private fun assignmentProbeBox(): String {
    assignmentProbeLog = ""
    val d = AssignmentProbeD()
    d.a += "foo"

    if (assignmentProbeLog != "init(D);pp = Dfoo;") return "1: assignmentProbeLog = \"$assignmentProbeLog\""

    assignmentProbeLog = ""
    AssignmentProbeE.t += "ET"

    if (assignmentProbeLog != "init(E);pp = EET;") return "2: assignmentProbeLog = \"$assignmentProbeLog\""

    assignmentProbeLog = ""
    val c = object { val b = object { val a = AssignmentProbeA("xcv") } }
    c.b.a += "eee"

    if (assignmentProbeLog != "init(xcv);pp = xcveee;") return "3: assignmentProbeLog = \"$assignmentProbeLog\""

    val b = object { val a = AssignmentProbeA("qwe") }
    b.a.pp += "ui"

    if (b.a.pp != "qweui") return "4: b.a.pp = \"${b.a.pp}\""

    return "OK"
}

// Explicit object receivers and bare assignments must share accessor backing fields.
private var backingFieldReceiverCalls = 0

private object BackingFieldValues {
    var annotatedGetter: Int = 1
        @JvmStatic get
    var annotatedSetter: Int = 1
        @JvmStatic set
    @JvmStatic var annotatedProperty: Int = 1
    var plain: Int = 1
    var setterCalls = 0
    var custom: Int = 1
        set(value) {
            setterCalls += 1
            field = value + 1
        }
    var nullable: Int? = null
        @JvmStatic get
    var computed: Int = 1
        get() = field + 1

    fun writeGetter(value: Int) { annotatedGetter = value }
}

private fun backingFieldReceiver(): BackingFieldValues {
    backingFieldReceiverCalls += 1
    return BackingFieldValues
}

private fun caseObjectAccessorBackingFields() {
    backingFieldReceiver().annotatedGetter = 2
    println("getter=${backingFieldReceiver().annotatedGetter}:$backingFieldReceiverCalls")
    backingFieldReceiver().annotatedSetter = 2
    println("setter=${backingFieldReceiver().annotatedSetter}:$backingFieldReceiverCalls")
    backingFieldReceiver().annotatedProperty = 2
    println("property=${backingFieldReceiver().annotatedProperty}:$backingFieldReceiverCalls")
    backingFieldReceiver().plain = 2
    println("plain=${backingFieldReceiver().plain}:$backingFieldReceiverCalls")
    backingFieldReceiver().custom = 2
    println("custom=${backingFieldReceiver().custom}:${BackingFieldValues.setterCalls}:$backingFieldReceiverCalls")
    backingFieldReceiver().nullable = 2
    println("nullable=${backingFieldReceiver().nullable}:$backingFieldReceiverCalls")
    backingFieldReceiver().nullable = null
    println("nullableNull=${backingFieldReceiver().nullable == null}:$backingFieldReceiverCalls")
    BackingFieldValues.writeGetter(3)
    println("bare=${BackingFieldValues.annotatedGetter}:$backingFieldReceiverCalls")
    backingFieldReceiver().annotatedGetter += 2
    println("compoundGetter=${backingFieldReceiver().annotatedGetter}:$backingFieldReceiverCalls")
    backingFieldReceiver().annotatedSetter += 2
    println("compoundSetter=${backingFieldReceiver().annotatedSetter}:$backingFieldReceiverCalls")
    backingFieldReceiver().plain += 2
    println("compoundPlain=${backingFieldReceiver().plain}:$backingFieldReceiverCalls")
    backingFieldReceiver().custom += 2
    println("compoundCustom=${backingFieldReceiver().custom}:${BackingFieldValues.setterCalls}:$backingFieldReceiverCalls")
    backingFieldReceiver().computed = 2
    println("computed=${backingFieldReceiver().computed}:$backingFieldReceiverCalls")
    backingFieldReceiver().computed += 2
    println("compoundComputed=${backingFieldReceiver().computed}:$backingFieldReceiverCalls")
}

// KUU-2001: Inapplicable members must not hide operator get extensions.

private data class IndexedGetPoint(val x: Int, val y: Int)
private data class IndexedGetConcretePoint(val x: Int, val y: Int)
private data class IndexedGetVertex<T>(val value: T)

private operator fun <T> List<List<T>>.get(at: IndexedGetPoint): T = this[at.y][at.x]
private operator fun List<List<Int>>.get(at: IndexedGetConcretePoint): Int = this[at.y][at.x]
private fun <T> List<List<T>>.at(at: IndexedGetPoint): T = this[at.y][at.x]

private class IndexedGetSlots {
    operator fun get(index: Int): Int = index + 10
}
private operator fun IndexedGetSlots.get(index: Int): Int = index + 100
private operator fun IndexedGetSlots.get(index: String): Int = index.length + 20
private operator fun IndexedGetSlots.get(x: Int, y: Int): Int = x + y + 30

private class IndexedGetLiteralSlots {
    operator fun get(index: String): Long = 0L
}
private operator fun IndexedGetLiteralSlots.get(index: Long): Long = index + 40L

private class IndexedGetNullableLiteralSlots {
    operator fun get(index: String): Boolean = false
}
private operator fun IndexedGetNullableLiteralSlots.get(index: Long?): Boolean = index != null

private fun <T> indexedLookup(vertices: Map<IndexedGetVertex<T>, Int>, key: IndexedGetVertex<T>?): Int? = vertices[key]

private fun caseIndexedGetExtensionApplicability() {
    val relations = mapOf('(' to ')')
    val missing: Char? = null
    val present: Char? = '('
    println(relations[missing])
    println(relations[present])
    println(relations['('])
    println(relations.get(missing))
    val mutable = mutableMapOf('(' to ')')
    println(mutable[missing])
    println(mutable[present])
    val vertices = mapOf(IndexedGetVertex(1) to 42)
    println(indexedLookup(vertices, null))
    println(indexedLookup(vertices, IndexedGetVertex(1)))
    val grid = listOf(listOf(7))
    println(2 + grid[IndexedGetPoint(0, 0)])
    println(2 + grid.get(IndexedGetPoint(0, 0)))
    println(2 + grid.at(IndexedGetPoint(0, 0)))
    println(2 + grid[IndexedGetConcretePoint(0, 0)])
    println(2 + grid.get(IndexedGetConcretePoint(0, 0)))
    println(grid[0][0])
    val slots = IndexedGetSlots()
    println(slots[1])
    println(slots["abc"])
    println(slots[1, 2])
    println(IndexedGetLiteralSlots()[1])
    println(IndexedGetNullableLiteralSlots()[0])
}

// KUU-2075: Multi-index operators must call the selected overload.

private operator fun Array<String>.get(a: Int, b: Int) = this[a + b]
private operator fun Array<String>.set(a: Int, b: Int, value: String) { this[a + b] = value }
private operator fun <T> List<T>.get(a: Int, b: Int): T = this[a + b]
private operator fun <T> MutableList<T>.set(a: Int, b: Int, value: T) { this[a + b] = value }
private operator fun IntArray.get(a: Int, b: Int): Int = this[a + b]
private operator fun IntArray.set(a: Int, b: Int, value: Int) { this[a + b] = value }

private fun caseMultiIndexGetSet() {
    // Preserve the issue's exact Array-constructor reproducer.
    val s = Array(1){""}; println(s[0,0])
    val strings = arrayOf("a", "b", "c")
    println(strings[1,1])
    strings[0,1] = "B"
    println(strings[1])
    println(strings.get(0,1))
    strings.set(1,1,"C")
    println(strings[1,1])
    val list = mutableListOf("d", "e", "f")
    println(list[1,1])
    list[0,1] = "E"
    println(list[0,1])
    val ints = intArrayOf(10,20,30)
    println(ints[1,1])
    ints[0,1] = 21
    println(ints[0,1])
}

private fun caseObjectQualifiedCompoundAssignment() {
    println(assignmentProbeBox())
}

fun main() {
    caseNonNullIdentityNullFold()
    println("[object_qualified_compound_assignment]")
    caseObjectQualifiedCompoundAssignment()
    println("[bitwise_operator_call_derived_operand]")
    caseBitwiseOperatorCallDerivedOperand()
    caseTypedBlockGetterIncrement()
    caseBlockGetterIndependentType()
    println("[object_accessor_backing_field_assignment]")
    caseObjectAccessorBackingFields()
    println("[indexed_get_extension_applicability]")
    caseIndexedGetExtensionApplicability()
    println("[multi_index_get_set]")
    caseMultiIndexGetSet()
    caseUnaryPlusLocalSnapshot()
    println("[measure_nano_time_nonnegative]")
    caseMeasureNanoTimeReturnsNonNegativeLong()
    println("[measure_nano_time_block_executes]")
    caseMeasureNanoTimeBlockBodyExecutes()
    println("[measure_nano_time_side_effects]")
    caseMeasureNanoTimeSideEffectsAreVisible()
    println("[measure_nano_time_nested_calls]")
    caseMeasureNanoTimeNestedCalls()
    println("[bitwise_or_accumulator_loop]")
    caseBitwiseOrAccumulatorLoop()
    println("[scoped_byte_short_bitwise_extensions]")
    caseScopedByteShortBitwiseExtensions()
    println("[compound_assignment_order] ${caseCompoundAssignmentEvaluationOrder()}")
    println("[CombinedMillisNanoTimeCompatibility]")
    caseCombinedMillisNanoTimeCompatibility()
    println("[TimedValueDurationAndInstantBoundaries]")
    caseTimedValueDurationAndInstantBoundaries()
    println("[object_property_receiver_evaluation]")
    caseObjectPropertyReceiver()
    println()
    println("[custom_getter_setter] ${caseCustomGetterSetterRead()}")
    println("[elvis_fallback_short_circuit] ${caseElvisFallbackShortCircuit()}")
    println("[indexed_compound_mixed_floating]")
    caseIndexedCompoundMixedFloating()
    caseIndexedMixedArithmetic()
    println("[MeasureTimeMillisBlockBodyExecutes]")
    caseMeasureTimeMillisBlockBodyExecutes()
    println("[MeasureTimeMillisNestedCalls]")
    caseMeasureTimeMillisNestedCalls()
    println("[MeasureTimeMillisPropagatesExceptionFromBlock]")
    caseMeasureTimeMillisPropagatesExceptionFromBlock()
    println("[MeasureTimeMillisReturnsNonNegativeLong]")
    caseMeasureTimeMillisReturnsNonNegativeLong()
    println("[MeasureTimeMillisSideEffectsAreVisible]")
    caseMeasureTimeMillisSideEffectsAreVisible()
}

private fun caseCombinedMillisNanoTimeCompatibility() {
    var count = 0
    val millis = kotlin.system.measureTimeMillis { count += 1 }
    val nanos = kotlin.system.measureNanoTime { count += 2 }
    println(millis >= 0)
    println(nanos >= 0)
    println(count)
}

private fun caseTimedValueDurationAndInstantBoundaries() {
    val measured = kotlin.time.measureTimedValue {
        40 + 2
    }
    println(measured.value)
    println(measured.duration.isPositive())

    val negative = (-5).seconds
    println(negative.inWholeSeconds)
    println(negative.isNegative())

    val epoch = kotlin.time.Instant.fromEpochMilliseconds(0L)
    val later = epoch + 1500.milliseconds
    println(later.epochSeconds)
    println(later.nanosecondsOfSecond)

    val earlier = later - 2.seconds
    println(earlier.epochSeconds)
    println(earlier.nanosecondsOfSecond)

    println(epoch.isDistantPast)
    println(epoch.isDistantFuture)
    println(kotlin.time.Instant.fromEpochMilliseconds(-3217862419200001L).isDistantPast)
    println(kotlin.time.Instant.fromEpochMilliseconds(-3217862419200000L).isDistantPast)
    println(kotlin.time.Instant.fromEpochMilliseconds(3093527980800000L).isDistantFuture)
    println(kotlin.time.Instant.fromEpochMilliseconds(3093527980799999L).isDistantFuture)
}

private class LoweredSlots(private val trace: MutableList<String>) {
    private var value = 2.5
    operator fun get(index: Int): Double {
        trace.add("get:$index")
        return value
    }
    operator fun set(index: Int, updated: Double) {
        trace.add("set:$index:$updated")
        value = updated
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseIndexedMixedArithmetic() {
    val trace = mutableListOf<String>()
    val slots = LoweredSlots(trace)
    fun receiver(): LoweredSlots {
        trace.add("receiver")
        return slots
    }
    fun index(): Int {
        trace.add("index")
        return 3
    }
    fun operand(): Float {
        trace.add("operand")
        return 1.5f
    }
    receiver()[index()] *= operand()
    println("[indexed_custom_multiply] ${trace.joinToString(",")}")

    val doubles = doubleArrayOf(2.5)
    val floats = arrayOf(1.5f)
    val int = 3
    val long = 5L
    doubles[0] += int
    floats[0] *= long
    val previousDouble = doubles[0]++
    println("[indexed_mixed_arrays] $previousDouble:${doubles[0]}:${floats[0]}")

    val unsigned = uintArrayOf(UInt.MAX_VALUE)
    val bytes = byteArrayOf(Byte.MAX_VALUE)
    unsigned[0] /= 2u
    val quotient = unsigned[0]
    unsigned[0] %= 3u
    val previousByte = bytes[0]++
    println("[increment_decrement_in_expression_position]")
    caseIncrementDecrementInExpressionPosition()
    println("[user_defined_increment_decrement_uses_operator_functions]")
    caseUserDefinedIncrementDecrementUsesOperatorFunctions()
    println("[local_initialized_from_variable_snapshots_value]")
    caseLocalInitializedFromVariableSnapshotsValue()
    println("[indexed_unsigned_and_byte] $quotient:${unsigned[0]}:$previousByte:${bytes[0]}")
    println("[increment_decrement_extension_operator_with_default_argument]")
    caseIncrementDecrementExtensionOperatorWithDefaultArgument()
    println("[increment_decrement_local_operator_capturing_default_argument]")
    caseIncrementDecrementLocalOperatorCapturingDefaultArgument()
    println("[increment_decrement_writes_back_nullable_smartcast_values]")
    caseIncrementDecrementWritesBackNullableSmartcastValues()
    println("[indexed_prefix_and_postfix_evaluate_target_and_virtual_operator_once]")
    caseIndexedPrefixAndPostfixEvaluateTargetAndVirtualOperatorOnce()
    println("[postfix_increment_passes_captures_to_local_extension_operator]")
    casePostfixIncrementPassesCapturesToLocalExtensionOperator()
    println("[user_defined_iterator_over_instance_field_collection]")
    caseUserDefinedIteratorOverInstanceFieldCollection()
    println("[user_defined_iterator_over_instance_field_int_array]")
    caseUserDefinedIteratorOverInstanceFieldIntArray()
}

private class IncDecFixtureCounter {
    var value = 0
    fun postfix(): Int = value++
    fun prefix(): Int = --value
}

private fun caseIncrementDecrementInExpressionPosition() {
    var i = 0
    val a = arrayOf(10, 20, 30)
    println("read=" + a[i++] + " i=" + i)
    println("post=" + i++ + " i=" + i)
    println("pre=" + ++i + " i=" + i)
    println("dec=" + i-- + " i=" + i)

    val counter = IncDecFixtureCounter()
    println("cpost=" + counter.postfix() + " value=" + counter.value)
    println("cpre=" + counter.prefix() + " value=" + counter.value)
}

private class IncDecFixtureVec(val x: Int) {
    operator fun inc(): IncDecFixtureVec = IncDecFixtureVec(x + 1)
    operator fun dec(): IncDecFixtureVec = IncDecFixtureVec(x - 1)
    override fun toString(): String = "V$x"
}

private fun caseUserDefinedIncrementDecrementUsesOperatorFunctions() {
    var w = IncDecFixtureVec(1)
    w++
    println(w)
    ++w
    println(w)
    w--
    println(w)
    val u = w++
    println("$u $w")
    val t = --w
    println("$t $w")
}

private fun caseLocalInitializedFromVariableSnapshotsValue() {
    var source = 1
    val snapshot = source
    source += 41
    println("snapshot=" + snapshot + " source=" + source)

    var text = "x"
    val copied = text
    text += "y"
    println("copied=" + copied + " text=" + text)
}

private var incDecGlobalDefaultResult = "fail"

private class IncDecGlobalDefaultFixture

private operator fun IncDecGlobalDefaultFixture.inc(s: String = "OK"): IncDecGlobalDefaultFixture { incDecGlobalDefaultResult = s; return this }
private operator fun IncDecGlobalDefaultFixture.dec(s: String = "KO"): IncDecGlobalDefaultFixture { incDecGlobalDefaultResult = s; return this }

private fun caseIncrementDecrementExtensionOperatorWithDefaultArgument() {
    var a = IncDecGlobalDefaultFixture()
    a++
    ++a
    println(incDecGlobalDefaultResult)
    a--
    --a
    println(incDecGlobalDefaultResult)
}

private var incDecLocalDefaultResult = "fail"

private class IncDecLocalDefaultFixture

private fun caseIncrementDecrementLocalOperatorCapturingDefaultArgument() {
    val tag = "OK"
    operator fun IncDecLocalDefaultFixture.inc(s: String = tag): IncDecLocalDefaultFixture { incDecLocalDefaultResult = s; return this }
    var a = IncDecLocalDefaultFixture()
    a++
    println(incDecLocalDefaultResult)
}

private class FloatCounter(initial: Float) {
    private var raw = initial
    var value: Float
        get() = raw
        set(newValue) { raw = newValue }
}

private fun caseIncrementDecrementWritesBackNullableSmartcastValues() {
    var i: Int?
    i = 10
    val oldI = i++
    println("int=$oldI/$i")

    var statementByte: Byte? = 0
    if (statementByte != null) statementByte--
    println("statement-byte=$statementByte")

    var byte: Byte? = 0
    if (byte != null) {
        val oldByte = byte--
        println("byte=$oldByte/$byte")
    }

    var float: Float? = 1.0f
    if (float != null) {
        val oldFloat = float++
        println("float=$oldFloat/$float")
    }

    var prefix: Byte? = 1
    if (prefix != null) {
        val newPrefix = ++prefix
        println("prefix=$newPrefix/$prefix")
    }

    val values = mutableListOf(2)
    values[0]--
    println("element=${values[0]}")

    val counter = FloatCounter(1.0f)
    val oldProperty = counter.value++
    println("property=$oldProperty/${counter.value}")
}

private open class Counter(val value: Int) {
    open operator fun inc(): Counter = Counter(-1)
    open operator fun dec(): Counter = Counter(-1)
}

private class StepCounter(value: Int) : Counter(value) {
    override fun inc(): Counter {
        println("inc")
        return StepCounter(value + 3)
    }
    override fun dec(): Counter {
        println("dec")
        return StepCounter(value - 2)
    }
}

private fun getArray(values: Array<Counter>): Array<Counter> {
    println("array")
    return values
}

private fun getIndex(): Int {
    println("index")
    return 0
}

private fun caseIndexedPrefixAndPostfixEvaluateTargetAndVirtualOperatorOnce() {
    val values = arrayOf<Counter>(StepCounter(10))
    val old = getArray(values)[getIndex()]++
    println("post=${old.value}/${values[0].value}")
    val new = --getArray(values)[getIndex()]
    println("pre=${new.value}/${values[0].value}")
}

private fun incDecLocalCaptureBox(): String {
    val sb = StringBuilder()
    operator fun String.inc(): String {
        sb.append(this)
        return this
    }
    var s = "A"
    s++
    return sb.toString()!!
}

private fun casePostfixIncrementPassesCapturesToLocalExtensionOperator() { println(incDecLocalCaptureBox()) }

private class Entry(val first: Int, val second: Int)

private class EntryIterator(private val values: MutableList<Entry>) {
    private var index = 0
    operator fun hasNext(): Boolean = index < values.size
    operator fun next(): Entry = values[index++]
}

private class EntryBag(private val values: MutableList<Entry>) {
    operator fun iterator(): EntryIterator = EntryIterator(values)
}

private fun caseUserDefinedIteratorOverInstanceFieldCollection() {
    val bag = EntryBag(mutableListOf(Entry(1, 2), Entry(3, 4), Entry(5, 6)))
    val entries = bag.iterator()
    var sum = 0
    while (entries.hasNext()) {
        val e = entries.next()
        sum += e.first + e.second
    }
    println("manual=" + sum)

    var forSum = 0
    for (e in EntryBag(mutableListOf(Entry(1, 2), Entry(3, 4)))) {
        forSum += e.first + e.second
    }
    println("forin=" + forSum)
}

private class IntArrayIterator(private val values: IntArray) {
    private var index = 0
    operator fun hasNext(): Boolean = index < values.size
    operator fun next(): Int = values[index++]
}

private class IntArrayBag(private val values: IntArray) {
    operator fun iterator(): IntArrayIterator = IntArrayIterator(values)
}

private fun caseUserDefinedIteratorOverInstanceFieldIntArray() {
    var sum = 0
    for (v in IntArrayBag(intArrayOf(1, 2, 3, 4))) {
        sum += v
    }
    println("intarray=" + sum)
}


private class IdentityNullFoldBox
private var identityNullFoldCalls = 0
private fun createIdentityNullFoldBox(): IdentityNullFoldBox { identityNullFoldCalls++; return IdentityNullFoldBox() }

private fun caseNonNullIdentityNullFold() {
    identityNullFoldCalls = 0
    println(createIdentityNullFoldBox() !== null)
    println(null !== createIdentityNullFoldBox())
    println(createIdentityNullFoldBox() === null)
    println(null === createIdentityNullFoldBox())
    println(identityNullFoldCalls)
    val present: IdentityNullFoldBox? = IdentityNullFoldBox()
    val absent: IdentityNullFoldBox? = null
    println(present !== null)
    println(present === null)
    println(absent !== null)
    println(absent === null)
    println(createIdentityNullFoldBox() != null)
    println(createIdentityNullFoldBox() == null)
    println(identityNullFoldCalls)
}
