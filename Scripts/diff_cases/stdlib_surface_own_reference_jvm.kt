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

fun main() {
    println("[bundled_triple]")
    caseBundledTriple()
    println("[put_if_absent_reflection]")
    casePutIfAbsentReflection()
    println("[precondition_control_flow]")
    casePreconditionControlFlow()
    println("[long_progression_step]")
    caseLongProgressionStep()
    println("[long_down_to]")
    caseLongDownTo()
}
