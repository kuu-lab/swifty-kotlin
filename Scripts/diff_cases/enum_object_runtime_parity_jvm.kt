// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.reflect.KProperty

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

fun report(block: () -> Any?) { println(block()) }
fun <T> invokeUnitFactory(block: () -> T): T = block()
fun expressionResult(): Any? = println("expression")
fun nonNullResult(): Any = println("nonnull")
fun explicitReturn(): Any? { return println("return") }
fun discarded() { println("discarded") }
fun wide(): Long { println("wide"); return 4294967296L }
private fun caseUnitObjectResultContracts() {
    println(expressionResult())
    println(nonNullResult())
    println(explicitReturn())
    println(invokeUnitFactory<Any?>({ println("generic") }))
    println(invokeUnitFactory { println("inferred") })
    report { mutableListOf<Int>().clear() }
    val callback: () -> Unit = { println("unit-callback") }
    println(callback())
    report { println("one"); println("two") }
    report { val value: Unit? = null; value }
    discarded()
    wide()
    println(wide())
    try { report { println("throw"); throw IllegalStateException("stop") } }
    catch (e: IllegalStateException) { println(e.message) }
}

private fun caseUnitLambdaObjectResult() { report { println("side") } }

private fun caseUnitObjectResults() {
    println("[unit_lambda_object_result]")
    caseUnitLambdaObjectResult()
    println("[unit_object_result_contracts]")
    caseUnitObjectResultContracts()
}

interface Labeled { val label: String }

enum class Room : Labeled {
    NORTH, SOUTH;

    override val label = "$name:$ordinal"

    fun local(name: String, ordinal: Int) = "$name:$ordinal"

    companion object {
        fun first(): Room = entries[0]
        fun size(): Int = entries.size
    }
}

class AnyIdentityHolder(val owner: Any?) {
    fun ownedBy(candidate: Any): Boolean = owner == candidate
}
fun sameAnyIdentity(left: Any?, right: Any): Boolean = left == right
private fun caseAnyIdentity() {
    val results = mutableListOf<String>()
    val first = Any()
    val second = Any()
    observeDeclarationParity(results, first == second)
    observeDeclarationParity(results, sameAnyIdentity(first, first))
    observeDeclarationParity(results, sameAnyIdentity(null, Any()))
    observeDeclarationParity(results, AnyIdentityHolder(first).ownedBy(first))
    observeDeclarationParity(results, AnyIdentityHolder(null).ownedBy(Any()))
    observeDeclarationParity(results, first.hashCode() == first.hashCode())
    observeDeclarationParity(results, listOf<Any>(Any(), "s").size)
    check(results == listOf("false", "true", "false", "true", "false", "true", "2"))
}

enum class EntryFindChannel { BLOG, VIDEO, PODCAST }
private fun caseEnumEntriesFind() {
    val results = mutableListOf<String>()
    var calls = 0
    observeDeclarationParity(results, EntryFindChannel.entries.find { calls += 1; it == EntryFindChannel.VIDEO })
    observeDeclarationParity(results, calls)
    observeDeclarationParity(results, EntryFindChannel.entries.find { false })
    check(results == listOf("VIDEO", "2", "null"))
}

enum class CompanionValuesChannel {
    BLOG, VIDEO;
    companion object {
        fun find(id: String): CompanionValuesChannel? = values().firstOrNull { it.name == id }
    }
}
private fun caseEnumCompanionValues() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, CompanionValuesChannel.find("VIDEO"))
    observeDeclarationParity(results, CompanionValuesChannel.find("ABSENT"))
    observeDeclarationParity(results, CompanionValuesChannel.values().lastIndex)
    check(results == listOf("VIDEO", "null", "1"))
}

private fun caseImplicitEnumReceiver() {
    val results = mutableListOf<String>()
    val north: Labeled = Room.first()
    observeDeclarationParity(results, north.label)
    observeDeclarationParity(results, Room.SOUTH.label)
    observeDeclarationParity(results, Room.SOUTH.local("local", 7))
    observeDeclarationParity(results, Room.size())
    check(results == listOf(
        "NORTH:0", "SOUTH:1", "local:7", "2"
    ))
}

private val resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum = mutableListOf<String>()
private fun observeEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum(value: Any?) {
    val text = value.toString()
    resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum.add(text)
    println(text)
}

private enum class BoundEnumStage {
    FIRST, LAST;
    companion object {
        fun unqualified(): Int = values().size
        fun shadowed(): Int {
            fun values(): Int = 42
            return values()
        }
    }
}
private fun caseEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum() {
    observeEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum(BoundEnumStage.unqualified())
    observeEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum(BoundEnumStage.shadowed())
    observeEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum(BoundEnumStage.values()[1].name)
}

class OwnedLazyProvider {
    operator fun provideDelegate(thisRef: Any?, property: KProperty<*>): Lazy<Int> {
        println(property.name); return lazy { println("initialize"); 42 }
    }
}
// Mark before the original top-level provideDelegate side effect.
private fun ownedLazyDelegateCaseLabel(): Int { println("[owned_m10_provide_delegate_returning_lazy_receives_property_token]"); return 0 }
private val ownedLazyDelegateCaseStart: Int = ownedLazyDelegateCaseLabel()
val top: Int by OwnedLazyProvider()
class OwnedLazyProviderBox { val number: Int by OwnedLazyProvider() }
private fun caseOwnedM10ProvideDelegateReturningLazyReceivesPropertyToken() {
    println(top); println(top)
    val box = OwnedLazyProviderBox(); println(box.number); println(box.number)
    val local: Int by OwnedLazyProvider(); println(local); println(local)
}

object Log { var attempts = 0 }
object Failed {
    init { Log.attempts++; throw IllegalStateException("failed") }
    fun value(): Int = 1
}
enum class Broken { VALUE { init { Log.attempts++; throw IllegalStateException("entry") } } }
private fun caseOwnedSingletonAndEnumInitializationFailuresAreCachedByJVM() {
    for (i in 1..2) {
        try { println(Failed.value()) } catch (failure: Throwable) { println(Log.attempts) }
    }
    for (i in 1..2) {
        try { println(Broken.VALUE) } catch (failure: Throwable) { println(Log.attempts) }
    }
}

interface Provider {
    fun get(): Int
    companion object { fun answer(): Int = 42 }
}
open class OwnedObjectInheritBase(protected val n: Int) { init { println("base") }; open fun value(): Int = n }
object Answer: OwnedObjectInheritBase(20), Provider {
    init { println("answer") }
    override fun value(): Int = n + 22
    override fun get(): Int = value()
}
private fun caseOwnedObjectsInheritClassesAndInterfaces() { println(Answer.get()); println(Answer.value()); println(Provider.answer()) }

object OwnedObjectCompanionCounter {
    var value = 1
    val self = OwnedObjectCompanionCounter
    val delayed: Int
    init { println("counter"); value += 1; delayed = 42 }
    fun add(n: Int): Int { value += n; return value }
}
class Factory private constructor(private val value: Int) {
    private fun read(): Int = value
    companion object Named {
        private val offset: Int
        init { offset = 20 }
        fun create(n: Int): Factory = Factory(n + offset)
        fun read(factory: Factory): Int = factory.read()
    }
}
private fun caseOwnedObjectsCompanionsInitializationAndPrivateAccess() {
    println(OwnedObjectCompanionCounter.add(40))
    println(OwnedObjectCompanionCounter.value)
    println(OwnedObjectCompanionCounter.delayed)
    println(OwnedObjectCompanionCounter == OwnedObjectCompanionCounter.self)
    println(Factory.read(Factory.create(22)))
    println(Factory.Named.read(Factory.create(1)))
}

open class OwnedObjectDefaultBase(val a: Int = 20, val b: Int = 22)
object Child: OwnedObjectDefaultBase(b = 42)
enum class Entry(val value: Int = 42) { FIRST, SECOND(value = 21) { override fun read(): Int = value * 2 }; open fun read(): Int = value }
class OwnedObjectDefaultBox(val value: Int = 1) { constructor(): this(42) }
private fun caseOwnedM9ObjectEnumSuperDefaultsAndExplicitNoarg() { println(Child.a); println(Child.b); println(Entry.FIRST.read()); println(Entry.SECOND.read()); println(OwnedObjectDefaultBox().value) }

fun main() {
    caseOwnedM10ProvideDelegateReturningLazyReceivesPropertyToken()
    println("[any_identity]")
    caseAnyIdentity()
    println("[enum_entries_find]")
    caseEnumEntriesFind()
    println("[enum_companion_values]")
    caseEnumCompanionValues()
    caseUnitObjectResults()
    println("[implicit_enum_receiver]")
    caseImplicitEnumReceiver()
    println("[enum_companion_resolves_only_bound_unqualified_values_to_the_enum]")
    resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum.clear()
    caseEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum()
    check(resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum == listOf(
        "2", "42", "LAST"
    ))
    println("[owned_singleton_and_enum_initialization_failures_are_cached_by_jvm]")
    caseOwnedSingletonAndEnumInitializationFailuresAreCachedByJVM()
    println("[owned_objects_inherit_classes_and_interfaces]")
    caseOwnedObjectsInheritClassesAndInterfaces()
    println("[owned_objects_companions_initialization_and_private_access]")
    caseOwnedObjectsCompanionsInitializationAndPrivateAccess()
    println("[owned_m9_object_enum_super_defaults_and_explicit_noarg]")
    caseOwnedM9ObjectEnumSuperDefaultsAndExplicitNoarg()
}
