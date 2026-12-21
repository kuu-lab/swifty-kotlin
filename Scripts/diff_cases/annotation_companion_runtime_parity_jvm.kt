// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve strict JVM class output and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.OverloadResolutionByLambdaReturnType
import kotlin.experimental.ExperimentalTypeInference
import kotlin.reflect.KClass

private fun <T> observeDeclarationParity(results: MutableList<String>, item: T) {
    val text = item.toString()
    results.add(text)
    println(text)
}

@Target(AnnotationTarget.TYPE)
annotation class Marker(val id: Int = 0)

fun <T> apply(value: T, transform: @Marker (item: T) -> String): String =
    transform(value)

fun add(transform: @Marker(2) (left: Int, right: Int) -> Int): Int =
    transform(2, 3)

private fun caseAnnotatedFunctionParameters() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, apply(4) { "item=$it" })
    observeDeclarationParity(results, add { left, right -> left + right })
    check(results == listOf(
        "item=4", "5"
    ))
}

annotation class Label(val text: String = "default", val count: Int = 3)
annotation class Values(val values: IntArray)
var events: String = ""
fun text(): String { events += "text;"; return "named" }
fun count(): Int { events += "count;"; return 7 }
@OptIn(ExperimentalTypeInference::class)
private fun caseAnnotationConstructors() {
    val results = mutableListOf<String>()
    val marker = OverloadResolutionByLambdaReturnType()
    observeDeclarationParity(results, marker is OverloadResolutionByLambdaReturnType)
    observeDeclarationParity(results, marker == OverloadResolutionByLambdaReturnType())
    val defaults = Label()
    observeDeclarationParity(results, defaults.text); observeDeclarationParity(results, defaults.count)
    val named = Label(count = count(), text = text())
    observeDeclarationParity(results, events); observeDeclarationParity(results, named.text); observeDeclarationParity(results, named.count)
    observeDeclarationParity(results, defaults == Label("default", 3))
    val array = Values(intArrayOf(1, 2))
    observeDeclarationParity(results, array.values[1]); observeDeclarationParity(results, array == Values(intArrayOf(1, 2)))
    check(results == listOf(
        "true", "true", "default", "3",
        "count;text;", "named", "7", "true",
        "2", "true"
    ))
}

annotation class Classes(val types: Array<KClass<*>> = [Int::class], val scalar: KClass<*> = String::class, val names: Array<String> = ["default"])
private fun caseAnnotationClassArrays() {
    val results = mutableListOf<String>()
    val explicit = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
    observeDeclarationParity(results, explicit.types[0].simpleName); observeDeclarationParity(results, explicit.types[1].simpleName)
    observeDeclarationParity(results, explicit.scalar.simpleName)
    observeDeclarationParity(results, Classes(emptyArray<KClass<*>>()).types.size)
    val defaults = Classes()
    observeDeclarationParity(results, defaults.types[0].simpleName); observeDeclarationParity(results, defaults.scalar.simpleName)
    observeDeclarationParity(results, defaults.names[0]); observeDeclarationParity(results, explicit.names[1])
    val copy = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
    observeDeclarationParity(results, explicit == copy); observeDeclarationParity(results, (explicit as Any).hashCode() == (copy as Any).hashCode())
    check(results == listOf(
        "String", "Int", "Int", "0",
        "Int", "String", "default", "right",
        "true", "true"
    ))
}

data class Schedule(val count: Int) {
    companion object
}

class Room {
    companion object Factory
    fun number(): Int = 42
}

fun Schedule.Companion.empty(): Schedule = Schedule(0)
fun Room.Factory.create(): Room = Room()

private fun caseBodylessCompanions() {
    val results = mutableListOf<String>()
    observeDeclarationParity(results, Schedule.empty().count)
    observeDeclarationParity(results, Room.create().number())
    check(results == listOf(
        "0", "42"
    ))
}

fun main() {
    println("[annotated_function_parameters]")
    caseAnnotatedFunctionParameters()
    println("[annotation_constructors]")
    caseAnnotationConstructors()
    println("[annotation_class_arrays]")
    caseAnnotationClassArrays()
    println("[bodyless_companions]")
    caseBodylessCompanions()
}
