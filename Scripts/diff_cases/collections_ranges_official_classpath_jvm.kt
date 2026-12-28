// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the explicit official Kotlin classpath contract.
// DIFF_JVM_RUNTIME_PARITY: official-class-with-classpath

@file:OptIn(kotlin.ExperimentalUnsignedTypes::class)

import kotlin.collections.isEmpty as standardEmpty

private var genericClampComparisonCount = 0
private class GenericClampRank(val rank: Int) : Comparable<GenericClampRank> {
    override fun compareTo(other: GenericClampRank): Int {
        genericClampComparisonCount++
        return rank.compareTo(other.rank)
    }
}
private fun <T : Comparable<T>> clampGeneric(value: T, minimum: T): T =
    value.coerceAtLeast(minimumValue = minimum)
private fun GenericClampRank.coerceAtLeast(label: String): String = "$label:$rank"
private class CompareValuesSelfObserved(private val fail: Boolean) : Comparable<CompareValuesSelfObserved> {
    var calls = 0
    override fun compareTo(other: CompareValuesSelfObserved): Int {
        calls++
        if (fail) error("self compare")
        return 0
    }
}

private fun caseGenericCoerceAtLeast() {
    val low = GenericClampRank(-5)
    val minimum = GenericClampRank(3)
    val equal = GenericClampRank(3)
    val high = GenericClampRank(9)
    println(clampGeneric(low, minimum) === minimum)
    println(clampGeneric(equal, minimum) === equal)
    println(clampGeneric(high, minimum) === high)
    println(genericClampComparisonCount)
    println(clampGeneric("a", "b"))
    println(clampGeneric("z", "b"))
    println(high.coerceAtLeast(label = "lexical"))
    println(2.coerceAtLeast(3))
    val same = CompareValuesSelfObserved(false)
    println(kotlin.comparisons.compareValues(same, same))
    println(same.calls)
    println(kotlin.comparisons.compareValuesBy(1, 2) { same })
    println(same.calls)
    println(kotlin.comparisons.compareValues<CompareValuesSelfObserved>(null, null))
    println(kotlin.comparisons.compareValues(null, same))
    println(kotlin.comparisons.compareValues(same, null))
    println(same.calls)
    val throwing = CompareValuesSelfObserved(true)
    try {
        println(kotlin.comparisons.compareValues(throwing, throwing))
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(throwing.calls)
}

private val rowsClosedFloatingPointRangesSupportContains = mutableListOf<String>()
private fun <T> observeClosedFloatingPointRangesSupportContains(value: T) {
    val text = value.toString()
    rowsClosedFloatingPointRangesSupportContains.add(text)
    println(text)
}

private class CustomOpenIntWindow : OpenEndRange<Int> {
    override val start: Int get() = 3
    override val endExclusive: Int get() = 8
    override operator fun contains(value: Int): Boolean = value == 4
    override fun isEmpty(): Boolean = false
}

private fun describeOpenIntWindow(range: OpenEndRange<Int>): String =
    "${range.start}:${range.endExclusive}:${range.contains(4)}:${range.isEmpty()}"

private fun caseDeclaredOpenRangeInterfaceDispatch() {
    println(describeOpenIntWindow(CustomOpenIntWindow()))
    println(describeOpenIntWindow((1..<4) as OpenEndRange<Int>))
    val range: OpenEndRange<Int>? = null
    println(range?.contains(4))
}

private fun describeClosedIntRange(range: ClosedRange<Int>): String =
    "${range.start}:${range.endInclusive}:${range.contains(2)}:${range.isEmpty()}"

private fun caseIntRangeNominalInterfaces() {
    val range: IntRange = 1..<4
    println(describeOpenIntWindow(range))
    println(describeClosedIntRange(range))
    println(range.start)
    println(range.endInclusive)
    println(range.endExclusive)
    val maximum: OpenEndRange<Int> = 0..Int.MAX_VALUE
    try {
        println(maximum.endExclusive)
    } catch (_: IllegalStateException) {
        println("overflow")
    }
}

private fun openLongRangeEndpointObservation(range: OpenEndRange<Long>): String =
    "${range.start}:${range.endExclusive}:${range.contains(2L)}:${range.isEmpty()}"
private fun closedLongRangeEndpointObservation(range: ClosedRange<Long>): String =
    "${range.start}:${range.endInclusive}:${range.contains(2L)}:${range.isEmpty()}"
private fun openCharRangeEndpointObservation(range: OpenEndRange<Char>): String =
    "${range.start}:${range.endExclusive}:${range.contains('b')}:${range.isEmpty()}"
private fun closedCharRangeEndpointObservation(range: ClosedRange<Char>): String =
    "${range.start}:${range.endInclusive}:${range.contains('b')}:${range.isEmpty()}"
private fun casePortableWideRangeEndpoints() {
    val longs: LongRange = 1L..3L
    println(openLongRangeEndpointObservation(longs))
    println(closedLongRangeEndpointObservation(longs))
    println(longs.start)
    println(longs.endInclusive)
    println(longs.endExclusive)
    val chars: CharRange = 'a'..'c'
    println(openCharRangeEndpointObservation(chars))
    println(closedCharRangeEndpointObservation(chars))
    println(chars.start)
    println(chars.endInclusive)
    println(chars.endExclusive)
    val wide: LongRange = Long.MIN_VALUE..(Long.MIN_VALUE + 2)
    println(wide.start)
    println(wide.endExclusive)
    val maxLong: OpenEndRange<Long> = 0L..Long.MAX_VALUE
    try { println(maxLong.endExclusive) } catch (_: IllegalStateException) { println("Long overflow") }
    val maxChar: OpenEndRange<Char> = 'a'..Char.MAX_VALUE
    try { println(maxChar.endExclusive) } catch (_: IllegalStateException) { println("Char overflow") }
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

private fun ClosedFloatingPointRange<Double>.start(): String = "extension:" + start
private fun ClosedFloatingPointRange<Float>.endInclusive(): String = "extension:" + endInclusive

private fun caseTypedFloatingRangeEndpoints() {
    val doubles: ClosedFloatingPointRange<Double> = 1.0..3.0
    val floats: ClosedFloatingPointRange<Float> = 1f..3f
    println(doubles.start)
    println(floats.endInclusive)
    println(doubles.start())
    println(floats.endInclusive())
    println(doubles.lessThanOrEquals(2.0, 3.0))
    println(floats.lessThanOrEquals(3f, 2f))
}

private val rowsDelegatedGetOrDefaultUsesOverriddenGet = mutableListOf<String>()
private fun <T> observeDelegatedGetOrDefaultUsesOverriddenGet(value: T) {
    val text = value.toString()
    rowsDelegatedGetOrDefaultUsesOverriddenGet.add(text)
    println(text)
}

private fun <T : Comparable<T>> clampNominalRange(value: T, range: ClosedFloatingPointRange<T>): T =
    value.coerceIn(range = range)
private fun <T : Comparable<T>> clampLexicalRange(value: T, range: ClosedFloatingPointRange<T>): String {
    fun <R : Comparable<R>> R.coerceIn(range: ClosedFloatingPointRange<R>): String = "lexical:${range.start}"
    return value.coerceIn(range = range)
}
private fun Float.coerceIn(label: String): String = "$label:$this"
private fun caseFloatingRangeCoercion() {
    println(clampNominalRange(4.0, 1.0..3.0))
    println(clampNominalRange(-1f, 0f..3f))
    println(clampNominalRange(-0.0f, 0f..3f).toRawBits())
    println(clampNominalRange(Float.NaN, 0f..3f).isNaN())
    try { println(clampNominalRange(1.0, 3.0..2.0)) } catch (_: IllegalArgumentException) { println("range empty") }
    println(clampLexicalRange(9.0, 1.0..3.0))
    println(3f.coerceIn(label = "lexical"))
    println(50L.coerceIn(0L, 5L))
    println(4.0.coerceIn(1.0..3.0))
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


private fun emptyCompanionLongRange(): LongRange = LongRange.EMPTY
private fun emptyCompanionCharRange(): CharRange = CharRange.Companion.EMPTY
private fun caseEmptyRangeCompanions() {
    println(emptyCompanionLongRange().isEmpty())
    println(emptyCompanionCharRange().isEmpty())
    println(emptyCompanionLongRange() === LongRange.Companion.EMPTY)
    println(emptyCompanionCharRange() === CharRange.EMPTY)
    println(emptyCompanionLongRange().first)
    println(emptyCompanionLongRange().last)
    println(emptyCompanionCharRange().first.code)
    println(emptyCompanionCharRange().last.code)
    println(IntRange.EMPTY.isEmpty())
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
    fun capturedDefault(key: String): Int {
        val assigned: Int
        return values.getOrElse(key) {
            assigned = 7
            assigned
        }
    }
    observeMapHigherOrderFunctionsUseBundledStdlib(capturedDefault("missing"))
    observeMapHigherOrderFunctionsUseBundledStdlib(capturedDefault("a"))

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

private class CoerceIntWindow(
    override val start: Int,
    override val endInclusive: Int
) : ClosedRange<Int> {
    override fun isEmpty(): Boolean = start > endInclusive
}
private fun Int.coerceIn(label: String): String = "$label:$this"
private fun clampInRange(value: Int, range: ClosedRange<Int>): Int = value.coerceIn(range = range)
private fun clampByBounds(value: Int, low: Int, high: Int): Int =
    value.coerceIn(minimumValue = low, maximumValue = high)
private fun caseDeclaredIntCoercion() {
    val window = CoerceIntWindow(-3, 4)
    println(3.coerceIn(label = "lexical"))
    println(clampInRange(-5, window))
    println(clampInRange(2, window))
    println(clampInRange(8, window))
    println(clampByBounds(Int.MIN_VALUE, -8, 9))
    println(clampByBounds(Int.MAX_VALUE, -8, 9))
    try { println(clampInRange(0, CoerceIntWindow(4, -3))) } catch (_: IllegalArgumentException) { println("empty range") }
    try { println(clampByBounds(0, 3, 2)) } catch (_: IllegalArgumentException) { println("inverted bounds") }
}

private val rowsSortedRangeDirect = mutableListOf<String>()
private fun <T> observeSortedRangeDirect(x: T) { val text = x.toString(); rowsSortedRangeDirect.add(text); println(text) }
private fun caseM22SortedCollectionRangeMethods() {
    val set: java.util.SortedSet<Int> = java.util.TreeSet<Int>()
    set.add(1)
    set.add(2)
    set.add(4)
    set.add(6)
    val subset = set.subSet(2, 5)
    observeSortedRangeDirect(subset.headSet(5))
    observeSortedRangeDirect(subset.tailSet(2))
    try {
        subset.subSet(1, 3)
        observeSortedRangeDirect("nested set range accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("nested set range rejected")
    }
    observeSortedRangeDirect(set.headSet(4))
    observeSortedRangeDirect(set.tailSet(4))
    observeSortedRangeDirect(subset)
    set.add(3)
    observeSortedRangeDirect(subset)
    subset.remove(3)
    observeSortedRangeDirect(set)
    try {
        subset.add(5)
        observeSortedRangeDirect("out-of-range set add accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("out-of-range set add rejected")
    }
    try {
        set.subSet(5, 2)
        observeSortedRangeDirect("invalid set range accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("invalid set range rejected")
    }

    val map: java.util.SortedMap<Int, String> = sortedMapOf(1 to "a", 2 to "b", 4 to "d", 6 to "f")
    observeSortedRangeDirect(map.headMap(4))
    observeSortedRangeDirect(map.tailMap(4))
    val subMap = map.subMap(2, 5)
    observeSortedRangeDirect(subMap.subMap(2, 5))
    try {
        subMap.subMap(1, 3)
        observeSortedRangeDirect("nested map range accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("nested map range rejected")
    }
    observeSortedRangeDirect(subMap)
    map.put(3, "c")
    observeSortedRangeDirect(subMap)
    subMap.remove(3)
    observeSortedRangeDirect(map)
    try {
        subMap.put(5, "e")
        observeSortedRangeDirect("out-of-range map put accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("out-of-range map put rejected")
    }
    try {
        map.subMap(5, 2)
        observeSortedRangeDirect("invalid map range accepted")
    } catch (error: IllegalArgumentException) {
        observeSortedRangeDirect("invalid map range rejected")
    }
}

private val outputCollectionAggregate = mutableListOf<String>()

private fun observeCollectionAggregate(value: Any?) {
    val text = value.toString()
    outputCollectionAggregate.add(text)
    println(text)
}

private fun checkCollectionAggregate(vararg expected: String) {
    check(outputCollectionAggregate == expected.toList())
}

private data class HalfOpenLongEndpoint(val value: Int)
private operator fun HalfOpenLongEndpoint.rangeUntil(other: HalfOpenLongEndpoint): String = "${value}:${other.value}"

private fun jvmLongUntil(start: Long, end: Long): LongRange = start..<end
private var longUntilOrder = ""
private fun firstLongUntilValue(): Long { longUntilOrder += "L"; return 1L }
private fun lastLongUntilValue(): Long { longUntilOrder += "R"; return 4L }
private fun caseLongHalfOpenRanges() {
    val inferred = 1L..<4L
    println(inferred)
    println(jvmLongUntil(Long.MIN_VALUE, Long.MIN_VALUE + 2))
    println(jvmLongUntil(1L, Long.MIN_VALUE))
    println(jvmLongUntil(Long.MAX_VALUE - 2, Long.MAX_VALUE))
    println(jvmLongUntil(5L, 2L))
    val leftWide: LongRange = 1L..<4
    val rightWide: LongRange = 1..<4L
    println(leftWide)
    println(rightWide)
    println(HalfOpenLongEndpoint(1)..<HalfOpenLongEndpoint(4))
    val ints: IntRange = 1..<4
    println(ints)
    println(firstLongUntilValue()..<lastLongUntilValue())
    println(longUntilOrder)
}

private fun caseCollectionAggregates() {
    outputCollectionAggregate.clear()
    observeCollectionAggregate(listOf(127.toByte(), 1.toByte()).sum())
    observeCollectionAggregate(listOf(32767.toShort(), 1.toShort()).sum())
    observeCollectionAggregate(listOf(10, 20).sum())
    observeCollectionAggregate(listOf(30L, 40L).sum())
    observeCollectionAggregate(listOf(1.25f, 2.75f).sum())
    observeCollectionAggregate(listOf(1.25, 2.75).sum())
    observeCollectionAggregate(listOf(1u, 2u).sum())
    observeCollectionAggregate(listOf(1uL, 2uL).sum())
    observeCollectionAggregate(listOf(UByte.MAX_VALUE, 1.toUByte()).sum())
    observeCollectionAggregate(listOf(UShort.MAX_VALUE, 1.toUShort()).sum())
    observeCollectionAggregate(listOf(UInt.MAX_VALUE, 1u).sum())
    observeCollectionAggregate(listOf(2, 4).average())
    observeCollectionAggregate(emptyList<Double>().average().isNaN())
    observeCollectionAggregate((5..1).average().isNaN())
    observeCollectionAggregate(listOf(1, 2, 3).runningReduce { accumulator, element -> accumulator + element })
    checkCollectionAggregate(
        "128", "32768", "30", "70", "4.0",
        "4.0", "3", "3", "256", "65536",
        "0", "3.0", "true", "true", "[1, 3, 6]"
    )
}

fun IntArray.isEmpty(): Boolean = false
fun UIntArray.isEmpty(): Boolean = false
private fun caseArrayIsEmptyPreservesExtensionAndMemberPrecedence() {
    println(IntArray(0).isEmpty())
    println(IntArray(0).standardEmpty())
    println(UIntArray(0).isEmpty())
}

private class JvmCollectionMarker : RandomAccess
private fun markerToJava(value: RandomAccess): java.util.RandomAccess = value
private fun markerFromJava(value: java.util.RandomAccess): RandomAccess = value

private fun caseJvmRandomAccessTypealias() {
    val marker: RandomAccess = JvmCollectionMarker()
    println(markerToJava(marker) is JvmCollectionMarker)
    println(markerFromJava(java.util.ArrayList<Int>()) is java.util.ArrayList<*>)
    println((java.util.LinkedList<Int>() as Any) is RandomAccess)
}

private fun caseCollectionFactoryBinding() {
    val elements = arrayOf(3, 1, 3)
    val nullable = arrayOf("a", null, "b", "a")
    val pairs = arrayOf("x" to 1, "y" to 2, "x" to 3)
    println(listOf(element = 7))
    println(listOf(*elements))
    println(listOfNotNull(element = "a"))
    println(listOfNotNull(*nullable))
    println(mutableListOf(*elements))
    println(arrayListOf(*elements))
    println(setOf(element = 7))
    println(setOf(*elements))
    println(setOfNotNull(element = "a"))
    println(setOfNotNull(*nullable))
    println(mutableSetOf(*elements))
    val hash = hashSetOf(*elements)
    println(hash.size)
    println(hash.contains(1))
    println(linkedSetOf(*elements))
    println(mapOf(pair = "z" to 9))
    println(mapOf(*pairs))
    println(mutableMapOf(*pairs))
    println(emptyList<Int>())
    println(emptySet<Int>())
    println(emptyMap<String, Int>())
}

private class RangeOperatorDispatchProbe(val value: Int) {
    operator fun rangeTo(other: RangeOperatorDispatchProbe): String {
        println("rangeTo")
        return "$value:${other.value}"
    }
    operator fun rangeUntil(other: RangeOperatorDispatchProbe) {
        println("rangeUntil:$value:${other.value}")
    }
    infix fun downTo(other: RangeOperatorDispatchProbe): String {
        println("downTo")
        return "$value:${other.value}"
    }
    infix fun step(other: RangeOperatorDispatchProbe): String {
        println("step")
        return "$value:${other.value}"
    }
}
private fun rangeOperatorDispatchProbe(label: String, value: Int): RangeOperatorDispatchProbe {
    println(label)
    return RangeOperatorDispatchProbe(value)
}
private fun caseRangeOperatorDispatchOrder() {
    println(rangeOperatorDispatchProbe("left-rangeTo", 1)..rangeOperatorDispatchProbe("right-rangeTo", 2))
    rangeOperatorDispatchProbe("left-rangeUntil", 3)..<rangeOperatorDispatchProbe("right-rangeUntil", 4)
    println(rangeOperatorDispatchProbe("left-downTo", 5) downTo rangeOperatorDispatchProbe("right-downTo", 6))
    println(rangeOperatorDispatchProbe("left-step", 7) step rangeOperatorDispatchProbe("right-step", 8))
}

fun main() {
    println("[collection_factory_binding]")
    caseCollectionFactoryBinding()
    println("[range_operator_dispatch_order]")
    caseRangeOperatorDispatchOrder()
    println("[random_access_jdk_typealias]")
    caseJvmRandomAccessTypealias()
    println("[array_is_empty_preserves_extension_and_member_precedence]")
    caseArrayIsEmptyPreservesExtensionAndMemberPrecedence()
    println("[collection_aggregates]")
    caseCollectionAggregates()
    println("[closedFloatingPointRangesSupportContains]")
    rowsClosedFloatingPointRangesSupportContains.clear()
    caseClosedFloatingPointRangesSupportContains()
    check(rowsClosedFloatingPointRangesSupportContains == listOf("true", "false", "true", "false", "true", "true", "true", "true"))
    println("[typed_floating_range_endpoints]")
    caseTypedFloatingRangeEndpoints()
    println("[declared_open_range_interface_dispatch]")
    caseDeclaredOpenRangeInterfaceDispatch()
    println("[int_range_nominal_interfaces]")
    caseIntRangeNominalInterfaces()
    println("[portable_wide_range_endpoints]")
    casePortableWideRangeEndpoints()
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
    check(rowsMapHigherOrderFunctionsUseBundledStdlib == listOf("7", "1", "missing-default", "0", "1", "insert-default", "5", "5", "{a=5}", "{A=1}", "{a=10}", "{a=1}", "{a=1}"))
    println("[generic_coerce_at_least]")
    caseGenericCoerceAtLeast()
    println("[map_for_each_supports_entry_destructuring]")
    caseMapForEachSupportsEntryDestructuring()
    check(rowsMapForEachSupportsEntryDestructuring == listOf("view:3", "click:1", "view=3", "click=1", "[view]=3", "[click]=1"))
    println("[map_for_each_entry_lambda_supports_non_local_return]")
    caseMapForEachEntryLambdaSupportsNonLocalReturn()
    check(rowsMapForEachEntryLambdaSupportsNonLocalReturn == listOf("1", "6", "p7;q8;", "m"))
    println("[floating_range_coercion]")
    caseFloatingRangeCoercion()
    println("[map_for_each_evaluates_callback_before_iterating]")
    caseMapForEachEvaluatesCallbackBeforeIterating()
    check(rowsMapForEachEvaluatesCallbackBeforeIterating == listOf("e:a=1", "e:b=2", "p:x=7", "p:c=3"))
    println("[mutable_map_put_all_copies_mapped_values]")
    caseMutableMapPutAllCopiesMappedValues()
    check(rowsMutableMapPutAllCopiesMappedValues == listOf("{source=override, count=2, label=x}", "{source=test}"))
    println("[declared_int_coercion]")
    caseDeclaredIntCoercion()
    println("[map_factories_and_conversions]")
    caseMapFactoriesAndConversions()
    check(rowsMapFactoriesAndConversions == listOf("{b=3, a=1}", "{b=3, a=1}", "{b=3, a=1, c=4}", "{}", "{only=7}", "{b=3, a=1}", "{a=1, b=3}", "{a=1, b=3}"))
    println("[empty_range_companions]")
    caseEmptyRangeCompanions()
    println("[m22_sorted_collection_range_methods]")
    rowsSortedRangeDirect.clear()
    caseM22SortedCollectionRangeMethods()
    check(rowsSortedRangeDirect == listOf("[2, 4]", "[2, 4]", "nested set range rejected", "[1, 2]", "[4, 6]", "[2, 4]", "[2, 3, 4]", "[1, 2, 4, 6]", "out-of-range set add rejected", "invalid set range rejected", "{1=a, 2=b}", "{4=d, 6=f}", "{2=b, 4=d}", "nested map range rejected", "{2=b, 4=d}", "{2=b, 3=c, 4=d}", "{1=a, 2=b, 4=d, 6=f}", "out-of-range map put rejected", "invalid map range rejected"))
    println("[long_half_open_ranges]")
    caseLongHalfOpenRanges()
}
