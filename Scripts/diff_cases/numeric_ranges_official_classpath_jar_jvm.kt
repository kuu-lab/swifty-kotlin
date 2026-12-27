// DIFF_JVM
// DIFF_SKIP_NATIVE: Use official Kotlin stdlib at compile time and runtime with JVM JAR emission.
// DIFF_JVM_RUNTIME_PARITY: official-jar-with-classpath

@file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

import kotlin.toBits as canonicalBits

private val outputNumericRange = mutableListOf<String>()

private fun observeNumericRange(value: Any?) {
    val text = value.toString()
    outputNumericRange.add(text)
    println(text)
}

private fun checkNumericRange(vararg expected: String) {
    check(outputNumericRange == expected.toList())
}

fun Float.toBits(): Int = 777

fun floatOrNull(present: Boolean): Float? {
    observeNumericRange("float")
    return if (present) Float.fromBits(0x7FC00123) else null
}

fun doubleOrNull(present: Boolean): Double? {
    observeNumericRange("double")
    return if (present) Double.fromBits(0x7FF8000000000123L) else null
}

fun companion(): Float.Companion {
    observeNumericRange("companion")
    return Float.Companion
}

fun payload(): Int {
    observeNumericRange("argument")
    return 0x7FC00123
}

private fun caseBitIntrinsicSideEffects() {
    outputNumericRange.clear()
    observeNumericRange(floatOrNull(false)?.toRawBits())
    observeNumericRange(floatOrNull(true)?.toRawBits())
    observeNumericRange(floatOrNull(true)?.canonicalBits())
    observeNumericRange(doubleOrNull(false)?.canonicalBits())
    observeNumericRange(doubleOrNull(true)?.toRawBits())
    observeNumericRange(doubleOrNull(true)?.canonicalBits())
    observeNumericRange(companion().fromBits(payload()).toRawBits())
    observeNumericRange(1.5f.toBits())
    checkNumericRange(
        "float", "null", "float", "2143289635", "float",
        "2143289344", "double", "null", "double", "9221120237041090851",
        "double", "9221120237041090560", "companion", "argument", "2143289635",
        "777"
    )
}

private fun caseRangeAverageOfficialStdlib() {
    outputNumericRange.clear()
    val range = 1..10
    observeNumericRange(range.take(3))
    observeNumericRange(range.drop(7))
    observeNumericRange((1..5).average())
    observeNumericRange((5 downTo 1).average())
    observeNumericRange((5..1).average())
    observeNumericRange((1..5).sorted())
    checkNumericRange(
        "[1, 2, 3]", "[8, 9, 10]", "3.0", "3.0", "NaN",
        "[1, 2, 3, 4, 5]"
    )
    println((1..3).first)
    println((4L..2L).isEmpty())
    println(('b'..'d').last)
    println((1.0..2.0).contains(1.5))
    println((2.0f..1.0f).isEmpty())
    println((1.0f..2.0f).contains(3.0f))
}

fun intMaybe(values: IntArray?): Boolean? = values?.isEmpty()
fun uintMaybe(values: UIntArray?): Boolean? = values?.isEmpty()
fun newInt(): IntArray { print("R"); return IntArray(0) }
fun UIntArray.emptyImplicit(): Boolean = isEmpty()

private fun caseArrayIsEmptyPreservesSafeCallsCallableReferencesAndReceiverEvaluation() {
    println(intMaybe(null)); println(intMaybe(IntArray(0))); println(intMaybe(IntArray(3)))
    println(uintMaybe(null)); println(uintMaybe(UIntArray(0))); println(uintMaybe(UIntArray(3)))
    println(newInt().isEmpty())
    val action: (IntArray) -> Boolean = IntArray::isEmpty
    val bound: () -> Boolean = IntArray(1)::isEmpty
    val unsigned: (UIntArray) -> Boolean = UIntArray::isEmpty
    println(action(IntArray(0))); println(bound()); println(unsigned(UIntArray(0)))
    println(UIntArray(0).emptyImplicit())
}

fun main() {
    caseOfficialCharProgressionIterator()
    println("[array_is_empty_preserves_safe_calls_callable_references_and_receiver_evaluation]")
    caseArrayIsEmptyPreservesSafeCallsCallableReferencesAndReceiverEvaluation()
    println("[bit_intrinsic_side_effects]")
    caseBitIntrinsicSideEffects()
    println("[range_average_official_stdlib]")
    caseRangeAverageOfficialStdlib()
}

private fun caseOfficialCharProgressionIterator() {
    val progression: CharProgression = CharRange('a', 'd')
    val iterator: kotlin.collections.CharIterator = progression.iterator()
    println(iterator.nextChar())
    println(iterator.next())
    val read = iterator::next
    println(read())
    println(read.call())
    println(ProgressionCaseLetters().read())
}

private class ProgressionCaseLetters : kotlin.collections.CharIterator() {
    override fun hasNext(): Boolean = true
    override fun nextChar(): Char = 'x'
    fun read(): Char = super.next()
}
