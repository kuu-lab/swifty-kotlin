// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the explicit official Kotlin classpath contract.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-classpath

private val rowsClosedFloatingPointRangesSupportContains = mutableListOf<String>()
private fun <T> observeClosedFloatingPointRangesSupportContains(value: T) {
    val text = value.toString()
    rowsClosedFloatingPointRangesSupportContains.add(text)
    println(text)
}

private fun caseClosedFloatingPointRangesSupportContains() {
    observeClosedFloatingPointRangesSupportContains((1.0..2.0).contains(1.5))
    observeClosedFloatingPointRangesSupportContains((1.0..2.0).contains(2.5))
    observeClosedFloatingPointRangesSupportContains((1.0f..2.0f).contains(1.5f))
    observeClosedFloatingPointRangesSupportContains((1.0f..2.0f).contains(2.5f))
    observeClosedFloatingPointRangesSupportContains((2.0..1.0).isEmpty())
    observeClosedFloatingPointRangesSupportContains((2.0f..1.0f).isEmpty())
    val doubleRange = 1.0..2.0
    val floatRange = 1.0f..2.0f
    observeClosedFloatingPointRangesSupportContains(doubleRange.contains(2.0))
    observeClosedFloatingPointRangesSupportContains(floatRange.contains(2.0f))
}

private val rowsDelegatedGetOrDefaultUsesOverriddenGet = mutableListOf<String>()
private fun <T> observeDelegatedGetOrDefaultUsesOverriddenGet(value: T) {
    val text = value.toString()
    rowsDelegatedGetOrDefaultUsesOverriddenGet.add(text)
    println(text)
}

class ReadOnlyMap : Map<String, Int> by mapOf("k" to 1)
class ReadWriteMap : MutableMap<String, Int> by mutableMapOf("a" to 1)
class OverridingGet(private val backing: MutableMap<String, Int?>) : MutableMap<String, Int?> by backing {
    override fun get(key: String): Int? = if (key == "override") 20 else backing.get(key)
}

private fun caseDelegatedGetOrDefaultUsesOverriddenGet() {
    observeDelegatedGetOrDefaultUsesOverriddenGet(ReadOnlyMap()["k"])
    observeDelegatedGetOrDefaultUsesOverriddenGet(ReadWriteMap()["a"])
    val overriding = OverridingGet(mutableMapOf())
    observeDelegatedGetOrDefaultUsesOverriddenGet(overriding.get("override"))
    observeDelegatedGetOrDefaultUsesOverriddenGet(overriding.getOrDefault("override", 9))
}


private val rowsMapPropertyDelegationUsesBundledAccessors = mutableListOf<String>()
private fun <T> observeMapPropertyDelegationUsesBundledAccessors(value: T) {
    val text = value.toString()
    rowsMapPropertyDelegationUsesBundledAccessors.add(text)
    println(text)
}

private fun caseMapPropertyDelegationUsesBundledAccessors() {
    val values = mapOf("x" to 7)
    val x: Int by values
    observeMapPropertyDelegationUsesBundledAccessors(x)

    val nullableKeys = mapOf<String?, String>("name" to "Ada")
    val name: String by nullableKeys
    observeMapPropertyDelegationUsesBundledAccessors(name)

    val mutableValues = mutableMapOf("count" to 1)
    var count: Int by mutableValues
    observeMapPropertyDelegationUsesBundledAccessors(count)
    count = 2
    observeMapPropertyDelegationUsesBundledAccessors(mutableValues["count"])
}

private val rowsMapHigherOrderFunctionsUseBundledStdlib = mutableListOf<String>()
private fun <T> observeMapHigherOrderFunctionsUseBundledStdlib(value: T) {
    val text = value.toString()
    rowsMapHigherOrderFunctionsUseBundledStdlib.add(text)
    println(text)
}

private fun caseMapHigherOrderFunctionsUseBundledStdlib() {
    val values = mapOf("a" to 1)
    observeMapHigherOrderFunctionsUseBundledStdlib(values.getOrElse("missing") { observeMapHigherOrderFunctionsUseBundledStdlib("missing-default"); 0 })
    observeMapHigherOrderFunctionsUseBundledStdlib(values.getOrElse("a") { observeMapHigherOrderFunctionsUseBundledStdlib("unused-getOrElse"); -1 })

    val mutable = mutableMapOf<String, Int>()
    observeMapHigherOrderFunctionsUseBundledStdlib(mutable.getOrPut("a") { observeMapHigherOrderFunctionsUseBundledStdlib("insert-default"); 5 })
    observeMapHigherOrderFunctionsUseBundledStdlib(mutable.getOrPut("a") { observeMapHigherOrderFunctionsUseBundledStdlib("unused-getOrPut"); 6 })
    observeMapHigherOrderFunctionsUseBundledStdlib(mutable)

    observeMapHigherOrderFunctionsUseBundledStdlib(values.mapKeys { it.key.uppercase() })
    observeMapHigherOrderFunctionsUseBundledStdlib(values.mapValues { it.value * 10 })
    observeMapHigherOrderFunctionsUseBundledStdlib(values.filterKeys { it == "a" })
    observeMapHigherOrderFunctionsUseBundledStdlib(values.filterValues { it > 0 })
}

private val rowsMapForEachSupportsEntryDestructuring = mutableListOf<String>()
private fun <T> observeMapForEachSupportsEntryDestructuring(value: T) {
    val text = value.toString()
    rowsMapForEachSupportsEntryDestructuring.add(text)
    println(text)
}

private fun caseMapForEachSupportsEntryDestructuring() {
    val analytics = mapOf("view" to 3, "click" to 1)
    analytics.forEach { (dest, events) -> observeMapForEachSupportsEntryDestructuring("$dest:$events") }
    analytics.forEach { entry -> observeMapForEachSupportsEntryDestructuring("${entry.key}=${entry.value}") }
    analytics.forEach { dest, events -> observeMapForEachSupportsEntryDestructuring("[$dest]=$events") }
}

private val rowsMapForEachEntryLambdaSupportsNonLocalReturn = mutableListOf<String>()
private fun <T> observeMapForEachEntryLambdaSupportsNonLocalReturn(value: T) {
    val text = value.toString()
    rowsMapForEachEntryLambdaSupportsNonLocalReturn.add(text)
    println(text)
}

fun firstByEntry(): Int {
    mapOf("a" to 1, "b" to 2).forEach { e -> if (e.key == "a") return e.value }
    return 0
}
fun firstByDestructured(): Int {
    mapOf("x" to 5, "y" to 6).forEach { (k, v) -> if (k == "y") return v }
    return 0
}
fun firstByKeyValue(): String {
    var seen = ""
    mapOf("p" to 7, "q" to 8).forEach { k, v -> seen += "$k$v;" }
    return seen
}
fun labeled(): String {
    var s = ""
    mapOf("m" to 1).forEach l@{ e -> s += e.key; if (e.key == "m") return@l; s += "!" }
    return s
}
private fun caseMapForEachEntryLambdaSupportsNonLocalReturn() {
    observeMapForEachEntryLambdaSupportsNonLocalReturn(firstByEntry())
    observeMapForEachEntryLambdaSupportsNonLocalReturn(firstByDestructured())
    observeMapForEachEntryLambdaSupportsNonLocalReturn(firstByKeyValue())
    observeMapForEachEntryLambdaSupportsNonLocalReturn(labeled())
}

private val rowsMapForEachEvaluatesCallbackBeforeIterating = mutableListOf<String>()
private fun <T> observeMapForEachEvaluatesCallbackBeforeIterating(value: T) {
    val text = value.toString()
    rowsMapForEachEvaluatesCallbackBeforeIterating.add(text)
    println(text)
}

fun entryAction(m: MutableMap<String, Int>): (Map.Entry<String, Int>) -> Unit {
    m["b"] = 2
    return { e -> observeMapForEachEvaluatesCallbackBeforeIterating("e:${e.key}=${e.value}") }
}
fun pairAction(m: MutableMap<String, Int>): (String, Int) -> Unit {
    m["c"] = 3
    return { k, v -> observeMapForEachEvaluatesCallbackBeforeIterating("p:$k=$v") }
}
private fun caseMapForEachEvaluatesCallbackBeforeIterating() {
    val m1 = mutableMapOf("a" to 1)
    m1.forEach(entryAction(m1))
    val m2 = mutableMapOf("x" to 7)
    m2.forEach(pairAction(m2))
}

private val rowsMutableMapPutAllCopiesMappedValues = mutableListOf<String>()
private fun <T> observeMutableMapPutAllCopiesMappedValues(value: T) {
    val text = value.toString()
    rowsMutableMapPutAllCopiesMappedValues.add(text)
    println(text)
}

fun submitInteraction(actionContext: Map<String, Any>? = null) {
    val actionContextFinal = mutableMapOf<String, String>()
    actionContextFinal["source"] = "test"
    actionContext?.let {
        actionContextFinal.putAll(it.mapValues { (_, value) -> value.toString() })
    }
    observeMutableMapPutAllCopiesMappedValues(actionContextFinal)
}

private fun caseMutableMapPutAllCopiesMappedValues() {
    submitInteraction(mapOf("source" to "override", "count" to 2, "label" to "x"))
    submitInteraction()
}

private val rowsMapFactoriesAndConversions = mutableListOf<String>()
private fun <T> observeMapFactoriesAndConversions(value: T) {
    val text = value.toString()
    rowsMapFactoriesAndConversions.add(text)
    println(text)
}

private fun caseMapFactoriesAndConversions() {
    val original = linkedMapOf("b" to 2, "a" to 1, "b" to 3)
    observeMapFactoriesAndConversions(original)

    val mutableCopy = original.toMutableMap()
    mutableCopy["c"] = 4
    observeMapFactoriesAndConversions(original)
    observeMapFactoriesAndConversions(mutableCopy)

    val empty = mutableMapOf<String, Int>()
    observeMapFactoriesAndConversions(empty.toMap())
    observeMapFactoriesAndConversions(mapOf("only" to 7).toMap())
    observeMapFactoriesAndConversions(original.toMap())
    observeMapFactoriesAndConversions(original.toSortedMap())
    observeMapFactoriesAndConversions(sortedMapOf("b" to 2, "a" to 1, "b" to 3))
}

fun main() {
    println("[closedFloatingPointRangesSupportContains]")
    rowsClosedFloatingPointRangesSupportContains.clear()
    caseClosedFloatingPointRangesSupportContains()
    check(rowsClosedFloatingPointRangesSupportContains == listOf("true", "false", "true", "false", "true", "true", "true", "true"))
    println("[delegatedGetOrDefaultUsesOverriddenGet]")
    rowsDelegatedGetOrDefaultUsesOverriddenGet.clear()
    caseDelegatedGetOrDefaultUsesOverriddenGet()
    check(rowsDelegatedGetOrDefaultUsesOverriddenGet == listOf("1", "1", "20", "20"))
    println("[mapPropertyDelegationUsesBundledAccessors]")
    rowsMapPropertyDelegationUsesBundledAccessors.clear()
    caseMapPropertyDelegationUsesBundledAccessors()
    check(rowsMapPropertyDelegationUsesBundledAccessors == listOf("7", "Ada", "1", "2"))
    println("[map_higher_order_functions_use_bundled_stdlib]")
    caseMapHigherOrderFunctionsUseBundledStdlib()
    check(rowsMapHigherOrderFunctionsUseBundledStdlib == listOf("missing-default", "0", "1", "insert-default", "5", "5", "{a=5}", "{A=1}", "{a=10}", "{a=1}", "{a=1}"))
    println("[map_for_each_supports_entry_destructuring]")
    caseMapForEachSupportsEntryDestructuring()
    check(rowsMapForEachSupportsEntryDestructuring == listOf("view:3", "click:1", "view=3", "click=1", "[view]=3", "[click]=1"))
    println("[map_for_each_entry_lambda_supports_non_local_return]")
    caseMapForEachEntryLambdaSupportsNonLocalReturn()
    check(rowsMapForEachEntryLambdaSupportsNonLocalReturn == listOf("1", "6", "p7;q8;", "m"))
    println("[map_for_each_evaluates_callback_before_iterating]")
    caseMapForEachEvaluatesCallbackBeforeIterating()
    check(rowsMapForEachEvaluatesCallbackBeforeIterating == listOf("e:a=1", "e:b=2", "p:x=7", "p:c=3"))
    println("[mutable_map_put_all_copies_mapped_values]")
    caseMutableMapPutAllCopiesMappedValues()
    check(rowsMutableMapPutAllCopiesMappedValues == listOf("{source=override, count=2, label=x}", "{source=test}"))
    println("[map_factories_and_conversions]")
    caseMapFactoriesAndConversions()
    check(rowsMapFactoriesAndConversions == listOf("{b=3, a=1}", "{b=3, a=1}", "{b=3, a=1, c=4}", "{}", "{only=7}", "{b=3, a=1}", "{a=1, b=3}", "{a=1, b=3}"))
}
