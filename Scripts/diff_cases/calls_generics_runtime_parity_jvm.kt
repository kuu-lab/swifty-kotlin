// DIFF_JVM
// DIFF_SKIP_NATIVE: Compare generic calling and inline dispatch in JVM class output with both stdlib implementations.
// DIFF_JVM_RUNTIME_PARITY: class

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

fun mark(n: Int): Int { println(n); return n }
fun combine(a: Int = mark(1), b: Int = a + mark(2), c: Int = mark(3)): Int = a * 100 + b * 10 + c
fun Int.decorate(left: Int = this, right: Int = 2): Int = this + left + right
class Box(val a: Int = mark(4), val b: Int = a + mark(5)) {
    constructor(text: String, n: Int = 5): this(b = n, a = 0)
    fun result(offset: Int = a): Int = a + b + offset
}
private fun caseOwnedM9NamedAndDefaultArgumentsPreserveEvaluationOrder() {
    println(combine(c = mark(9), a = mark(7)))
    println(combine())
    println(2.decorate(right = 4))
    println(Box(b = mark(6)).result())
    println(Box("hello").result(offset = 2))
    println(Box().result())
}

interface Value { fun value(n: Int = 21): Int }
open class Base { open fun value(n: Int = 20): Int = n }
class Derived: Base() { override fun value(n: Int): Int = n * 2 }
class Direct: Value { override fun value(n: Int): Int = n + 1 }
inline fun calculate(n: Int = 21, block: (Int) -> Int = { it * 2 }): Int = block(n)
inline fun choose(n: Int = 1, block: () -> Int): Int = block() + n
fun early(): Int { choose(block = { return 42 }); return 0 }
private fun caseOwnedM9InheritedInterfaceAndInlineDefaults() {
    val direct = Direct()
    val value: Value = direct
    println(direct.value())
    println(value.value())
    println(Derived().value())
    println(calculate())
    println(calculate(block = { it + 1 }))
    println(calculate(block = { it * 2 }, n = 10))
    println(early())
}

fun many(p0: Int = 1, p1: Int = 2, p2: Int = 3, p3: Int = 4, p4: Int = 5, p5: Int = 6, p6: Int = 7, p7: Int = 8, p8: Int = 9, p9: Int = 10, p10: Int = 11, p11: Int = 12, p12: Int = 13, p13: Int = 14, p14: Int = 15, p15: Int = 16, p16: Int = 17, p17: Int = 18, p18: Int = 19, p19: Int = 20, p20: Int = 21, p21: Int = 22, p22: Int = 23, p23: Int = 24, p24: Int = 25, p25: Int = 26, p26: Int = 27, p27: Int = 28, p28: Int = 29, p29: Int = 30, p30: Int = 31, p31: Int = 32, p32: Int = 33, p33: Int = 34): Int = p0 + p31 + p32 + p33
class Wide(val first: Long = 40L, val second: Double = 2.0, val text: String = "wide")
fun fail(): Int { throw IllegalStateException("default") }
fun optional(n: Int = fail()): Int = n
fun nullable(text: String? = null): String? = text
fun direct(n: Int = throw IllegalStateException("direct")): Int = n
inline fun stop(n: Int = throw IllegalStateException("stop")): Int = n
private fun caseOwnedM9MultipleMasksWideValuesAndThrowingDefaults() {
    println(many()); println(many(p33 = 1, p0 = 2)); println(many(p31 = 3, p32 = 4))
    val wide = Wide(second = 3.5)
    println(wide.first); println(wide.second); println(wide.text)
    println(optional(n = 42))
    try { println(optional()) } catch (error: IllegalStateException) { println("caught") }
    println(nullable()); println(nullable(text = "provided"))
    try { direct() } catch (error: IllegalStateException) { println("direct") }
    try { stop() } catch (error: IllegalStateException) { println("stop") }
    println(direct(n = 42))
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

fun main() {
    println("[inline_generic_result_unit]")
    caseInlineGenericResultUnit()
    println("[nested_inline_also]")
    caseNestedInlineAlso()
    println("[owned_m9_named_and_default_arguments_preserve_evaluation_order]")
    caseOwnedM9NamedAndDefaultArgumentsPreserveEvaluationOrder()
    println("[owned_m9_inherited_interface_and_inline_defaults]")
    caseOwnedM9InheritedInterfaceAndInlineDefaults()
    println("[owned_m9_multiple_masks_wide_values_and_throwing_defaults]")
    caseOwnedM9MultipleMasksWideValuesAndThrowingDefaults()
    println("[overloaded_generic_receiver_builder]")
    caseOverloadedGenericReceiverBuilder()
}
