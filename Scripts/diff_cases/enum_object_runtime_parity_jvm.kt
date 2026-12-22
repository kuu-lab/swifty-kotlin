// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import Factories.inherited as inheritedValue
import Factories.next as nextValue
import Initializer.read as importedRead

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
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

private fun caseImportedSingletonReceivers() {
    val results = mutableListOf<String>()
    val nullable: Factories? = null
    observeDeclarationParity(results, nullable.readNullable())
    observeDeclarationParity(results, nullable.readInherited())
    observeDeclarationParity(results, Factories.readNullable())
    observeDeclarationParity(results, Factories.readInherited())
    observeDeclarationParity(results, "receiver".readImported())
    observeDeclarationParity(results, Reader().read())
    observeDeclarationParity(results, nullable?.next())
    observeDeclarationParity(results, Factories.next())
    observeDeclarationParity(results, shadow())
    observeDeclarationParity(results, Initializer.initial)
    check(results == listOf(
        "11", "2", "12", "4",
        "15", "17", "null", "18",
        "99", "7"
    ))
}

fun main() {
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
    println("[implicit_enum_receiver]")
    caseImplicitEnumReceiver()
    println("[enum_companion_resolves_only_bound_unqualified_values_to_the_enum]")
    resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum.clear()
    caseEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum()
    check(resultsEnumCompanionResolvesOnlyBoundUnqualifiedValuesToTheEnum == listOf(
        "2", "42", "LAST"
    ))
    println("[imported_singleton_receivers]")
    caseImportedSingletonReceivers()
}
