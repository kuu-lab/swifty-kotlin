// DIFF_JVM
// DIFF_SKIP_NATIVE: Compare generic calling and inline dispatch in JVM class output with both stdlib implementations.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.reflect.KClass
import kotlin.reflect.KFunction

import java.io.Closeable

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

class TestCloseable(private val failure: Throwable?) : Closeable {
    override fun close() {
        observeInlineResult("close")
        if (failure != null) throw failure
    }
}

fun returnFromUse(): Int {
    TestCloseable(null).use { return 42 }
}

private fun caseCloseableUseControlFlow() {
    outputInlineResult.clear()
    val missing: TestCloseable? = null
    observeInlineResult(missing.use { it == null })
    observeInlineResult(returnFromUse())
    try {
        TestCloseable(IllegalStateException("close failure")).use { observeInlineResult("body") }
    } catch (error: IllegalStateException) {
        observeInlineResult(error.message)
    }
    try {
        TestCloseable(IllegalStateException("suppressed")).use {
            throw IllegalArgumentException("primary")
        }
    } catch (error: IllegalArgumentException) {
        observeInlineResult(error.message)
        observeInlineResult(error.suppressed[0].message)
    }
    checkInlineResult(
        "true", "close", "42", "body", "close",
        "close failure", "close", "primary", "suppressed"
    )
}

fun foo(): String {
    fun bar(x: String, y: String = x): String {
        return y
    }
    return bar("OK")
}

private fun caseLocalFunctionDefaultArguments() {
    outputInlineResult.clear()
    fun sumTo(n: Int, acc: Int = 0): Int = if (n == 0) acc else sumTo(n - 1, acc + n)
    observeInlineResult(sumTo(100))
    observeInlineResult(sumTo(3, 10))
    fun greet(name: String, punct: String = "!") = "hi $name$punct"
    observeInlineResult(greet("a"))
    observeInlineResult(greet("b", "?"))

    val base = 100
    var counter = 0
    fun addBase(x: Int, extra: Int = 1): Int {
        counter++
        return base + x + extra
    }
    observeInlineResult(addBase(5))
    observeInlineResult(addBase(5, 10))
    observeInlineResult(addBase(extra = 2, x = 1))
    observeInlineResult(counter)
    observeInlineResult(foo())
    checkInlineResult(
        "5050", "16", "hi a!", "hi b?", "106",
        "115", "103", "3", "OK"
    )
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
    println("[closeable_use_control_flow]")
    caseCloseableUseControlFlow()
    println("[local_function_default_arguments]")
    caseLocalFunctionDefaultArguments()
    println("[kclass_non_null_upper_bound]")
    caseKClassNonNullUpperBound()
}
