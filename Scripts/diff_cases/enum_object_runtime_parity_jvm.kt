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
    println("[imported_singleton_receivers]")
    caseImportedSingletonReceivers()
}
