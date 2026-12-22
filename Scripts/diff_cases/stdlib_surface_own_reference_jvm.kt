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

fun main() {
    println("[bundled_triple]")
    caseBundledTriple()
    println("[own_also_receiver_and_non_local_return]")
    caseOwnAlsoReceiverAndNonLocalReturn()
    println("[own_enum_array_first_or_null_and_last_index]")
    caseOwnEnumArrayFirstOrNullAndLastIndex()
    println("[put_if_absent_reflection]")
    casePutIfAbsentReflection()
    println("[precondition_control_flow]")
    casePreconditionControlFlow()
}
