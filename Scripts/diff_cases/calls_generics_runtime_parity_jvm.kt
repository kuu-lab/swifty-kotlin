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

inline fun ownedInlineTwice(value: Int, block: (Int) -> Int): Int = block(value) + block(value)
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
    println(ownedInlineTwice(10) { calls += 1; it + calls })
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
