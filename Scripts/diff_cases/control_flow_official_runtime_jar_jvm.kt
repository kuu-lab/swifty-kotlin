// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-jar

import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.measureTime

private val officialLanguageJarResults = mutableListOf<String>()

private fun <T> observeLanguageJarOfficial(actual: T) {
    val text = actual.toString()
    officialLanguageJarResults.add(text)
    println(text)
}

private fun caseListRangeSliceCopiesElementsAndChecksBounds() {
    val list = mutableListOf("first", "second", "third")
    val middle = list.slice(1..2)
    list[1] = "changed"
    observeLanguageJarOfficial(middle)
    observeLanguageJarOfficial(list.slice(9..8))
    try {
        list.slice(1..3)
    } catch (e: IndexOutOfBoundsException) {
        observeLanguageJarOfficial("bounds")
    }
}

var evaluationOrder = ""
fun zero(): Int = 0
fun add(a: Int, b: Int): Int = a + b
fun combine(a: Int, b: Int, c: Int, d: Int): Int = a * 1000 + b * 100 + c * 10 + d
fun markValue(label: String, value: Any?): Any? {
    evaluationOrder = evaluationOrder + label
    return value
}
fun markArray(label: String, values: Array<Any?>): Array<Any?> {
    evaluationOrder = evaluationOrder + label
    return values
}
private fun caseM11CallableReferenceCallArraySpreadPreservesEvaluationOrder() {
    observeLanguageJarOfficial(::zero.call(*emptyArray<Any?>()))
    observeLanguageJarOfficial(::add.call(4, 5))
    val parameters: Array<Any?> = arrayOf(2, 3)
    observeLanguageJarOfficial(::add.call(*parameters))
    evaluationOrder = ""
    observeLanguageJarOfficial(::combine.call(
        markValue("1", 1),
        *markArray("2", arrayOf(2)),
        *markArray("3", arrayOf(3, 4))
    ))
    observeLanguageJarOfficial(evaluationOrder)
}

private fun caseAnnotatedCatchParameterPreservesExceptionBinding() {
    try {
        error("caught")
    } catch (@Suppress("SwallowedException") exception: IllegalStateException) {
        observeLanguageJarOfficial(exception.message)
    }
}

private fun caseContextualFunctionTypeAnnotationsCompileAndRunOnJvm() {
    val f: context(String) () -> String = context(a: String) fun() = a
    observeLanguageJarOfficial(f("O"))
}

fun parse(input: String): String =
    input.takeIf { it.isNotEmpty() }
        ?: "empty"

private fun caseMultilineElvisAfterTrailingLambda() {
    observeLanguageJarOfficial(parse("value"))
    observeLanguageJarOfficial(parse(""))
    val filter: (String, (String) -> Boolean) -> String? = String::takeIf
    observeLanguageJarOfficial(filter("reference") { it.isNotEmpty() })
    observeLanguageJarOfficial(filter("reference") { it.isEmpty() })
}


private val rowsQualifiedKotlinUnitValuesUseJvmObjects = mutableListOf<String>()
private fun <T> observeQualifiedKotlinUnitValuesUseJvmObjects(value: T) {
    val text = value.toString()
    rowsQualifiedKotlinUnitValuesUseJvmObjects.add(text)
    println(text)
}

class Holder {
    val member = kotlin.Unit
    companion object {
        val companionUnit = kotlin.Unit
    }
}
@JvmInline
value class Box<T>(val value: T) {
    companion object {
        val Unit = Box(kotlin.Unit)
    }
}
private fun caseQualifiedKotlinUnitValuesUseJvmObjects() {
    val local = kotlin.Unit
    observeQualifiedKotlinUnitValuesUseJvmObjects(kotlin.Unit === Unit)
    observeQualifiedKotlinUnitValuesUseJvmObjects(local === Unit)
    observeQualifiedKotlinUnitValuesUseJvmObjects(Holder().member === Unit)
    observeQualifiedKotlinUnitValuesUseJvmObjects(Holder.companionUnit === Unit)
    observeQualifiedKotlinUnitValuesUseJvmObjects(Box.Unit.value === Unit)
}

private val rowsGroupingByFoldToInlinesAndSupportsNonLocalReturn = mutableListOf<String>()
private fun <T> observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(value: T) {
    val text = value.toString()
    rowsGroupingByFoldToInlinesAndSupportsNonLocalReturn.add(text)
    println(text)
}

fun valueTotal(values: List<String>): Int {
    values.groupingBy { it.length }.foldTo(mutableMapOf<Int, Int>(), 0) { accumulator, value ->
        if (value.isEmpty()) return -1
        accumulator + value.length
    }
    return 0
}

fun selectorTotal(values: List<String>): Int {
    values.groupingBy { it.length }.foldTo(
        mutableMapOf<Int, Int>(),
        { _, value -> if (value == "stop") return -2; value.length },
        { _, accumulator, value -> accumulator + value.length }
    )
    return 0
}

private fun caseGroupingByFoldToInlinesAndSupportsNonLocalReturn() {
    val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
        .groupingBy { it.substring(0, 1) }

    val valueDestination = mutableMapOf("z" to 100)
    val valueFolded = grouping.foldTo(valueDestination, 0) { accumulator, element ->
        accumulator + element.length
    }
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(valueFolded)
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(valueFolded === valueDestination)

    val selectorDestination = mutableMapOf("z" to 100, "a" to 1)
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(
        grouping.foldTo(
            selectorDestination,
            { key, element -> key.length + element.length },
            { key, accumulator, element -> accumulator + key.length + element.length }
        )
    )

    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(valueTotal(listOf("a", "", "b")))
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(valueTotal(listOf("a", "b")))
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(selectorTotal(listOf("a", "stop")))
    observeGroupingByFoldToInlinesAndSupportsNonLocalReturn(selectorTotal(listOf("a", "b")))
}

private fun caseDurationPlusValueClassAbiMatchesKotlinc() {
    val sum = 30.seconds.plus(20.seconds)
    observeLanguageJarOfficial(sum.inWholeSeconds)
}

private fun caseDurationPlusAssignValueClassAbiMatchesKotlinc() {
    var duration = 30.seconds
    duration += 20.seconds
    observeLanguageJarOfficial(duration.inWholeSeconds)
}

private fun caseDurationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath() {
    val duration: Duration? = 30.seconds
    observeLanguageJarOfficial(duration?.plus(20.seconds)?.inWholeSeconds)
    val absent: Duration? = null
    observeLanguageJarOfficial(absent?.plus(20.seconds)?.inWholeSeconds)
}

fun String.trimIndent(): String = "mine:" + this

private fun caseKuu4734UserTextExtensionReferenceIsNotRedirected() {
    observeLanguageJarOfficial(listOf(" a").map(String::trimIndent))
}

private fun caseCollectionTransformsResolveAndRunOnJVM() {
    observeLanguageJarOfficial(listOf(listOf(1, 2), listOf(3)).flatMap { it })
    observeLanguageJarOfficial(listOf(1, 2, 3).mapNotNull { if (it > 1) it else null })
    observeLanguageJarOfficial(listOf(1, null, 3).filterNotNull())
    observeLanguageJarOfficial(listOf(1, 2, 3).distinctBy { it % 2 })
    observeLanguageJarOfficial(listOf(1, 2, 3).mapIndexed { i, v -> i * v })
}

fun IntArray.withIndex(): List<IndexedValue<Int>> = listOf(IndexedValue(9, 90))

private fun caseArrayWithIndexUsesUserDefinedExtension() {
    val values = intArrayOf(10, 20)
    for ((index, value) in values.withIndex()) observeLanguageJarOfficial("$index:$value")
    val indexed = values.withIndex()
    for ((index, value) in indexed) observeLanguageJarOfficial("$index:$value")
}

class OverloadedObjectReceiver
interface OverloadedObjectValue { fun result(): Int }

fun OverloadedObjectReceiver.transform(seed: Int, transform: (Int) -> Int): OverloadedObjectValue =
    object : OverloadedObjectValue {
        override fun result(): Int = transform(seed)
    }

fun OverloadedObjectReceiver.transform(seed: String, transform: (String) -> Int): OverloadedObjectValue =
    object : OverloadedObjectValue {
        override fun result(): Int = transform(seed)
    }

private fun caseOverloadedExtensionAnonymousObjectsHaveDistinctNames() {
    val receiver = OverloadedObjectReceiver()
    println(receiver.transform(3) { it + 4 }.result())
    println(receiver.transform("abc") { it.length }.result())
}

context(prefix: String)
private fun greetNamedContextProbe(): String = prefix + "!"
private fun caseNamedContextParameter() { println(with("hello") { greetNamedContextProbe() }) }

private fun greetExplicitContextProbe(prefix: String): String = prefix + "!"
private fun caseExplicitContextParameter() { println(greetExplicitContextProbe("hello")) }

private fun durationSecondsNullableSign(duration: Duration?): Boolean? = duration?.isNegative()

private fun caseDurationSecondsAndMeasureTime() {
    println(3.seconds.inWholeMilliseconds)
    println((-3).seconds.inWholeMilliseconds)
    println(Long.MAX_VALUE.seconds.inWholeMilliseconds)
    println(Long.MIN_VALUE.seconds.inWholeMilliseconds)
    println(3L.seconds.inWholeSeconds)
    println(0.5.seconds.inWholeMilliseconds)
    val elapsed = measureTime {
        var total = 0
        repeat(10) { total += it }
    }
    println(elapsed.isNegative())
    println(elapsed.inWholeNanoseconds >= 0L)
    println((-3).seconds.isNegative())
    println(durationSecondsNullableSign((-3).seconds))
    println(durationSecondsNullableSign(null))
}

fun main() {
    println("[overloadedExtensionAnonymousObjectsHaveDistinctNames]")
    caseOverloadedExtensionAnonymousObjectsHaveDistinctNames()
    println("[annotatedCatchParameterPreservesExceptionBinding]")
    officialLanguageJarResults.clear()
    caseAnnotatedCatchParameterPreservesExceptionBinding()
    check(officialLanguageJarResults == listOf(
        "caught"
    ))
    println("[contextualFunctionTypeAnnotationsCompileAndRunOnJvm]")
    officialLanguageJarResults.clear()
    caseContextualFunctionTypeAnnotationsCompileAndRunOnJvm()
    check(officialLanguageJarResults == listOf(
        "O"
    ))
    println("[list_range_slice_copies_elements_and_checks_bounds]")
    officialLanguageJarResults.clear()
    caseListRangeSliceCopiesElementsAndChecksBounds()
    check(officialLanguageJarResults == listOf(
        "[second, third]", "[]", "bounds"
    ))
    println("[m11_callable_reference_call_array_spread_preserves_evaluation_order]")
    officialLanguageJarResults.clear()
    caseM11CallableReferenceCallArraySpreadPreservesEvaluationOrder()
    check(officialLanguageJarResults == listOf(
        "0", "9", "5", "1234", "123"
    ))
    println("[multilineElvisAfterTrailingLambda]")
    officialLanguageJarResults.clear()
    caseMultilineElvisAfterTrailingLambda()
    check(officialLanguageJarResults == listOf(
        "value", "empty", "reference", "null"
    ))
    println("[durationPlusValueClassAbiMatchesKotlinc]")
    officialLanguageJarResults.clear()
    caseDurationPlusValueClassAbiMatchesKotlinc()
    check(officialLanguageJarResults == listOf(
        "50"
    ))
    println("[durationPlusAssignValueClassAbiMatchesKotlinc]")
    officialLanguageJarResults.clear()
    caseDurationPlusAssignValueClassAbiMatchesKotlinc()
    check(officialLanguageJarResults == listOf(
        "50"
    ))
    println("[durationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath]")
    officialLanguageJarResults.clear()
    caseDurationNullablePlusValueClassAbiMatchesKotlincWithoutClasspath()
    check(officialLanguageJarResults == listOf(
        "50",
        "null"
    ))
    println("[qualifiedKotlinUnitValuesUseJvmObjects]")
    rowsQualifiedKotlinUnitValuesUseJvmObjects.clear()
    caseQualifiedKotlinUnitValuesUseJvmObjects()
    check(rowsQualifiedKotlinUnitValuesUseJvmObjects == listOf("true", "true", "true", "true", "true"))
    println("[groupingByFoldToInlinesAndSupportsNonLocalReturn]")
    rowsGroupingByFoldToInlinesAndSupportsNonLocalReturn.clear()
    caseGroupingByFoldToInlinesAndSupportsNonLocalReturn()
    check(rowsGroupingByFoldToInlinesAndSupportsNonLocalReturn == listOf("{z=100, a=12, b=15, c=6}", "true", "{z=100, a=15, b=24, c=14}", "-1", "0", "-2", "0"))
    println("[kuu4734UserTextExtensionReferenceIsNotRedirected]")
    officialLanguageJarResults.clear()
    caseKuu4734UserTextExtensionReferenceIsNotRedirected()
    check(officialLanguageJarResults == listOf(
        "[mine: a]"
    ))
    println("[collection_transforms_resolve_and_run_on_j_v_m]")
    officialLanguageJarResults.clear()
    caseCollectionTransformsResolveAndRunOnJVM()
    check(officialLanguageJarResults == listOf("[1, 2, 3]", "[2, 3]", "[1, 3]", "[1, 2]", "[0, 2, 6]"))
    println("[arrayWithIndexUsesUserDefinedExtension]")
    officialLanguageJarResults.clear()
    caseArrayWithIndexUsesUserDefinedExtension()
    check(officialLanguageJarResults == listOf("9:90", "9:90"))
    println("[namedContextParameter]")
    caseNamedContextParameter()
    println("[explicitContextParameter]")
    caseExplicitContextParameter()
    println("[duration_seconds_and_measure_time]")
    caseDurationSecondsAndMeasureTime()
}
