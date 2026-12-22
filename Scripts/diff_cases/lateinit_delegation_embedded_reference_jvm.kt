// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// Keep lateinit top distinct from the observable top delegates in other suites.

import kotlin.reflect.KMutableProperty
import kotlin.reflect.KProperty

lateinit var top: String
class Box {
    lateinit var text: String
    fun ready(): Boolean = this::text.isInitialized
}

private val delegateTrace = mutableListOf<String>()

private lateinit var delegateOrderTop: String
interface A { fun a(): Int }
interface B { fun b(): Int }
class Impl: A, B { override fun a(): Int = 1; override fun b(): Int = 2 }
fun makeA(): A { delegateTrace.add(10.toString()); return Impl() }
fun makeB(): B { delegateTrace.add(20.toString()); return Impl() }
class Multiple: B by makeB(), A by makeA() {
    fun ready(): Boolean = ::delegateOrderTop.isInitialized
}
class Value {
    var token: KProperty<*>? = null
    operator fun provideDelegate(thisRef: Any?, p: KProperty<*>): Value { token = p; return this }
    operator fun getValue(thisRef: Any?, p: KProperty<*>): Int {
        delegateTrace.add((p == token).toString())
        delegateTrace.add((p is KMutableProperty<*>).toString())
        delegateTrace.add((thisRef == null).toString())
        return 42
    }
    operator fun setValue(thisRef: Any?, p: KProperty<*>, value: Int) { delegateTrace.add((p == token).toString()) }
}
class Owner { var number: Int by Value() }

fun caseLateinitFieldsLocalsAndInitializationQuery() {
    val observed = mutableListOf<String>()
    val box = Box()
    observed.add(::top.isInitialized.toString())
    observed.add(box.ready().toString())
    try { observed.add(top) } catch (e: UninitializedPropertyAccessException) { observed.add(e.message.toString()) }
    try { observed.add(box.text) } catch (e: UninitializedPropertyAccessException) { observed.add(e.message.toString()) }
    top = "top"
    box.text = "member"
    observed.add(::top.isInitialized.toString())
    observed.add(box.ready().toString())
    observed.add(top)
    observed.add(box.text)
    lateinit var local: String
    val read = { local }
    try { observed.add(read()) } catch (e: UninitializedPropertyAccessException) { observed.add(e.message.toString()) }
    local = "local"
    observed.add(read())
    check(observed == listOf(
        "false", "false",
        "lateinit property top has not been initialized",
        "lateinit property text has not been initialized",
        "true", "true", "top", "member",
        "lateinit property local has not been initialized",
        "local",
    ))
    for (line in observed) println(line)
}

fun casePrivateFieldsDelegateOrderAndMutableTokens() {
    val multiple = Multiple()
    delegateTrace.add((multiple.a() + multiple.b()).toString())
    delegateTrace.add(multiple.ready().toString())
    delegateOrderTop = "ok"
    delegateTrace.add(multiple.ready().toString())
    val owner = Owner()
    delegateTrace.add(owner.number.toString())
    owner.number = 1
    var local: Int by Value()
    delegateTrace.add(local.toString())
    local = 1
    check(delegateTrace == listOf(
        "20", "10", "3", "false", "true",
        "true", "true", "false", "42", "true", "true",
        "true", "true", "42", "true",
    ))
    for (line in delegateTrace) println(line)
}

fun main() {
    println("[lateinit_fields_locals_and_initialization_query]")
    caseLateinitFieldsLocalsAndInitializationQuery()
    println("[private_fields_delegate_order_and_mutable_tokens]")
    casePrivateFieldsDelegateOrderAndMutableTokens()
}
