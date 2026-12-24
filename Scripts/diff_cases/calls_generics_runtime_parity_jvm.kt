// DIFF_JVM
// DIFF_SKIP_NATIVE: Compare generic calling and inline dispatch in JVM class output with both stdlib implementations.
// DIFF_JVM_RUNTIME_PARITY: class

import Factories.inherited as inheritedValue
import Factories.next as nextValue
import Initializer.read as importedRead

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

open class FactoryBase {
    private var inheritedCount = 0
    fun inherited(step: Int = 2): Int { inheritedCount += step; return inheritedCount }
}
object Factories : FactoryBase() {
    private var count = 10
    fun next(step: Int = 1): Int { count += step; return count }
}
object Initializer {
    private var value = 7
    val initial = importedRead()
    fun read(): Int = value
}
fun Factories?.readNullable(): Int = nextValue()
fun Factories?.readInherited(): Int = inheritedValue()
fun String.readImported(): Int = nextValue(3)
class Reader { fun read(): Int = nextValue(2) }
fun shadow(): Int { val nextValue: () -> Int = { 99 }; return nextValue() }
private fun caseImportedSingletonReceivers() {
    val nullable: Factories? = null
    println(nullable.readNullable())
    println(nullable.readInherited())
    println(Factories.readNullable())
    println(Factories.readInherited())
    println("receiver".readImported())
    println(Reader().read())
    println(nullable?.next())
    println(Factories.next())
    println(shadow())
    println(Initializer.initial)
}

typealias Count = Int
typealias Numbers<T> = List<T>
var ownedAliasTop: Count = 2
class Box(var value: Count) { fun add(n: Count): Count = value + n }
fun twice(n: Count): Count = n * 2
private fun caseOwnedM11AliasesAndCallableReflection() {
    println(Box::class.simpleName); println(Box::class.qualifiedName)
    val b = Box(20); println(b::class.isInstance(b))
    val f = ::twice; println(f.name); println(f(21)); println(f.call(3))
    val bound = b::add; println(bound(4)); println(bound.parameters.size)
    val p = Box::value; println(p.name); println(p.get(b)); p.set(b, 30)
    val bp = b::value; println(bp.get()); bp.set(40); println(b.value)
    val t = ::ownedAliasTop; println(t.get()); t.set(5); println(ownedAliasTop)
    val ctor = ::Box; println(ctor(7).value)
    val numbers: Numbers<Count> = listOf(1, 2); println(numbers.size)
    println(Int::class.simpleName); println(Box::class.java.name)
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

fun Int.ownedReceiverTwice(): Int = this * 2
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
    println(21.ownedReceiverTwice())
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
    println("[imported_singleton_receivers]")
    caseImportedSingletonReceivers()
    println("[owned_m11_aliases_and_callable_reflection]")
    caseOwnedM11AliasesAndCallableReflection()
    println("[owned_generic_classes_and_functions_execute]")
    caseOwnedGenericClassesAndFunctionsExecute()
    println("[owned_generic_interface_bridges_and_bounds]")
    caseOwnedGenericInterfaceBridgesAndBounds()
    println("[owned_lambdas_closures_higher_order_and_shared_mutation]")
    caseOwnedLambdasClosuresHigherOrderAndSharedMutation()
    println("[owned_extension_functions_receiver_lambdas_and_nested_receivers]")
    caseOwnedExtensionFunctionsReceiverLambdasAndNestedReceivers()
}
