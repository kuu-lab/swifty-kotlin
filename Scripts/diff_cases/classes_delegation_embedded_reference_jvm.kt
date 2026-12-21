// DIFF_JVM
// DIFF_SKIP_NATIVE
// DIFF_JVM_RUNTIME_PARITY: official-class-with-embedded-reference
// Uses the runM10 embedded-reference classpath, unlike the cross-backend suite.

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

fun main() {
    println("[class_delegation_and_overrides]")
    caseClassDelegationAndOverrides()
    println("[generic_class_delegation_and_property_operators]")
    caseGenericClassDelegationAndPropertyOperators()
}
