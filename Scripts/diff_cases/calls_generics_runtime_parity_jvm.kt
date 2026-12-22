// DIFF_JVM
// DIFF_SKIP_NATIVE: Compare generic calling and inline dispatch in JVM class output with both stdlib implementations.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.reflect.KClass
import kotlin.reflect.KFunction

private val outputInlineResult = mutableListOf<String>()

private fun observeInlineResult(value: Any?) {
    val text = value.toString()
    outputInlineResult.add(text)
    println(text)
}

private fun checkInlineResult(vararg expected: String) {
    check(outputInlineResult == expected.toList())
}


fun recordUnitResult() { observeInlineResult("recorded") }

private fun caseInlineGenericResultUnit() {
    outputInlineResult.clear()
    val result: Result<Unit> = runCatching { recordUnitResult() }
    observeInlineResult(result.getOrThrow() == Unit)
    observeInlineResult(runCatching { 42 }.getOrThrow())
    checkInlineResult("recorded", "true", "42")
}

private fun caseNestedInlineAlso() {
    outputInlineResult.clear()
    observeInlineResult("outer".also { outer ->
        "inner".also { observeInlineResult("$outer/$it") }
    })
    checkInlineResult("outer/inner", "outer")
}

class ReceiverBuilderHolder<T>(var value: T)
fun <T> receiverBuilderInitial(): List<T> = emptyList()
fun <T> buildReceiverState(initialValue: T, block: ReceiverBuilderHolder<T>.() -> Unit): T = ReceiverBuilderHolder(initialValue).apply(block).value
fun <T> buildReceiverState(initialValue: T, key: String, block: ReceiverBuilderHolder<T>.() -> Unit): T = ReceiverBuilderHolder(initialValue).apply(block).value
private fun caseOverloadedGenericReceiverBuilder() {
    outputInlineResult.clear()
    val result = buildReceiverState(initialValue = receiverBuilderInitial(), key = "window") { value = listOf("feature") }
    observeInlineResult(result)
    checkInlineResult("[feature]")
}

private class ConstructorProjectionItem

private fun projectedConstructors(type: KClass<in ConstructorProjectionItem>): Collection<KFunction<Any>> =
    type.constructors

private fun caseKClassNonNullUpperBound() {
    val projected: KClass<in ConstructorProjectionItem> = ConstructorProjectionItem::class
    println(projectedConstructors(projected).size)
}

fun main() {
    println("[inline_generic_result_unit]")
    caseInlineGenericResultUnit()
    println("[nested_inline_also]")
    caseNestedInlineAlso()
    println("[overloaded_generic_receiver_builder]")
    caseOverloadedGenericReceiverBuilder()
    println("[kclass_non_null_upper_bound]")
    caseKClassNonNullUpperBound()
}
