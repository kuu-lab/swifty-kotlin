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

class Failure(message: String): RuntimeException(message)
fun returning(): Int {
    try { return 7 } finally { println("return-finally") }
}
fun ownedExceptionNested(): Int {
    try {
        try { throw IllegalArgumentException("inner") }
        finally { println("inner-finally") }
    } catch (e: RuntimeException) { println(e.message); return 9 }
    finally { println("outer-finally") }
}
private fun caseOwnedExceptionsCatchFinallyAndEscapingControlFlow() {
    val result = try { throw Failure("failure"); 0 }
        catch (e: IllegalArgumentException) { 1 }
        catch (e: Failure) { println(e.message); 42 }
        finally { println("finally") }
    println(result)
    println(returning())
    println(ownedExceptionNested())
    for (i in 1..3) {
        try { if (i == 1) continue; if (i == 2) break }
        finally { println(i) }
    }
    try { println(intArrayOf(1)[5]) }
    catch (e: IndexOutOfBoundsException) { println("bounds") }
    try { val n = 0; println(10 / n) }
    catch (e: ArithmeticException) { println("divide") }
}

class OwnedFinallyBox(val number: Int)
open class OwnedFinallyParent(val number: Int)
class OwnedFinallyChild(): OwnedFinallyParent(try { val zero = 0; 10 / zero } catch(e: ArithmeticException) { 11 })
fun ownedFinallyShadow(): Int {
    val x = 1
    try { val x = 2; return x } finally { println(x) }
}
fun replace(): Int { try { return 7 } finally { return 8 } }
fun replaceException(flag: Boolean): Int {
    try {
        try { return 1 }
        finally { println("inner"); if (flag) throw IllegalStateException("replacement"); return 2 }
    } finally { println("outer") }
}
fun lexicalBreak(): Int {
    var n = 0
    while (n < 2) {
        try { while (n < 2) { n++; return 7 } }
        finally { break }
    }
    return 9
}
private fun caseOwnedFinallyLexicalScopesOverridesAndPendingConstructors() {
    println(ownedFinallyShadow())
    println(replace())
    println(replaceException(false))
    try { println(replaceException(true)) } catch(e: IllegalStateException) { println(e.message) }
    println(lexicalBreak())
    val box = OwnedFinallyBox(try { throw IllegalArgumentException("arg"); 0 } catch(e: IllegalArgumentException) { 42 })
    println(box.number)
    println(OwnedFinallyChild().number)
    try {
        try { throw IllegalArgumentException("first") }
        catch(e: IllegalArgumentException) { throw IllegalStateException("catch") }
        finally { println("catch-finally") }
    } catch(e: IllegalStateException) { println(e.message) }
    val erased: Any = 42
    println(erased is Int)
    println(erased as? String)
    try { println(erased as String) } catch(e: ClassCastException) { println("cast") }
}

fun interface Op { fun apply(value: Int): Int; fun tag(): Int = 9 }
fun interface OwnedSAMTransform<T> { fun apply(value: T): T }
fun use(op: Op): Int = op.apply(21)
private fun caseOwnedSamConstructorsConversionsGenericsAndDefaultMethods() {
    var offset = 1
    val op = Op { value -> value + offset }
    offset = 2
    println(op.apply(40))
    println(op.tag())
    println(use { it * 2 })
    val callback: (Int) -> Int = { it * 3 }
    println(use(callback))
    val transform = OwnedSAMTransform<String> { it }
    println(transform.apply("sam"))
    val unit = Op { 7 }
    println(unit.apply(0))
}

fun interface Action { fun run(value: String): String }
inline fun <reified T> ownedSAMCast(v: Any?): T = v as T
inline fun <reified T> ownedSAMIdentity(v: T): T = v
inline fun <reified T> label(sample: T, klass: kotlin.reflect.KClass<*> = T::class): String? = klass.simpleName
inline fun <reified U> ownedSAMFactory(): (U) -> String? = ::label
interface Names { val eager: String; fun ref(): (Any?) -> Any? }
inline fun <reified T> names(): Names = object: Names {
    override val eager = T::class.java.name
    override fun ref(): (Any?) -> T = ::ownedSAMCast
}
private fun caseOwnedM16SAMDefaultTokensAndReferenceEquality() {
    val action: Action = Action(::ownedSAMIdentity); println(action.run("sam"))
    println(ownedSAMFactory<String>()("x")); println(ownedSAMFactory<Int>()(1))
    val a: (String) -> String = ::ownedSAMIdentity; val b: (Int) -> Int = ::ownedSAMIdentity
    println(a == b)
    val n = names<Array<Int>>(); println(n.eager)
    println((n.ref()(arrayOf(1)) as Array<Int>)[0])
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
    println("[owned_exceptions_catch_finally_and_escaping_control_flow]")
    caseOwnedExceptionsCatchFinallyAndEscapingControlFlow()
    println("[owned_finally_lexical_scopes_overrides_and_pending_constructors]")
    caseOwnedFinallyLexicalScopesOverridesAndPendingConstructors()
    println("[owned_sam_constructors_conversions_generics_and_default_methods]")
    caseOwnedSamConstructorsConversionsGenericsAndDefaultMethods()
    println("[owned_m16_s_a_m_default_tokens_and_reference_equality]")
    caseOwnedM16SAMDefaultTokensAndReferenceEquality()
}
