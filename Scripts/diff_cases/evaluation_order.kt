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

fun main() {
    println("[bitwise_operator_call_derived_operand]")
    caseBitwiseOperatorCallDerivedOperand()
    caseTypedBlockGetterIncrement()
    caseBlockGetterIndependentType()
    caseUnaryPlusLocalSnapshot()
    println("[bitwise_or_accumulator_loop]")
    caseBitwiseOrAccumulatorLoop()
    println("[compound_assignment_order] ${caseCompoundAssignmentEvaluationOrder()}")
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
