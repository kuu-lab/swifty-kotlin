// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the self-hosted JVM stdlib surface with a separate stock-runtime oracle.
// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference

private val observedStdlibOutput = mutableListOf<String>()

private fun observeStdlibOutput(value: Any?) {
    val text = value.toString()
    observedStdlibOutput.add(text)
    println(text)
}

private fun checkStdlibOutput(vararg expected: String) {
    check(observedStdlibOutput == expected.toList())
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

fun main() {
    println("[bundled_triple]")
    caseBundledTriple()
    println("[put_if_absent_reflection]")
    casePutIfAbsentReflection()
    println("[precondition_control_flow]")
    casePreconditionControlFlow()
    println("[own_numeric_radix_conversions]")
    caseOwnNumericRadixConversions()
    println("[own_collection_numeric_aggregates]")
    caseOwnCollectionNumericAggregates()
    println("[own_repeat]")
    caseOwnRepeat()
}
