// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// Uses the runM10 embedded-reference classpath, unlike the cross-backend suite.

import kotlin.properties.Delegates
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty
import kotlin.reflect.KMutableProperty

interface Counter { var value: Int; fun next(step: Int = 1): Int; fun twice(): Int = next(2) }
class Store(override var value: Int): Counter { override fun next(step: Int): Int { value += step; return value } }
class Forward(var target: Counter): Counter by target
class Override(target: Counter): Counter by target { override fun next(step: Int): Int = step * 10 }
object Global: Counter by Store(20)
class AnonymousDelegate: Counter by (object: Counter by Store(50) {}) { fun read(): Int = value }

interface Cell<T> { var value: T; fun exchange(next: T): T; fun <R> identity(value: R): R = value }
class IntCell(override var value: Int): Cell<Int> {
    override fun exchange(next: Int): Int { val old = value; value = next; return old }
}
class Relay(delegate: Cell<Int>): Cell<Int> by delegate
class Standard: ReadWriteProperty<Any?, Int> {
    private var stored = 4
    override operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = stored
    override operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) { stored = value }
}
class ExtensionDelegate<T>(var stored: T)
operator fun <T> ExtensionDelegate<T>.getValue(thisRef: Any?, property: KProperty<*>): T = stored
operator fun <T> ExtensionDelegate<T>.setValue(thisRef: Any?, property: KProperty<*>, value: T) { stored = value }
class Holder { var member: Int by Standard() }

fun caseClassDelegationAndOverrides() {
    val observed = mutableListOf<String>()
    val store = Store(10)
    val forward = Forward(store)
    observed.add(forward.next().toString())
    forward.value = 30
    observed.add(store.value.toString())
    forward.target = Store(100)
    observed.add(forward.twice().toString())
    observed.add(forward.value.toString())
    val override = Override(store)
    observed.add(override.next(3).toString())
    observed.add(override.twice().toString())
    observed.add(Global.next().toString())
    val anonymous: Counter = object: Counter by Store(40) {}
    observed.add(anonymous.next().toString())
    val captured: Counter = object: Counter by store {}
    observed.add(captured.next().toString())
    observed.add(AnonymousDelegate().read().toString())
    check(observed == listOf("11", "30", "32", "32", "30", "34", "21", "41", "35", "50"))
    for (line in observed) println(line)
}

fun caseGenericClassDelegationAndPropertyOperators() {
    val observed = mutableListOf<String>()
    val relay = Relay(IntCell(10))
    val cell: Cell<Int> = relay
    observed.add(cell.exchange(20).toString())
    observed.add(relay.value.toString())
    relay.value = 30
    observed.add(cell.value.toString())
    observed.add(relay.identity("generic"))
    val h = Holder()
    observed.add(h.member.toString())
    h.member = 8
    observed.add(h.member.toString())
    var x: Int by ExtensionDelegate(3)
    x += 5
    observed.add(x.toString())
    check(observed == listOf("10", "20", "30", "generic", "4", "8", "8"))
    for (line in observed) println(line)
}

private val provideDelegateTrace = mutableListOf<String>()

class Value(private var stored: Int) {
    operator fun getValue(owner: Any?, property: KProperty<*>): Int {
        provideDelegateTrace.add(property.name)
        return stored
    }

    operator fun setValue(owner: Any?, property: KProperty<*>, value: Int) {
        provideDelegateTrace.add(property.name)
        stored = value
    }
}
class Provider {
    operator fun provideDelegate(owner: Any?, property: KProperty<*>): Value {
        provideDelegateTrace.add(property.name)
        return Value(10)
    }
}
var top: Int by Value(1)
class Box { var number: Int by Provider() }

private val namedFactoriesTrace = mutableListOf<String>()

interface Extensions { fun Int.doubled(): Int }
class Implementation: Extensions { override fun Int.doubled(): Int = this * 2 }
class MemberExtensionForward(delegate: Extensions): Extensions by delegate {
    fun run(): Int = 21.doubled()
}
class Delegate(val value: Int)
class Owner {
    operator fun Delegate.getValue(thisRef: Owner, p: KProperty<*>): Int = value
    val number: Int by Delegate(42)
}
var computed: Int = 1
    get() = field + 1
    private set(value) { field += value }

fun caseDelegatedPropertiesAndProvideDelegate() {
    provideDelegateTrace.add(top.toString())
    top = 2
    provideDelegateTrace.add(top.toString())
    val box = Box()
    provideDelegateTrace.add(box.number.toString())
    box.number += 5
    provideDelegateTrace.add(box.number.toString())
    var local: Int by Value(3)
    val change = {
        local += 4
        local
    }
    provideDelegateTrace.add(change().toString())
    provideDelegateTrace.add(change().toString())
    check(provideDelegateTrace == listOf(
        "top", "1", "top", "top", "2",
        "number", "number", "10", "number", "number", "number", "15",
        "local", "local", "local", "7", "local", "local", "local", "11",
    ))
    for (line in provideDelegateTrace) println(line)
}

fun caseMemberExtensionDelegationAndNamedFactories() {
    namedFactoriesTrace.add(MemberExtensionForward(Implementation()).run().toString())
    namedFactoriesTrace.add(Owner().number.toString())
    var observed: Int by Delegates.observable(
        onChange = { p, old, new -> namedFactoriesTrace.add(new.toString()) },
        initialValue = 1,
    )
    observed = 2
    namedFactoriesTrace.add(observed.toString())
    var limited: Int by Delegates.vetoable(onChange = { p, old, new -> new > old }, initialValue = 10)
    limited = 5
    namedFactoriesTrace.add(limited.toString())
    computed = 3
    namedFactoriesTrace.add(computed.toString())
    check(namedFactoriesTrace == listOf(
        "42", "42", "2", "2", "10", "5",
    ))
    for (line in namedFactoriesTrace) println(line)
}

private val initializationTrace = mutableListOf<String>()

fun mark(n: Int): Int { initializationTrace.add(n.toString()); return n }
interface I { fun read(): Int }
class Impl(val n: Int): I { override fun read(): Int = n }
open class Base { init { initializationTrace.add(1.toString()) } }
class Wrapper: Base(), I by Impl(mark(2)) {
    val value: Int by lazy { mark(5) }
    val initial = mark(3)
    init { initializationTrace.add(4.toString()) }
}

fun caseStandardDelegatesAndInitializationOrder() {
    val wrapper = Wrapper()
    initializationTrace.add(wrapper.read().toString())
    initializationTrace.add(wrapper.value.toString())
    initializationTrace.add(wrapper.value.toString())
    var observed: Int by Delegates.observable(1) { p, old, new ->
        initializationTrace.add(p.name)
        initializationTrace.add(old.toString())
        initializationTrace.add(new.toString())
    }
    observed = 2
    initializationTrace.add(observed.toString())
    var accepted: Int by Delegates.vetoable(10) { p, old, new -> new > old }
    accepted = 5
    initializationTrace.add(accepted.toString())
    accepted = 20
    initializationTrace.add(accepted.toString())
    var required: String by Delegates.notNull()
    try { initializationTrace.add(required) } catch (e: IllegalStateException) { initializationTrace.add("missing") }
    required = "ready"
    initializationTrace.add(required)
    check(initializationTrace == listOf(
        "1", "2", "3", "4", "2", "5", "5", "5",
        "observed", "1", "2", "2",
        "10", "20", "missing", "ready",
    ))
    for (line in initializationTrace) println(line)
}

interface Operation { operator fun invoke(n: Int = 21): Int }
class DoubleOperation: Operation { override fun invoke(n: Int): Int = n * 2 }
class OperationForward(delegate: Operation): Operation by delegate
class Immediate: Lazy<Int> {
    override val value: Int get() = 42
    override fun isInitialized(): Boolean = true
}
class LazyForward(delegate: Lazy<Int>): Lazy<Int> by delegate

fun caseDelegatedInvokeAndLazyInterfaceBridges() {
    val observed = mutableListOf<String>()
    val operation = OperationForward(DoubleOperation())
    observed.add(operation().toString())
    observed.add(OperationForward(DoubleOperation())(20).toString())
    val direct: Lazy<Int> = Immediate()
    observed.add(direct.value.toString())
    val forwarded: Lazy<Int> = LazyForward(direct)
    observed.add(forwarded.value.toString())
    observed.add(forwarded.isInitialized().toString())
    val delegated: Int by Immediate()
    observed.add(delegated.toString())
    check(observed == listOf(
        "42", "40", "42", "42", "true", "42",
    ))
    for (line in observed) println(line)
}

var embeddedM101Calls = 0
val embeddedM101Top: Int by lazy { embeddedM101Calls += 1; 10 }
class EmbeddedM101Box(val seed: Int) { val value: Int by lazy { embeddedM101Calls += 1; seed * 2 } }
private fun caseM10LazyInitializationAndRetry() {
    println(embeddedM101Calls); println(embeddedM101Top); println(embeddedM101Top); println(embeddedM101Calls)
    val first = EmbeddedM101Box(5); val second = EmbeddedM101Box(7)
    println(first.value); println(first.value); println(second.value); println(embeddedM101Calls)
    var attempts = 0
    val retry by lazy(LazyThreadSafetyMode.NONE) { attempts += 1; if (attempts == 1) throw IllegalStateException("retry"); 42 }
    try { println(retry) } catch (e: IllegalStateException) { println(e.message) }
    println(retry); println(retry); println(attempts)
    val nullable: String? by lazy(LazyThreadSafetyMode.PUBLICATION) { embeddedM101Calls += 1; null }
    println(nullable); println(nullable); println(embeddedM101Calls)
    val state = lazy(lock = null) { 8 }
    println(state.isInitialized()); println(state.value); println(state.isInitialized())
}

private lateinit var embeddedM103Top: String
interface EmbeddedM103A { fun a(): Int }
interface EmbeddedM103B { fun b(): Int }
class EmbeddedM103Impl: EmbeddedM103A, EmbeddedM103B { override fun a(): Int = 1; override fun b(): Int = 2 }
fun embeddedM103MakeA(): EmbeddedM103A { println(10); return EmbeddedM103Impl() }
fun embeddedM103MakeB(): EmbeddedM103B { println(20); return EmbeddedM103Impl() }
class EmbeddedM103Multiple: EmbeddedM103B by embeddedM103MakeB(), EmbeddedM103A by embeddedM103MakeA() {
    fun ready(): Boolean = ::embeddedM103Top.isInitialized
}
class EmbeddedM103Value {
    var token: KProperty<*>? = null
    operator fun provideDelegate(thisRef: Any?, p: KProperty<*>): EmbeddedM103Value { token = p; return this }
    operator fun getValue(thisRef: Any?, p: KProperty<*>): Int {
        println(p == token); println(p is KMutableProperty<*>); println(thisRef == null); return 42
    }
    operator fun setValue(thisRef: Any?, p: KProperty<*>, value: Int) { println(p == token) }
}
class EmbeddedM103Owner { var number: Int by EmbeddedM103Value() }
private fun caseM10PrivateFieldsDelegateOrderAndMutableTokens() {
    val multiple = EmbeddedM103Multiple(); println(multiple.a() + multiple.b()); println(multiple.ready())
    embeddedM103Top = "ok"; println(multiple.ready())
    val owner = EmbeddedM103Owner(); println(owner.number); owner.number = 1
    var local: Int by EmbeddedM103Value(); println(local); local = 1
}

fun main() {
    println("[class_delegation_and_overrides]")
    caseClassDelegationAndOverrides()
    println("[generic_class_delegation_and_property_operators]")
    caseGenericClassDelegationAndPropertyOperators()
    println("[delegated_properties_and_provide_delegate]")
    caseDelegatedPropertiesAndProvideDelegate()
    println("[member_extension_delegation_and_named_factories]")
    caseMemberExtensionDelegationAndNamedFactories()
    println("[standard_delegates_and_initialization_order]")
    caseStandardDelegatesAndInitializationOrder()
    println("[delegated_invoke_and_lazy_interface_bridges]")
    caseDelegatedInvokeAndLazyInterfaceBridges()
    println("[m10_lazy_initialization_and_retry]")
    caseM10LazyInitializationAndRetry()
    println("[m10_private_fields_delegate_order_and_mutable_tokens]")
    caseM10PrivateFieldsDelegateOrderAndMutableTokens()
}
