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
data class Point(val x: Int, var label: String) { var ignored = 0 }
data class Box<T>(val value: T)
data class Samples(val value: Double, val flags: IntArray)
data class Number(val value: Double)
data class Custom(val value: Int) { override fun toString(): String = "custom"; override fun hashCode(): Int = 7 }
private fun caseOwnedDataClassesComponentsCopyEqualityAndFormatting() {
    val first = Point(21, "left")
    println(first)
    println(first.component1())
    println(first.copy(x = 42))
    println(first.copy())
    val other = Point(21, "left")
    other.ignored = 9
    println(first == other)
    println(first.hashCode() == other.hashCode())
    val (x, label) = first
    println(x); println(label)
    println(Box("generic").copy().value)
    val array = intArrayOf(1, 2)
    println(Samples(0.5, array))
    println(Samples(0.5, array) == Samples(0.5, array))
    println(Samples(0.5, array) == Samples(0.5, intArrayOf(1, 2)))
    val nan = 0.0 / 0.0
    println(Number(nan) == Number(nan))
    println(Number(-0.0) == Number(0.0))
    println(Custom(1).copy())
    println(Custom(1).hashCode())
}

enum class Mode(val code: Int) {
    FIRST(20) { override fun result(): Int = code * 2 },
    SECOND(22) { override fun result(): Int = code + 20 };
    abstract fun result(): Int
    companion object { fun total(): Int = FIRST.code + SECOND.code }
}
enum class Flag { ON { override val value: Int = 42 }; abstract val value: Int }
enum class Empty { ; abstract fun unused(): Int }
private fun caseOwnedEnumsEntriesValuesAndConstantBodies() {
    println(Mode.FIRST.name)
    println(Mode.SECOND.ordinal)
    println(Mode.FIRST.result())
    println(Mode.valueOf("SECOND").result())
    println(Mode.total())
    val values = Mode.values()
    values[0] = Mode.SECOND
    println(Mode.values()[0].name)
    println(Mode.entries.size)
    println(Mode.entries[1].name)
    for (mode in Mode.entries) { println(mode.code) }
    try { Mode.valueOf("missing") } catch (error: IllegalArgumentException) { println("missing") }
    println(Flag.ON.value)
    println(Empty.values().size)
}

sealed class Shape {
    data class Circle(val radius: Int): Shape()
    object Empty: Shape()
}
fun area(shape: Shape): Int = when (shape) {
    is Shape.Circle -> shape.radius * 2
    Shape.Empty -> 0
}
sealed interface Outcome
object Done: Outcome
fun result(outcome: Outcome): Int = when (outcome) { Done -> 42 }
fun classify(value: Any?): Int = when (value) { is Int -> 1; is String? -> 2; else -> 3 }
private fun caseOwnedSealedClassesNestedDataAndExhaustiveWhen() {
    println(area(Shape.Circle(21)))
    println(area(Shape.Empty))
    println(Shape.Circle(2).copy(radius = 3))
    val shape: Shape? = null
    println(when (shape) { null -> 7; is Shape.Circle -> 8; Shape.Empty -> 9 })
    println(classify(42)); println(classify(null)); println(classify(false))
    println(result(Done))
}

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

class Outer(private var value: Int) {
    private fun read(): Int = value
    inner class Inner(val extra: Int = value) {
        fun sum(): Int = read() + extra
        fun change(n: Int) { value = n }
        fun owner(): Outer = this@Outer
        inner class Deep { fun sum(): Int = this@Inner.sum() + this@Outer.read() }
    }
    fun make(): Inner = Inner()
}
class Names(val p0: Int) { inner class Inner(val p1: Int = p0, val p2: Int = p1 + 1) }
private fun caseOwnedM9InnerInstancesAndNestedOuterChains() {
    println(Names(40).Inner().p2)
    val first = Outer(10)
    val second = Outer(20)
    val a = first.Inner(extra = 2)
    val b = second.make()
    println(a.sum()); println(b.sum())
    a.change(30)
    println(a.sum()); println(b.sum())
    println(a.owner() == first)
    println(a.Deep().sum())
}

interface Counter { fun next(): Int }
open class Base(val seed: Int = 10) { open fun next(): Int = seed }
fun counter(start: Int): Counter {
    var n = start
    val first = object: Counter { override fun next(): Int { n++; return n } }
    val second = object: Counter { override fun next(): Int { n += 10; return n } }
    first.next()
    second.next()
    return first
}
class Owner(private var n: Int) {
    private fun read(): Int = n
    fun make(): Counter = object: Counter {
        override fun next(): Int { n++; return read() }
    }
}
private fun caseOwnedM9AnonymousObjectsCaptureAndInitializePerInstance() {
    val a = counter(0); val b = counter(100)
    println(a.next()); println(b.next()); println(a.next())
    var local = 2
    val x = object: Base(seed = local + 1), Counter {
        val initial = local
        init { local += 10 }
        override fun next(): Int = super.next() + local + initial
        fun own(): Int = initial
    }
    println(x.next()); println(x.own()); println(local)
    val owner = Owner(20)
    val c = owner.make(); val d = owner.make()
    println(c.next()); println(d.next())
    val anonymous = object { val answer = 42; fun read(): Int = answer }
    println(anonymous.read())
}

open class OwnedM9InitBase { init { println(value()) }; open fun value(): Int = 0 }
class OwnedM9InitOuter(private val x: Int) {
    open inner class Parent: OwnedM9InitBase() { override fun value(): Int = x }
    inner class Child: Parent()
    fun anonymous(): OwnedM9InitBase = object: Parent() { override fun value(): Int = x + 1 }
}
private fun caseOwnedM9CapturesExistDuringBaseInitializationAndAnonymousDefaults() {
    val x = 42
    val a = object: OwnedM9InitBase() { override fun value(): Int = x }
    val b = object { fun result(n: Int = x): Int = n }
    println(b.result())
    val outer = OwnedM9InitOuter(20)
    outer.Child()
    outer.anonymous()
}

interface Getter<T> { fun get(): T }
fun <T> getter(value: T): Getter<T> = object: Getter<T> { override fun get(): T = value }
class OwnedM9GenericOuter<T>(val value: T) { inner class Inner<U>(val other: U) { fun first(): T = value; fun second(): U = other } }
private fun caseOwnedM9GenericAnonymousAndInnerClasses() { val x = OwnedM9GenericOuter(42).Inner("inner"); println(x.first()); println(x.second()); println(getter("anonymous").get()) }

fun main() {
    caseOwnedM10ProvideDelegateReturningLazyReceivesPropertyToken()
    println("[any_identity]")
    caseAnyIdentity()
    println("[owned_data_classes_components_copy_equality_and_formatting]")
    caseOwnedDataClassesComponentsCopyEqualityAndFormatting()
    println("[owned_enums_entries_values_and_constant_bodies]")
    caseOwnedEnumsEntriesValuesAndConstantBodies()
    println("[owned_sealed_classes_nested_data_and_exhaustive_when]")
    caseOwnedSealedClassesNestedDataAndExhaustiveWhen()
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
    println("[owned_m9_inner_instances_and_nested_outer_chains]")
    caseOwnedM9InnerInstancesAndNestedOuterChains()
    println("[owned_m9_anonymous_objects_capture_and_initialize_per_instance]")
    caseOwnedM9AnonymousObjectsCaptureAndInitializePerInstance()
    println("[owned_m9_captures_exist_during_base_initialization_and_anonymous_defaults]")
    caseOwnedM9CapturesExistDuringBaseInitializationAndAnonymousDefaults()
    println("[owned_m9_generic_anonymous_and_inner_classes]")
    caseOwnedM9GenericAnonymousAndInnerClasses()
}
