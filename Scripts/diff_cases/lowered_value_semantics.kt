data class LoweredDouble(val value: Double)
data class LoweredFloat(val value: Float)
data class LoweredNullableDouble(val value: Double?)
data class LoweredNullableFloat(val value: Float?)
data class LoweredNullableScalars(val i: Int?, val l: Long?, val b: Boolean?)
data class LoweredMixedScalars(val i: Int, val l: Long, val d: Double, val nullable: Double?)
data class LoweredHash(val x: Int, val y: Int)

private fun caseDataClassFloatingEquality() {
    val otherDoubleNaN = Double.fromBits(0x7ff8000000000001L)
    val otherFloatNaN = Float.fromBits(0x7fc00001)
    println("[data_class_double_equality] " +
        listOf(LoweredDouble(Double.NaN) == LoweredDouble(otherDoubleNaN),
            LoweredDouble(-0.0) == LoweredDouble(0.0),
            LoweredDouble(2.0) == LoweredDouble(2.0),
            LoweredDouble(2.0) == LoweredDouble(3.0)))
    println("[data_class_float_equality] " +
        listOf(LoweredFloat(Float.NaN) == LoweredFloat(otherFloatNaN),
            LoweredFloat(-0.0f) == LoweredFloat(0.0f),
            LoweredFloat(2.0f) == LoweredFloat(2.0f),
            LoweredFloat(2.0f) == LoweredFloat(3.0f)))
    println("[data_class_nullable_double_equality] " +
        listOf(LoweredNullableDouble(null) == LoweredNullableDouble(null),
            LoweredNullableDouble(null) == LoweredNullableDouble(0.0),
            LoweredNullableDouble(Double.NaN) == LoweredNullableDouble(otherDoubleNaN),
            LoweredNullableDouble(-0.0) == LoweredNullableDouble(0.0)))
    println("[data_class_nullable_float_equality] " +
        listOf(LoweredNullableFloat(null) == LoweredNullableFloat(null),
            LoweredNullableFloat(null) == LoweredNullableFloat(0.0f),
            LoweredNullableFloat(Float.NaN) == LoweredNullableFloat(otherFloatNaN),
            LoweredNullableFloat(-0.0f) == LoweredNullableFloat(0.0f)))
}

private fun caseDataClassScalarEquality() {
    val absent = LoweredNullableScalars(null, null, null)
    val present = LoweredNullableScalars(1000, 1000L, true)
    println("[data_class_nullable_scalars] " +
        listOf(absent == LoweredNullableScalars(null, null, null),
            present == LoweredNullableScalars(1000, 1000L, true),
            present == LoweredNullableScalars(null, 1000L, true),
            present == LoweredNullableScalars(1000, 999L, true),
            present == LoweredNullableScalars(1000, 1000L, false)))
    val mixed = LoweredMixedScalars(7, 8, Double.NaN, -0.0)
    println("[data_class_mixed_scalars] " +
        listOf(mixed == LoweredMixedScalars(7, 8, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(6, 8, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(7, 9, Double.NaN, -0.0),
            mixed == LoweredMixedScalars(7, 8, 1.0, -0.0),
            mixed == LoweredMixedScalars(7, 8, Double.NaN, 0.0),
            mixed == LoweredMixedScalars(7, 8, Double.NaN, null)))
}

data class LoweredComponent(val value: Int) {
    val Int.value: Int get() = this + 100
    fun extensionValue() = 4.value
}

private fun caseDataClassComponentAndOverflowHash() {
    val instance = LoweredComponent(17)
    val (value) = instance
    println("[data_class_component] ${value}:${instance.extensionValue()}")
    println("[data_class_hash_overflow] ${LoweredHash(Int.MAX_VALUE, Int.MAX_VALUE).hashCode()}")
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
    println("[indexed_unsigned_and_byte] $quotient:${unsigned[0]}:$previousByte:${bytes[0]}")
}

private class LoweredOuter(private val x: Int) {
    inner class Inner(private val y: Int) {
        fun sum() = x + y
    }
}

private fun caseInnerReadsItsOwnOuter() {
    val first = LoweredOuter(100).Inner(3)
    val second = LoweredOuter(-20).Inner(7)
    println("[inner_outer_link] ${first.sum()}:${second.sum()}:${first.sum()}")
}

fun main() {
    caseDataClassFloatingEquality()
    caseDataClassScalarEquality()
    caseDataClassComponentAndOverflowHash()
    caseIndexedMixedArithmetic()
    caseInnerReadsItsOwnOuter()
}
