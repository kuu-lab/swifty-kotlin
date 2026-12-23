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

class OwnedGenericBox<T>(var value: T) { fun get(): T = value }
fun <T> identity(value: T): T = value
fun <T: Any> bounded(value: T): T = value
fun <T: Any> maybe(value: T?): T? = value
private fun caseOwnedGenericClassesAndFunctionsExecute() {
    val text = OwnedGenericBox<String>("hello")
    println(text.get())
    text.value = "changed"
    println(text.value)
    val number = OwnedGenericBox(21)
    println(number.get() * 2)
    println(identity<Int>(7))
    println(identity("inferred"))
    println(bounded("bound"))
    println(maybe<String>(null))
    val optional: Int? = 8
    println(optional!! + 1)
    println(optional == 8)
    println(maybe<Int>(null) ?: 7)
    val nan: Double? = 0.0 / 0.0
    val zero: Double? = -0.0
    println(nan == nan)
    println(zero == 0.0)
    val erased: Any? = nan
    println(erased == nan)
}

interface Transform<T> { fun apply(value: T): T }
class Increment: Transform<Int> { override fun apply(value: Int): Int = value + 1 }
class Echo: Transform<String> { override fun apply(value: String): String = value }
interface Source<T> { fun get(): T }
class IntSource: Source<Int> { override fun get(): Int = 12 }
interface Named { fun name(): String }
class Name: Named { override fun name(): String = "bounded" }
fun <T: Named> same(value: T): T = value
fun <T: Number> number(value: T): Int = value.toInt()
private fun caseOwnedGenericInterfaceBridgesAndBounds() {
    val increment: Transform<Int> = Increment()
    println(increment.apply(41))
    val echo: Transform<String> = Echo()
    println(echo.apply("bridge"))
    val source: Source<Int> = IntSource()
    println(source.get())
    println(same(Name()).name())
    println(number(42L))
}

fun apply(value: Int, operation: (Int) -> Int): Int = operation(value)
fun counter(start: Int): () -> Int { var current = start; return { current += 1; current } }
fun shared(): List<() -> Int> {
    var current = 0
    val next = { current += 1; current }
    val read = { current }
    return listOf(next, read)
}
private fun caseOwnedLambdasClosuresHigherOrderAndSharedMutation() {
    val scale = 3
    println(apply(14) { it * scale })
    val next = counter(8)
    println(next())
    println(next.invoke())
    val callbacks = shared()
    println(callbacks[0]())
    println(callbacks[1]())
    println(callbacks[0]())
    println(callbacks[1]())
    var outside = 10
    val change: (Int) -> Int = { n -> outside += n; outside }
    outside = 20
    println(change(22))
    println(outside)
    val nested: (Int) -> () -> Int = { x -> { x + scale } }
    println(nested(4)())
    val wide: (Long, Double) -> Double = { a, b -> a.toDouble() + b }
    println(wide(10L, 0.5))
}

fun Int.twice(): Int = this * 2
fun Int.withOperation(block: Int.() -> Int): Int = block()
fun String?.orFallback(): String = if (this == null) "fallback" else this!!
fun <T> T.pipe(block: (T) -> T): T = block(this)
class Counter(var value: Int) {
    private fun add(n: Int): Int { value += n; return value }
    fun make(): (Int) -> Int = { n -> add(n) }
    fun Int.shift(): Int = this + value
    fun run(): Int = 2.shift()
}
class Outer(val n: Int) { fun score(): Int = n }
class Inner
class MemberPriority { fun pick(): Int = 5 }
fun exercise(): Int {
    val f: Outer.() -> Int = outer@ {
        val g: Inner.() -> Int = { score() + this@outer.n }
        g(Inner())
    }
    return f(Outer(7))
}
private fun caseOwnedExtensionFunctionsReceiverLambdasAndNestedReceivers() {
    println(21.twice())
    println(20.withOperation { this + 22 })
    println((null as String?).orFallback())
    val c = Counter(1)
    val change = c.make()
    println(change(2))
    println(c.run())
    val receiver: Int.(Int) -> Int = { other -> this + other }
    println(20.receiver(22))
    println(exercise())
    println(21.pipe { it * 2 })
    val pick: MemberPriority.() -> Int = { 99 }
    println(MemberPriority().pick())
    val increment: Int.() -> Int = { this + 1 }
    val escaped = { 41.increment() }
    println(escaped())
    val outer: Int.() -> Int = {
        val callback: Int.() -> Int = { this * 2 }
        val inner: Inner.() -> Int = { callback() }
        inner(Inner())
    }
    println(outer(21))
}

open class Parent(val block: () -> Int) { fun result(): Int = block() }
class Child(start: Int): Parent({ start + 1 })
interface OwnedClosureSource {
    fun base(): Int
    fun callback(): () -> Int = { base() }
}
class Impl: OwnedClosureSource { override fun base(): Int = 11 }
interface Extension<T> { fun T.score(): Int; fun run(value: T): Int = value.score() }
class IntExtension: Extension<Int> { override fun Int.score(): Int = this * 2 }
class Accessor {
    var value: Int = 7
        get() { val read = { val nested = { field }; nested() }; return read() }
        set(value) { val write = { val nested = { field = value }; nested() }; write() }
}
class Owner(private var number: Int) {
    private fun plus(value: Int): Int { number += value; return number }
    val callback: (Int) -> Int = { value -> plus(value) }
    fun action(): () -> Int = { number += 1; number }
}
private fun caseOwnedClosuresInMembersInterfacesAndConstructorArguments() {
    println(Child(41).result())
    println(Impl().callback()())
    val owner = Owner(10)
    println(owner.callback(2))
    println(owner.action()())
    val accessor = Accessor()
    println(accessor.value)
    accessor.value = 9
    println(accessor.value)
    val extension: Extension<Int> = IntExtension()
    println(extension.run(21))
}

fun operate(block: (Int) -> Int): Int = block(2)
private fun caseOwnedLambdaLocalReturnsAndExceptionsPreserveCapturedCells() {
    var total = 0
    val change: (Int) -> Int = action@ { n ->
        try {
            total += n
            if (n < 0) throw IllegalStateException("negative")
            if (n == 0) return@action total
            total
        } finally { println("finally") }
    }
    println(change(3))
    try { change(-1) } catch(e: IllegalStateException) { println(e.message) }
    println(change(0))
    println(operate { value -> if (value == 2) return@operate 42; 0 })
    var index = 0
    val callbacks = mutableListOf<() -> Int>()
    for (i in 1..3) { callbacks.add { i } }
    while (index < callbacks.size) { println(callbacks[index]()); index++ }
}

fun later(callback: (Int) -> Int): () -> Int = { callback(21) }
private fun caseOwnedClosuresPreserveLexicalBindingsAndCallableCaptures() {
    val outer = 7
    val read = { outer }
    println(({ val outer = 100; read() + outer })())
    val typed = { left: Int, right: Int -> left + right }
    val callback = later { typed(it, it) }
    println(callback())
    var operation: ((Int) -> Int)? = null
    val replace = { operation = { it * 2 } }
    replace()
    println(operation!!(21))
    val callbacks = mutableListOf<() -> Int>()
    for (i in 1..3) {
        var value = i
        callbacks.add { value += 10; value }
    }
    println(callbacks[0]())
    println(callbacks[1]())
    println(callbacks[0]())
    val wide = 20L
    val decimal = 0.5
    println(({ wide + decimal })())
}

inline fun twice(value: Int, block: (Int) -> Int): Int = block(value) + block(value)
inline fun guarded(block: () -> Int): Int {
    try { return block() } finally { println("guard") }
}
inline fun <T> T.ownedInlinePipe(block: (T) -> T): T = block(this)
inline fun save(noinline block: () -> Int): () -> Int = block
inline fun wrap(crossinline block: () -> Int): () -> Int = { block() }
fun ownedInlineEarly(): Int { guarded { return 42 }; return 0 }
fun local(): Int = guarded { if (true) return@guarded 7; 0 }
private fun caseOwnedInlineFunctionsExpandCallbacksAndNonLocalReturns() {
    var calls = 0
    println(twice(10) { calls += 1; it + calls })
    println(calls)
    println(ownedInlineEarly())
    println(local())
    println(21.ownedInlinePipe { it * 2 })
    println(save { 8 }())
    println(wrap { 9 }())
}

fun ownedArrayMark(n: Int): Int { println(n); return n }
fun initializer(): (Int) -> Int { println("init"); return { it + 1 } }
fun operation(): (Int, Int) -> Int { println("operation"); return { a, b -> a + b } }
private fun caseOwnedM9NamedArrayAndHigherOrderArguments() {
    val values = IntArray(init = initializer(), size = ownedArrayMark(3))
    println(message = values.fold(operation = operation(), initial = ownedArrayMark(10)))
    println(values.map(transform = { it * 2 })[2])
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
    println("[owned_generic_classes_and_functions_execute]")
    caseOwnedGenericClassesAndFunctionsExecute()
    println("[owned_generic_interface_bridges_and_bounds]")
    caseOwnedGenericInterfaceBridgesAndBounds()
    println("[owned_lambdas_closures_higher_order_and_shared_mutation]")
    caseOwnedLambdasClosuresHigherOrderAndSharedMutation()
    println("[owned_extension_functions_receiver_lambdas_and_nested_receivers]")
    caseOwnedExtensionFunctionsReceiverLambdasAndNestedReceivers()
    println("[owned_closures_in_members_interfaces_and_constructor_arguments]")
    caseOwnedClosuresInMembersInterfacesAndConstructorArguments()
    println("[owned_lambda_local_returns_and_exceptions_preserve_captured_cells]")
    caseOwnedLambdaLocalReturnsAndExceptionsPreserveCapturedCells()
    println("[owned_closures_preserve_lexical_bindings_and_callable_captures]")
    caseOwnedClosuresPreserveLexicalBindingsAndCallableCaptures()
    println("[owned_inline_functions_expand_callbacks_and_non_local_returns]")
    caseOwnedInlineFunctionsExpandCallbacksAndNonLocalReturns()
    println("[owned_m9_named_array_and_higher_order_arguments]")
    caseOwnedM9NamedArrayAndHigherOrderArguments()
}
