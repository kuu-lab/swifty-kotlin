// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// Uses the runM10 embedded-reference classpath, unlike the cross-backend suite.

import kotlin.properties.Delegates
import kotlin.reflect.KMutableProperty
import kotlin.properties.ReadWriteProperty
import kotlin.reflect.KProperty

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

class EmbeddedM100Value(private var stored: Int) {
    operator fun getValue(owner: Any?, property: KProperty<*>): Int { println(property.name); return stored }
    operator fun setValue(owner: Any?, property: KProperty<*>, value: Int) { println(property.name); stored = value }
}
class EmbeddedM100Provider {
    operator fun provideDelegate(owner: Any?, property: KProperty<*>): EmbeddedM100Value { println(property.name); return EmbeddedM100Value(10) }
}
var top: Int by EmbeddedM100Value(1)
class EmbeddedM100Box { var number: Int by EmbeddedM100Provider() }
private fun caseM10DelegatedPropertiesAndProvideDelegate() {
    println(top); top = 2; println(top)
    val box = EmbeddedM100Box(); println(box.number); box.number += 5; println(box.number)
    var local: Int by EmbeddedM100Value(3)
    val change = { local += 4; local }
    println(change()); println(change())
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

fun embeddedM102Mark(n: Int): Int { println(n); return n }
interface EmbeddedM102I { fun read(): Int }
class EmbeddedM102Impl(val n: Int): EmbeddedM102I { override fun read(): Int = n }
open class EmbeddedM102Base { init { println(1) } }
class EmbeddedM102Wrapper: EmbeddedM102Base(), EmbeddedM102I by EmbeddedM102Impl(embeddedM102Mark(2)) {
    val value: Int by lazy { embeddedM102Mark(5) }
    val initial = embeddedM102Mark(3)
    init { println(4) }
}
private fun caseM10StandardDelegatesAndInitializationOrder() {
    val wrapper = EmbeddedM102Wrapper(); println(wrapper.read()); println(wrapper.value); println(wrapper.value)
    var observed: Int by Delegates.observable(1) { p, old, new -> println(p.name); println(old); println(new) }
    observed = 2; println(observed)
    var accepted: Int by Delegates.vetoable(10) { p, old, new -> new > old }
    accepted = 5; println(accepted); accepted = 20; println(accepted)
    var required: String by Delegates.notNull()
    try { println(required) } catch (e: IllegalStateException) { println("missing") }
    required = "ready"; println(required)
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

interface EmbeddedM104Extensions { fun Int.doubled(): Int }
class EmbeddedM104Implementation: EmbeddedM104Extensions { override fun Int.doubled(): Int = this * 2 }
class EmbeddedM104Forward(delegate: EmbeddedM104Extensions): EmbeddedM104Extensions by delegate { fun run(): Int = 21.doubled() }
class EmbeddedM104Delegate(val value: Int)
class EmbeddedM104Owner {
    operator fun EmbeddedM104Delegate.getValue(thisRef: EmbeddedM104Owner, p: KProperty<*>): Int = value
    val number: Int by EmbeddedM104Delegate(42)
}
var embeddedM104Computed: Int = 1
    get() = field + 1
    private set(value) { field += value }
private fun caseM10MemberExtensionDelegationAndNamedFactories() {
    println(EmbeddedM104Forward(EmbeddedM104Implementation()).run()); println(EmbeddedM104Owner().number)
    var observed: Int by Delegates.observable(onChange = { p, old, new -> println(new) }, initialValue = 1)
    observed = 2; println(observed)
    var limited: Int by Delegates.vetoable(onChange = { p, old, new -> new > old }, initialValue = 10)
    limited = 5; println(limited)
    embeddedM104Computed = 3; println(embeddedM104Computed)
}

interface EmbeddedM105Operation { operator fun invoke(n: Int = 21): Int }
class EmbeddedM105Implementation: EmbeddedM105Operation { override fun invoke(n: Int): Int = n * 2 }
class EmbeddedM105Forward(delegate: EmbeddedM105Operation): EmbeddedM105Operation by delegate
class EmbeddedM105Immediate: Lazy<Int> {
    override val value: Int get() = 42
    override fun isInitialized(): Boolean = true
}
class EmbeddedM105LazyForward(delegate: Lazy<Int>): Lazy<Int> by delegate
private fun caseM10DelegatedInvokeAndLazyInterfaceBridges() {
    val operation = EmbeddedM105Forward(EmbeddedM105Implementation())
    println(operation()); println(EmbeddedM105Forward(EmbeddedM105Implementation())(20))
    val direct: Lazy<Int> = EmbeddedM105Immediate()
    println(direct.value)
    val forwarded: Lazy<Int> = EmbeddedM105LazyForward(direct)
    println(forwarded.value); println(forwarded.isInitialized())
    val delegated: Int by EmbeddedM105Immediate(); println(delegated)
}

fun main() {
    println("[m10_delegated_properties_and_provide_delegate]")
    caseM10DelegatedPropertiesAndProvideDelegate()
    println("[m10_lazy_initialization_and_retry]")
    caseM10LazyInitializationAndRetry()
    println("[m10_standard_delegates_and_initialization_order]")
    caseM10StandardDelegatesAndInitializationOrder()
    println("[m10_private_fields_delegate_order_and_mutable_tokens]")
    caseM10PrivateFieldsDelegateOrderAndMutableTokens()
    println("[m10_member_extension_delegation_and_named_factories]")
    caseM10MemberExtensionDelegationAndNamedFactories()
    println("[m10_delegated_invoke_and_lazy_interface_bridges]")
    caseM10DelegatedInvokeAndLazyInterfaceBridges()
    println("[class_delegation_and_overrides]")
    caseClassDelegationAndOverrides()
    println("[generic_class_delegation_and_property_operators]")
    caseGenericClassDelegationAndPropertyOperators()
}
