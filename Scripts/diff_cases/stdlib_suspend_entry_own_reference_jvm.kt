// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the repository JVM library and generated suspend entrypoint.
// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference

import kotlin.coroutines.*

@JvmInline value class Counter(val value: Int)

fun branch(flag: Boolean): Long {
    val result: Long
    if (flag) { result = 4000000000L } else { result = 7L }
    return result
}
fun choice(value: Int): String {
    val result: String
    when (value) { 0 -> result = "zero"; else -> result = "other" }
    return result
}
fun loop(): Int {
    var result: Int
    while (true) { result = 5; break }
    return result
}
fun doLoop(): Int {
    var result: Int
    do { result = 6 } while (false)
    return result
}
fun exceptional(fail: Boolean): Int {
    var result: Int
    try {
        if (fail) throw IllegalStateException("expected")
        result = 8
    } catch (error: IllegalStateException) { result = 9 }
    return result
}
fun finalized(): Int {
    var result: Int
    while (true) {
        try { result = 10; break } finally { println("finally") }
    }
    return result
}
fun <T> identity(value: T): T { val result: T; result = value; return result }
suspend fun resumed(): Int = suspendCoroutine<Int> { continuation -> continuation.resume(11) }
private suspend fun caseDeferredLocalInitialization() {
    var direct: Int; direct = 1; println(direct)
    val flag: Boolean; flag = true; println(flag)
    val byte: Byte; byte = 2; println(byte)
    val short: Short; short = 3; println(short)
    val char: Char; char = 'A'; println(char)
    val float: Float; float = 1.5f; println(float)
    val double: Double; double = 2.5; println(double)
    println(branch(true)); println(branch(false))
    println(choice(0)); println(choice(1)); println(loop()); println(doLoop())
    println(exceptional(false)); println(exceptional(true)); println(finalized())
    val nullable: String?; nullable = null; println(nullable)
    val array: IntArray; array = intArrayOf(12); println(array[0])
    val callable: (Int) -> Int; callable = { it + 1 }; println(callable(12))
    var shared: Int; shared = 13
    val increment = { shared += 1 }; increment(); println(shared)
    val captured: Int; captured = 15
    val reader = object { fun read(): Int = captured }; println(reader.read())
    val callbacks = mutableListOf<() -> Int>()
    for (index in 1..3) { var item: Int; item = index; callbacks.add { item } }
    println(callbacks.map { it() })
    val result: Int; result = resumed(); println(result)
    println(identity("generic"))
    val unit: Unit; unit = println("unit initializer"); println(unit)
    var mutableUnit: Unit; mutableUnit = Unit
    val unitReader = { mutableUnit }; println(unitReader())
    val unitObject = object { fun read(): Unit = unit }; println(unitObject.read())
    val mutableUnitObject = object { fun read(): Unit = mutableUnit }; println(mutableUnitObject.read())
    val unsigned: UInt; unsigned = 42u; println(unsigned)
    val nullableInt: Int?; nullableInt = 17; println(nullableInt)
    val counter: Counter; counter = Counter(18); println(counter.value)
}

@JvmInline value class Text(val value: String)
interface Echo { suspend fun echo(v: Text): Text }
class Normal: Echo { override suspend fun echo(v: Text): Text = v }
@JvmInline value class Own(val value: Long): Echo {
    override suspend fun echo(v: Text): Text = v
    suspend fun get(v: Text = Text("member")): Text = v
}
inline fun save(v: Text, noinline block: (Text) -> Text): () -> Text = { block(v) }
inline fun cross(v: Text, crossinline block: (Text) -> Text): () -> Text = { block(v) }
private suspend fun caseM14SuspendReferenceInterfacesAndValueMembers() {
    val normal: Echo = Normal(); val own: Echo = Own(9L)
    println(normal.echo(Text("normal"))); println(own.echo(Text("own")))
    println(Own(7L).get()); println(save(Text("saved")) { it }()); println(cross(Text("cross")) { it }())
}

interface Value { suspend fun result(n: Int = 21): Int }
class Impl: Value { override suspend fun result(n: Int): Int = n * 2 }
suspend fun suspended(a: Int = 20, b: Int = a + 2): Int = suspendCoroutine<Int> { it.resume(a + b) }
suspend fun Int.add(n: Int = 2): Int = suspended(a = this, b = n)
private suspend fun caseM9SuspendDefaultCallsUseContinuationBeforeMasks() {
    println(suspended()); println(suspended(b = 22)); println(40.add())
    val v: Value = Impl(); println(v.result())
}

interface Source<T> { suspend fun get(value: T): T }
open class Base : Source<Int> { override suspend fun get(value: Int): Int = value + 1 }
class Derived : Base() { override suspend fun get(value: Int): Int = super.get(value) + 1 }
fun main(value: Int): Int = value
suspend fun twice(value: Int): Int = value * 2
private suspend fun caseSuspendMainFunctionsReceiverLambdasAndGenericBridges() {
    val source: Source<Int> = Derived()
    println(source.get(40))
    val operation: suspend Int.(Int) -> Int = { other -> twice(this) + other }
    println(operation(20, 2))
    val callback: suspend () -> Int = { twice(21) }
    println(callback())
    println(main(7))
}

@JvmInline value class V(val value: Int)
@JvmInline value class Wide(val value: Long)
interface SuspendValueSource { suspend fun get(v: V): V }
open class SuspendValueBase: SuspendValueSource { override suspend fun get(v: V): V = V(v.value + 1) }
class Child: SuspendValueBase() { override suspend fun get(v: V): V { val x = super.get(v); return V(x.value + 1) } }
suspend fun echo(v: V = V(21)): V = v
suspend fun optional(v: V? = null): V? = v
suspend fun V.plus(other: V = V(1)): V = V(value + other.value)
suspend fun wide(v: Wide): Wide = v
suspend fun number(v: Int): Int = v
private suspend fun caseValueClassesDefaultsAndDispatch() {
    println(echo()); println(optional()); println(optional(V(7))); println(V(20).plus())
    val source: SuspendValueSource = Child(); println(source.get(V(40)))
    val callback: suspend () -> V = { echo(V(42)) }; println(callback())
    println(wide(Wide(9L)))
    val ref: suspend (V) -> V = ::echo; println(ref(V(9)))
    val plain: suspend (Int) -> Int = ::number; println(plain(10))
    println(V(number(11)))
}

suspend fun main() {
    println("[deferred_local_initialization]")
    caseDeferredLocalInitialization()
    println("[m14_suspend_reference_interfaces_and_value_members]")
    caseM14SuspendReferenceInterfacesAndValueMembers()
    println("[m9_suspend_default_calls_use_continuation_before_masks]")
    caseM9SuspendDefaultCallsUseContinuationBeforeMasks()
    println("[suspend_main_functions_receiver_lambdas_and_generic_bridges]")
    caseSuspendMainFunctionsReceiverLambdasAndGenericBridges()
    println("[suspend_value_classes_defaults_and_dispatch]")
    caseValueClassesDefaultsAndDispatch()
}
