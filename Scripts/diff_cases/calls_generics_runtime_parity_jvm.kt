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

fun mark(n: Int): Int { println(n); return n }
fun combine(a: Int = mark(1), b: Int = a + mark(2), c: Int = mark(3)): Int = a * 100 + b * 10 + c
fun Int.decorate(left: Int = this, right: Int = 2): Int = this + left + right
class OwnedDefaultBox(val a: Int = mark(4), val b: Int = a + mark(5)) {
    constructor(text: String, n: Int = 5): this(b = n, a = 0)
    fun result(offset: Int = a): Int = a + b + offset
}
private fun caseOwnedM9NamedAndDefaultArgumentsPreserveEvaluationOrder() {
    println(combine(c = mark(9), a = mark(7)))
    println(combine())
    println(2.decorate(right = 4))
    println(OwnedDefaultBox(b = mark(6)).result())
    println(OwnedDefaultBox("hello").result(offset = 2))
    println(OwnedDefaultBox().result())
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

@JvmInline value class V(val value: Int)
inline fun <reified T> test(value: Any?): Boolean = value is T
inline fun <reified T> ownedM15Cast(value: Any?): T = value as T
inline fun <reified T> ownedM15Safe(value: Any?): T? = value as? T
inline fun <reified T: Any> klass(): kotlin.reflect.KClass<T> = T::class
inline fun <reified T> array(n: Int): Array<T?> = arrayOfNulls<T>(n)
inline fun <reified U> ownedM15Forward(value: Any?): Boolean = test<U>(value)
inline fun <reified U> arrayTest(value: Any?): Boolean = test<Array<U>>(value)
inline fun <reified T: Number> ownedM15Bounded(value: Any?): T = value as T
private fun caseOwnedM15ReifiedOperationsAndForwarding() {
    println(test<Int>(21)); println(test<String>(21)); println(test<Int?>(null)); println(test<Int>(null))
    println(ownedM15Cast<Int>(21)); println(ownedM15Safe<Int>("wrong")); println(ownedM15Safe<String>("text"))
    println(klass<Int>().simpleName); println(klass<Int>().java.name); println(klass<String>().java.name)
    val a = array<String>(2); a[1] = "item"; println(a.size); println(a[1]); println(a.javaClass.name)
    println(array<Int>(1).javaClass.name); println(ownedM15Forward<String>("yes"))
    println(arrayTest<String>(arrayOf("yes"))); println(arrayTest<String>(arrayOf(1)))
    println(test<V>(V(7))); println(ownedM15Cast<V>(V(8))); println(ownedM15Bounded<Int>(9))
    try { ownedM15Cast<String>(21) } catch (e: ClassCastException) { println("cast") }
}

inline fun <reified T> predicate(): (Any?) -> Boolean = { it is T }
inline fun <reified T> caster(): (Any?) -> T? = { it as? T }
inline fun <reified T: Any> token(): () -> String = { T::class.java.name }
inline fun <reified T> factory(): (Int) -> Array<T?> = { arrayOfNulls<T>(it) }
inline fun <reified T> unsafe(): (Any?) -> T = { it as T }
inline fun <reified T: Number> ownedM15ArrayBounded(n: Int): Array<T?> = arrayOfNulls<T>(n)
inline fun <reified T> ownedM15Nested(): () -> ((Any?) -> Boolean) = { predicate<T>() }
inline fun <reified T> arrays(): (Any?) -> Boolean = predicate<Array<T>>()
private fun caseOwnedM15EscapingReifiedClosures() {
    val p = predicate<Int>(); println(p(1)); println(p("wrong")); println(p(null))
    val nullable = predicate<String?>(); println(nullable(null)); println(nullable("yes")); println(nullable(1))
    val c = caster<Int>(); println(c(7)); println(c("wrong"))
    println(token<Int>()()); println(factory<String>()(2).javaClass.name)
    try { unsafe<String>()(null) } catch (e: NullPointerException) { println("null cast") }
    try { unsafe<String>()(1) } catch (e: ClassCastException) { println("bad cast") }
    println(ownedM15ArrayBounded<Int>(1).javaClass.name)
    println(ownedM15Nested<String>()()("yes")); println(arrays<Int>()(arrayOf(1))); println(arrays<Int>()(arrayOf("wrong")))
}

@JvmInline value class OwnedM16V(val value: Int)
inline fun <reified T> cast(v: Any?): T = v as T
inline fun <reified T> safe(v: Any?): T? = v as? T
inline fun <reified T> ownedM16Identity(v: T): T = v
inline fun <reified T> defaulted(v: T, n: Int = 2): T = v
inline fun <reified T> forward(): (Any?) -> T = ::cast
inline fun <reified T> T.token(): String = T::class.java.name
class Holder(val n: Int) { inline fun <reified T> same(v: T): T = v }
var evaluations = 0
fun owner(): Holder { evaluations++; return Holder(evaluations) }
private fun caseOwnedM16ReifiedReferencesSpecializeAndEscape() {
    val text: (Any?) -> String = ::cast; println(text("yes"))
    val number: (Int) -> Int = ::ownedM16Identity; println(number(21))
    val nullable: (Any?) -> String? = ::cast; println(nullable(null))
    val safe: (Any?) -> Int? = ::safe; println(safe("wrong")); println(safe(42))
    val v: (Any?) -> OwnedM16V = ::cast; println(v(OwnedM16V(8)).value)
    val a: (Any?) -> Array<String> = ::cast; println(a(arrayOf("item"))[0])
    val member: (String) -> String = owner()::same; println(member("bound")); println(evaluations)
    val unbound: (Holder, Int) -> Int = Holder::same; println(unbound(Holder(1), 7))
    val ext: (String) -> String = String::token; println(ext("value"))
    val bound: () -> String = "value"::token; println(bound())
    val default: (String) -> String = ::defaulted; println(default("default")); println(default is kotlin.reflect.KFunction<*>)
    val unit: () -> Unit = "value"::token; unit(); println(unit is kotlin.reflect.KFunction<*>)
    println(forward<String>()("escaped")); println(forward<Int?>()(null))
    try { text(null) } catch (e: NullPointerException) { println("null") }
    try { text(1) } catch (e: ClassCastException) { println("cast") }
    println((text as kotlin.reflect.KFunction<*>).name); println((text as kotlin.reflect.KFunction<*>).isInline)
}

interface Probe {
    val initial: Boolean
    val name: String
    fun matches(v: Any?): Boolean
    fun cast(v: Any?): Any?
    fun safe(v: Any?): Any?
    fun array(n: Int): Array<out Any?>
    fun nested(): (Any?) -> Boolean
}
inline fun <reified T> probe(seed: Any?): Probe = object: Probe {
    override val initial = seed is T
    override val name: String get() = T::class.java.name
    override fun matches(v: Any?): Boolean = v is T
    override fun cast(v: Any?): Any? = v as T
    override fun safe(v: Any?): Any? = v as? T
    override fun array(n: Int): Array<out Any?> = arrayOfNulls<T>(n)
    override fun nested(): (Any?) -> Boolean = { it is T }
}
interface OwnedM16ProbeBox<T> { fun get(): T; fun matches(v: Any?): Boolean }
inline fun <reified T> ownedM16ProbeBox(value: T): OwnedM16ProbeBox<T> = object: OwnedM16ProbeBox<T> {
    override fun get(): T = value
    override fun matches(v: Any?): Boolean = v is T
}
private fun caseOwnedM16AnonymousObjectsCaptureRuntimeTypes() {
    val a = probe<Int>(1); val b = probe<String?>(null)
    println(a.javaClass == probe<Int>(2).javaClass)
    println(a.initial); println(b.initial); println(a.name); println(b.name)
    println(a.matches(2)); println(a.matches("wrong")); println(a.matches(null)); println(b.matches(null))
    println(a.cast(7)); println(a.safe("wrong")); println(b.cast(null))
    println(a.array(2).javaClass.name); println(b.array(1).javaClass.name)
    println(a.nested()(1)); println(b.nested()(null))
    try { a.cast(null) } catch (e: NullPointerException) { println("null") }
    try { a.cast("wrong") } catch (e: ClassCastException) { println("cast") }
    val x = ownedM16ProbeBox(9); val y = ownedM16ProbeBox("text"); println(x.get()); println(y.get()); println(x.matches("wrong")); println(y.matches("yes"))
}

private fun caseOwnedM16GenericCaptureLayoutAndNestedObjects() {
    val a = ownedM16GenericBox(1); val b = ownedM16GenericBox("text"); println(a.get()); println(b.get())
    val x = mutableBox(2); val y = mutableBox("before")
    x.set(7); y.set("after"); println(x.get()); println(y.get()); println(x.matches(7)); println(y.matches(null))
    val p = nested<Int, String?>(); println(p.first(1)); println(p.second(null)); println(p.first("wrong"))
    val inner = OwnedM16GenericOuter(4).Inner()
    val f: (Int) -> Int = inner::add; println(f(3))
    println(memberReference<Int, String>()("wrong")); println(memberReference<String, String>()("yes")); println(memberReference<String?, String?>()(null))
}
interface OwnedM16GenericBox<T> { fun get(): T }
inline fun <reified T> ownedM16GenericBox(value: T): OwnedM16GenericBox<T> = object: OwnedM16GenericBox<T> { override fun get(): T = value }
interface Mutable<T> { fun get(): T; fun set(value: T); fun matches(v: Any?): Boolean }
inline fun <reified T> mutableBox(value: T): Mutable<T> {
    var current = value
    return object: Mutable<T> {
        override fun get(): T = current
        override fun set(value: T) { current = value }
        override fun matches(v: Any?): Boolean = v is T
    }
}
interface Dual { fun first(v: Any?): Boolean; fun second(v: Any?): Boolean }
inline fun <reified A, reified B> nested(): Dual {
    val outer = object: Dual {
        override fun first(v: Any?): Boolean = v is A
        override fun second(v: Any?): Boolean {
            val inner = object { fun test(): Boolean = v is B }
            return inner.test()
        }
    }
    return outer
}
inline fun <reified A, reified B> memberReference(): (B) -> Boolean {
    val target = object { inline fun <reified C> matches(v: C): Boolean = v is A }
    return target::matches
}
class OwnedM16GenericOuter(val value: Int) {
    inner class Inner { inline fun <reified T> add(n: T): Int = if (n is Int) value + n else 0 }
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


private fun invokeOrderArgument(label: String, value: Int): Int {
    println(label)
    return value
}

private fun invokeOrderFunction(): (Int, Int) -> Int {
    println("function")
    return { a, b -> println("body"); a + b }
}

private class InvokeOrderOwner {
    val callback: (Int, Int) -> Int
        get() {
            println("getter")
            return { a, b -> println("member-body"); a + b }
        }
}

private fun invokeOrderOwner(): InvokeOrderOwner {
    println("owner")
    return InvokeOrderOwner()
}

private fun Int.invokeOrderImplicit(callback: Int.(Int) -> Int): Int =
    callback(invokeOrderArgument("implicit-arg", 2))

private fun invokeOrderStop(): Int { throw IllegalStateException("stop") }

private fun caseFunctionValueInvocationOrder() {
    println(invokeOrderFunction()(invokeOrderArgument("a", 10), invokeOrderArgument("b", 20)))
    println(invokeOrderFunction().invoke(invokeOrderArgument("c", 11), invokeOrderArgument("d", 21)))
    println(invokeOrderOwner().callback(invokeOrderArgument("e", 12), invokeOrderArgument("f", 22)))
    val extension: Int.(Int, Int) -> Int = { a, b -> println("extension-body"); this + a + b }
    println(invokeOrderArgument("receiver", 10).extension(invokeOrderArgument("g", 1), invokeOrderArgument("h", 2)))
    println(40.invokeOrderImplicit { println("implicit-body"); this + it })
    try {
        invokeOrderFunction()(invokeOrderStop(), invokeOrderArgument("unreachable", 0))
    } catch (e: IllegalStateException) {
        println(e.message)
    }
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
    println("[owned_m15_reified_operations_and_forwarding]")
    caseOwnedM15ReifiedOperationsAndForwarding()
    println("[owned_m15_escaping_reified_closures]")
    caseOwnedM15EscapingReifiedClosures()
    println("[owned_m16_reified_references_specialize_and_escape]")
    caseOwnedM16ReifiedReferencesSpecializeAndEscape()
    println("[owned_m16_anonymous_objects_capture_runtime_types]")
    caseOwnedM16AnonymousObjectsCaptureRuntimeTypes()
    println("[owned_m16_generic_capture_layout_and_nested_objects]")
    caseOwnedM16GenericCaptureLayoutAndNestedObjects()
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
    println("[owned_exceptions_catch_finally_and_escaping_control_flow]")
    caseOwnedExceptionsCatchFinallyAndEscapingControlFlow()
    println("[owned_finally_lexical_scopes_overrides_and_pending_constructors]")
    caseOwnedFinallyLexicalScopesOverridesAndPendingConstructors()
    println("[owned_sam_constructors_conversions_generics_and_default_methods]")
    caseOwnedSamConstructorsConversionsGenericsAndDefaultMethods()
    println("[owned_m16_s_a_m_default_tokens_and_reference_equality]")
    caseOwnedM16SAMDefaultTokensAndReferenceEquality()
    println("[owned_generic_classes_and_functions_execute]")
    caseOwnedGenericClassesAndFunctionsExecute()
    println("[owned_generic_interface_bridges_and_bounds]")
    caseOwnedGenericInterfaceBridgesAndBounds()
    println("[owned_lambdas_closures_higher_order_and_shared_mutation]")
    caseOwnedLambdasClosuresHigherOrderAndSharedMutation()
    println("[owned_extension_functions_receiver_lambdas_and_nested_receivers]")
    caseOwnedExtensionFunctionsReceiverLambdasAndNestedReceivers()
    println("[function_value_invocation_order]")
    caseFunctionValueInvocationOrder()
}
