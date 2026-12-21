// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve class output and both official/self-hosted JVM runtimes.
// DIFF_JVM_RUNTIME_PARITY: class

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
fun String.implicitLength(): Int = length
fun List<Int>.shadowedSize(): Int { val size = 9; return size }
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
    observeAccessorLine("a😀".implicitLength())
    observeAccessorLine(listOf(1).shadowedSize())
    checkAccessorOutput(
        "2", "7", "1", "2",
        "2", "3", "3", "3",
        "9"
    )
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


fun main() {
    println("[iterable_unsigned_sum]")
    caseIterableUnsignedSum()
    println("[implicit_collection_receiver]")
    caseImplicitCollectionReceiver()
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
}
