// DIFF_EXPECT_STDERR_EMPTY
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.isDistantFuture
import kotlin.time.isDistantPast
import kotlin.time.measureTimedValue
import kotlin.time.measureTime
import kotlin.experimental.and as bitAnd
import kotlin.experimental.or as bitOr
import kotlin.experimental.xor as bitXor
import kotlin.experimental.inv as bitInv
import kotlin.time.Duration
import kotlin.time.TestTimeSource
import kotlin.time.TimeMark
import kotlin.time.TimeSource
import kotlin.time.measureTime

// Pinned JetBrains Kotlin testData plus the KUU-2337 minimal reproduction.
private fun Long.prefixNotId() = this

private fun String.prefixNotDrop2() = if (length >= 2) subSequence(2, length) else null

private fun String.prefixNotAnyLength(): Any = length
private fun prefixNotDoSimple(s: String?) = s?.length == 3

private fun prefixNotDoLongReceiver(x: Long) = x?.prefixNotId() == 3L

private fun prefixNotDoChain(s: String?) = s?.prefixNotDrop2()?.length == 1

private fun prefixNotDoIf(s: String?) =

if (s?.length == 1) "A" else "B"

private fun prefixNotDoCmpWithAny(s: String?) =

s?.prefixNotAnyLength() == 3

private fun prefixNotDoIfNot(s: String?) =

if (!(s?.length == 1)) "A" else "B"

private fun prefixNotDoIfNotNot(s: String?) =

if (!!(s?.length == 1)) "A" else "B"

private fun prefixNotBox(): String = when {

prefixNotDoSimple(null) -> "failed 1"

prefixNotDoSimple("1") -> "failed 2"

!prefixNotDoSimple("123") -> "failed 3"
prefixNotDoLongReceiver(2L) -> "failed 4"

!prefixNotDoLongReceiver(3L) -> "failed 5"

prefixNotDoChain(null) -> "failed 6"

prefixNotDoChain("1") -> "failed 7"

!prefixNotDoChain("123") -> "failed 7"

prefixNotDoIf("1") != "A" -> "failed 8"

prefixNotDoIf("123") != "B" -> "failed 9"

prefixNotDoIf(null) != "B" -> "failed 10"

prefixNotDoCmpWithAny(null) -> "failed 11"

prefixNotDoCmpWithAny("1") -> "failed 12"

!prefixNotDoCmpWithAny("123") -> "failed 13"

prefixNotDoIfNot("1") != "B" -> "failed 8"

prefixNotDoIfNot("123") != "A" -> "failed 9"

prefixNotDoIfNot(null) != "A" -> "failed 10"

prefixNotDoIfNotNot("1") != "A" -> "failed 8"
prefixNotDoIfNotNot("123") != "B" -> "failed 9"

prefixNotDoIfNotNot(null) != "B" -> "failed 10"

else -> "OK"

}

private fun prefixNotBoxMin(): String = if (!!true) "OK" else "FAIL"
private fun prefixNotBoxNested(): String = if (!(!true)) "OK" else "FAIL"
private fun prefixNotBoxSpaced(): String = if (! !true) "OK" else "FAIL"
private fun prefixNotBoxSingle(): String = if (!false) "OK" else "FAIL"
private fun prefixNotPostfixNullAssertion(value: String?): String = value!!

private fun caseAdjacentPrefixNot() {
    println(prefixNotBox())
    println(prefixNotBoxMin())
    println(prefixNotBoxNested())
    println(prefixNotBoxSpaced())
    println(prefixNotBoxSingle())
    println(prefixNotPostfixNullAssertion("OK"))
}

// Pinned JetBrains Kotlin testData: compiler/testData/codegen/box/binaryOp/overflowLong.kt
// commit: 679366a83f99851b42f64795f10ed803ff011c73
private fun typedOverflowBox(): String {
    val a: Long = 2147483647 + 1
    if (a != -2147483648L) return "fail: in this case we should add to ints and than cast the result to long - overflow expected"

    val l1 = Long.MAX_VALUE
    val l2 = l1 + 1
    if (l2 > l1) return "fail: Long.MAX_VALUE + 1 should overflow to negative."

    val l3 = Long.MIN_VALUE
    val l4 = l3 - 1
    if (l4 < l3) return "fail: Long.MIN_VALUE - 1 should overflow to positive."

    return "OK"
}

private fun typedOverflowValue(): Long = 2147483647 + 1

private fun caseTypedLongOverflow() {
    println(typedOverflowBox())
    println(typedOverflowValue())
    val direct: Long = 1
    val typed: Long = 2147483647L + 1L
    println(direct)
    println(typed)
}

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

private open class MemberReceiverSnapshot(val value: Int) {
    fun addDirect(operand: Int): Int = value + operand
    open fun addVirtual(operand: Int): Int = value + operand
}

private class DerivedMemberReceiverSnapshot(value: Int) : MemberReceiverSnapshot(value) {
    override fun addVirtual(operand: Int): Int = value + operand + 100
}

private fun caseMemberReceiverSnapshot() {
    val first = MemberReceiverSnapshot(10)
    val second = DerivedMemberReceiverSnapshot(20)
    var selected: MemberReceiverSnapshot = first
    val direct = selected.addDirect(if (first !== second) { selected = second; 5 } else 0)
    println("direct_receiver=$direct:${selected === second}")

    selected = first
    val virtual = selected.addVirtual(if (first !== second) { selected = second; 5 } else 0)
    println("virtual_receiver=$virtual:${selected === second}")
    println("member_receiver_control=${selected.addVirtual(1)}")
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

private open class CompoundAssignmentReceiverSnapshot(initial: Int) {
    var stored = initial
    open var custom = initial
        set(value) { field = value + 1 }
}

private class DerivedCompoundAssignmentReceiverSnapshot(initial: Int) : CompoundAssignmentReceiverSnapshot(initial) {
    override var custom = initial
        set(value) { field = value + 100 }
}

private fun caseCompoundAssignmentReceiverSnapshot() {
    val first = CompoundAssignmentReceiverSnapshot(10)
    val second = DerivedCompoundAssignmentReceiverSnapshot(20)
    var selected: CompoundAssignmentReceiverSnapshot = first
    selected.stored += if (first !== second) { selected = second; 5 } else 0
    println("compound_stored=${first.stored}:${second.stored}")
    selected = first
    selected.custom += if (first !== second) { selected = second; 5 } else 0
    println("compound_custom=${first.custom}:${second.custom}")
    val stable: CompoundAssignmentReceiverSnapshot = DerivedCompoundAssignmentReceiverSnapshot(20)
    stable.stored += 2
    stable.custom += 1
    println("compound_stable=${stable.stored}:${stable.custom}")
}

fun caseCompoundAssignmentEvaluationOrder(): String {
    caseCompoundAssignmentReceiverSnapshot()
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

private open class MemberAssignmentReceiverSnapshot(initial: Int) {
    var stored = initial
    open var custom = initial
        set(value) { field = value + 1 }
}

private class DerivedMemberAssignmentReceiverSnapshot(initial: Int) : MemberAssignmentReceiverSnapshot(initial) {
    override var custom = initial
        set(value) { field = value + 100 }
}

private fun caseMemberAssignmentReceiverSnapshot() {
    val first = MemberAssignmentReceiverSnapshot(10)
    val second = DerivedMemberAssignmentReceiverSnapshot(20)
    var selected: MemberAssignmentReceiverSnapshot = first
    selected.stored = if (first !== second) { selected = second; 42 } else 0
    println("stored=${first.stored}:${second.stored}")
    selected = first
    selected.custom = if (first !== second) { selected = second; 42 } else 0
    println("custom=${first.custom}:${second.custom}")
    selected.stored = 7
    selected.custom = 7
    println("stable=${second.stored}:${second.custom}")
}

fun caseCustomGetterSetterRead(): String {
    caseMemberAssignmentReceiverSnapshot()
    val temperature = Fahrenheit(37.0)
    val before = temperature.value
    temperature.value = 212.0
    return "$before|${temperature.celsius}|${temperature.value}"
}

private open class SafeAssignmentReceiverSnapshot(initial: Int) {
    var stored = initial
    open var custom = initial
        set(value) { field = value + 1 }
}

private class DerivedSafeAssignmentReceiverSnapshot(initial: Int) : SafeAssignmentReceiverSnapshot(initial) {
    override var custom = initial
        set(value) { field = value + 100 }
}

private fun caseSafeAssignmentReceiverSnapshot(present: Boolean) {
    val first = SafeAssignmentReceiverSnapshot(10)
    val second = DerivedSafeAssignmentReceiverSnapshot(20)
    var selected: SafeAssignmentReceiverSnapshot? = if (present) first else null
    selected?.stored = if (first !== second) { selected = second; 42 } else 0
    println("safe_stored=${first.stored}:${second.stored}:${selected === second}")
    selected = if (present) first else null
    selected?.custom = if (first !== second) { selected = second; 42 } else 0
    println("safe_custom=${first.custom}:${second.custom}:${selected === second}")
    val stable: SafeAssignmentReceiverSnapshot? = if (present) DerivedSafeAssignmentReceiverSnapshot(20) else null
    stable?.stored = 7
    stable?.custom = 7
    println("safe_stable=${stable?.stored}:${stable?.custom}")
}

fun caseElvisFallbackShortCircuit(): String {
    caseSafeAssignmentReceiverSnapshot(true)
    caseSafeAssignmentReceiverSnapshot(false)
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

private fun caseIndexedCompoundReceiverSnapshot() {
    val original = intArrayOf(10)
    val replacement = intArrayOf(20)
    var selected = original
    selected[0] += if (original[0] == 10) { selected = replacement; 5 } else 0
    println("rhs=${original[0]}:${replacement[0]}:${selected === replacement}")

    selected = original
    selected[if (replacement.size == 1) { selected = replacement; 0 } else 0] += 2
    println("index=${original[0]}:${replacement[0]}:${selected === replacement}")

    selected = original
    selected[0] += 3
    println("control=${original[0]}:${replacement[0]}:${selected === original}")

    val firstTrace = mutableListOf<String>()
    val secondTrace = mutableListOf<String>()
    val first = LoweredSlots(firstTrace)
    val second = LoweredSlots(secondTrace)
    var chosen = first
    chosen[1] *= if (first !== second) { chosen = second; 2.0 } else 1.0
    println("custom=${firstTrace.joinToString(",")}|${secondTrace.joinToString(",")}:${chosen === second}")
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

class CustomMark(var elapsed: Duration) : TimeMark {
    override fun elapsedNow(): Duration = elapsed
}

private fun caseTimeMarksUseOwnSource() {
    val source = TestTimeSource()
    val start = source.markNow()
    val erased: TimeMark = start
    source += 5.milliseconds
    println(start.elapsedNow().inWholeMilliseconds)
    println(erased.elapsedNow().inWholeMilliseconds)
    println((source.markNow() - start).inWholeMilliseconds)
    val future = start + 10.milliseconds
    println(future.elapsedNow().inWholeMilliseconds)
    println(future.hasNotPassedNow())
    println((erased - 2.milliseconds).elapsedNow().inWholeMilliseconds)
    source += 10.milliseconds
    println(future.elapsedNow().inWholeMilliseconds)
    println(future.hasPassedNow())
    val timeSource: TimeSource = source
    println(timeSource.measureTime { source += 3.milliseconds }.inWholeMilliseconds)
    val custom = CustomMark(5.milliseconds)
    val mark: TimeMark = custom
    val adjusted = (mark + 10.milliseconds) - 2.milliseconds
    println(adjusted.elapsedNow().inWholeMilliseconds)
    custom.elapsed = 9.milliseconds
    println(adjusted.elapsedNow().inWholeMilliseconds)
}

private fun caseMeasureTimeMillisBlockBodyExecutes() {
    var executed = false
    val elapsed = kotlin.system.measureTimeMillis {
        executed = true
    }
    println(executed)
    println(elapsed >= 0)
}

fun measureTimeWork(): Int {
    var sum = 0
    for (i in 1..1000) {
        sum += i
    }
    return sum
}

fun measureTimeNoop() {
}

fun caseMeasureTimeBundled() {
    println(measureTime { measureTimeWork() }.inWholeNanoseconds >= 0L)
    println(measureTime(::measureTimeNoop).inWholeNanoseconds >= 0L)

    val timed = measureTimedValue { measureTimeWork() }
    println(timed.value)
    println(timed.duration.inWholeNanoseconds >= 0L)

    try {
        measureTime { throw RuntimeException("boom") }
    } catch (e: RuntimeException) {
        println(e.message)
    }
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

private open class SafeArgumentSnapshot {
    fun pairDirect(a: Int, b: Int): Int = a * 100 + b
    open fun pairVirtual(a: Int, b: Int): Int = a * 100 + b
}

private class DerivedSafeArgumentSnapshot : SafeArgumentSnapshot() {
    override fun pairVirtual(a: Int, b: Int): Int = a * 100 + b + 1
}

private fun safeArgumentSnapshot(present: Boolean) {
    val receiver: SafeArgumentSnapshot? = if (present) DerivedSafeArgumentSnapshot() else null
    var n = 10
    println(receiver?.pairDirect(n, if (n == 10) { n = 20; 15 } else 0))
    println(n)
    n = 10
    println(receiver?.pairVirtual(b = n, a = if (n == 10) { n = 20; 15 } else 0))
    println(n)
    println(receiver?.pairDirect(n, 1))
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
    safeArgumentSnapshot(true)
    safeArgumentSnapshot(false)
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

    val original = intArrayOf(41, 42)
    val replacement = intArrayOf(51, 52)
    var selected = original
    val read = selected[if (replacement.size == 2) { selected = replacement; 1 } else 0]
    println("indexed_receiver=$read:${selected === replacement}")

    selected = original
    val multi = selected[0, if (replacement.size == 2) { selected = replacement; 1 } else 0]
    println("multi_index_receiver=$multi:${selected === replacement}")
    println("indexed_receiver_control=${selected[1]}")

    var text = "ab"
    val char = text[if (text.length == 2) { text = "xy"; 1 } else 0]
    println("string_receiver=$char:$text")
}

private fun caseObjectQualifiedCompoundAssignment() {
    println(assignmentProbeBox())
}

object GetterOnly {
    var calls = ""
    var value: Int = 1
        get() { calls += "g"; return field }

    fun incrementTwice(): Int {
        value++
        ++value
        return value
    }
}

class CompanionAccessors {
    companion object {
        var calls = ""
        var value: Int = 1
            get() { calls += "g"; return field }
            set(newValue) { calls += "s"; field = newValue }

        fun incrementTwice(): Int {
            value++
            ++value
            return value
        }
    }
}

private fun caseObjectCompanionCustomAccessorIncDec() {
    println(GetterOnly.incrementTwice())
    println(GetterOnly.calls)
    println(CompanionAccessors.incrementTwice())
    println(CompanionAccessors.calls)
}

fun main() {
    println("[object_companion_custom_accessor_incdec]")
    caseObjectCompanionCustomAccessorIncDec()
    caseNonNullIdentityNullFold()
    println("[safe_member_receiver_snapshot]")
    caseSafeMemberReceiverSnapshot(true)
    caseSafeMemberReceiverSnapshot(false)
    println("[object_qualified_compound_assignment]")
    caseObjectQualifiedCompoundAssignment()
    println("[bitwise_operator_call_derived_operand]")
    caseBitwiseOperatorCallDerivedOperand()
    println("[overflow_operator_regression]")
    caseTypedLongOverflow()
    println("[prefix_operator_regression]")
    caseAdjacentPrefixNot()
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
    println("[member_receiver_snapshot]")
    caseMemberReceiverSnapshot()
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
    println("[indexed_compound_receiver_snapshot]")
    caseIndexedCompoundReceiverSnapshot()
    caseIndexedMixedArithmetic()
    println("[MeasureTimeMillisBlockBodyExecutes]")
    caseMeasureTimeMillisBlockBodyExecutes()
    println("[time_marks_use_own_source]")
    caseTimeMarksUseOwnSource()
    println("[MeasureTimeMillisNestedCalls]")
    caseMeasureTimeMillisNestedCalls()
    println("[MeasureTimeMillisPropagatesExceptionFromBlock]")
    caseMeasureTimeMillisPropagatesExceptionFromBlock()
    println("[MeasureTimeMillisReturnsNonNegativeLong]")
    caseMeasureTimeMillisReturnsNonNegativeLong()
    println("[measure_time_bundled]")
    caseMeasureTimeBundled()
    println("[MeasureTimeMillisSideEffectsAreVisible]")
    caseMeasureTimeMillisSideEffectsAreVisible()
    println("[indexed_postfix_tail_position]")
    caseIndexedPostfixTailPosition()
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
    println("[indexed_integer_array_width]")
    caseIndexedIntegerArrayWidth()
    println("[numeric_array_increment]")
    caseNumericArrayIncrement()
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

private operator fun String.inc() = this + "i"
private operator fun String.dec() = this + "d"

private object IndexedPostfixTailA {
    var x = "s"
    operator fun get(vararg a: String): String { return x }
    operator fun set(vararg a: String, value: String) { x = value }
}

private fun caseIndexedPostfixTailPosition() {
    val increment = { IndexedPostfixTailA["m"]++ }
    println(increment())
    println(IndexedPostfixTailA.x)

    val decrement = { IndexedPostfixTailA["n"]-- }
    println(decrement())
    println(IndexedPostfixTailA.x)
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


private open class SafeMemberReceiverSnapshot(val value: Int) {
    fun addDirect(operand: Int): Int = value + operand
    open fun addVirtual(operand: Int): Int = value + operand
}

private class DerivedSafeMemberReceiverSnapshot(value: Int) : SafeMemberReceiverSnapshot(value) {
    override fun addVirtual(operand: Int): Int = value + operand + 100
}

private fun caseSafeMemberReceiverSnapshot(present: Boolean) {
    val first = SafeMemberReceiverSnapshot(10)
    val second = DerivedSafeMemberReceiverSnapshot(20)
    var selected: SafeMemberReceiverSnapshot? = if (present) first else null
    val direct = selected?.addDirect(if (first !== second) { selected = second; 5 } else 0)
    println("safe_direct=$direct:${selected === second}")

    selected = if (present) first else null
    val virtual = selected?.addVirtual(if (first !== second) { selected = second; 5 } else 0)
    println("safe_virtual=$virtual:${selected === second}")
    println("safe_receiver_control=${selected?.addVirtual(1)}")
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

@OptIn(ExperimentalUnsignedTypes::class)
private fun indexedIntegerArrayWidthBox(): String {
    val ints = intArrayOf(Int.MAX_VALUE, Int.MIN_VALUE)
    ints[0] += 1
    ints[1] -= 1
    if (ints[0] != Int.MIN_VALUE || ints[1] != Int.MAX_VALUE) {
        return "IntArray wrap failed: ${ints[0]}, ${ints[1]}"
    }

    val uints = uintArrayOf(UInt.MAX_VALUE, 0u)
    uints[0] += 1u
    uints[1] -= 1u
    if (uints[0] != 0u || uints[1] != UInt.MAX_VALUE) {
        return "UIntArray wrap failed: ${uints[0]}, ${uints[1]}"
    }

    val bytes = byteArrayOf(127, -128)
    bytes[0]++
    bytes[1]--
    if (bytes[0] != (-128).toByte() || bytes[1] != 127.toByte()) {
        return "ByteArray wrap failed: ${bytes[0]}, ${bytes[1]}"
    }

    val shorts = shortArrayOf(32767, -32768)
    shorts[0]++
    shorts[1]--
    if (shorts[0] != (-32768).toShort() || shorts[1] != 32767.toShort()) {
        return "ShortArray wrap failed: ${shorts[0]}, ${shorts[1]}"
    }

    val ubytes = ubyteArrayOf(255u, 0u)
    ubytes[0]++
    ubytes[1]--
    if (ubytes[0] != 0u.toUByte() || ubytes[1] != 255u.toUByte()) {
        return "UByteArray wrap failed: ${ubytes[0]}, ${ubytes[1]}"
    }

    val ushorts = ushortArrayOf(65535u, 0u)
    ushorts[0]++
    ushorts[1]--
    if (ushorts[0] != 0u.toUShort() || ushorts[1] != 65535u.toUShort()) {
        return "UShortArray wrap failed: ${ushorts[0]}, ${ushorts[1]}"
    }

    val boxedInts = arrayOf<Int>(Int.MAX_VALUE)
    boxedInts[0] += 1
    if (boxedInts[0] != Int.MIN_VALUE) {
        return "Array<Int> wrap failed: ${boxedInts[0]}"
    }

    val boxedBytes = arrayOf<Byte>(127)
    boxedBytes[0]++
    if (boxedBytes[0] != (-128).toByte()) {
        return "Array<Byte> wrap failed: ${boxedBytes[0]}"
    }

    val byteList = mutableListOf<Byte>(127, -128)
    byteList[0]++
    byteList[1]--
    if (byteList[0] != (-128).toByte() || byteList[1] != 127.toByte()) {
        return "MutableList<Byte> wrap failed: ${byteList[0]}, ${byteList[1]}"
    }

    return "OK"
}

private fun caseIndexedIntegerArrayWidth() {
    println(indexedIntegerArrayWidthBox())
}

private fun numericArrayIncrementBox(): String {
    val aByte: Array<Byte> = arrayOf<Byte>(1)
    val bByte: ByteArray = byteArrayOf(1)

    val aShort: Array<Short> = arrayOf<Short>(1)
    val bShort: ShortArray = shortArrayOf(1)

    val aInt: Array<Int> = arrayOf<Int>(1)
    val bInt: IntArray = intArrayOf(1)

    val aLong: Array<Long> = arrayOf<Long>(1)
    val bLong: LongArray = longArrayOf(1)

    val aFloat: Array<Float> = arrayOf<Float>(1.0f)
    val bFloat: FloatArray = floatArrayOf(1.0f)

    val aDouble: Array<Double> = arrayOf<Double>(1.0)
    val bDouble: DoubleArray = doubleArrayOf(1.0)

    aByte[0]--
    bByte[0]--
    if (aByte[0] != bByte[0]) return "Failed post-decrement Byte: ${aByte[0]} != ${bByte[0]}"

    aByte[0]++
    bByte[0]++
    if (aByte[0] != bByte[0]) return "Failed post-increment Byte: ${aByte[0]} != ${bByte[0]}"

    aShort[0]--
    bShort[0]--
    if (aShort[0] != bShort[0]) return "Failed post-decrement Short: ${aShort[0]} != ${bShort[0]}"

    aShort[0]++
    bShort[0]++
    if (aShort[0] != bShort[0]) return "Failed post-increment Short: ${aShort[0]} != ${bShort[0]}"

    aInt[0]--
    bInt[0]--
    if (aInt[0] != bInt[0]) return "Failed post-decrement Int: ${aInt[0]} != ${bInt[0]}"

    aInt[0]++
    bInt[0]++
    if (aInt[0] != bInt[0]) return "Failed post-increment Int: ${aInt[0]} != ${bInt[0]}"

    aLong[0]--
    bLong[0]--
    if (aLong[0] != bLong[0]) return "Failed post-decrement Long: ${aLong[0]} != ${bLong[0]}"

    aLong[0]++
    bLong[0]++
    if (aLong[0] != bLong[0]) return "Failed post-increment Long: ${aLong[0]} != ${bLong[0]}"

    aFloat[0]++
    bFloat[0]++
    if (aFloat[0] != bFloat[0]) return "Failed post-increment Float: ${aFloat[0]} != ${bFloat[0]}"

    aFloat[0]--
    bFloat[0]--
    if (aFloat[0] != bFloat[0]) return "Failed post-decrement Float: ${aFloat[0]} != ${bFloat[0]}"

    aDouble[0]++
    bDouble[0]++
    if (aDouble[0] != bDouble[0]) return "Failed post-increment Double: ${aDouble[0]} != ${bDouble[0]}"

    aDouble[0]--
    bDouble[0]--
    if (aDouble[0] != bDouble[0]) return "Failed post-decrement Double: ${aDouble[0]} != ${bDouble[0]}"

    return "OK"
}
private fun byteArrayIncrementProducesTwo(): String {
    val values = byteArrayOf(1)
    values[0]++
    return if (values[0] == 2.toByte()) "OK" else "FAIL"
}

private fun numericArrayIncrementValuesAreCorrect(): String {
    val boxedShort = arrayOf<Short>(1)
    val primitiveShort = shortArrayOf(1)
    val boxedLong = arrayOf<Long>(1L)
    val primitiveLong = longArrayOf(1L)
    val boxedFloat = arrayOf<Float>(1.0f)
    val primitiveFloat = floatArrayOf(1.0f)
    val boxedDouble = arrayOf<Double>(1.0)
    val primitiveDouble = doubleArrayOf(1.0)

    boxedShort[0]++
    primitiveShort[0]++
    boxedLong[0]++
    primitiveLong[0]++
    boxedFloat[0]++
    primitiveFloat[0]++
    boxedDouble[0]++
    primitiveDouble[0]++

    if (boxedShort[0] != 2.toShort() || primitiveShort[0] != 2.toShort()) return "FAIL"
    if (boxedLong[0] != 2L || primitiveLong[0] != 2L) return "FAIL"
    if (boxedFloat[0] != 2.0f || primitiveFloat[0] != 2.0f) return "FAIL"
    if (boxedDouble[0] != 2.0 || primitiveDouble[0] != 2.0) return "FAIL"
    return "OK"
}

private fun caseNumericArrayIncrement() {
    println(numericArrayIncrementBox())
    println(byteArrayIncrementProducesTwo())
    println(numericArrayIncrementValuesAreCorrect())
}
