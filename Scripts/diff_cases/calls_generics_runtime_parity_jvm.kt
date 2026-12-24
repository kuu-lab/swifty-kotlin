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

fun sequence(block: () -> Int): Int = block()
fun iterator(block: () -> Int): Int = block()
private fun caseOwnedM21UserFunctionsShadowBuilderNames() { println(sequence { 42 }); println(iterator { 43 }) }

lateinit var top: String
class OwnedLateinitBox {
    lateinit var text: String
    fun ready(): Boolean = this::text.isInitialized
}
private fun caseOwnedM10LateinitFieldsLocalsAndInitializationQuery() {
    val box = OwnedLateinitBox()
    println(::top.isInitialized); println(box.ready())
    try { println(top) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    try { println(box.text) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    top = "top"; box.text = "member"
    println(::top.isInitialized); println(box.ready()); println(top); println(box.text)
    lateinit var local: String
    val read = { local }
    try { println(read()) } catch (e: UninitializedPropertyAccessException) { println(e.message) }
    local = "local"; println(read())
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
    println("[owned_m21_user_functions_shadow_builder_names]")
    caseOwnedM21UserFunctionsShadowBuilderNames()
    println("[owned_m10_lateinit_fields_locals_and_initialization_query]")
    caseOwnedM10LateinitFieldsLocalsAndInitializationQuery()
}
