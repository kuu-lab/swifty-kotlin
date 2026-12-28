// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve class output and both official/self-hosted JVM runtimes.
// DIFF_JVM_RUNTIME_PARITY: class

import java.lang.ref.WeakReference
import java.util.concurrent.ConcurrentHashMap

private var collectionAccessorOutput = StringBuilder()

private fun <T> observeAccessorLine(value: T) {
    val text = value.toString()
    collectionAccessorOutput.append(text).append('\n')
    println(text)
}

private fun <T> observeAccessorFragment(value: T) {
    val text = value.toString()
    collectionAccessorOutput.append(text)
    print(text)
}

private fun checkAccessorOutput(vararg expected: String) {
    check(collectionAccessorOutput.toString() == expected.joinToString(separator = "\n", postfix = "\n"))
}

fun List<Int>.implicitSize(): Int = size
fun List<Int>.implicitIteratorValue(): Int = iterator().next()
fun MutableList<Int>.implicitMutableSize(): Int = size
fun Set<Int>.implicitSetSize(): Int = size
fun Collection<Int>.implicitCollectionSize(): Int = size
fun Map<String, Int>.implicitSize(): Int = size
fun IntArray.implicitSize(): Int = size
private fun caseImplicitCollectionReceiver() {
    collectionAccessorOutput = StringBuilder()
    observeAccessorLine(listOf(1, 2).implicitSize())
    observeAccessorLine(listOf(7, 8).implicitIteratorValue())
    observeAccessorLine(mapOf("a" to 1).implicitSize())
    observeAccessorLine(mutableListOf(3, 4).implicitMutableSize())
    observeAccessorLine(setOf(5, 6).implicitSetSize())
    val collection: Collection<Int> = listOf(8, 9, 10)
    observeAccessorLine(collection.implicitCollectionSize())
    observeAccessorLine(intArrayOf(3, 4, 5).implicitSize())
    checkAccessorOutput(
        "2", "7", "1", "2", "2", "3", "3"
    )
}

private fun caseArrayDequeAsList() {
    collectionAccessorOutput = StringBuilder()
    val queue = ArrayDeque<String>()
    queue.addLast("right")
    queue.addFirst("left")
    val list: MutableList<String> = queue
    observeAccessorLine(queue.removeFirst())
    observeAccessorLine(list.removeAt(0))
    checkAccessorOutput("left", "right")
}

private fun caseHashCollectionStress() {
    collectionAccessorOutput = StringBuilder()
    val count = 100000
    val map = mutableMapOf<Int, Int>()
    val set = mutableSetOf<Int>()

    var value = 0
    while (value < count) {
        map[value] = value * 3
        set.add(value)
        value++
    }

    // Updating an existing key must keep its original position.
    map[0] = -1
    set.add(0)

    var checksum = 0
    value = 0
    while (value < count) {
        if (value % 997 == 0) {
            checksum += map[value] ?: 0
            if (set.contains(value)) checksum++
        }
        value++
    }

    observeAccessorLine("${map.size},${set.size},${map[0]},${map.keys.first()},${map.keys.last()},${set.first()},${set.last()},$checksum")
    checkAccessorOutput(
        "100000,100000,-1,0,99999,0,99999,15104650"
    )
}

private val resultsAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers = mutableListOf<String>()
private fun observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(value: Any?) {
    val text = value.toString()
    resultsAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers.add(text)
    println(text)
}

private class ReadonlyParityProbeSet<E>(private val elements: List<E>): AbstractSet<E>() {
    override val size: Int get() = elements.size
    override fun iterator(): Iterator<E> = elements.iterator()
}
private fun caseAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers() {
    val ordered = ReadonlyParityProbeSet(listOf(1, 2, 3))
    val reordered = ReadonlyParityProbeSet(listOf(3, 1, 2))
    val differentSize = ReadonlyParityProbeSet(listOf(1, 2))
    val differentElements = ReadonlyParityProbeSet(listOf(1, 2, 4))
    val withNull = ReadonlyParityProbeSet(listOf<String?>(null, "a"))
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered == reordered); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered.equals(reordered))
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered == differentSize); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered == differentElements)
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers((ordered as Any) == listOf(1, 2, 3)); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered.equals(null))
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(ordered.hashCode() == reordered.hashCode())
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(withNull.hashCode() == "a".hashCode())
    val set: Set<Int> = ordered
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(set.size); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(set.contains(2)); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(set.toList().size)
    val erased: Any = ordered
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(erased is Set<*>); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(erased is Collection<*>)
    observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers(erased is MutableSet<*>); observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers((erased as? MutableSet<Int>) == null)
    try { erased as MutableSet<Int>; observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers("bad") }
    catch (failure: ClassCastException) { observeAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers("readonly") }
}

private val resultsAbstractSetContainsAllUsesInheritedAndOverriddenImplementations = mutableListOf<String>()
private fun observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(value: Any?) {
    val text = value.toString()
    resultsAbstractSetContainsAllUsesInheritedAndOverriddenImplementations.add(text)
    println(text)
}

private open class ContainsAllParityProbeSet(private val elements: List<Int>): AbstractSet<Int>() {
    override val size: Int get() = elements.size
    override fun iterator(): Iterator<Int> = elements.iterator()
    fun containsTwoViaImplicitReceiver(): Boolean = containsAll(listOf(2))
}
private class ContainsAllParityRejectingSet: ContainsAllParityProbeSet(listOf(1, 2, 3)) {
    override fun containsAll(elements: Collection<Int>): Boolean = false
}
private fun caseAbstractSetContainsAllUsesInheritedAndOverriddenImplementations() {
    val concrete = ContainsAllParityProbeSet(listOf(1, 2, 3))
    val erased: AbstractSet<Int> = concrete
    val interfaceView: Set<Int> = concrete
    val overridden: AbstractSet<Int> = ContainsAllParityRejectingSet()
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(concrete.containsAll(listOf(2, 2)))
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(erased.containsAll(listOf(4)))
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(interfaceView.containsAll(emptyList<Int>()))
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(overridden.containsAll(listOf(2)))
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations(concrete.containsTwoViaImplicitReceiver())
    observeAbstractSetContainsAllUsesInheritedAndOverriddenImplementations((overridden as ContainsAllParityRejectingSet).containsTwoViaImplicitReceiver())
}

private fun caseCollectionDefaultAccessorFallbackOrder() {
    var calls = 0
    val values = mutableMapOf<String, Int?>("hit" to 7, "null" to null)
    println(values.getOrElse("hit") { println("unexpected"); calls++; 11 })
    println(values.getOrElse("null") { println("null-fallback"); calls++; 12 })
    println(values.getOrElse("missing") { println("missing-fallback"); calls++; 13 })
    println(values.getOrPut("null") { println("put-null"); calls++; 14 })
    println(values.getOrPut("null") { println("unexpected"); calls++; 15 })
    println(values.getOrPut("absent") { println("put-absent"); calls++; 16 })
    println(values["null"])
    println(values["absent"])
    println(calls)
    val list = listOf("present")
    println(list.getOrElse(0) { println("unexpected"); "fallback" })
    println(list.getOrElse(2) { println("list-fallback:$it"); "fallback" })
}

private fun caseCollectionMemberDispatch() {
    collectionAccessorOutput = StringBuilder()
    observeAccessorLine(listOf(1, 2, 3).reduce { a, b -> a + b })
    observeAccessorLine(listOf(1, 2, 3).subList(1, 3))
    observeAccessorLine(mapOf("a" to 1).containsValue(1))
    observeAccessorLine(listOf(4).getOrElse(0) { 99 })
    observeAccessorLine(listOf(4).getOrElse(8) { it })
    observeAccessorLine(mapOf("a" to 1).getOrElse("a") { 7 })
    observeAccessorLine(mapOf("a" to 1).getOrElse("b") { 7 })
    val mutable = mutableMapOf("a" to 1)
    observeAccessorLine(mutable.getOrPut("a") { 8 })
    observeAccessorLine(mutable.getOrPut("b") { 8 })
    observeAccessorLine(mutable)
    try {
        emptyList<Int>().reduce { a, b -> a + b }
        observeAccessorLine("empty-reduce-missed")
    } catch (_: UnsupportedOperationException) {
        observeAccessorLine("empty-reduce-threw")
    }
    checkAccessorOutput(
        "6", "[2, 3]", "true", "4",
        "8", "1", "7", "1",
        "8", "{a=1, b=8}", "empty-reduce-threw"
    )
}

private val linesCollectionContainsAllUsesCollectionArgumentABI = mutableListOf<String>()
private fun observeCollectionContainsAllUsesCollectionArgumentABI(value: Any?) {
    val text = value.toString()
    linesCollectionContainsAllUsesCollectionArgumentABI.add(text)
    println(text)
}

private fun caseCollectionContainsAllUsesCollectionArgumentABI() {
    val values: MutableList<Any> = mutableListOf("one", 2)
    observeCollectionContainsAllUsesCollectionArgumentABI(values.containsAll(listOf<Any>("one", 2)))
    observeCollectionContainsAllUsesCollectionArgumentABI(values.containsAll(listOf<Any>("missing")))
    observeCollectionContainsAllUsesCollectionArgumentABI(values.containsAll(emptyList<Any>()))
    val readOnly: Collection<Int> = listOf(3, 5)
    observeCollectionContainsAllUsesCollectionArgumentABI(readOnly.containsAll(listOf(5)))
    observeCollectionContainsAllUsesCollectionArgumentABI(readOnly.containsAll(listOf(7)))
}

private val linesCollectionContainsAllPinsBareFactoryArgumentFromReceiver = mutableListOf<String>()
private fun observeCollectionContainsAllPinsBareFactoryArgumentFromReceiver(value: Any?) {
    val text = value.toString()
    linesCollectionContainsAllPinsBareFactoryArgumentFromReceiver.add(text)
    println(text)
}

private fun caseCollectionContainsAllPinsBareFactoryArgumentFromReceiver() {
    val list = listOf(1, 2, 3)
    observeCollectionContainsAllPinsBareFactoryArgumentFromReceiver(list.containsAll(emptyList()))
    observeCollectionContainsAllPinsBareFactoryArgumentFromReceiver(list.containsAll(listOf()))
    observeCollectionContainsAllPinsBareFactoryArgumentFromReceiver(setOf("a").containsAll(emptyList()))
    observeCollectionContainsAllPinsBareFactoryArgumentFromReceiver(mutableListOf(4).containsAll(listOf(4)))
}

private val linesConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess = mutableListOf<String>()
private fun observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(value: Any?) {
    val text = value.toString()
    linesConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess.add(text)
    println(text)
}

private fun caseConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess() {
    val m = ConcurrentHashMap<String, String>()
    m["empty"] = ""
    m["value"] = "x"
    val removed = m.values.removeAll { it.isEmpty() }
    m["k"] = "v"
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(removed)
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.values.size)
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m["empty"])
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m["k"])
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.keys.contains("value"))
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.keys.contains("k"))
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.keys.remove("k"))
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.size)
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m.entries.size)
    observeConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess(m["k"])
}

private val linesConcurrentHashMapIndexedReadPreservesValueType = mutableListOf<String>()
private fun observeConcurrentHashMapIndexedReadPreservesValueType(value: Any?) {
    val text = value.toString()
    linesConcurrentHashMapIndexedReadPreservesValueType.add(text)
    println(text)
}

fun readString(map: ConcurrentHashMap<String, String>, token: String): String? = map[token]
fun readInt(map: ConcurrentHashMap<String, Int>, token: String): Int? = map[token]
fun readWeak(map: ConcurrentHashMap<String, WeakReference<String>>, token: String): String? = map[token]?.get()

private fun caseConcurrentHashMapIndexedReadPreservesValueType() {
    val m = ConcurrentHashMap<String, String>()
    m["a"] = "x"
    observeConcurrentHashMapIndexedReadPreservesValueType(readString(m, "a"))
    observeConcurrentHashMapIndexedReadPreservesValueType(readString(m, "missing"))
    val n = ConcurrentHashMap<String, Int>()
    n["a"] = 42
    observeConcurrentHashMapIndexedReadPreservesValueType(readInt(n, "a"))
    observeConcurrentHashMapIndexedReadPreservesValueType(readInt(n, "missing"))
    val refs = ConcurrentHashMap<String, WeakReference<String>>()
    refs["r"] = WeakReference("weak")
    observeConcurrentHashMapIndexedReadPreservesValueType(readWeak(refs, "r"))
    observeConcurrentHashMapIndexedReadPreservesValueType(readWeak(refs, "missing"))
}

private val linesMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements = mutableListOf<String>()
private fun observeMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements(value: Any?) {
    val text = value.toString()
    linesMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements.add(text)
    println(text)
}

private fun caseMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements() {
    val xs: MutableCollection<Int> = mutableListOf(1, 1)
    var seen = 0
    val changed = xs.removeAll { ++seen == 1 }
    observeMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements(changed)
    observeMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements(xs.size)
    observeMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements(xs.contains(1))
}

private fun caseIterableUnsignedSum() {
    val byteSum: UInt = listOf(UByte.MAX_VALUE, 1.toUByte()).sum()
    val shortSum: UInt = listOf(UShort.MAX_VALUE, 1.toUShort()).sum()
    val intSum: UInt = listOf(UInt.MAX_VALUE, 1u).sum()
    val longSum: ULong = listOf(ULong.MAX_VALUE, 1uL).sum()
    val widened: Iterable<UInt> = listOf(1u, 2u)
    check(byteSum == 256u && shortSum == 65536u)
    check(intSum == 0u && longSum == 0uL)
    check(widened.sum() == 3u)
    check(listOf(1uL, 2uL).sum() == 3uL)
    println(byteSum)
    println(shortSum)
    println(intSum)
    println(longSum)
    println(widened.sum())
    println(listOf(1uL, 2uL).sum())
    check(emptyList<UByte>().sum() == 0u)
    check(emptyList<UShort>().sum() == 0u)
    check(emptyList<UInt>().sum() == 0u)
    check(emptyList<ULong>().sum() == 0uL)
    println("empty unsigned sums are zero")
}


private fun casePrecompiledMutableListReverse() {
    val empty = mutableListOf<String>()
    val single = mutableListOf("one")
    val odd = mutableListOf("one", "two", "three")
    val even = mutableListOf("one", null, "three", "four")
    empty.reverse()
    single.reverse()
    odd.reverse()
    even.reverse()
    println(empty)
    println(single)
    println(odd)
    println(even)
}

private fun casePrecompiledIterableRemoveAll() {
    val values = mutableListOf(1, 2, 3, 2, 4)
    val iterable: MutableIterable<Int> = values
    println(iterable.removeAll { it % 2 == 0 })
    println(values)
    println(iterable.removeAll { false })
    println(values)
}

var builderOracleEscapedList: MutableList<Int>? = null
var builderOracleEscapedMap: MutableMap<Int, String>? = null
fun builderOracleResult(label: String, action: () -> Unit) {
    try { action(); println(label + "=OK") }
    catch (failure: Throwable) { println(label + "=" + failure::class.simpleName) }
}
fun builderOracleLeaveList(): Int {
    buildList<Int> { builderOracleEscapedList = this; add(11); return 7 }
    return -1
}
fun builderOracleLeaveMap(): Int {
    buildMap<Int, String> { builderOracleEscapedMap = this; put(11, "eleven"); return 8 }
    return -1
}
private fun caseCollectionBuildersPreserveCompletionReturnsAndEscapedReceiverState() {
    val numbers = buildList { add(1); add(2) }
    val labels = buildMap { put(1, "one"); put(2, "two"); put(1, "ONE") }
    println(numbers); println(labels)
    val assigned: Int
    val built = buildList<Int> { assigned = 12; builderOracleEscapedList = this; add(3); add(4) }
    println(assigned); println(built)
    println(built === builderOracleEscapedList)
    builderOracleResult("list-add") { builderOracleEscapedList!!.add(5) }
    builderOracleResult("list-set") { builderOracleEscapedList!![0] = 5 }
    builderOracleResult("list-remove") { builderOracleEscapedList!!.remove(99) }
    builderOracleResult("list-clear") { builderOracleEscapedList!!.clear() }
    println(built)
    val mapped = buildMap<Int, String>(capacity = 2) { builderOracleEscapedMap = this; put(3, "three") }
    println(mapped); println(mapped === builderOracleEscapedMap)
    builderOracleResult("map-put") { builderOracleEscapedMap!!.put(4, "four") }
    builderOracleResult("map-remove") { builderOracleEscapedMap!!.remove(99) }
    builderOracleResult("map-clear") { builderOracleEscapedMap!!.clear() }
    println(mapped)
    var called = 0
    builderOracleResult("negative-list") { buildList<Int>(-1) { called++ } }
    builderOracleResult("negative-map") { buildMap<Int, String>(-1) { called++ } }
    println(called)
    println(buildList<Int>(0) { add(6); return@buildList; add(9) })
    println(buildMap<Int, String>(0) { put(6, "six"); return@buildMap; put(9, "nine") })
    builderOracleResult("throw-list") { buildList<Int> { builderOracleEscapedList = this; add(9); throw IllegalStateException("stop") } }
    builderOracleEscapedList!!.add(10); println(builderOracleEscapedList)
    builderOracleResult("throw-map") { buildMap<Int, String> { builderOracleEscapedMap = this; put(9, "nine"); throw IllegalStateException("stop") } }
    builderOracleEscapedMap!!.put(10, "ten"); println(builderOracleEscapedMap)
    println(builderOracleLeaveList()); builderOracleEscapedList!!.add(12); println(builderOracleEscapedList)
    println(builderOracleLeaveMap()); builderOracleEscapedMap!!.put(12, "twelve"); println(builderOracleEscapedMap)
    println(buildList<Int> { } == emptyList<Int>())
    println(buildMap<Int, String> { } == emptyMap<Int, String>())
}

private fun caseCollectionArrayOperandsExpandElementsAndRemoveAllMatches() {
    val list = listOf(1, 2, 2, 3)
    val extra = arrayOf(2, 4, 4)
    println(list + extra); println(list.plus(extra).size)
    println(list - arrayOf(2, 3)); println(list.minus(arrayOf(2, 3)).size)
    val collection: Collection<Int> = list
    println(collection + extra)
    val iterable: Iterable<Int> = list
    println(iterable + extra); println(iterable - arrayOf(2, 3))
    println(list + emptyArray<Int>()); println(list - emptyArray<Int>())
    println(list); println(extra.toList())
    val set = setOf(3, 1, 2)
    val added: Set<Int> = set + arrayOf(2, 4, 4, 0)
    val removed: Set<Int> = set - arrayOf(3, 2, 2)
    println(added); println(removed); println(set)
    println(emptySet<Int>() + arrayOf(2, 2, 1))
    val nullable = listOf<Int?>(null, 1, null, 2)
    println(nullable - arrayOf<Int?>(null, 2))
    println(nullable + arrayOf<Int?>(null, 3))
    val primitive = intArrayOf(2, 3)
    val scalarArray: List<Any> = listOf(1) + primitive
    println(scalarArray.size)
    val nested: List<Array<Int>> = listOf(arrayOf(1)).plus<Array<Int>>(arrayOf(2, 3))
    println(nested.size); println(nested[1].toList())
    val map = mapOf(1 to "a", 2 to "b", 3 to "c")
    println(map - arrayOf(2, 3)); println(map.minus(arrayOf(9)))
    println(map - emptyArray<Int>()); println(map)
}

fun bulkOracle28Additions(): Sequence<Int> = sequence {
    println("consume add")
    yield(2); yield(4); yield(4)
}
fun bulkOracle28Removals(): Sequence<Int> = sequence {
    println("consume remove")
    yield(2); yield(3); yield(2)
}
private fun caseCollectionSequenceOperandsAreConsumedAsBulkInputs() {
    val list = listOf(1, 2, 2, 3)
    val result = list + bulkOracle28Additions()
    println(result); println(result.size)
    println(list - bulkOracle28Removals())
    val iterable: Iterable<Int> = list
    println(iterable + sequenceOf(5, 5)); println(iterable - sequenceOf(2, 3))
    println(list + emptySequence<Int>()); println(list - emptySequence<Int>())
    val set = setOf(3, 1, 2)
    val added: Set<Int> = set + bulkOracle28Additions()
    val removed: Set<Int> = set - bulkOracle28Removals()
    println(added); println(removed); println(set)
    val map = mapOf(1 to "a", 2 to "b", 3 to "c")
    println(map - sequenceOf(2, 3, 2)); println(map - emptySequence<Int>())
    println(map)
    val nullable = listOf<Int?>(null, 1, null, 2)
    println(nullable - sequenceOf<Int?>(null, 2))
    println(nullable + sequenceOf<Int?>(null, 3))
}

class BulkOracle91HashKey(val id: Int, val limit: Int = 1) {
    var calls = 0
    override fun hashCode(): Int {
        calls += 1
        if (calls > limit) throw IllegalStateException("extra hash")
        return 7
    }
}
fun bulkOracle91SingletonRemoval(kind: Int) {
    val key = BulkOracle91HashKey(1)
    val missing = BulkOracle91HashKey(2)
    val source = mapOf(key to (null as String?))
    try {
        val result: Map<BulkOracle91HashKey, String?> = when (kind) {
            0 -> source - emptyList<BulkOracle91HashKey>()
            1 -> source - emptyArray<BulkOracle91HashKey>()
            2 -> source - emptySequence<BulkOracle91HashKey>()
            else -> source - missing
        }
        println(result.size)
        println(result.values.iterator().next() == null)
    } catch (e: IllegalStateException) { println(e.message) }
    println(key.calls)
    println(missing.calls)
    println(source.size)
}
private fun caseMapMinusSingletonReadsEntryWithoutHashLookup() {
    bulkOracle91SingletonRemoval(0); bulkOracle91SingletonRemoval(1); bulkOracle91SingletonRemoval(2); bulkOracle91SingletonRemoval(3)
    val removed = BulkOracle91HashKey(3, 2)
    println((mapOf(removed to 1) - removed).size)
    println(removed.calls)
    val first = BulkOracle91HashKey(4, 10); val second = BulkOracle91HashKey(5, 10)
    val source = mapOf(first to 1, second to 2)
    first.calls = 0; second.calls = 0
    println((source - emptyList<BulkOracle91HashKey>()).size)
    println(first.calls); println(second.calls)
}

class BulkOracle112CompoundCounter(var value: Int) {
    operator fun plusAssign(other: Int) { value = value + other }
}
class BulkOracle112CompoundValue(val value: Int) {
    operator fun plus(other: Int): BulkOracle112CompoundValue = BulkOracle112CompoundValue(value + other)
}
class BulkOracle112CompoundOwner {
    var reads = 0
    var writes = 0
    private var stored = listOf(1)
    var values: List<Int>
        get() { reads = reads + 1; return stored }
        set(value) { writes = writes + 1; stored = value }
    var number = 1
    val counter = BulkOracle112CompoundCounter(1)
}
private fun caseResolvedCompoundAssignmentsPreserveReceiverAndReassignment() {
    var list: List<Int> = listOf(1, 2, 2)
    list += 3; list += listOf(4, 4)
    list -= 2; list -= arrayOf(4)
    list += sequenceOf(5, 5); list -= sequenceOf(3)
    println(list)
    var set: Set<Int> = setOf(2, 1)
    set += 1; set += arrayOf(3, 3)
    set -= listOf(2); set += sequenceOf(4, 4)
    println(set)
    val counter = BulkOracle112CompoundCounter(1); counter += 2; println(counter.value)
    var boxed = BulkOracle112CompoundValue(1); boxed += 2; println(boxed.value)
    val owner = BulkOracle112CompoundOwner(); owner.values += 2; owner.values -= listOf(1)
    println(owner.reads); println(owner.writes); println(owner.values)
    owner.counter += 3; println(owner.counter.value)
    var order: List<Int> = listOf(1)
    order += if (true) { order = listOf(9); 2 } else 0
    println(order)
    var numeric = 1; numeric += if (true) { numeric = 9; 2 } else 0
    println(numeric)
    var propertyOwner = BulkOracle112CompoundOwner(); val original = propertyOwner
    propertyOwner.values += if (true) { propertyOwner = BulkOracle112CompoundOwner(); 2 } else 0
    println(original.values); println(propertyOwner.values)
    var numericOwner = BulkOracle112CompoundOwner(); val originalNumeric = numericOwner
    numericOwner.number += if (true) { numericOwner = BulkOracle112CompoundOwner(); 2 } else 0
    println(originalNumeric.number); println(numericOwner.number)
    var overflow = Int.MAX_VALUE; overflow += 1; println(overflow)
    var unsigned = UInt.MAX_VALUE; unsigned += 1u; println(unsigned)
    var text = "a"; text += "b"; println(text)
}

private fun caseSetOperatorsRetainSetTypeAndIterationOrder() {
    val source = setOf(3, 1, 2)
    val duplicate: Set<Int> = source + 1
    println(duplicate); println(duplicate.size)
    val appended: Set<Int> = source.plus(4)
    println(appended)
    val other: Iterable<Int> = listOf(2, 4, 4, 0)
    val bulk: Set<Int> = source + other
    println(bulk)
    val removed: Set<Int> = source - 1
    println(removed)
    val missing: Set<Int> = source.minus(8)
    println(missing)
    val bulkRemoved: Set<Int> = source - listOf(3, 3, 2)
    println(bulkRemoved)
    println(source)
    val empty: Set<Int> = emptySet<Int>() + listOf(2, 2, 1)
    println(empty)
    val nullable = setOf<Int?>(null, 1, 2)
    val withoutNull: Set<Int?> = nullable - null
    println(withoutNull); println(nullable + listOf(null, 3))
    val iterable: Iterable<Int> = source
    val list: List<Int> = iterable + 1
    println(list)
}

private fun caseMutableCollectionBulkCallsAcceptRangeArguments() {
    val removed = mutableListOf(1, 2, 3, 4, 5)
    println(removed.removeAll(2..4))
    println(removed)
    val range = 2..4
    val viaLocal = mutableListOf(1, 2, 3, 4, 5)
    println(viaLocal.removeAll(range))
    println(viaLocal)
    val retained = mutableListOf(1, 2, 3, 4, 5)
    println(retained.retainAll(2..4))
    println(retained)
    val appended = mutableListOf(1, 2, 3)
    println(appended.addAll(2..4))
    println(appended)
    val set = mutableSetOf(1, 2, 3, 4, 5)
    println(set.removeAll(2..4))
    println(set)
    val stepped = mutableListOf(1, 2, 3, 4, 5, 6)
    println(stepped.removeAll(1..6 step 2))
    println(stepped)
    val collection: MutableCollection<Int> = mutableListOf(1, 2, 3, 4, 5)
    println(collection.removeAll(2..4))
    println(collection)
}

private fun caseReferenceArrayAsIterable() {
    val source = arrayOf<String?>("a", null)
    val iterable = source.asIterable()
    println(iterable.joinToString(","))
    source[0] = "changed"
    println(iterable.joinToString(","))
    println(emptyArray<String>().asIterable().joinToString(","))
    println(emptyArray<String>().asIterable() is List<*>)
}

private fun caseReferenceArrayAsList() {
    val source = arrayOf<String?>("ready", null)
    val view = source.asList()
    println(view)
    source[0] = "changed"
    println(view)
    println(emptyArray<String>().asList())
    println(arrayOf(arrayOf("nested")).asList()[0][0])
}

class CollectionCopyOracleParser<T>
fun collectionCopyOracleMutation(map: Map<String, Int>) {
    try {
        val changed = map as MutableMap<String, Int>
        changed["z"] = 9
        println("mutable")
    } catch (e: ClassCastException) { println("cast") }
      catch (e: UnsupportedOperationException) { println("immutable") }
}
private fun caseCollectionOperatorsPreserveCopiesAndOfficialRuntimeABI() {
    val list = listOf(1, 2, 2, 3)
    println(list + 4); println(list.plus(4))
    println(list + listOf(4, 5)); println(list.plus(listOf(4, 5)))
    println(list - 2); println(list.minus(2))
    println(list - setOf(1, 3)); println(list.minus(listOf(1, 3)))
    println(list)
    val map = mapOf("a" to 1, "b" to 2, "c" to 3)
    println(map - "b"); println(map.minus("missing"))
    println(map - setOf("a", "c"))
    println(map + ("b" to 7)); println(map.plus(mapOf("d" to 4)))
    println(map)
    val nullable = mapOf<String?, Int?>(null to null, "a" to 1)
    println(nullable - "a"); println(nullable + ("b" to null))
    val nullableList = listOf<Int?>(null, 1, null)
    println(nullableList - null); println(nullableList - listOf(null))
    val values: List<Any?> = emptyList()
    println((values + CollectionCopyOracleParser<Boolean>()).size)
    collectionCopyOracleMutation(mapOf("a" to 1) - "a")
    collectionCopyOracleMutation(mapOf("a" to 1, "b" to 2) - "a")
    collectionCopyOracleMutation(emptyMap<String, Int>() + ("a" to 1))
    collectionCopyOracleMutation(emptyMap<String, Int>() + mapOf("a" to 1))
}

fun MutableList<Int>.removeAll(elements: Array<Int>): Boolean {
    println("custom remove")
    return false
}
fun MutableList<Int>.addAll(elements: Array<Int>): Boolean {
    println("custom add")
    return false
}
fun MutableSet<Int>.removeAll(elements: Array<Int>): Boolean {
    println("custom set remove")
    return false
}
fun MutableSet<Int>.addAll(elements: Array<Int>): Boolean {
    println("custom set add")
    return false
}
private fun caseMutableCollectionBulkCallsPreserveUserExtensions() {
    val values = mutableListOf(1)
    println(values.removeAll(arrayOf(1)))
    println(values.addAll(arrayOf(2)))
    println(values)
    val set = mutableSetOf(1)
    println(set.removeAll(arrayOf(1)))
    println(set.addAll(arrayOf(2)))
    println(set)
}

private fun casePrecompiledMutableListSort() {
    val empty = mutableListOf<String>()
    val single = mutableListOf("one")
    val values = mutableListOf("b", "c", "a", "b")
    empty.sort()
    single.sort()
    values.sort()
    println(empty)
    println(single)
    println(values)
}

private fun indexedOrderArray(value: IntArray): IntArray {
    println("array-receiver")
    return value
}
private fun indexedOrderList(value: MutableList<Int>): MutableList<Int> {
    println("list-receiver")
    return value
}
private fun indexedOrderMap(value: ConcurrentHashMap<String, Int>): ConcurrentHashMap<String, Int> {
    println("map-receiver")
    return value
}
private fun indexedOrderIndex(): Int { println("index"); return 0 }
private fun indexedOrderKey(): String { println("key"); return "k" }
private fun indexedOrderValue(): Int { println("value"); return 7 }
private fun indexedOrderThrow(): Int { println("throw"); throw IllegalStateException("stop") }

private fun caseIndexedReceiverPreparationOrder() {
    val array = intArrayOf(1)
    indexedOrderArray(array)[indexedOrderIndex()] = indexedOrderValue()
    indexedOrderArray(array)[indexedOrderIndex()] += indexedOrderValue()
    println(indexedOrderArray(array)[indexedOrderIndex()])

    val list = mutableListOf(2)
    indexedOrderList(list)[indexedOrderIndex()] = indexedOrderValue()
    indexedOrderList(list)[indexedOrderIndex()] += indexedOrderValue()
    println(indexedOrderList(list)[indexedOrderIndex()])
    try {
        indexedOrderList(list)[indexedOrderIndex()] = indexedOrderThrow()
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(list[0])

    val map = ConcurrentHashMap<String, Int>()
    indexedOrderMap(map)[indexedOrderKey()] = indexedOrderValue()
    println(indexedOrderMap(map)[indexedOrderKey()])
}

fun main() {
    println("[indexed_receiver_preparation_order]")
    caseIndexedReceiverPreparationOrder()
    println("[mutable_collection_bulk_calls_preserve_user_extensions]")
    caseMutableCollectionBulkCallsPreserveUserExtensions()
    println("[collection_operators_preserve_copies_and_official_runtime_abi]")
    caseCollectionOperatorsPreserveCopiesAndOfficialRuntimeABI()
    println("[referenceArrayAsIterable]")
    caseReferenceArrayAsIterable()
    println("[referenceArrayAsList]")
    caseReferenceArrayAsList()
    println("[mutableCollectionBulkCallsAcceptRangeArguments]")
    caseMutableCollectionBulkCallsAcceptRangeArguments()
    println("[collection_array_operands_expand_elements_and_remove_all_matches]")
    caseCollectionArrayOperandsExpandElementsAndRemoveAllMatches()
    println("[collection_sequence_operands_are_consumed_as_bulk_inputs]")
    caseCollectionSequenceOperandsAreConsumedAsBulkInputs()
    println("[map_minus_singleton_reads_entry_without_hash_lookup]")
    caseMapMinusSingletonReadsEntryWithoutHashLookup()
    println("[resolved_compound_assignments_preserve_receiver_and_reassignment]")
    caseResolvedCompoundAssignmentsPreserveReceiverAndReassignment()
    println("[set_operators_retain_set_type_and_iteration_order]")
    caseSetOperatorsRetainSetTypeAndIterationOrder()
    println("[collection_builders_preserve_completion_returns_and_escaped_receiver_state]")
    caseCollectionBuildersPreserveCompletionReturnsAndEscapedReceiverState()
    println("[PrecompiledMutableListReverse]")
    casePrecompiledMutableListReverse()
    println("[PrecompiledIterableRemoveAll]")
    casePrecompiledIterableRemoveAll()
    println("[collection_contains_all_uses_collection_argument_abi]")
    linesCollectionContainsAllUsesCollectionArgumentABI.clear()
    caseCollectionContainsAllUsesCollectionArgumentABI()
    check(linesCollectionContainsAllUsesCollectionArgumentABI == listOf(
        "true", "false", "true", "true", "false"
    ))
    println("[collection_contains_all_pins_bare_factory_argument_from_receiver]")
    linesCollectionContainsAllPinsBareFactoryArgumentFromReceiver.clear()
    caseCollectionContainsAllPinsBareFactoryArgumentFromReceiver()
    check(linesCollectionContainsAllPinsBareFactoryArgumentFromReceiver == listOf(
        "true", "true", "true", "true"
    ))
    println("[concurrent_hash_map_supports_mutable_map_views_and_indexed_access]")
    linesConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess.clear()
    caseConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess()
    check(linesConcurrentHashMapSupportsMutableMapViewsAndIndexedAccess == listOf(
        "true", "2", "null", "v", "true",
        "true", "true", "1", "1", "null"
    ))
    println("[concurrent_hash_map_indexed_read_preserves_value_type]")
    linesConcurrentHashMapIndexedReadPreservesValueType.clear()
    caseConcurrentHashMapIndexedReadPreservesValueType()
    check(linesConcurrentHashMapIndexedReadPreservesValueType == listOf(
        "x", "null", "42", "null", "weak",
        "null"
    ))
    println("[mutable_collection_remove_all_predicate_keeps_equal_non_matching_elements]")
    linesMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements.clear()
    caseMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements()
    check(linesMutableCollectionRemoveAllPredicateKeepsEqualNonMatchingElements == listOf(
        "true", "1", "true"
    ))
    println("[iterable_unsigned_sum]")
    caseIterableUnsignedSum()
    println("[implicit_collection_receiver]")
    caseImplicitCollectionReceiver()
    println("[array_deque_as_list]")
    caseArrayDequeAsList()
    println("[hash_collection_stress]")
    caseHashCollectionStress()
    println("[abstract_sets_retain_set_inheritance_equality_and_read_only_markers]")
    resultsAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers.clear()
    caseAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers()
    check(resultsAbstractSetsRetainSetInheritanceEqualityAndReadOnlyMarkers == listOf(
        "true", "true", "false", "false", "false",
        "false", "true", "true", "3", "true",
        "3", "true", "true", "false", "true",
        "readonly"
    ))
    println("[abstract_set_contains_all_uses_inherited_and_overridden_implementations]")
    resultsAbstractSetContainsAllUsesInheritedAndOverriddenImplementations.clear()
    caseAbstractSetContainsAllUsesInheritedAndOverriddenImplementations()
    check(resultsAbstractSetContainsAllUsesInheritedAndOverriddenImplementations == listOf(
        "true", "false", "true", "false", "true",
        "false"
    ))
    println("[collection_member_dispatch]")
    caseCollectionMemberDispatch()
    println("[collection_default_accessor_fallback_order]")
    caseCollectionDefaultAccessorFallbackOrder()
    println("[casePrecompiledMutableListSort]")
    casePrecompiledMutableListSort()
}
