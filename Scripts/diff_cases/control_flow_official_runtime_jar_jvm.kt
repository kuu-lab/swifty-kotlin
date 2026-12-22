// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-jar

import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

private val officialLanguageJarResults = mutableListOf<String>()

private fun <T> observeLanguageJarOfficial(actual: T) {
    val text = actual.toString()
    officialLanguageJarResults.add(text)
    println(text)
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

fun main() {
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
}
