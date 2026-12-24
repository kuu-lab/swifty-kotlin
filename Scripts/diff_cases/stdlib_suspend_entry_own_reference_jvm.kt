// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the repository JVM library and generated suspend entrypoint.
// DIFF_JVM_RUNTIME_PARITY: own-class-with-official-reference

import kotlin.coroutines.*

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
    println("[m14_suspend_reference_interfaces_and_value_members]")
    caseM14SuspendReferenceInterfacesAndValueMembers()
    println("[m9_suspend_default_calls_use_continuation_before_masks]")
    caseM9SuspendDefaultCallsUseContinuationBeforeMasks()
    println("[suspend_main_functions_receiver_lambdas_and_generic_bridges]")
    caseSuspendMainFunctionsReceiverLambdasAndGenericBridges()
    println("[suspend_value_classes_defaults_and_dispatch]")
    caseValueClassesDefaultsAndDispatch()
}
