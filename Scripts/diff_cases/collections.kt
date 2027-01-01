import kotlin.collections.removeFirst as removeFirstKotlinExtension
import kotlin.collections.removeLast as removeLastKotlinExtension

// KUU-1893: preserve a private nested Set element through both predicate lambdas.
class MigratedFoldSolver {
    private data class Range(val start: Long) {
        operator fun contains(n: Long) = n == start
        fun translate(n: Long) = n + 10L
    }

    private val maps = listOf(setOf(Range(3L)))

    fun solve(): Long = maps.fold(3L) { acc, ranges ->
        ranges.firstOrNull { acc in it }?.translate(acc) ?: acc
    }

    fun empty(): Long = listOf(emptySet<Range>()).fold(3L) { acc, ranges ->
        ranges.firstOrNull { acc in it }?.translate(acc) ?: acc
    }

    fun missing(): Long = maps.fold(4L) { acc, ranges ->
        ranges.firstOrNull { acc in it }?.translate(acc) ?: acc
    }

    fun chained(): Long = listOf(setOf(Range(3L)), setOf(Range(13L))).fold(3L) { acc, ranges ->
        ranges.firstOrNull { acc in it }?.translate(acc) ?: acc
    }
}

private data class MigratedFoldTopLevelRange(val start: Long) {
    operator fun contains(n: Long) = n == start
    fun translate(n: Long) = n + 10L
}

class MigratedFoldTopLevelSolver {
    private val maps = listOf(setOf(MigratedFoldTopLevelRange(3L)))

    fun solve(): Long = maps.fold(3L) { acc, ranges ->
        ranges.firstOrNull { acc in it }?.translate(acc) ?: acc
    }
}

private fun casePrivateNestedContainsInFold() {
    val solver = MigratedFoldSolver()
    println(solver.solve())
    println(MigratedFoldTopLevelSolver().solve())
    println(solver.empty())
    println(solver.missing())
    println(solver.chained())
}

fun caseGenericCollectionHof(): String {
    val grouped = listOf("a1", "b2", "a3", "b4").groupBy { it.first() }
    return grouped.mapValues { (_, values) -> values.map { it.last().digitToInt() }.sum() }
        .toSortedMap()
        .entries
        .joinToString(",") { "${it.key}:${it.value}" }
}

private fun dumpCollectionParameterForEach(c: Collection<Int>) {
    c.forEach { println(it) }
}

private class VisitFailureList(values: List<Int>) : List<Int> by values {
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private var position = 0
        override fun hasNext(): Boolean = position < 2
        override fun next(): Int {
            if (position++ == 1) throw IllegalStateException("next")
            return 7
        }
    }
}

private fun checkVisitFailure() {
    val values: List<Int> = VisitFailureList(listOf(1, 2))
    try {
        values.forEach { println(it) }
    } catch (failure: IllegalStateException) {
        println("iterator")
    }
}

private fun reportListVisit(value: Int) {
    println(value + 10)
}

private fun forwardListAction(values: List<Int>, action: (Int) -> Unit) {
    values.forEach(action)
}

private fun firstListMatch(values: List<Int>): Int {
    values.forEach {
        if (it > 1) return it
    }
    return -1
}

private fun localListVisit(values: List<Int>): String {
    fun List<Int>.forEach(block: (Int) -> Unit): String {
        block(8)
        return "local"
    }
    return values.forEach(block = { println(it) })
}

private fun caseListForEachDeclaration() {
    val values = listOf(1, 2, 3)
    values.forEach(::reportListVisit)
    var total = 0
    forwardListAction(values) { total += it }
    println(total)
    println(firstListMatch(values))
    println(firstListMatch(emptyList<Int>()))
    println(localListVisit(values))
    try {
        values.forEach {
            println(it)
            if (it == 2) throw IllegalStateException("visit")
        }
    } catch (failure: IllegalStateException) {
        println("caught")
    }
    checkVisitFailure()
}

private fun caseCollectionAndMapValuesForEach() {
    dumpCollectionParameterForEach(listOf(1))
    mapOf("a" to 2).values.forEach { println(it) }
}


private class CollectionAssignRegressionRegistry {
    companion object {
        val list: MutableList<Int> = mutableListOf(1)
        val set: MutableSet<Int> = mutableSetOf(1)
        val booleans: MutableList<Boolean> = mutableListOf()
        init {
            list += 2
            list += listOf(3)
            list -= 1
            list -= listOf(2)
            set += 2
            set += listOf(3)
            set -= 1
            set -= listOf(2)
            booleans += true
        }
    }
}

private fun caseCollectionCompoundAssignmentInCompanionAndLocals() {
    val list: MutableList<Int> = mutableListOf(1)
    list += 2
    list += listOf(3)
    list -= 1
    list -= listOf(2)
    println(list)

    val set: MutableSet<Int> = mutableSetOf(1)
    set += 2
    set += listOf(3)
    set -= 1
    set -= listOf(2)
    println(set)

    val booleans: MutableList<Boolean> = mutableListOf()
    booleans += true
    println(CollectionAssignRegressionRegistry.list)
    println(CollectionAssignRegressionRegistry.set)
    println(CollectionAssignRegressionRegistry.booleans)
    println(booleans)
}

private class Version(val major: Int, val minor: Int) : Comparable<Version> {
    override fun compareTo(other: Version): Int {
        val majorOrder = major.compareTo(other.major)
        return if (majorOrder != 0) majorOrder else minor.compareTo(other.minor)
    }
}


fun caseUserComparableSorting(): String = listOf(
    Version(1, 5), Version(1, 2), Version(0, 9),
).sorted().joinToString(",") { "${it.major}.${it.minor}" }

private class ObservedBackwardSearchList<T>(
    private val values: MutableList<T>,
    private val trace: MutableList<String>,
    private val mode: Int = 0
) : AbstractList<T>() {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun get(index: Int): T {
        trace.add("get:$index")
        return values[index]
    }
    override fun listIterator(index: Int): ListIterator<T> {
        trace.add("listIterator:$index")
        val inner = values.listIterator(index)
        return object : ListIterator<T> {
            override fun hasPrevious(): Boolean {
                trace.add("hasPrevious")
                return inner.hasPrevious()
            }
            override fun previous(): T {
                trace.add("previous")
                if (mode == 1) error("previous-stop")
                return inner.previous()
            }
            override fun nextIndex(): Int {
                trace.add("nextIndex")
                if (mode == 2) error("nextIndex-stop")
                return inner.nextIndex()
            }
            override fun previousIndex(): Int = inner.previousIndex()
            override fun hasNext(): Boolean = inner.hasNext()
            override fun next(): T = inner.next()
        }
    }
}

// KSP-424: List access functions are provided by bundled Kotlin source
// (ListAccessHOF.kt / ListSearchHOF.kt), not by kk_list_* runtime bridges.
private fun caseCodegenListFirstAndLastPredicateUseSourceImplementation() {
    val nums = listOf(2, 4, 3, 4, 5)
    println(nums.first { it > 3 })
    println(nums.last { it < 4 })

    val trace = mutableListOf<String>()
    val values = mutableListOf(1, 2, 3, 4)
    val observed: List<Int> = ObservedBackwardSearchList(values, trace)
    val predicate: (Int) -> Boolean = {
        trace.add("predicate:$it")
        it == 2
    }
    println(observed.last(predicate))
    println(trace)
    trace.clear()
    println(observed.lastOrNull(predicate))
    println(trace)
    trace.clear()
    println(observed.findLast(predicate))
    println(trace)
    trace.clear()
    println(observed.indexOfLast(predicate))
    println(trace)
    trace.clear()
    println(observed.indexOfLast {
        trace.add("predicate:$it")
        if (it == 4) values[1] = 9
        it == 9
    })
    println(trace)
    trace.clear()
    val nullable: List<Int?> = ObservedBackwardSearchList(mutableListOf<Int?>(1, null, 2), trace)
    println(nullable.lastOrNull { trace.add("nullable:$it"); it == null })
    println(trace)
    trace.clear()
    val empty: List<Int> = ObservedBackwardSearchList(mutableListOf<Int>(), trace)
    try { empty.last(predicate) }
    catch (e: NoSuchElementException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingPrevious: List<Int> = ObservedBackwardSearchList(values, trace, 1)
    try { failingPrevious.findLast(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingIndex: List<Int> = ObservedBackwardSearchList(values, trace, 2)
    try { failingIndex.indexOfLast { it == 9 } }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    fun nonlocalLastOrNull(source: List<Int>): String {
        source.lastOrNull {
            trace.add("nonlocal-last:$it")
            if (it == 9) return "last:$it"
            false
        }
        return "last-miss"
    }
    fun nonlocalFindLast(source: List<Int>): String {
        source.findLast {
            trace.add("nonlocal-find:$it")
            if (it == 9) return "find:$it"
            false
        }
        return "find-miss"
    }
    fun nonlocalIndexOfLast(source: List<Int>): String {
        source.indexOfLast {
            trace.add("nonlocal-index:$it")
            if (it == 9) return "index:$it"
            false
        }
        return "index-miss"
    }
    for (source in listOf(observed, failingIndex, empty)) {
        for (operation in listOf<(List<Int>) -> String>(
            { nonlocalLastOrNull(it) }, { nonlocalFindLast(it) }, { nonlocalIndexOfLast(it) }
        )) {
            trace.clear()
            println(operation(source))
            println(trace)
        }
    }
}

private fun describeCollectionFirstFamily(values: Iterable<Int>): String {
    val first = values.first()
    val firstMatching = values.first { it > 1 }
    val firstOrNull = values.firstOrNull()
    val firstMatchingOrNull = values.firstOrNull { it > 10 }
    val firstNotNull = values.firstNotNullOf { if (it > 1) "hit" else null }
    val firstNotNullOrNull = values.firstNotNullOfOrNull { if (it > 10) "hit" else null }
    return "$first|$firstMatching|$firstOrNull|$firstMatchingOrNull|$firstNotNull|$firstNotNullOrNull"
}

private fun case_list_max_by_or_null_with_negated_key() {
    val values = listOf(3, 1, 4, 2)
    println(values.maxByOrNull { -it })
    println(emptyList<Int>().maxByOrNull { -it })
}

private fun case_iterable_first_not_null_of_or_null_match_and_miss() {
    val result: String? = listOf(1, 2, 3).firstNotNullOfOrNull { if (it > 1) "hit" else null }
    println(result)
    val missing: String? = listOf(1, 3, 5).firstNotNullOfOrNull { if (it % 2 == 0) "even" else null }
    println(missing)
}

private fun case_list_min_of_or_null_with_scaled_key() {
    println(listOf(5, 2, 3).minOfOrNull { it * 10 })
    println(emptyList<Int>().minOfOrNull { it * 10 } == null)
}

private class SharedNullableEndsList(private val values: List<String?>) : AbstractList<String?>() {
    val trace = StringBuilder()
    override val size: Int get() { trace.append("S;"); return values.size }
    override fun isEmpty(): Boolean { trace.append("E;"); return values.isEmpty() }
    override fun get(index: Int): String? { trace.append("G$index;"); return values[index] }
    override fun iterator(): Iterator<String?> { trace.append("I;"); return values.iterator() }
}

private class SharedNullableEndsIterable(private val values: List<String?>) : Iterable<String?> {
    val trace = StringBuilder()
    private var used = false
    override fun iterator(): Iterator<String?> {
        if (used) throw IllegalStateException("second")
        used = true
        trace.append("I;")
        val delegate = values.iterator()
        return object : Iterator<String?> {
            override fun hasNext(): Boolean { trace.append("H;"); return delegate.hasNext() }
            override fun next(): String? { trace.append("N;"); return delegate.next() }
        }
    }
}

private fun sharedNullableEndsProbe() {
    for (values in listOf(emptyList<String?>(), listOf(null), listOf("a", null, "b"))) {
        val list = SharedNullableEndsList(values)
        val typed: List<String?> = list
        println("${typed.firstOrNull()}:${list.trace}")
        list.trace.clear()
        println("${typed.lastOrNull()}:${list.trace}")
        val erased: Iterable<String?> = list
        list.trace.clear()
        println("${erased.firstOrNull()}:${list.trace}")
        list.trace.clear()
        println("${erased.lastOrNull()}:${list.trace}")
        val first = SharedNullableEndsIterable(values)
        println("${first.firstOrNull()}:${first.trace}")
        val last = SharedNullableEndsIterable(values)
        println("${last.lastOrNull()}:${last.trace}")
    }
}

private fun caseCodegenIterableFirstFamilyUsesSourceImplementation() {
    sharedNullableEndsProbe()
    println(describeCollectionFirstFamily(listOf(1, 2, 3)))
}

private fun caseFirstNotNullOfDeclaredTransforms() {
    val values: Iterable<Int> = listOf(1, 2, 3)
    var calls = 0
    println(values.firstNotNullOf(transform = { item -> calls++; if (item == 2) "two" else null }))
    println(calls)
    fun exitIterable(source: Iterable<String?>): Int {
        source.firstNotNullOf<String?, String> { if (it == "stop") return 41; if (it == "hit") it else null }
        return -1
    }
    fun exitSequence(source: Sequence<String?>): Int {
        source.firstNotNullOf<String?, String> { if (it == "stop") return 42; if (it == "hit") it else null }
        return -1
    }
    fun exitArray(source: Array<String?>): Int {
        source.firstNotNullOf<String?, String> { if (it == "stop") return 43; if (it == "hit") it else null }
        return -1
    }
    val exitItems = listOf<String?>(null, "stop", "hit")
    val exitProbe = SharedNullableEndsIterable(exitItems)
    println(exitIterable(exitProbe))
    println(exitProbe.trace.toString())
    val sequenceExitProbe = SharedNullableEndsIterable(exitItems)
    val sequenceExit: Sequence<String?> = object : Sequence<String?> {
        override fun iterator(): Iterator<String?> = sequenceExitProbe.iterator()
    }
    println(exitSequence(sequenceExit))
    println(sequenceExitProbe.trace.toString())
    println(exitArray(arrayOf(null, "stop", "hit")))
    for (mode in listOf("empty", "hit", "miss", "throw")) {
        val items: List<String?> = when (mode) {
            "empty" -> emptyList()
            "hit" -> listOf(null, "hit", "late")
            else -> listOf(null, "late")
        }
        for (sequenceMode in listOf(false, true)) {
            val probe = SharedNullableEndsIterable(items)
            val sequence: Sequence<String?> = object : Sequence<String?> {
                override fun iterator(): Iterator<String?> = probe.iterator()
            }
            val transform: (String?) -> String? = {
                if (it == "late" && mode == "throw") throw IllegalStateException("transform")
                if (it == "hit") it else null
            }
            try {
                println(if (sequenceMode) sequence.firstNotNullOf(transform) else probe.firstNotNullOf(transform))
            } catch (e: NoSuchElementException) {
                println(e.message)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.trace.toString())
        }
    }
    val changing = arrayOf<String?>(null, "before", "late")
    println(changing.firstNotNullOf { element ->
        if (element == null) changing[1] = "hit"
        if (element == "hit") element else null
    })
    println(values.firstNotNullOfOrNull(transform = { item -> if (item > 3) "late" else null }))
    println(arrayOf(1, 2, 3).firstNotNullOfOrNull(transform = { if (it == 2) "array" else null }))
    println(mapOf(1 to "one", 2 to "two").firstNotNullOfOrNull(
        transform = { entry -> if (entry.key == 2) entry.value else null }
    ))
    println(sequenceOf(1, 2, 3).firstNotNullOf(transform = { if (it == 2) "sequence" else null }))

    for (count in listOf(0, 1, 3)) {
        for (mode in 0..2) {
            for (fail in listOf("", "H2", "N2", "T2", "miss")) {
                val backing = linkedMapOf<Int, String?>()
                for (key in 1..count) backing[key] = if (key == 1) null else "value$key"
                val trace = mutableListOf<String>()
                val source: Map<Int, String?> = object : Map<Int, String?> by backing {
                    override val entries: Set<Map.Entry<Int, String?>>
                        get() {
                            trace.add("E")
                            return object : Set<Map.Entry<Int, String?>> by backing.entries {
                                override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                    trace.add("I")
                                    val iterator = backing.entries.iterator()
                                    var probes = 0
                                    var nexts = 0
                                    return object : Iterator<Map.Entry<Int, String?>> {
                                        override fun hasNext(): Boolean {
                                            probes++
                                            val event = "H$probes"
                                            trace.add(event)
                                            if (event == fail) error(event)
                                            return iterator.hasNext()
                                        }
                                        override fun next(): Map.Entry<Int, String?> {
                                            nexts++
                                            val event = "N$nexts"
                                            trace.add(event)
                                            if (event == fail) error(event)
                                            return iterator.next()
                                        }
                                    }
                                }
                            }
                        }
                }
                val transform: (Map.Entry<Int, String?>) -> String? = { entry ->
                    val event = "T${entry.key}"
                    trace.add(event)
                    if (event == fail) error(event)
                    if (fail == "miss") null else entry.value
                }
                try {
                    when (mode) {
                        0 -> println(source.firstNotNullOf(transform))
                        1 -> println(source.firstNotNullOfOrNull(transform))
                        else -> println(source.mapNotNull(transform))
                    }
                } catch (e: NoSuchElementException) { println(e.message) }
                catch (e: IllegalStateException) { println(e.message) }
                println(trace)
            }
        }
    }
    fun mapFirstNonlocal(): String {
        mapOf<Int, String?>(1 to null, 2 to "later").firstNotNullOf {
            if (it.value == null) return "map-first-nonlocal"
            it.value
        }
        return "missed"
    }
    fun mapAllNonlocal(): String {
        linkedMapOf<Int, String?>(1 to "accepted", 2 to null, 3 to "tail").mapNotNull {
            if (it.value == null) return "map-map-nonlocal"
            it.value
        }
        return "missed"
    }
    println(mapFirstNonlocal())
    println(mapAllNonlocal())
}

private class ObservedQuantifierList<T>(
    private val values: MutableList<T>,
    private val trace: MutableList<String>,
    private val mode: Int = 0
) : AbstractList<T>() {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun isEmpty(): Boolean {
        trace.add("isEmpty")
        if (mode == 1) error("empty-stop")
        return values.isEmpty()
    }
    override fun get(index: Int): T {
        trace.add("get:$index")
        return values[index]
    }
    override fun iterator(): Iterator<T> {
        trace.add("iterator")
        if (mode == 2) error("iterator-stop")
        val inner = values.iterator()
        return object : Iterator<T> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return inner.hasNext()
            }
            override fun next(): T {
                trace.add("next")
                return inner.next()
            }
        }
    }
}

private fun caseLexicalAggregateExtensions() {
    val p: (Int) -> Boolean = { it > 0 }
    val f: (Int) -> Int = { it }
    var factoryCalls = 0
    fun predicateFactory(): (Int) -> Boolean {
        factoryCalls += 1
        return p
    }
    fun selectorFactory(): (Int) -> Int {
        factoryCalls += 1
        return f
    }
    run {
        fun List<Int>.count(p: (Int) -> Boolean): String = "own"
        fun List<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: List<Int> = listOf(1, 2)
        println("List " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
        println("factory " + r.count(predicateFactory()) + " " + r.sumOf(selectorFactory()) + " calls=" + factoryCalls)
    }
    run {
        fun MutableList<Int>.count(p: (Int) -> Boolean): String = "own"
        fun MutableList<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: MutableList<Int> = mutableListOf(1, 2)
        println("MutableList " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun Set<Int>.count(p: (Int) -> Boolean): String = "own"
        fun Set<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: Set<Int> = setOf(1, 2)
        println("Set " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun MutableSet<Int>.count(p: (Int) -> Boolean): String = "own"
        fun MutableSet<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: MutableSet<Int> = mutableSetOf(1, 2)
        println("MutableSet " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun Collection<Int>.count(p: (Int) -> Boolean): String = "own"
        fun Collection<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: Collection<Int> = listOf(1, 2)
        println("Collection " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun MutableCollection<Int>.count(p: (Int) -> Boolean): String = "own"
        fun MutableCollection<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: MutableCollection<Int> = mutableListOf(1, 2)
        println("MutableCollection " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun Iterable<Int>.count(p: (Int) -> Boolean): String = "own"
        fun Iterable<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: Iterable<Int> = listOf(1, 2)
        println("Iterable " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun Sequence<Int>.count(p: (Int) -> Boolean): String = "own"
        fun Sequence<Int>.sumOf(p: (Int) -> Int): String = "own"
        val r: Sequence<Int> = sequenceOf(1, 2)
        println("Sequence " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
    run {
        fun List<Int>.count(word: String): String = word
        fun List<Int>.sumOf(word: String): String = word
        val r: List<Int> = listOf(1, 2)
        println("ordinary " + r.count(p) + " " + r.count { it > 0 } + " " + r.sumOf(f) + " " + r.sumOf { it })
    }
}

private fun caseCodegenListAnyNoneCountUseSourceImplementation() {
    val nums = listOf(1, 2, 3)
    println(nums.any())
    println(nums.none())
    println(nums.count())
    val empty = listOf<Int>()
    println(empty.any())
    println(empty.none())

    val trace = mutableListOf<String>()
    val values = mutableListOf(1, 2, 3, 4)
    val observed: List<Int> = ObservedQuantifierList(values, trace)
    val predicate: (Int) -> Boolean = {
        trace.add("predicate:$it")
        it == 2
    }
    println(observed.any())
    println(observed.none())
    println(observed.count())
    println(trace)
    trace.clear()
    println(observed.any(predicate))
    println(trace)
    trace.clear()
    println(observed.none(predicate))
    println(trace)
    trace.clear()
    println(observed.all(predicate))
    println(trace)
    trace.clear()
    println(observed.count(predicate))
    println(trace)
    trace.clear()
    println(observed.count {
        trace.add("predicate:$it")
        if (it == 1) values[2] = 9
        it == 9
    })
    println(trace)
    trace.clear()
    val emptyObserved: List<Int> = ObservedQuantifierList(mutableListOf<Int>(), trace, 2)
    println(emptyObserved.any())
    println(emptyObserved.none())
    println(emptyObserved.any(predicate))
    println(emptyObserved.none(predicate))
    println(emptyObserved.all(predicate))
    println(emptyObserved.count(predicate))
    println(trace)
    trace.clear()
    val failingEmpty: List<Int> = ObservedQuantifierList(values, trace, 1)
    try { failingEmpty.any(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingIterator: List<Int> = ObservedQuantifierList(values, trace, 2)
    try { failingIterator.count(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    try { observed.all { trace.add("predicate:$it"); error("predicate-stop") } }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
}

private fun case_list_access_basic() {
    val list = listOf(10, 20, 30)
    val empty = emptyList<Int>()
    val single = listOf(42)

    println(list.getOrNull(0))
    println(list.getOrNull(2))
    println(list.getOrNull(3))
    println(list.getOrNull(-1))
    println(empty.getOrNull(0))

    println(list.getOrElse(1) { it * 100 })
    println(list.getOrElse(3) { it * 100 })
    println(list.getOrElse(-2) { it * 100 })
    println(empty.getOrElse(0) { -1 })
    fun nonlocalDefault(source: List<Int>, index: Int): String {
        val value = source.getOrElse(index) { return "default:$it" }
        return "hit:$value"
    }
    for (count in listOf(0, 2)) {
        for (failure in listOf(0, 2)) {
            for (index in listOf(0, 3)) {
                val probe = ForwardFoldDispatchProbe(count, failure)
                try { println(nonlocalDefault(probe, index)) }
                catch (e: IllegalStateException) { println(e.message) }
                println(probe.calls)
            }
        }
    }

    println(list.elementAt(1))
    println(list.elementAtOrNull(2))
    println(list.elementAtOrNull(-1))
    println(empty.elementAtOrNull(0))
    println(list.elementAtOrElse(0) { it - 1 })
    println(list.elementAtOrElse(9) { it - 1 })
    println(empty.elementAtOrElse(-1) { it - 1 })

    println(list.first())
    println(list.firstOrNull())
    println(empty.firstOrNull())
    println(list.last())
    println(list.lastOrNull())
    println(empty.lastOrNull())
    println(single.single())
    println(single.singleOrNull())
    println(empty.singleOrNull())
    println(list.singleOrNull())

    try {
        empty.elementAt(0)
    } catch (e: IndexOutOfBoundsException) {
        println("elementAt empty: caught")
    }
    try {
        list.elementAt(-1)
    } catch (e: IndexOutOfBoundsException) {
        println("elementAt negative: caught")
    }
    try {
        empty.first()
    } catch (e: NoSuchElementException) {
        println("first empty: caught")
    }
    try {
        empty.last()
    } catch (e: NoSuchElementException) {
        println("last empty: caught")
    }
    try {
        empty.single()
    } catch (e: NoSuchElementException) {
        println("single empty: caught")
    }
    try {
        list.single()
    } catch (e: IllegalArgumentException) {
        println("single many: caught")
    }
}


private class AbstractEmptyDiffCollection : AbstractCollection<String?>() {
    override val size: Int get() = 1
    override fun iterator(): Iterator<String?> = emptyList<String?>().iterator()
}

private fun abstractEmptyDiffIsEmpty(value: Collection<String?>): Boolean = value.isEmpty()

private fun caseAbstractCollectionIsEmptyDispatch() {
    println(abstractEmptyDiffIsEmpty(AbstractEmptyDiffCollection()))
}



private fun caseCodegenMutableListSortByDescendingMutatesPrimitiveAndObjectSelectorListsInPlace() {
    val ints = mutableListOf(21, 12, 22, 11)
    ints.sortByDescending { it % 10 }
    println(ints)

    val strings = mutableListOf("b", "a", "c")
    strings.sortByDescending { it }
    println(strings)

    val nullableKeys = mutableListOf("bad", "22", "2", "1", "xx", "02")
    val selector: (String) -> Int? = { it.toIntOrNull() }
    nullableKeys.sortByDescending(selector = selector)
    println(nullableKeys.joinToString(","))
}

private fun caseCodegenMutableListSortByMutatesPrimitiveAndObjectSelectorListsInPlace() {
    val ints = mutableListOf(22, 12, 21, 11)
    ints.sortBy { it % 10 }
    println(ints)

    val strings = mutableListOf("b", "a", "c")
    strings.sortBy { it }
    println(strings)

    val nullableKeys = mutableListOf("bad", "22", "2", "1", "xx", "02")
    val selector: (String) -> Int? = { it.toIntOrNull() }
    nullableKeys.sortBy(selector = selector)
    println(nullableKeys.joinToString(","))
}

private fun caseCodegenMutableListSortMutatesPrimitiveAndObjectListsInPlace() {
    val ints = mutableListOf(5, 3, 8, 1, 4)
    ints.sort()
    println(ints)

    val strings = mutableListOf("b", "a", "c")
    strings.sort()
    println(strings)
}

inline fun <reified T : Comparable<T>> sortThree(x: T, y: T, z: T): Triple<T, T, T> {
    val values = mutableListOf(x, y, z)
    values.sort()
    return Triple(values[0], values[1], values[2])
}

private fun caseReifiedInlineGenericSortOnLocallyCreatedMutableList() {
    println(sortThree(3, 1, 2))
}

private fun caseTripleComponents() {
    println("[triple_components]")
    val value = Triple(1, "two", 3L)
    println(value.first)
    println(value.second)
    println(value.third)
    val (a, b, c) = value
    println(a)
    println(b)
    println(c)
    val changed = value.copy(first = 1, second = "changed", third = 3L)
    println(changed.first)
    println(changed.second)
    println(changed.third)
    val nullable = Triple(null, false, 0)
    println(nullable.first == null)
    println(nullable.second)
    println(nullable.third)
    println(value == Triple(1, "two", 3L))
    println(value != changed)
    println(value.hashCode())
    val parts = value.toList()
    println(parts.size)
    println(parts[0])
    println(parts[1])
    println(parts[2])
    val erased: Any = value
    println(erased is Triple<*, *, *>)
}



private fun case_migrated_mutable_list_fill_uses_runtime_helper() {
    val list = mutableListOf(1, 2, 3)
    list.fill(9)
    println(list)
}

private fun case_migrated_list_element_at_or_null_uses_runtime_helper() {
    val list = listOf(10, 20, 30)
    println(list.elementAtOrNull(1) ?: -1)
    println(list.elementAtOrNull(5) ?: -1)
}

private class AverageObservedList<T>(private val values: List<T>, private val failure: Int) : AbstractList<T>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        if (failure == 1) throw IllegalStateException("average size")
        return values.size
    }
    override fun get(index: Int): T {
        calls += "G"
        return values[index]
    }
    override fun iterator(): Iterator<T> {
        calls += "I"
        if (failure == 2) throw IllegalStateException("average iterator")
        return values.iterator()
    }
}

private fun case_migrated_list_average_uses_runtime_helper() {
    val list = listOf(2, 4, 6)
    println(list.average())
    for (failure in 0..2) {
        for (count in listOf(0, 2)) {
            val probe = AverageObservedList(if (count == 0) emptyList<Int>() else listOf(Int.MAX_VALUE, Int.MIN_VALUE), failure)
            val values: List<Int> = probe
            try {
                println(values.average())
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun case_migrated_list_average_supports_double_elements() {
    println(listOf(1.0, 2.5, 3.5).average())
    for (failure in 0..2) {
        for (count in listOf(0, 2)) {
            val probe = AverageObservedList(if (count == 0) emptyList<Double>() else listOf(-0.0, 2.5), failure)
            val values: List<Double> = probe
            try {
                println(values.average())
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun declaredListByteAverage(xs: List<Byte>): Double = xs.average()
private fun declaredListShortAverage(xs: List<Short>): Double = xs.average()
private fun declaredListIntAverage(xs: List<Int>): Double = xs.average()
private fun declaredListLongAverage(xs: List<Long>): Double = xs.average()
private fun declaredListFloatAverage(xs: List<Float>): Double = xs.average()
private fun declaredListDoubleAverage(xs: List<Double>): Double = xs.average()
private fun declaredListSafeLongAverage(xs: List<Long>?): Double? = xs?.average()
private fun caseDeclaredListNumericAverageWidths() {
    val bytes = mutableListOf<Byte>()
    bytes.add(1)
    bytes.add(2)
    val shorts = mutableListOf<Short>()
    shorts.add(1)
    shorts.add(2)
    val ints = mutableListOf<Int>()
    ints.add(1)
    ints.add(2)
    val longs = mutableListOf<Long>()
    longs.add(4294967297L)
    longs.add(4294967299L)
    val floats = mutableListOf<Float>()
    floats.add(1.0f)
    floats.add(2.5f)
    val doubles = mutableListOf<Double>()
    doubles.add(1.0)
    doubles.add(2.5)
    println(declaredListByteAverage(bytes))
    println(declaredListShortAverage(shorts))
    println(declaredListIntAverage(ints))
    println(declaredListLongAverage(longs))
    println(declaredListFloatAverage(floats))
    println(declaredListDoubleAverage(doubles))
    println(if (declaredListSafeLongAverage(null) == null) "null" else "unexpected")
    println(declaredListSafeLongAverage(longs)!!)
    val empty = mutableListOf<Int>()
    println(declaredListIntAverage(empty))
}

private fun case_migrated_list_min_or_null_smallest_or_empty() {
    println(listOf(5, 2, 3).minOrNull())
    println(emptyList<Int>().minOrNull() == null)
}

private fun case_migrated_list_min_by_or_null_selected_or_empty() {
    val values = listOf(5, 2, 3)
    println(values.minByOrNull { it % 3 })
    val empty = emptyList<Int>()
    println(empty.minByOrNull { it % 3 } == null)
}



private fun case_list_associate_duplicate_key_order() {
    val values = listOf(1, 2, 3)
    println(values.associate { (it % 2) to (it * 10) })
}

private fun case_list_associate_with_integer_values() {
    val values = listOf(1, 2, 3)
    println(values.associateWith { it * 10 })
}

private fun case_list_associate_by_integer_overloads() {
    val values = listOf(1, 2, 3)
    println(values.associateBy { it % 2 })
    println(values.associateBy({ it % 2 }, { it * 10 }))
}

private fun case_list_group_by_length_and_value_transform() {
    val values = listOf("a", "bb", "cc", "ddd")
    println(values.groupBy { it.length })
    println(values.groupBy({ it.length }, { it.uppercase() }))
}

private fun caseListGroupingCapturedSelectorsDuplicatesAndEmptyInputs() {
    val values = listOf(1, 2, 3, 4, 5)
    val modulus = 2
    val offset = 100
    println(values.groupBy { it % 2 })
    println(values.groupBy({ it % 2 }, { it * 10 }))
    println(values.groupBy { it % modulus })
    println(values.groupBy({ it % modulus }, { it + offset }))
    println(values.associateBy { it % 2 })
    println(values.associateBy({ it % 2 }, { it * 10 }))
    println(values.associateBy { it % modulus })
    println(values.associateBy({ it % modulus }, { it + offset }))
    val empty = emptyList<Int>()
    println(empty.groupBy { it % 2 })
    println(empty.groupBy({ it % modulus }, { it + offset }))
    println(empty.associateBy { it % 2 })
    println(empty.associateBy({ it % modulus }, { it + offset }))
    val partial = mutableMapOf<Int, MutableList<Int>>()
    val ordinary: Iterable<Int> = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> = listOf(1, 2).iterator()
    }
    try {
        ordinary.groupByTo(partial, { 0 }, { value ->
            if (value == 1) error("iterable group value stop")
            value
        })
    } catch (e: IllegalStateException) { println(e.message) }
    println(partial)
    class IterableGroupingTraceMap(
        val probe: ForwardFoldDispatchProbe, val failure: Int, seeded: Boolean
    ) : AbstractMutableMap<Int, MutableList<Int>>() {
        private val backing = mutableMapOf<Int, MutableList<Int>>()
        init { if (seeded) backing.put(0, mutableListOf(9)) }
        override val entries: MutableSet<MutableMap.MutableEntry<Int, MutableList<Int>>> get() = backing.entries
        override fun get(key: Int): MutableList<Int>? {
            probe.calls += "G$key;"
            if (failure == 3) error("iterable group get stop")
            return backing[key]
        }
        override fun put(key: Int, value: MutableList<Int>): MutableList<Int>? {
            probe.calls += "P$key:${value.size};"
            if (failure == 4) error("iterable group put stop")
            return backing.put(key, value)
        }
    }
    for (transformed in listOf(false, true)) {
        for (seeded in listOf(false, true)) {
            for (failure in 0..5) {
                val probe = ForwardFoldDispatchProbe(2, failure)
                val source: Iterable<Int> = object : Iterable<Int> {
                    override fun iterator(): Iterator<Int> = probe.iterator()
                }
                val dest = IterableGroupingTraceMap(probe, failure, seeded)
                fun key(value: Int): Int { probe.calls += "K$value;"; return 0 }
                fun valueTransform(value: Int): Int {
                    probe.calls += "V$value;"
                    if (failure == 5) error("iterable group value stop")
                    return value * 2
                }
                try {
                    val returned = if (transformed) source.groupByTo(dest, { key(it) }, { valueTransform(it) })
                        else source.groupByTo(dest) { key(it) }
                    println(returned === dest)
                } catch (e: IllegalStateException) { println(e.message) }
                println(dest.entries.map { "${it.key}:${it.value}" })
                println(probe.calls)
            }
        }
    }
}

private fun case_list_partition_and_with_index_traversal() {
    val values = listOf(1, 2, 3, 4)
    println(values.partition { it % 2 == 0 })
    val indexed = values.withIndex()
    for (iv in indexed) {
        println(iv.index)
        println(iv.value)
    }
}

private fun case_list_associate_group_hofs() {
    val values = listOf("a", "bb", "ccc", "dd")

    println(values.associate { it to it.length })
    println(values.associateBy { it.length })
    println(values.associateBy({ it.length }, { it.uppercase() }))
    println(values.associateWith { it.length })

    val associateToDestination = mutableMapOf<String, Int>()
    println(values.associateTo(associateToDestination) { it to it.length })

    val associateByToDestination = mutableMapOf<Int, String>()
    println(values.associateByTo(associateByToDestination) { it.length })

    val associateByToTransformedDestination = mutableMapOf<Int, Int>()
    println(values.associateByTo(associateByToTransformedDestination, { it.length }, { it.length * 2 }))

    val associateWithToDestination = mutableMapOf<String, Int>()
    println(values.associateWithTo(associateWithToDestination) { it.length })
    class AssociationTraceMap(
        val probe: ForwardFoldDispatchProbe, val fail: Boolean
    ) : AbstractMutableMap<Int, Int>() {
        private val backing = mutableMapOf<Int, Int>()
        override val entries: MutableSet<MutableMap.MutableEntry<Int, Int>> get() = backing.entries
        override fun put(key: Int, value: Int): Int? {
            probe.calls += "P$key:$value;"
            if (fail) error("association put")
            return backing.put(key, value)
        }
    }
    for (operation in 0..3) {
        for (count in listOf(0, 2)) {
            for (failure in 0..4) {
                val probe = ForwardFoldDispatchProbe(count, failure)
                val source: List<Int> = probe
                val dest = AssociationTraceMap(probe, failure == 4)
                fun key(value: Int): Int {
                    probe.calls += "K$value;"
                    if (failure == 3 && value == 2) error("association callback")
                    return 0
                }
                fun transformed(value: Int): Int {
                    probe.calls += "V$value;"
                    if (failure == 3 && value == 2) error("association callback")
                    return value * 2
                }
                try {
                    val returned = when (operation) {
                        0 -> source.associateTo(dest) { key(it) to transformed(it) }
                        1 -> source.associateByTo(dest) { key(it) }
                        2 -> source.associateByTo(dest, { key(it) }, { transformed(it) })
                        else -> source.associateWithTo(dest) { transformed(it) }
                    }
                    println(returned === dest)
                } catch (e: IllegalStateException) { println(e.message) }
                println(dest.entries.map { "${it.key}:${it.value}" })
                println(probe.calls)
            }
        }
    }
    fun nonlocalAssociationDestination(
        source: List<Int>, dest: AssociationTraceMap, probe: ForwardFoldDispatchProbe, operation: Int
    ): String {
        when (operation) {
            0 -> source.associateTo(dest) { value ->
                probe.calls += "escape-pair:$value;"
                if (value == 2) return "pair"
                value to value * 10
            }
            1 -> source.associateByTo(dest) { value ->
                probe.calls += "escape-key:$value;"
                if (value == 2) return "key"
                value
            }
            2 -> source.associateByTo(dest, { value ->
                probe.calls += "escape-key2:$value;"
                if (value == 2) return "key2"
                value
            }, { value -> probe.calls += "value:$value;"; value * 10 })
            3 -> source.associateByTo(dest, { value ->
                probe.calls += "key:$value;"
                value
            }, { value ->
                probe.calls += "escape-value:$value;"
                if (value == 2) return "value"
                value * 10
            })
            else -> source.associateWithTo(dest) { value ->
                probe.calls += "escape-with:$value;"
                if (value == 2) return "with"
                value * 10
            }
        }
        return "miss"
    }
    for (operation in 0..4) {
        for (count in listOf(0, 2)) {
            val probe = ForwardFoldDispatchProbe(count, 0)
            val dest = AssociationTraceMap(probe, false)
            println(nonlocalAssociationDestination(probe, dest, probe, operation))
            println(dest.entries.map { "${it.key}:${it.value}" })
            println(probe.calls)
        }
    }

    println(values.groupBy { it.length })
    println(values.groupBy({ it.length }, { it.uppercase() }))

    val groupByToDestination = mutableMapOf<Int, MutableList<String>>()
    println(values.groupByTo(groupByToDestination) { it.length })

    val groupByToTransformedDestination = mutableMapOf<Int, MutableList<Int>>()
    println(values.groupByTo(groupByToTransformedDestination, { it.length }, { it.length * 2 }))
    val partial = mutableMapOf<Int, MutableList<Int>>()
    try {
        listOf(1, 2).groupByTo(partial, { 0 }, { value ->
            if (value == 1) error("group value stop")
            value
        })
    } catch (e: IllegalStateException) { println(e.message) }
    println(partial)
    class GroupingTraceMap(
        val probe: ForwardFoldDispatchProbe, val fail: Int, seeded: Boolean
    ) : AbstractMutableMap<Int, MutableList<Int>>() {
        private val backing = mutableMapOf<Int, MutableList<Int>>()
        init { if (seeded) backing.put(0, mutableListOf(9)) }
        override val entries: MutableSet<MutableMap.MutableEntry<Int, MutableList<Int>>> get() = backing.entries
        override fun get(key: Int): MutableList<Int>? {
            probe.calls += "G$key;"
            if (fail == 3) error("group get stop")
            return backing[key]
        }
        override fun put(key: Int, value: MutableList<Int>): MutableList<Int>? {
            probe.calls += "P$key:${value.size};"
            if (fail == 4) error("group put stop")
            return backing.put(key, value)
        }
    }
    for (transformed in listOf(false, true)) {
        for (seeded in listOf(false, true)) {
            for (failure in 0..5) {
                val probe = ForwardFoldDispatchProbe(2, failure)
                val source: List<Int> = probe
                val dest = GroupingTraceMap(probe, failure, seeded)
                fun key(value: Int): Int { probe.calls += "K$value;"; return 0 }
                fun valueTransform(value: Int): Int {
                    probe.calls += "V$value;"
                    if (failure == 5) error("group value stop")
                    return value * 2
                }
                try {
                    val returned = if (transformed) source.groupByTo(dest, { key(it) }, { valueTransform(it) })
                        else source.groupByTo(dest) { key(it) }
                    println(returned === dest)
                } catch (e: IllegalStateException) { println(e.message) }
                println(dest.entries.map { "${it.key}:${it.value}" })
                println(probe.calls)
            }
        }
    }
    fun nonlocalGroupDestination(
        source: List<Int>, dest: GroupingTraceMap, probe: ForwardFoldDispatchProbe, operation: Int
    ): String {
        when (operation) {
            0 -> source.groupByTo(dest) { value ->
                probe.calls += "escape-key:$value;"
                if (value == 2) return "key"
                value
            }
            1 -> source.groupByTo(dest, { value ->
                probe.calls += "escape-key2:$value;"
                if (value == 2) return "key2"
                value
            }, { value -> probe.calls += "value:$value;"; value * 10 })
            else -> source.groupByTo(dest, { value ->
                probe.calls += "key:$value;"
                value
            }, { value ->
                probe.calls += "escape-value:$value;"
                if (value == 2) return "value"
                value * 10
            })
        }
        return "miss"
    }
    for (operation in 0..2) {
        for (count in listOf(0, 2)) {
            val probe = ForwardFoldDispatchProbe(count, 0)
            val dest = GroupingTraceMap(probe, 0, false)
            println(nonlocalGroupDestination(probe, dest, probe, operation))
            println(dest.entries.map { "${it.key}:${it.value}" })
            println(probe.calls)
        }
    }

    val seen = mutableListOf<String>()
    val indexedSeen = mutableListOf<String>()
    val onEachResult = values.onEach { seen.add(it) }
    val onEachIndexedResult = values.onEachIndexed { index, value -> indexedSeen.add("$index:$value") }
    println(onEachResult)
    println(seen)
    println(onEachIndexedResult)
    println(indexedSeen)

    println(values.partition { it.length % 2 == 0 })
    println(values.zip(listOf(1, 2, 3, 4)).unzip())
}


private class ThrowingList : AbstractMutableList<Int>() {
    override val size: Int get() = 0
    override fun get(index: Int): Int = throw IllegalStateException("get")
    override fun set(index: Int, element: Int): Int = throw IllegalStateException("set")
    override fun add(index: Int, element: Int) { throw IllegalStateException("addAt") }
    override fun removeAt(index: Int): Int = throw IllegalStateException("removeAt")
    override fun add(element: Int): Boolean = throw IllegalStateException("add")
    override fun addAll(elements: Collection<Int>): Boolean = throw IllegalStateException("addAll")
    override fun remove(element: Int): Boolean = throw IllegalStateException("remove")
    override fun clear() { throw IllegalStateException("clear") }
    override fun removeAll(elements: Collection<Int>): Boolean = throw IllegalStateException("removeAll")
    override fun retainAll(elements: Collection<Int>): Boolean = throw IllegalStateException("retainAll")
}

private fun mutateCollection(target: MutableCollection<Int>, path: Int) {
    when (path) {
        0 -> target.add(1)
        1 -> target.addAll(emptyList<Int>())
        2 -> target.remove(1)
        3 -> target.clear()
        4 -> target.removeAll(emptyList<Int>())
        5 -> target.retainAll(emptyList<Int>())
    }
}

private fun mutateList(target: MutableList<Int>, path: Int) {
    when (path) {
        0 -> target.add(1)
        1 -> target.addAll(emptyList<Int>())
        2 -> target.remove(1)
        3 -> target.clear()
        4 -> target.removeAll(emptyList<Int>())
        5 -> target.retainAll(emptyList<Int>())
    }
}

private fun caseThrowingCollectionAliasOverrides() {
    for (path in 0..5) {
        try {
            mutateCollection(ThrowingList(), path)
            println("accepted")
        } catch (e: UnsupportedOperationException) {
            println("wrong exception")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
    }
    for (path in 0..5) {
        try {
            mutateList(ThrowingList(), path)
            println("accepted")
        } catch (e: UnsupportedOperationException) {
            println("wrong exception")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
    }
}


private fun caseCodegenListToMapKeepsLastValueForDuplicateKeys() {
    val map = listOf(1 to "one", 2 to "two", 1 to "uno").toMap()
    println(map.size)
    println(map[1])
    println(map[2])
    println(map.containsKey(3))
    for (failSize in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val backing = emptyList<Pair<Long?, String?>>()
        val source: List<Pair<Long?, String?>> = object : List<Pair<Long?, String?>> by backing {
            override val size: Int get() {
                trace.add("size")
                if (failSize) error("size")
                return 0
            }
            override fun iterator(): Iterator<Pair<Long?, String?>> {
                trace.add("iterator")
                error("iterator")
            }
        }
        try {
            val result = source.toMap()
            println("${result.isEmpty()}:${result === emptyMap<Long?, String?>()}")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(trace)
    }
    println(listOf(null to "first", Long.MIN_VALUE to null, null to "last").toMap())
}

private class SharedOrEmptyTrace : AbstractCollection<String?>() {
    var reads = 0
    override val size: Int get() { reads++; return 0 }
    override fun iterator(): Iterator<String?> { reads++; return emptyList<String?>().iterator() }
}

private fun sharedCollectionOrEmptyProbe() {
    val absent: Collection<String?>? = null
    println(absent.orEmpty() === emptyList<String?>())
    val traced = SharedOrEmptyTrace()
    val present: Collection<String?>? = traced
    println("${present.orEmpty() === traced}:${traced.reads}")
    val mutable = mutableListOf<String?>(null, "a")
    val source: Collection<String?>? = mutable
    val result: Collection<String?> = source.orEmpty()
    println(result === mutable)
    mutable.add("b")
    println(result)
    val empty: Collection<String?>? = mutableListOf()
    println(empty.orEmpty() === empty)
    val list: List<String?>? = null
    val listResult: List<String?> = list.orEmpty()
    println(listResult === emptyList<String?>())
}

private class NativeJoinMarkedText(val label: String) : CharSequence {
    override val length: Int get() = label.length
    var reads = 0
    override fun get(index: Int): Char {
        reads++
        return label[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = label.subSequence(startIndex, endIndex)
    override fun toString(): String = "converted:$label"
}

private class NativeJoinObservedAppendable : Appendable {
    val events = mutableListOf<String>()
    override fun append(value: CharSequence?): Appendable {
        events.add(when (value) {
            null -> "null"
            is NativeJoinMarkedText -> "marked:${value.label}"
            else -> "sequence:$value"
        })
        return this
    }
    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        events.add("range:$value:$startIndex:$endIndex")
        return this
    }
    override fun append(value: Char): Appendable {
        events.add("char:$value")
        return this
    }
}

private fun <T, A : Appendable> joinItemsInto(
    items: Iterable<T>, destination: A, mapper: (T) -> CharSequence
): A = items.joinTo(destination, prefix = "<", postfix = ">", limit = 2, transform = mapper)

private fun localJoinResult(values: Iterable<Int>): String {
    fun Iterable<Int>.joinToString(vararg flags: Int, transform: (Int) -> String): String {
        return transform(flags.size)
    }
    return values.joinToString(7, 8, transform = { "local-$it" })
}

private fun caseJoinDeclarationOwnership() {
    val values: Iterable<Int> = listOf(1, 2, 3)
    val output = StringBuilder()
    val result: StringBuilder = joinItemsInto(values, output) { n ->
        println(n)
        "v$n"
    }
    println(result === output)
    println(output.toString())
    println(values.joinToString())
    println(values.joinToString(transform = { "x$it" }, separator = "|"))
    println(values.joinToString(limit = 1, truncated = "*") { "t$it" })
    println(localJoinResult(values))
}

private fun caseCodegenListKSP429SurfaceUsesBundledImplementations() {
    sharedCollectionOrEmptyProbe()
    val values = listOf(1, 2, 3)
    println((null as List<Int>?).orEmpty())


    val buffer = StringBuilder()
    values.joinTo(buffer, separator = "|", prefix = "<", postfix = ">")
    println(buffer.toString())
    println(values.joinToString())
    println(values.joinToString(" | "))
    println(values.joinToString(prefix = "<", postfix = ">"))

    val nullableValues: List<Int>? = values
    println(nullableValues?.joinToString(","))
    println(nullableValues?.joinToString(prefix = "<", postfix = ">"))
    val mixed: List<Any?> = listOf(null, "null", 'x', 42, NativeJoinMarkedText("element"))
    val separator = NativeJoinMarkedText("sep")
    val prefix = NativeJoinMarkedText("prefix")
    val postfix = NativeJoinMarkedText("postfix")
    val truncated = NativeJoinMarkedText("truncated")
    val observed = NativeJoinObservedAppendable()
    println(mixed.joinTo(observed, separator, prefix, postfix) === observed)
    println(observed.events)
    val limited = NativeJoinObservedAppendable()
    println(mixed.asSequence().joinTo(limited, separator, prefix, postfix, 1, truncated) === limited)
    println(limited.events)
    val zero = NativeJoinObservedAppendable()
    mixed.joinTo(zero, separator, prefix, postfix, 0, truncated)
    println(zero.events)
    val transformed = NativeJoinObservedAppendable()
    mixed.joinTo(transformed, separator, prefix, postfix, 2, truncated) {
        NativeJoinMarkedText(if (it == null) "replacement" else "value")
    }
    println(transformed.events)
    val sequenceTransform = NativeJoinObservedAppendable()
    mixed.asSequence().joinTo(sequenceTransform, separator, prefix, postfix, 0, truncated) { error("unexpected transform") }
    println(sequenceTransform.events)
    val empty = NativeJoinObservedAppendable()
    emptyList<Any?>().joinTo(empty, separator, prefix, postfix)
    println(empty.events)
}

private fun case_list_plus_set_appends_members() {
    val list = listOf(1, 2)
    val set = setOf(4, 5)
    println(list + set)
}

private fun caseCodegenListUnionUsesRuntimeSetOperation() {
    val values: List<Int> = listOf(1, 2, 2, 3)
    val other: List<Int> = listOf(3, 4, 2, 5)
    val unioned = values.union(other)
    println(unioned.size)
    println(unioned.contains(1))
    println(unioned.contains(4))
    println(unioned.contains(9))
}

private fun caseCodegenCollectionAndIterableToMutableListReturnIndependentCopies() {
    val sourceCollection: Collection<Int> = listOf(1, 2, 3)
    val collectionCopy = sourceCollection.toMutableList()
    collectionCopy.add(4)
    println(sourceCollection)
    println(collectionCopy)

    val sourceIterable: Iterable<Int> = setOf(3, 1, 2)
    val iterableCopy = sourceIterable.toMutableList()
    iterableCopy.add(9)
    println(sourceIterable)
    println(iterableCopy)
}

private fun caseIterableToListSmallCollectionDispatch() {
    for (listReceiver in listOf(false, true)) {
        for (reportedSize in listOf(0, 1, -1)) {
            for (emptyBacking in listOf(false, true)) {
                val trace = mutableListOf<String>()
                val backing = if (emptyBacking) emptyList<String?>() else listOf(null, "later")
                val source: Iterable<String?> = if (listReceiver) {
                    object : List<String?> by backing {
                        override val size: Int
                            get() {
                                trace.add("size")
                                if (reportedSize == -1) error("size failed")
                                return reportedSize
                            }
                        override fun get(index: Int): String? {
                            trace.add("get:$index")
                            return backing[index]
                        }
                        override fun iterator(): Iterator<String?> {
                            trace.add("iterator")
                            return backing.iterator()
                        }
                    }
                } else {
                    object : Collection<String?> by backing {
                        override val size: Int
                            get() {
                                trace.add("size")
                                if (reportedSize == -1) error("size failed")
                                return reportedSize
                            }
                        override fun iterator(): Iterator<String?> {
                            trace.add("iterator")
                            return backing.iterator()
                        }
                    }
                }
                try {
                    println(source.toList())
                } catch (_: NoSuchElementException) {
                    println("iterator exhausted")
                } catch (_: IndexOutOfBoundsException) {
                    println("index bounds")
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                }
                println(trace)
            }
        }
    }
    for (backing in listOf(mutableListOf<String?>(), mutableListOf<String?>(null), mutableListOf<String?>("a", "b"))) {
        var iterators = 0
        val source: Iterable<String?> = Iterable { iterators++; backing.iterator() }
        val result = source.toList()
        backing.clear()
        println(result)
        println(iterators)
    }
}

private fun caseCodegenCollectionToListCopiesListAndSetReceivers() {
    val sourceList = listOf(1, 2, 3)
    val copiedList = sourceList.toList()
    println(copiedList)

    val sourceSet = setOf(3, 1, 3, 2)
    val copiedSetList = sourceSet.toList()
    println(copiedSetList)
    println(copiedSetList.contains(2))
}

private fun caseCodegenCollectionToTypedArrayCopiesListAndSetReceivers() {
    val sourceCollection: Collection<Int> = listOf(1, 2, 3)
    val copiedArray = sourceCollection.toTypedArray()
    println(copiedArray.toList())
    copiedArray[0] = 9
    println(sourceCollection)
    println(copiedArray.toList())

    val sourceSet: Collection<Int> = setOf(3, 1, 3, 2)
    val setArray = sourceSet.toTypedArray()
    println(setArray.toList())
    println(setArray.size)
}

// KUU-2154: Iterable/Sequence extensions must preserve source mutations,
// Collection overload dispatch, and incremental traversal on failure.
private class BulkAddSet(val frozen: Boolean = false) : AbstractMutableSet<Int>() {
    val backing = mutableSetOf<Int>()
    var calls = ""
    override val size: Int get() = backing.size
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun add(element: Int): Boolean {
        calls += "A"
        if (frozen) throw UnsupportedOperationException()
        if (element == 99) throw IllegalStateException("add")
        return backing.add(element)
    }
    override fun addAll(elements: Collection<Int>): Boolean {
        calls += "C"
        if (frozen) throw UnsupportedOperationException()
        for (element in elements) {
            if (element == 99) throw IllegalStateException("collection")
        }
        return backing.addAll(elements)
    }
}

private class BulkAddIterable(val values: List<Int>, val failure: String = "") : Iterable<Int> {
    override fun iterator(): Iterator<Int> {
        if (failure == "iterator") throw IllegalStateException("iterator")
        return object : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean {
                if (index == 1 && failure == "hasNext") throw IllegalStateException("hasNext")
                return index < values.size
            }
            override fun next(): Int {
                if (index == 1 && failure == "next") throw IllegalStateException("next")
                return values[index++]
            }
        }
    }
}

private class BulkAddSequence(val values: Iterable<Int>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

private class InheritedBulkAddSet : AbstractMutableSet<Int>() {
    val backing = mutableSetOf<Int>()
    override val size: Int get() = backing.size
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun add(element: Int): Boolean = backing.add(element)
}

private fun reportBulkAdd(label: String, set: MutableSet<Int>, input: Iterable<Int>) {
    try { println("$label:${set.addAll(input)}:${set.size}") }
    catch (_: UnsupportedOperationException) { println("$label:UOE:${set.size}") }
    catch (e: IllegalStateException) { println("$label:${e.message}:${set.size}") }
}

private fun reportBulkAdd(label: String, set: MutableSet<Int>, input: Sequence<Int>) {
    try { println("$label:${set.addAll(input)}:${set.size}") }
    catch (_: UnsupportedOperationException) { println("$label:UOE:${set.size}") }
    catch (e: IllegalStateException) { println("$label:${e.message}:${set.size}") }
}

private fun exerciseBulkAdd(label: String, set: MutableSet<Int>) {
    reportBulkAdd("$label-collection-empty", set, emptyList<Int>())
    reportBulkAdd("$label-collection", set, listOf(1, 1, 2))
    reportBulkAdd("$label-collection-duplicate", set, listOf(1, 2))
    reportBulkAdd("$label-pure-empty", set, BulkAddIterable(emptyList<Int>()))
    reportBulkAdd("$label-pure", set, BulkAddIterable(listOf(2, 3, 3)))
    reportBulkAdd("$label-pure-duplicate", set, BulkAddIterable(listOf(1, 2, 3)))
    reportBulkAdd("$label-sequence-empty", set, sequenceOf<Int>())
    reportBulkAdd("$label-sequence", set, sequenceOf(3, 4, 4))
    reportBulkAdd("$label-sequence-duplicate", set, sequenceOf(1, 2, 3, 4))
    reportBulkAdd("$label-source-sequence", set, BulkAddSequence(BulkAddIterable(listOf(4, 5))))
    println("$label-content:${set.contains(1)}:${set.contains(5)}:${set.contains(6)}")
}

private fun exerciseBulkAddFailure(label: String, set: MutableSet<Int>) {
    reportBulkAdd("$label-iterator", set, BulkAddIterable(listOf(10), "iterator"))
    reportBulkAdd("$label-hasNext", set, BulkAddIterable(listOf(11, 12), "hasNext"))
    reportBulkAdd("$label-next", set, BulkAddIterable(listOf(13, 14), "next"))
    reportBulkAdd("$label-sequence-iterator", set, BulkAddSequence(BulkAddIterable(listOf(20), "iterator")))
    reportBulkAdd("$label-sequence-hasNext", set, BulkAddSequence(BulkAddIterable(listOf(21, 22), "hasNext")))
    reportBulkAdd("$label-sequence-next", set, BulkAddSequence(BulkAddIterable(listOf(23, 24), "next")))
    println("$label-content:${set.contains(11)}:${set.contains(12)}:${set.contains(23)}:${set.contains(24)}")
}

private fun caseMutableSetBulkAddSourceDispatch() {
    exerciseBulkAdd("native", mutableSetOf<Int>())
    @Suppress("UNCHECKED_CAST")
    val nativeFrozen = buildSet<Int> {} as MutableSet<Int>
    exerciseBulkAdd("native-frozen", nativeFrozen)
    val source = BulkAddSet()
    exerciseBulkAdd("source", source)
    println("source-calls:${source.calls}")
    val frozen = BulkAddSet(true)
    exerciseBulkAdd("frozen", frozen)
    println("frozen-calls:${frozen.calls}")
    exerciseBulkAddFailure("native-failure", mutableSetOf<Int>())
    exerciseBulkAddFailure("source-failure", BulkAddSet())
    val throwing = BulkAddSet()
    reportBulkAdd("throwing-pure", throwing, BulkAddIterable(listOf(30, 99, 31)))
    reportBulkAdd("throwing-sequence", throwing, sequenceOf(32, 99, 33))
    reportBulkAdd("throwing-collection", throwing, listOf(99))
    println("throwing-content:${throwing.contains(30)}:${throwing.contains(31)}:${throwing.contains(32)}:${throwing.contains(33)}")
    println("throwing-calls:${throwing.calls}")
    val control: MutableSet<Int> = BulkAddSet()
    println("control-collection:${control.addAll(listOf(40))}:${control.size}")
    println("control-array:${control.addAll(arrayOf(41, 42))}:${control.size}")
    val concrete = HashSet<Int>()
    println("concrete-pure:${concrete.addAll(BulkAddIterable(listOf(50)))}:${concrete.size}")
    println("concrete-sequence:${concrete.addAll(sequenceOf(51))}:${concrete.size}")
    val inherited: MutableSet<Int> = InheritedBulkAddSet()
    reportBulkAdd("inherited-collection", inherited, listOf(60))
    reportBulkAdd("inherited-pure", inherited, BulkAddIterable(listOf(61)))
    reportBulkAdd("inherited-sequence", inherited, sequenceOf(62))
}

private fun caseCodegenIterableToMutableSetDeduplicatesAndReturnsIndependentCopy() {
    val sourceIterable: Iterable<Int> = listOf(3, 1, 2, 1)
    val mutableSet = sourceIterable.toMutableSet()
    mutableSet.add(9)
    println(sourceIterable)
    println(mutableSet)
    println(mutableSet.contains(1))
}

private fun case_list_binary_search() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.binarySearch(3))
    println(list.binarySearch(1))
    println(list.binarySearch(5))
    println(list.binarySearch { it - 4 })
    fun comparison(value: Int): Int = value - 2
    println(list.binarySearch(comparison = ::comparison))
    println(list.binarySearch(toIndex = 2, element = 5, fromIndex = 0))
    val comparator = Comparator<Int> { left, right -> left - right }
    println(list.binarySearch(comparator = comparator, element = 5, toIndex = 2))
    println(list.binarySearch(fromIndex = 1, toIndex = 4) { it - 3 })
    val compareToFour: (Int) -> Int = { it - 4 }
    println(list.binarySearch(comparison = compareToFour))
    val nullable: List<Int>? = null
    println(nullable?.binarySearch { it - 3 })
}

// KUU-1306: source-backed selectors use the erased function-value ABI.
private data class SearchEntry(val key: Int)

private fun entryKey(entry: SearchEntry): Int = entry.key

private fun caseListBinarySearchGenericSelectors() {
    val numbers = listOf(1, 3, 5, 7)
    println(numbers.binarySearchBy(5) { it })
    println(numbers.binarySearchBy(4) { it })
    println(numbers.binarySearchBy(5, 1) { it })
    println(numbers.binarySearchBy(5, 1, 3) { it })
    println(numbers.binarySearchBy(5, fromIndex = 0, toIndex = 2, selector = { it }))
    val offset = 10
    println(numbers.binarySearchBy(15) { it + offset })
    val selector: (Int) -> Int = { it + offset }
    println(numbers.binarySearchBy(15, selector = selector))
    println(listOf(SearchEntry(1), SearchEntry(3), SearchEntry(5)).binarySearchBy(3, selector = ::entryKey))
    println(listOf(1L, 3L, 5L).binarySearchBy(3L) { it })
    println(listOf(1.0, 3.0, 5.0).binarySearchBy(3.0) { it })
    println(listOf("a", "bb", "ccc").binarySearchBy("bb") { it })
    println(listOf("a", "bb", "ccc").binarySearchBy(2) { it.length })
    println(emptyList<Int>().binarySearchBy(5) { it })
    println(numbers.binarySearchBy(5, 2, 2) { it })
    try {
        numbers.binarySearchBy(5) { throw IllegalStateException("selector") }
    } catch (e: IllegalStateException) {
        println("selector threw")
    }
}

private fun caseListBinarySearchOverloads() {
    val nums = listOf(1, 3, 5, 7, 9)
    println(nums.binarySearch(5))
    println(nums.binarySearch(4))
    println(nums.binarySearch(5, 1, 4))
    println(nums.binarySearch { it - 7 })
    println(nums.binarySearchBy(7) { it })
    val natural = naturalOrder<Int>()
    println(nums.binarySearch(6, natural))
    println(nums.binarySearch(3, natural, fromIndex = 2))
    println(nums.binarySearch(9, natural, toIndex = 4))
    println(nums.binarySearch(6, natural, toIndex = 4))
    println(nums.binarySearch(6, natural, fromIndex = 1, toIndex = 4))
}

private fun caseIteratorNextPastEnd() {
    val listIt = listOf(1).iterator()
    println("first=${listIt.next()}")
    try {
        println("second=${listIt.next()}")
    } catch (e: NoSuchElementException) {
        println("list-caught")
    }

    val rangeIt = (1..1).iterator()
    println("range=${rangeIt.next()}")
    try {
        rangeIt.next()
    } catch (e: NoSuchElementException) {
        println("range-caught")
    }

    val mapIt = mapOf("a" to 1).keys.iterator()
    println("map=${mapIt.next()}")
    try {
        mapIt.next()
    } catch (e: NoSuchElementException) {
        println("map-caught")
    }
}

private fun makeIter(): Iterator<String> = ForwardIter()

private fun makeCounted(): Counter = ForwardCounter(3)

private class ForwardIter : Iterator<String> {
    private var i = 0
    override fun hasNext(): Boolean = i < 2
    override fun next(): String {
        i++
        return "x" + i
    }
}

private interface Counter {
    fun count(): Int
    fun label(): String
}

private class ForwardCounter(private var n: Int) : Counter {
    override fun count(): Int = n
    override fun label(): String = "n=" + n
}

private fun caseForwardDeclaredInterfaceIteratorDispatch() {
    val it = makeIter()
    while (it.hasNext()) println("got=" + it.next())
    val c = makeCounted()
    println("count=" + c.count() + ",label=" + c.label())
}

private class NullableComparatorRanked(val value: Int) : Comparable<NullableComparatorRanked> {
    override fun compareTo(other: NullableComparatorRanked): Int = other.value - value
}

private fun caseNullableComparatorMethodReference() {
    val cmp = Comparable<NullableComparatorRanked>::compareTo
    val comparator = nullsFirst(cmp)
    println(comparator.compare(NullableComparatorRanked(1), NullableComparatorRanked(2)) > 0)
    println(comparator.compare(NullableComparatorRanked(2), NullableComparatorRanked(1)) < 0)
    println(comparator.compare(NullableComparatorRanked(2), NullableComparatorRanked(2)) == 0)
    println(comparator.compare(null, NullableComparatorRanked(1)) == -1)
    println(comparator.compare(NullableComparatorRanked(1), null) == 1)
}

private fun List<Int>.binarySearchBy(tag: String): String = tag
private fun caseDeclaredListBinarySearchBy() {
    val values: List<Int> = listOf(1, 3, 5, 7)
    val callback: (Int) -> Int = { it * 2 }
    println(values.binarySearchBy(selector = callback, toIndex = 4, key = 10, fromIndex = 1))
    println(values.binarySearchBy(key = 9, selector = callback))
    val nullable: List<Int>? = null
    println(nullable?.binarySearchBy(3) { it })
    println(values.binarySearchBy(tag = "lexical"))
}

private fun case_list_binary_search_comparator() {
    val ascending = listOf(1, 3, 5, 7, 9)
    val descending = listOf(9, 7, 5, 3, 1)

    val natural = naturalOrder<Int>()
    val reversed = reverseOrder<Int>()

    println("=== binarySearch(element, comparator, fromIndex, toIndex) ===")
    println(ascending.binarySearch(5, natural))
    println(ascending.binarySearch(6, natural))
    println(ascending.binarySearch(6, natural, fromIndex = 1))
    println(ascending.binarySearch(6, natural, toIndex = 4))
    println(ascending.binarySearch(6, natural, fromIndex = 1, toIndex = 4))

    println("=== reversed comparator ===")
    println(descending.binarySearch(5, reversed))
    println(descending.binarySearch(6, reversed, fromIndex = 1))
}

private fun caseMigratedImplicitSelectorsResolve() {
    println(compareValuesBy(1, 2, { it }, { it }))
    println(compareValuesBy("a", "b", { it.length }, { it }))
    println(compareValuesBy(1, 2, { it }, { it }, { it }))
    println(compareValuesBy(1, 2, { x: Int -> x }, { it }))
    println(compareValuesBy(1, 2, { it }, { x: Int -> x }))
    println(compareValuesBy(1, 2, { it }, { it }, { it }, { it }))
    println(compareValuesBy(1, 2, { it }))
    println(compareValuesBy(1, 2, reverseOrder<Int>()) { it })
}

private fun caseMigratedTestCodegenCompilesCompareByDescendingSelector() {
    val words = listOf("pear", "fig", "apple")
    val byLengthDesc = compareByDescending<String> { it.length }
    println(words.sortedWith(byLengthDesc))
}

private fun caseMigratedTestCodegenListMinWithReturnsComparatorMinimumAndThrowsOnEmpty() {
    println(listOf(5, 2, 3).minWith(reverseOrder<Int>()))
    try {
        emptyList<Int>().minWith(reverseOrder<Int>())
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun caseCompareByStringSelector() {
    val words = listOf("bb", "ccc", "a")
    println(words.sortedWith(compareBy { it.length }))
    println(words.sortedWith(compareBy<String> { it.length }))
    val cmp = compareBy<String> { it.length }
    println(cmp.compare("bb", "ccc"))
    println(cmp.compare("ccc", "a"))
    println(cmp.compare("bb", "zz"))
}

private fun caseCompareBySelectorExceptions() {
    val message = "selector failed"
    val cmp = compareBy<String> {
        if (it == "bad") throw IllegalArgumentException(message)
        it.length
    }
    try {
        println(cmp.compare("bad", "a"))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    try {
        println(cmp.compare("a", "bad"))
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    println(cmp.compare("bb", "a"))
}

private fun caseCompareByVarargSelectors() {
    val cmp = compareBy<Int>({ it / 100 }, { it % 100 / 10 }, { it % 10 }, { -it })
    println(listOf(231, 132, 121, 221).sortedWith(cmp))
}

private fun caseCompareByFixedTwoSelectors() {
    val cmp = compareBy<Int>({ it / 100 }, { it % 100 / 10 })
    println(listOf(231, 132, 121, 221).sortedWith(cmp))
}

private fun caseCompareByFixedThreeSelectors() {
    val cmp = compareBy<Int>({ it / 100 }, { it % 100 / 10 }, { it % 10 })
    println(listOf(231, 132, 121, 221).sortedWith(cmp))
}

private fun caseCompareValuesByVarargSelectors() {
    println(compareValuesBy(231, 132, { it / 100 }, { it % 100 / 10 }, { it % 10 }, { -it }))
}

private fun caseCompareValuesByFixedOneSelectorCapturingVariable() {
    val mul = 10
    val off = 1
    val selector: (Int) -> Int = { x -> x % mul + off }
    println(compareValuesBy(13, 25, selector))
}

private fun caseComparatorThenByComparatorSelector() {
    val primary = compareBy<Int> { it % 10 }
    val secondary = compareBy<Int> { it }
    val cmp = primary.thenBy(secondary) { it / 10 }
    println(listOf(23, 15, 13).sortedWith(cmp))
}

private fun caseCompareValuesByComparatorSelector() {
    val ascending = compareBy<Int> { it }
    println(compareValuesBy(13, 25, ascending) { it % 10 })
}

private fun caseComparatorThenByDescendingComparatorSelector() {
    val primary = compareBy<Int> { it % 10 }
    val secondary = compareBy<Int> { it }
    val cmp = primary.thenByDescending(secondary) { it / 10 }
    println(listOf(23, 15, 13).sortedWith(cmp))
}

private fun caseCompareByDescendingComparatorSelector() {
    val byLength = compareByDescending<String, Int>(compareBy<Int> { it }) { it.length }
    println(listOf("pear", "fig", "apple").sortedWith(byLength))
}

private fun caseCompareByComparatorSelector() {
    val byLength = compareBy<String, Int>(compareBy<Int> { it }) { it.length }
    println(listOf("pear", "fig", "apple").sortedWith(byLength))
}

private data class Entry(val group: Int, val score: Int)

private fun caseComparatorThenByDescendingSelector() {
    val values = listOf(
        Entry(1, 30),
        Entry(1, 20),
        Entry(2, 10),
        Entry(2, 40),
    )
    // thenByDescending { selector }: group ascending, then score descending.
    val cmp = compareBy<Entry> { it.group }
        .thenByDescending { it.score }
    println(values.sortedWith(cmp).map { "${it.group}:${it.score}" })
}

private fun caseComparatorThenComparator() {
    val values = listOf(
        Entry(1, 30),
        Entry(1, 20),
        Entry(2, 10),
        Entry(2, 40),
    )
    // thenComparator { a, b -> ... }: the comparison fn is used as-is for the tie-break,
    // so an ascending score comparison keeps the tie-break ascending.
    val cmp = compareBy<Entry> { it.group }
        .thenComparator { a, b -> a.score - b.score }
    println(values.sortedWith(cmp).map { "${it.group}:${it.score}" })
}

// bundled comparator factories must preserve captured function values.
private fun caseBundledComparatorFactoriesPreserveFunctionCaptures() {
    val c = compareBy<Int> { it }
    println("made")
    println(c.compare(1, 2))
    println(listOf(3, 1, 2).sortedWith(compareBy<Int> { it }))
    println(listOf(3, 1, 2).sortedWith(compareByDescending { it }))
    val values = mutableListOf(3, 1, 2)
    values.sortWith(compareBy { -it })
    println(values)
    val tied = compareBy<Int> { it % 2 }
    println(listOf(3, 1, 2, 4).sortedWith(tied.thenBy { it }))
    println(listOf(3, 1, 2, 4).sortedWith(tied.thenByDescending { it }))
    println(listOf(3, 1, 2, 4).sortedWith(tied.thenComparator { a, b -> a.compareTo(b) }))
    println(naturalOrder<Int>().compare(1, 2))
    println(Comparator<Int> { a, b -> a - b }.compare(1, 2))
}

// JVM-compatible binary-lambda comparator composition.
private fun caseThenComparingBinaryLambda() {
    val natural = naturalOrder<Int>()
    println(natural.thenComparing { x, y -> 0 }.compare(1, 1))

    var calls = 0
    val offset = 7
    val secondary = natural.thenComparing { a, b ->
        calls += 1
        a - b + offset
    }
    println(secondary.compare(1, 2))
    println(secondary.compare(2, 1))
    println(calls)
    println(secondary.compare(1, 1))
    println(calls)

    val tied = Comparator<Int> { a, b -> 0 }
    val descending = tied.thenComparing { a, b -> b - a }
    println(descending.compare(1, 3))
    println(descending.compare(3, 1))
    println(descending.compare(2, 2))
    println(descending.thenComparing { a, b -> 9 }.compare(2, 2))
    println(descending.reversed().compare(1, 3))
    println(tied.thenComparator { a, b -> b - a }.compare(1, 3))
    println(tied.thenComparing(descending).compare(1, 3))
    println(natural.thenComparing(descending).compare(1, 3))
    val trace = mutableListOf<String>()
    val extreme: (Int, Int) -> Int = { a, b ->
        trace.add("$a:$b")
        if (a < b) Int.MIN_VALUE else if (a > b) Int.MAX_VALUE else 0
    }
    val descendingTie = tied.thenDescending(extreme)
    println(descendingTie.compare(1, 3))
    println(descendingTie.compare(3, 1))
    println(descendingTie.compare(2, 2))
    println(trace)
    val primary = natural.thenDescending(extreme)
    println(primary.compare(1, 3))
    println(trace)
    println(primary.compare(2, 2))
    println(trace)
    val descendingSAM = tied.thenDescending(Comparator<Int> { a, b -> extreme(a, b) })
    println(descendingSAM.compare(3, 1))
    println(trace)
}

// returned Comparator SAMs must preserve selector environments and data class arguments.
data class DirectCompareFixture(val g: Int, val s: Int)

fun directCompareGroup(p: DirectCompareFixture): Int = p.g
fun directCompareScore(p: DirectCompareFixture): Int = p.s

fun directCompareCapturedComparator(direction: Int): Comparator<DirectCompareFixture> {
    val first: (DirectCompareFixture) -> Int = { it.g * direction }
    val second: (DirectCompareFixture) -> Int = { it.s * direction }
    return compareBy<DirectCompareFixture>(first, second)
}

private fun caseCompareByDataClassDirectCompare() {
    val comparator = compareBy<DirectCompareFixture>({ it.g }, { it.s })
    println(comparator.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println(comparator.compare(DirectCompareFixture(1, 2), DirectCompareFixture(2, 1)))
    println(comparator.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 1)))
    println(comparator.compare(DirectCompareFixture(1, 1), DirectCompareFixture(1, 2)))
    println(comparator.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 2)))

    var firstCalls = 0
    var secondCalls = 0
    val first: (DirectCompareFixture) -> Int = { firstCalls++; it.g }
    val second: (DirectCompareFixture) -> Int = { secondCalls++; it.s }
    val counted = compareBy<DirectCompareFixture>(first, second)
    println(counted.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println("$firstCalls:$secondCalls")
    println(counted.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 1)))
    println("$firstCalls:$secondCalls")

    val captured = directCompareCapturedComparator(-1)
    println(captured.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println(captured.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 1)))
    println(captured.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 2)))

    val references = compareBy<DirectCompareFixture>(::directCompareGroup, ::directCompareScore)
    println(references.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println(references.compare(DirectCompareFixture(1, 1), DirectCompareFixture(1, 2)))

    val three = compareBy<DirectCompareFixture>({ it.g }, { 0 }, { it.s })
    println(three.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println(three.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 1)))
    println(three.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 2)))

    val four = compareBy<DirectCompareFixture>({ it.g }, { 0 }, { 0 }, ::directCompareScore)
    println(four.compare(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2)))
    println(four.compare(DirectCompareFixture(1, 1), DirectCompareFixture(1, 2)))
    println(four.compare(DirectCompareFixture(1, 2), DirectCompareFixture(1, 2)))

    val values = listOf(DirectCompareFixture(2, 1), DirectCompareFixture(1, 2), DirectCompareFixture(1, 1), DirectCompareFixture(1, 2))
    println(values.sortedWith(comparator).map { "${it.g}:${it.s}" })
    println(values.sortedWith(captured).map { "${it.g}:${it.s}" })
    println(values.sortedWith(three).map { "${it.g}:${it.s}" })
    println(values.sortedWith(four).map { "${it.g}:${it.s}" })

    // Adjacent single-selector regression reported as KUU-1199.
    println(compareBy<String> { it.length }.compare("a", "bbb"))
    println(compareByDescending<String> { it.length }.compare("a", "bbb"))
    println(arrayOf("bbb", "a", "cc").sortedArrayWith(compareBy<String> { it.length }).joinToString(","))
}

private fun caseCompareBySpreadSelectors() {
    val values = listOf(13, 21, 12, 11)
    val tens: (Int) -> Comparable<*>? = { it / 10 }
    val units: (Int) -> Comparable<*>? = { it % 10 }
    val decreasingUnits: (Int) -> Comparable<*>? = { -(it % 10) }
    println(values.sortedWith(compareBy<Int>(*arrayOf(tens))))
    println(values.sortedWith(compareBy<Int>(*arrayOf(tens, units))))
    println(values.sortedWith(compareBy<Int>(*arrayOf(tens, units, decreasingUnits))))
}

data class CapturedValuesSelectorFixture(val n: String, val a: Int, val c: Int, val d: Int)

private fun caseCompareValuesByVarargCapturedPrimitiveSelector() {
    val t1 = CapturedValuesSelectorFixture("x", 1, 1, 1)
    val t2 = CapturedValuesSelectorFixture("x", 1, 1, 2)
    var calls = 0
    println(compareValuesBy(t1, t2, { it.n }, { calls++; it.a }, { it.c }, { it.d }))
    println(calls)
}

private fun caseCompareByVarargMultiCaptureSelector() {
    val hundredsDiv: Int = 100
    val tensBonus: Int = 3
    val cmp = compareBy<Int>(
        { x -> x / hundredsDiv + tensBonus },
        { x -> x % 100 / 10 },
        { x -> x % 10 },
        { x -> -x }
    )
    println(listOf(231, 132, 121, 221).sortedWith(cmp))
}

private fun caseCompareValuesByVarargMultiCaptureSelector() {
    val hundredsDiv: Int = 100
    val tensBonus: Int = 3
    println(compareValuesBy(231, 132,
        { x -> x / hundredsDiv + tensBonus },
        { x -> x % 100 / 10 },
        { x -> x % 10 },
        { x -> -x }
    ))
}

private data class StoredSelectorComparatorRow(val first: Int, val second: Int)
private fun caseCompareByStoredPrimitiveSelectors() {
    val stored: (StoredSelectorComparatorRow) -> Int = { it.second }
    val comparator = compareBy<StoredSelectorComparatorRow>(stored, stored, stored, stored)
    println(comparator.compare(StoredSelectorComparatorRow(1, 1), StoredSelectorComparatorRow(1, 2)))
}

private fun caseCompareValuesByComparatorMultiCaptureSelector() {
    val mul: Int = 10
    val off: Int = 1
    val ascending = compareBy<Int> { it }
    println(compareValuesBy(13, 25, ascending) { x -> x % mul + off })
}

private class ObservedSelectorExtremaList<T>(
    private val values: List<T>,
    private val trace: MutableList<String>
) : AbstractList<T>() {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun get(index: Int): T {
        trace.add("get:$index")
        return values[index]
    }
    override fun iterator(): Iterator<T> {
        trace.add("iterator")
        val underlying = values.iterator()
        return object : Iterator<T> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return underlying.hasNext()
            }
            override fun next(): T {
                trace.add("next")
                return underlying.next()
            }
        }
    }
}

private class SelectorExtremaEntry(
    val rank: Int,
    val label: String,
    private val trace: MutableList<String>
) : Comparable<SelectorExtremaEntry> {
    override fun compareTo(other: SelectorExtremaEntry): Int {
        trace.add("key:$label:${other.label}")
        return rank.compareTo(other.rank)
    }
}

private fun case_list_comparator_consumers() {
    val values = listOf("a", "bb", "ccc", "dddd")
    val comparator: Comparator<Any> = Comparator { left, right ->
        left.toString().length - right.toString().length
    }

    println(values.maxWith(comparator))
    println(values.maxWithOrNull(comparator))
    println(values.minWith(comparator))
    println(values.minWithOrNull(comparator))
    println(values.sortedWith(comparator = comparator))
    println(values.sortedByDescending { value ->
        if (value.length % 2 == 0) null else value.length
    })

    val mutableValues = mutableListOf("a", "bb", "ccc", "dddd")
    mutableValues.sortWith(comparator = comparator)
    println(mutableValues)

    val trace = mutableListOf<String>()
    val first = SelectorExtremaEntry(2, "first", trace)
    val maximum = SelectorExtremaEntry(3, "max", trace)
    val minimum = SelectorExtremaEntry(1, "min", trace)
    val tied = SelectorExtremaEntry(3, "tie", trace)
    val observed: List<SelectorExtremaEntry> =
        ObservedSelectorExtremaList(listOf(first, maximum, minimum, tied), trace)
    val selector: (SelectorExtremaEntry) -> SelectorExtremaEntry = {
        trace.add("select:${it.label}")
        it
    }
    val cmp = Comparator<SelectorExtremaEntry> { left, right ->
        trace.add("compare:${left.label}:${right.label}")
        left.rank.compareTo(right.rank)
    }
    println(observed.maxBy(selector) === maximum)
    println(trace)
    trace.clear()
    println(observed.minBy(selector) === minimum)
    println(trace)
    trace.clear()
    println(observed.maxByOrNull(selector) === maximum)
    println(trace)
    trace.clear()
    println(observed.minByOrNull(selector) === minimum)
    println(trace)
    trace.clear()
    println(observed.maxOfWith(cmp, selector) === maximum)
    println(trace)
    trace.clear()
    println(observed.minOfWith(cmp, selector) === minimum)
    println(trace)
    trace.clear()
    println(observed.maxOfWithOrNull(cmp, selector) === maximum)
    println(trace)
    trace.clear()
    println(observed.minOfWithOrNull(cmp, selector) === minimum)
    println(trace)
    trace.clear()

    val singleton: List<SelectorExtremaEntry> = ObservedSelectorExtremaList(listOf(first), trace)
    println(singleton.maxBy(selector) === first)
    println(trace)
    trace.clear()
    println(singleton.maxOfWith(cmp, selector) === first)
    println(trace)
    trace.clear()
    val emptyObserved: List<SelectorExtremaEntry> = ObservedSelectorExtremaList(emptyList(), trace)
    println(emptyObserved.minByOrNull(selector))
    println(trace)
    trace.clear()
    try { emptyObserved.minOfWith(cmp, selector) }
    catch (e: NoSuchElementException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingSelector: (SelectorExtremaEntry) -> SelectorExtremaEntry = { error("selector-stop") }
    try { observed.maxBy(failingSelector) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failing = Comparator<SelectorExtremaEntry> { _, _ -> error("compare-stop") }
    try { observed.minOfWith(failing, selector) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
}

private fun case_list_filter_is_instance_accumulates_destination() {
    val values: List<Any> = listOf(1, "two", 3, "four")
    val dest = mutableListOf<Int>(99)
    val result = values.filterIsInstanceTo(dest)
    println(result)
    println(dest)
    for (count in listOf(0, 2)) {
        for (failure in 0..3) {
            val probe = ForwardFoldDispatchProbe(count, failure)
            val source: List<*> = probe
            val target = BulkAddSet(failure == 3)
            target.backing.add(7)
            try {
                println(source.filterIsInstance<Int>())
                println(source.filterIsInstance<String>())
                println(source.filterIsInstanceTo<Int, BulkAddSet>(target) === target)
            } catch (_: UnsupportedOperationException) { println("frozen") }
            catch (e: IllegalStateException) { println(e.message) }
            println(target.backing.toList())
            println(target.calls)
            println(probe.calls)
        }
    }
    val nullableProbe = SharedNullableEndsList(listOf("a", null, "b"))
    val nullable: List<*> = nullableProbe
    val stringTarget = mutableListOf("seed")
    println(nullable.filterIsInstance<String>())
    println(nullable.filterIsInstanceTo<String, MutableList<String>>(stringTarget) === stringTarget)
    println(stringTarget)
    println(nullableProbe.trace.toString())
}

private fun case_list_and_set_membership_and_subsets() {
    val list = listOf(1, 2, 3)
    println(list.contains(2))
    println(list.contains(9))
    println(list.containsAll(listOf(1, 3)))
    println(list.containsAll(listOf(1, 9)))

    val set = setOf("a", "b")
    println(set.contains("a"))
    println(set.containsAll(listOf("a", "b")))
    println(set.containsAll(listOf("a", "c")))
}

private fun case_list_contains_all() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.containsAll(listOf(1, 3)))
    println(list.containsAll(listOf(1, 6)))
    println(list.containsAll(emptyList()))
}

private class SharedFlattenProbe<T>(private val label: String, private val source: List<T>, private val trace: StringBuilder) : Iterable<T> {
    private var used = false
    override fun iterator(): Iterator<T> {
        if (used) throw IllegalStateException("second:$label")
        used = true
        trace.append("$label.iterator;")
        val delegate = source.iterator()
        return object : Iterator<T> {
            override fun hasNext(): Boolean = delegate.hasNext()
            override fun next(): T {
                trace.append("$label.next;")
                return delegate.next()
            }
        }
    }
}

private fun sharedFlattenProbe() {
    val trace = StringBuilder()
    val inner = SharedFlattenProbe("a", listOf("first", null), trace)
    val empty = SharedFlattenProbe<String?>("empty", emptyList(), trace)
    val outer: Iterable<Iterable<String?>> = SharedFlattenProbe("outer", listOf(inner, empty, SharedFlattenProbe("b", listOf("last"), trace)), trace)
    val result: List<String?> = outer.flatten()
    println(result)
    println(trace)
    try { outer.flatten() } catch (e: IllegalStateException) { println(e.message) }
    println(emptyList<Iterable<String?>>().flatten())
    run {
        fun Iterable<Iterable<String?>>.flatten(): String = "shadow"
        println(outer.flatten())
    }
}

private fun case_list_flat_map_plain() {
    val values = listOf(1, 2, 3)
    val result = values.flatMap { listOf(it, it * 10) }
    println(result)
    sharedFlattenProbe()
    for (count in listOf(0, 2)) {
        for (failure in 0..2) {
            for (mode in 0..4) {
                val probe = ForwardFoldDispatchProbe(count, failure)
                val source: List<Int> = probe
                val nestedTrace = StringBuilder()
                val shared: Iterable<Int> = SharedFlattenProbe("shared", listOf(7, 7), nestedTrace)
                val transform: (Int) -> Iterable<Int> = { value ->
                    probe.calls += "T$value;"
                    nestedTrace.append("transform:$value;")
                    when (mode) {
                        0 -> SharedFlattenProbe("$value", listOf(value, value), nestedTrace)
                        1 -> SharedFlattenProbe<Int>("empty:$value", emptyList(), nestedTrace)
                        2 -> BulkAddIterable(listOf(value, value + 1), "next")
                        3 -> shared
                        else -> if (value == 2) error("flat transform stop")
                            else SharedFlattenProbe("$value", listOf(value), nestedTrace)
                    }
                }
                try { println(source.flatMap(transform)) }
                catch (e: IllegalStateException) { println(e.message) }
                println(probe.calls)
                println(nestedTrace.toString())
            }
        }
    }
}

private fun case_list_flat_map_empty_input() {
    val values = emptyList<Int>()
    val result = values.flatMap { listOf(it, it * 10) }
    println(result)
    println(result.size)
}

private fun case_list_flat_map_conditional_empty() {
    val values = listOf(1, 2, 3, 4, 5)
    val result = values.flatMap { if (it % 2 == 0) listOf(it) else listOf<Int>() }
    println(result)
}

private fun case_list_flat_map_indexed() {
    val indexedValues = listOf(10, 20, 30)
    val result = indexedValues.flatMapIndexed { index, value -> listOf(index, value) }
    println(result)
    println(indexedValues.flatMapIndexed(transform = { index, value -> sequenceOf(index, value) }))
    val absent: List<Int>? = null
    println(absent?.flatMapIndexed { index, value -> sequenceOf(index, value) })
    val sequenceTransform: (Int, Int) -> Sequence<Int> = { index, value -> sequenceOf(index, value) }
    println(indexedValues.flatMapIndexed(sequenceTransform))
    class IterableBulkDestination(private val fail: String?) : AbstractMutableCollection<Int>() {
        val values = mutableListOf<Int>()
        val trace = mutableListOf<String>()
        override val size: Int get() = values.size
        override fun iterator(): MutableIterator<Int> = values.toMutableList().iterator()
        override fun add(element: Int): Boolean {
            trace.add("add:$element")
            if (fail == "add") error("individual failure")
            return values.add(element)
        }
        override fun addAll(elements: Collection<Int>): Boolean {
            trace.add("bulk:${elements.size}")
            if (fail == "bulk") error("bulk failure")
            for (item in elements) values.add(item)
            return false
        }
    }
    for (indexed in listOf(false, true)) {
        for (fail in listOf(null, "bulk", "add", "iterator")) {
            val destination = IterableBulkDestination(fail)
            val source: Iterable<Int> = listOf(0, 1, 2)
            fun transform(value: Int): Iterable<Int> {
                destination.trace.add("transform:$value")
                return when (value) {
                    0 -> emptyList()
                    1 -> listOf(10, 11)
                    else -> object : Iterable<Int> {
                        private var used = false
                        override fun iterator(): Iterator<Int> {
                            destination.trace.add("iterator")
                            if (used || fail == "iterator") error("iterator failure")
                            used = true
                            return listOf(20, 21).iterator()
                        }
                    }
                }
            }
            val plain: (Int) -> Iterable<Int> = { transform(it) }
            val withIndex: (Int, Int) -> Iterable<Int> = { index, value ->
                destination.trace.add("index:$index")
                transform(value)
            }
            try {
                val returned = if (indexed) source.flatMapIndexedTo(destination, withIndex)
                    else source.flatMapTo(destination, plain)
                println(returned === destination)
            } catch (e: IllegalStateException) { println(e.message) }
            println(destination.values)
            println(destination.trace)
        }
        val alias = IterableBulkDestination(null)
        alias.values.add(7)
        val source: Iterable<Int> = listOf(0)
        val plain: (Int) -> Iterable<Int> = { alias }
        val withIndex: (Int, Int) -> Iterable<Int> = { _, _ -> alias }
        if (indexed) source.flatMapIndexedTo(alias, withIndex)
        else source.flatMapTo(alias, plain)
        println(alias.values)
        println(alias.trace)
    }
}

private fun case_list_flat_map_non_list_transforms() {
    val values = listOf(1, 2, 3)
    println(values.flatMap { setOf(it) })
    println(values.flatMap { sequenceOf(it) })
    val f: (Int) -> Iterable<Int> = { 1..it }
    println(values.flatMap(f))
    for (indexed in listOf(false, true)) {
        for (failure in 0..2) {
            for (mode in 0..6) {
                val probe = ForwardFoldDispatchProbe(2, failure)
                val source: List<Int> = probe
                val dest = BulkAddSet(mode == 6)
                dest.backing.add(7)
                fun transform(value: Int): Iterable<Int> {
                    probe.calls += "T$value;"
                    if (value == 1) return emptyList()
                    return when (mode) {
                        0 -> listOf(2, 2, 3)
                        1 -> BulkAddIterable(listOf(2, 3))
                        2 -> listOf(2, 99)
                        3 -> BulkAddIterable(listOf(2, 99))
                        4 -> BulkAddIterable(listOf(2, 3), "next")
                        5 -> dest
                        else -> error("unreachable after frozen empty collection")
                    }
                }
                val plain: (Int) -> Iterable<Int> = { transform(it) }
                val withIndex: (Int, Int) -> Iterable<Int> = { index, value ->
                    probe.calls += "X$index;"
                    transform(value)
                }
                try {
                    val returned = if (indexed) source.flatMapIndexedTo(dest, withIndex)
                        else source.flatMapTo(dest, plain)
                    println(returned === dest)
                } catch (_: UnsupportedOperationException) { println("frozen") }
                catch (e: IllegalStateException) { println(e.message) }
                println(dest.backing.toList())
                println(dest.calls)
                println(probe.calls)
            }
        }
    }
    fun nonlocalFlatMapDestination(
        source: List<Int>, dest: BulkAddSet, probe: ForwardFoldDispatchProbe, indexed: Boolean
    ): String {
        if (indexed) source.flatMapIndexedTo(dest) { index, value ->
            probe.calls += "escape-index:$index:$value;"
            if (value == 2) return "index:$index"
            listOf(value, value * 10)
        } else source.flatMapTo(dest) { value ->
            probe.calls += "escape:$value;"
            if (value == 2) return "plain:$value"
            listOf(value, value * 10)
        }
        return "miss"
    }
    for (indexed in listOf(false, true)) {
        for (count in listOf(0, 2)) {
            val probe = ForwardFoldDispatchProbe(count, 0)
            val dest = BulkAddSet()
            dest.backing.add(7)
            println(nonlocalFlatMapDestination(probe, dest, probe, indexed))
            println(dest.backing.toList())
            println(dest.calls)
            println(probe.calls)
        }
    }
}

private fun case_list_null_transform_preserves_zero() {
    val values = listOf(1, 0, 2)
    val numbers = values.mapNotNull { it }
    println(numbers)

    val nullable = listOf("a", null, "b", null)
    println(nullable.filterNotNull())
}

private fun case_list_filter_not_even() {
    val values = listOf(1, 2, 3, 4)
    println(values.filterNot { it % 2 == 0 })
    class FilterObservedList(
        val values: MutableList<Int?>, val trace: MutableList<String>, val fail: String?
    ) : AbstractList<Int?>() {
        override val size: Int get() { trace.add("size"); return values.size }
        override fun get(index: Int): Int? { trace.add("get:$index"); return values[index] }
        override fun iterator(): Iterator<Int?> {
            trace.add("iterator")
            if (fail == "iterator") error("iterator failure")
            var index = 0
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): Int? {
                    trace.add("next:$index")
                    if (fail == "next" && index == 1) error("next failure")
                    return values[index++]
                }
            }
        }
    }
    for (operation in 0..7) {
        for (fail in listOf(null, "iterator", "next", "predicate")) {
            val trace = mutableListOf<String>()
            val input = mutableListOf<Int?>(1, null, 3)
            val source: List<Int?> = FilterObservedList(input, trace, fail)
            val dest = mutableListOf<Int?>(99)
            val nonnullDest = mutableListOf(99)
            fun predicate(value: Int?): Boolean {
                trace.add("predicate:$value")
                if (value == 1) input[2] = 4
                if (fail == "predicate" && value == null) error("predicate failure")
                return value != null && value % 2 == 0
            }
            try {
                when (operation) {
                    0 -> println(source.filter { predicate(it) })
                    1 -> println(source.filterNot { predicate(it) })
                    2 -> println(source.filterNotNull())
                    3 -> println(source.filterIndexed { index, value -> trace.add("index:$index"); predicate(value) })
                    4 -> println(source.filterTo(dest) { predicate(it) } === dest)
                    5 -> println(source.filterNotTo(dest) { predicate(it) } === dest)
                    6 -> println(source.filterNotNullTo(nonnullDest) === nonnullDest)
                    7 -> println(source.filterIndexedTo(dest) { index, value ->
                        trace.add("index:$index"); predicate(value)
                    } === dest)
                }
            } catch (e: IllegalStateException) { println(e.message) }
            println(dest)
            println(nonnullDest)
            println(trace)
        }
    }
    fun nonlocalFilterDestination(
        source: List<Int?>, dest: MutableList<Int?>, trace: MutableList<String>, operation: Int
    ): String {
        when (operation) {
            0 -> source.filterTo(dest) {
                trace.add("escape-filter:$it")
                if (it == null) return "filter"
                true
            }
            1 -> source.filterNotTo(dest) {
                trace.add("escape-not:$it")
                if (it == null) return "not"
                false
            }
            else -> source.filterIndexedTo(dest) { index, value ->
                trace.add("escape-index:$index:$value")
                if (value == null) return "index:$index"
                true
            }
        }
        return "miss"
    }
    for (operation in 0..2) {
        for (empty in listOf(false, true)) {
            val trace = mutableListOf<String>()
            val input = if (empty) mutableListOf<Int?>() else mutableListOf<Int?>(1, null, 3)
            val source: List<Int?> = FilterObservedList(input, trace, null)
            val dest = mutableListOf<Int?>(99)
            println(nonlocalFilterDestination(source, dest, trace, operation))
            println(dest)
            println(trace)
        }
    }
}

private fun case_list_indexed_foreach_map_filter() {
    val values = listOf("a", "bb")
    values.forEachIndexed { index, value ->
        println(index * 10 + value.length)
    }
    println(values.mapIndexed { index, value -> index + value.length })
    println(listOf(10, 20, 30, 40).filterIndexed { index, value -> index + value > 21 })

    var consumed = 0
    val bounded = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> = object : Iterator<Int> {
            override fun hasNext(): Boolean = consumed < 512
            override fun next(): Int { consumed++; return 0 }
        }
    }
    val empty = bounded.filterIndexedTo(mutableListOf<Int>()) { _, _ -> false }
    println(empty.size)
    println(consumed)
    consumed = 0
    println(bounded.filterIndexedTo(mutableListOf<Int>()) { index, _ -> index == 128 }.size)
}

private fun case_list_filter_is_instance() {
    val mixed: List<Any> = listOf(1, "hello", 2, "world", 3)
    val strings = mixed.filterIsInstance<String>()
    println(strings)
    val ints = mixed.filterIsInstance<Int>()
    println(ints)

    val collection: Collection<Any> = listOf(1, "hello", 2, "world", 3)
    println(collection.filterIsInstance<String>())

    val empty: List<Any> = listOf()
    println(empty.filterIsInstance<String>())

    val values: List<Any> = listOf(1, "two", 3)
    println(values.filterIsInstance<Int>())
}

private fun caseReifiedFilterDestinationUsesDeclaredTypeArguments() {
    val mixed: Iterable<Any?> = listOf("a", 7, null, "b")
    val destination = mutableListOf("start")
    println(mixed.filterIsInstanceTo(destination = destination) === destination)
    println(destination)
    val indexed = mixed.asSequence()
    val destination2 = mutableListOf<Int>()
    println(indexed.filterIsInstanceTo(destination = destination2) === destination2)
    println(destination2)
    val destination3 = mutableListOf<Any>()
    println(mixed.filterIsInstanceTo<String, MutableList<Any>>(destination = destination3) === destination3)
    println(destination3)
}

private fun caseCodegenCollectionPlusHandlesListAndMapVariants() {
    val values = listOf(1, 2)
    println(values + 3)
    println(values + listOf(4, 5))

    val map = mapOf("a" to 1)
    val added = map + ("b" to 2)
    val overwritten = added + ("a" to 9)
    println(added)
    println(overwritten)
}

private fun caseCodegenCollectionPlusElementAppendsElementToIterableAsList() {
    println(listOf(1, 2).plusElement(3))
    println(setOf("a", "b").plusElement("c"))
    val nestedList: Iterable<List<Int>> = listOf(listOf(1))
    println(nestedList.plusElement(listOf(2, 3)))
    val nestedArray: Iterable<Array<Int>> = listOf(arrayOf(1))
    println(nestedArray.plusElement(arrayOf(2, 3)).map { it.toList() })
    val nestedIterable: Iterable<Iterable<Int>> = listOf(listOf(1))
    println(nestedIterable.plusElement(listOf(2, 3)).map { it.toList() })
    val nestedSequence: Iterable<Sequence<Int>> = listOf(sequenceOf(1))
    println(nestedSequence.plusElement(sequenceOf(2, 3)).map { it.toList() })
    println(listOf<Int?>(null, 1, 1).plusElement(null))

    val trace = mutableListOf<String>()
    val oneShot = object : Iterable<Int> {
        var consumed = false
        override fun iterator(): Iterator<Int> {
            if (consumed) throw IllegalStateException("already consumed")
            consumed = true
            trace.add("iterator")
            return object : Iterator<Int> {
                var position = 0
                override fun hasNext(): Boolean = position < 2
                override fun next(): Int {
                    trace.add("next:$position")
                    return ++position
                }
            }
        }
    }
    println(oneShot.plusElement(3))
    println(trace)
    val throwing = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> {
            trace.add("throwing-iterator")
            return object : Iterator<Int> {
                var position = 0
                override fun hasNext(): Boolean = position < 3
                override fun next(): Int {
                    trace.add("throwing-next:$position")
                    if (position++ == 1) throw IllegalStateException("source")
                    return 1
                }
            }
        }
    }
    trace.clear()
    try {
        throwing.plusElement(7.also { trace.add("argument") })
        println("unexpected")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
    println(trace)
}

private class NativeMutableShuffleObserved(
    initial: List<Int?>,
    private val mode: Int
) : AbstractMutableList<Int?>() {
    val values = initial.toMutableList()
    var trace = ""
    override val size: Int get() {
        trace += "size;"
        return values.size
    }
    override fun get(index: Int): Int? {
        trace += "get$index;"
        return values[index]
    }
    override fun set(index: Int, element: Int?): Int? {
        trace += "set$index=$element;"
        val previous = values.set(index, element)
        if (mode == 1) return 99
        if (mode == 2) error("after-set")
        return previous
    }
    override fun add(index: Int, element: Int?) { values.add(index, element) }
    override fun removeAt(index: Int): Int? = values.removeAt(index)
}

private class NativeMutableShuffleObservedRandom(
    private val traceList: NativeMutableShuffleObserved,
    private val self: Boolean
) : kotlin.random.Random() {
    override fun nextBits(bitCount: Int): Int = error("unexpected bits")
    override fun nextInt(until: Int): Int {
        traceList.trace += "draw$until;"
        return if (self) until - 1 else 0
    }
}

private fun caseDeclaredMutableListShuffle() {
    val values = mutableListOf(1, 2, 3, 4, 5)
    values.shuffle(random = kotlin.random.Random(7))
    println(values)
    val another = mutableListOf(1, 2, 3, 4, 5)
    another.shuffle(kotlin.random.Random(7))
    println(another == values)
    val single = mutableListOf("same")
    single.shuffle()
    println(single)
    val empty = mutableListOf<Int>()
    empty.shuffle()
    println(empty)
    val nullable: MutableList<Int>? = null
    println(nullable?.shuffle(random = kotlin.random.Random(8)))
    for (mode in 0..2) {
        for (self in listOf(false, true)) {
            val observed = NativeMutableShuffleObserved(listOf(1, null, 3), mode)
            val list: MutableList<Int?> = observed
            try { list.shuffle(NativeMutableShuffleObservedRandom(observed, self)) }
            catch (e: IllegalStateException) { println(e.message) }
            println("${observed.values}:${observed.trace}")
        }
    }
    val seeded = mutableListOf(1, 2, 3, 4, 5)
    seeded.shuffle(kotlin.random.Random(42))
    println(seeded)
}

private fun caseCodegenCollectionRandomReadsCollectionReceivers() {
    println(setOf("solo").random())
    val values: Collection<Int> = setOf(7)
    println(values.random())
    val probe = SharedNullableEndsList(listOf("only"))
    val custom: Collection<String?> = probe
    println(custom.random())
    println(probe.trace.toString())

    val explicit = SharedNullableEndsList(listOf("first", "last"))
    val explicitValues: Collection<String?> = explicit
    val random = object : kotlin.random.Random() {
        override fun nextBits(bitCount: Int): Int = error("unexpected bits")
        override fun nextInt(until: Int): Int {
            explicit.trace.append("D$until;")
            return until - 1
        }
    }
    println(explicitValues.random(random))
    println(explicit.trace.toString())
    val nonList: Collection<String> = linkedSetOf("first", "last")
    println(nonList.random(random))
}

private fun caseCodegenCollectionRandomOrNullReadsCollectionReceivers() {
    println(setOf("solo").randomOrNull())
    println(emptySet<Int>().randomOrNull() == null)
    val values: Collection<Int> = setOf(7)
    println(values.randomOrNull())
    val singleton = SharedNullableEndsList(listOf<String?>(null))
    val custom: Collection<String?> = singleton
    println(custom.randomOrNull())
    println(singleton.trace.toString())

    for (elements in listOf(emptyList<String?>(), listOf("first", null))) {
        val probe = SharedNullableEndsList(elements)
        val explicitValues: Collection<String?> = probe
        val random = object : kotlin.random.Random() {
            override fun nextBits(bitCount: Int): Int = error("unexpected bits")
            override fun nextInt(until: Int): Int {
                probe.trace.append("D$until;")
                return until - 1
            }
        }
        println(explicitValues.randomOrNull(random))
        println(probe.trace.toString())
    }
}

private class FoldRightDispatchProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        return count
    }
    override fun isEmpty(): Boolean {
        calls += "E"
        return count == 0
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun listIterator(index: Int): ListIterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("backward iterator")
        val inner = (if (count == 0) emptyList<Int>() else listOf(1, 2)).listIterator(index)
        return object : ListIterator<Int> {
            override fun hasPrevious(): Boolean {
                calls += "H"
                return inner.hasPrevious()
            }
            override fun previousIndex(): Int {
                calls += "X"
                if (failure == 2) throw IllegalStateException("previous index")
                return inner.previousIndex()
            }
            override fun previous(): Int {
                calls += "P"
                if (failure == 3) throw IllegalStateException("previous")
                return inner.previous()
            }
            override fun hasNext(): Boolean = inner.hasNext()
            override fun next(): Int = inner.next()
            override fun nextIndex(): Int = inner.nextIndex()
        }
    }
}

private fun case_list_fold_right() {
    val list = listOf(1, 2, 3, 4)
    // foldRight: ((1, (2, (3, (4, ""))))) → "1234"
    val result = list.foldRight("") { item, acc -> "$item$acc" }
    println(result)  // 1234

    val sum = list.foldRight(0) { item, acc -> item + acc }
    println(sum)  // 10
    val widenedFoldRight: Number = list.foldRight<Int, Number>(initial = 0L, operation = { item, acc ->
        if (item == 1) item else acc
    })
    println(widenedFoldRight)

    // foldRightIndexed
    val indexed = list.foldRightIndexed("") { idx, item, acc -> "[$idx:$item]$acc" }
    println(indexed)  // [0:1][1:2][2:3][3:4]

    val widened: Number = list.foldRightIndexed<Int, Number>(initial = 0L, operation = { index, item, acc ->
        if (index == 0) item else acc
    })
    println(widened)

    for (mode in 0..1) {
        for (scenario in 0..4) {
            val probe = FoldRightDispatchProbe(if (scenario == 0) 0 else 2, if (scenario < 2) 0 else scenario - 1)
            val custom: List<Int> = probe
            try {
                val answer = if (mode == 0) {
                    custom.foldRight(0) { item, acc -> probe.calls += "C"; item + acc }
                } else {
                    custom.foldRightIndexed(0) { index, item, acc -> probe.calls += "C"; index + item + acc }
                }
                println(answer)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun case_list_get_or_null() {
    val list = listOf(1, 2, 3)
    println(list.getOrNull(1))
    println(list.getOrNull(5))
    println(list.getOrElse(5) { -1 })
    println(list.elementAtOrNull(0))
    println(list.elementAtOrNull(10))
}

private fun case_list_hof_transform_type_tag() {
    println(listOf(1, 3, 2).zipWithNext { a, b -> a < b })
    println(listOf(1, 2, 3).chunked(2) { it.size == 2 })
    println(listOf('x', 'y', 'z').windowed(2) { it[1] })
    println(listOf(1, 2, 3).windowed(2) { it.sum() > 3 })
    println(listOf(1, 2, 3).zip(listOf(3, 2, 1)) { a, b -> a < b })
    println(listOf('a', 'b').zip(listOf('c', 'd')) { a, b -> if (a < 'b') b else a })
    println(sequenceOf(1, 3, 2).zipWithNext { a, b -> a < b }.toList())
    println(sequenceOf(1, 2, 3).chunked(2) { it.size == 2 }.toList())
    println(sequenceOf('x', 'y', 'z').windowed(2) { it[1] }.toList())
    println(sequenceOf(1, 2, 3).zip(sequenceOf(3, 2, 1)) { a, b -> a < b }.toList())
    println(sequenceOf(1, 2, 3).map { it > 1 }.toList())
    println(sequenceOf(1, 2, 3).mapIndexed { i, v -> v > i }.toList())

    // KUU-1434: transform results must keep the Boolean/Char type tag across
    // the erased `R` boundary — nested List<Boolean> (ticket repro), a
    // capturing transform, and a transform stored in a val.
    val numbers = listOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
    println(numbers.chunked(3) { chunk -> chunk.map { it % 2 == 0 } })
    println(numbers.windowed(3) { chunk -> chunk.map { it % 2 == 0 } })
    val limit = 2
    println(listOf(1, 2, 3, 4).chunked(2) { it.first() <= limit })
    val pred: (List<Int>) -> Boolean = { it.size == 2 }
    println(listOf(1, 2, 3, 4).chunked(2, pred))
    println(listOf('a', 'b', 'c', 'd').windowed(2) { it[0] })
}

private fun caseCodegenListLastIndexOfUsesRuntimeHelper() {
    val ints: List<Int> = listOf(1, 2, 3, 2)
    println(ints.lastIndexOf(2))
    println(ints.lastIndexOf(4))

    val words: List<String> = listOf("alpha", "beta", "alpha")
    println(words.lastIndexOf("alpha"))
    println(words.lastIndexOf("gamma"))
}

private fun caseCodegenListLastOrNullUsesRuntimeHelper() {
    val ints = listOf(1, 2, 3)
    println(ints.lastOrNull() ?: -1)

    val emptyInts = emptyList<Int>()
    println(emptyInts.lastOrNull() ?: -1)

    val words = listOf("alpha", "beta")
    println(words.lastOrNull() ?: "missing")

    val emptyWords = emptyList<String>()
    println(emptyWords.lastOrNull() ?: "missing")
}

private fun caseCodegenMapValuesFirstAndLast() {
    val map = mutableMapOf("k" to 1)
    println(map.values.first())
    println(map.values.last())
}

private fun case_list_index_of() {
    val list = listOf(1, 2, 3, 2, 1)
    println(list.indexOf(2))
    println(list.indexOf(5))
    println(list.lastIndexOf(2))
    println(list.lastIndexOf(5))
    println(list.indexOfFirst { it > 2 })
    println(list.indexOfFirst { it > 5 })
    println(list.indexOfLast { it < 3 })
    println(list.indexOfLast { it > 5 })
}

private fun case_list_indexed() {
    val values = listOf(10, 20)
    values.forEachIndexed { index, value -> println(index * 100 + value) }
    println(values.mapIndexed { index, value -> index + value })
}

private fun caseCodegenCollectionGenericMembersUseBundledSource() {
    val collection: Collection<Int> = listOf(1, 2, 3)
    println(collection.any())
    println(collection.all { it > 0 })
    println(collection.last())
    println(collection.toList())
    println(collection.size)
    println(collection.isEmpty())
    println(collection.toTypedArray().size)
    println(collection.toCollection(mutableListOf(0)))

    val iterable: Iterable<String> = setOf("x", "y")
    println(iterable.any { it == "y" })
    println(iterable.last())
    println(iterable.toMutableList().size)

    val set: Collection<String> = setOf("p", "q", "r")
    println(set.size)
    println(set.joinToString(prefix = "<", postfix = ">"))
}

private class ObservedForwardSearchList<T>(
    private val values: MutableList<T>,
    private val trace: MutableList<String>,
    private val mode: Int = 0
) : AbstractList<T>() {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun get(index: Int): T {
        trace.add("get:$index")
        return values[index]
    }
    override fun iterator(): Iterator<T> {
        trace.add("iterator")
        if (mode == 1) error("iterator-stop")
        val inner = values.iterator()
        return object : Iterator<T> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return inner.hasNext()
            }
            override fun next(): T {
                trace.add("next")
                if (mode == 2) error("next-stop")
                return inner.next()
            }
        }
    }
}

private fun caseCodegenListIndexOfLastUsesRuntimeHelper() {
    println(listOf(1, 4, 5, 6).indexOfLast { it % 2 == 0 })
    println(listOf(1, 3, 5).indexOfLast { it % 2 == 0 })

    val trace = mutableListOf<String>()
    val values = mutableListOf(1, 2, 3, 4)
    val observed: List<Int> = ObservedForwardSearchList(values, trace)
    val predicate: (Int) -> Boolean = {
        trace.add("predicate:$it")
        it == 2
    }
    println(observed.first(predicate))
    println(trace)
    trace.clear()
    println(observed.firstOrNull(predicate))
    println(trace)
    trace.clear()
    println(observed.find(predicate))
    println(trace)
    trace.clear()
    println(observed.indexOfFirst(predicate))
    println(trace)
    trace.clear()
    println(observed.indexOfFirst {
        trace.add("predicate:$it")
        if (it == 1) values[2] = 9
        it == 9
    })
    println(trace)
    trace.clear()
    val nullable: List<Int?> = ObservedForwardSearchList(mutableListOf<Int?>(1, null, 2), trace)
    println(nullable.firstOrNull { trace.add("nullable:$it"); it == null })
    println(trace)
    trace.clear()
    val empty: List<Int> = ObservedForwardSearchList(mutableListOf<Int>(), trace)
    try { empty.first(predicate) }
    catch (e: NoSuchElementException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingIterator: List<Int> = ObservedForwardSearchList(values, trace, 1)
    try { failingIterator.find(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingNext: List<Int> = ObservedForwardSearchList(values, trace, 2)
    try { failingNext.indexOfFirst(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    try { observed.firstOrNull { value -> trace.add("predicate:$value"); error("predicate-stop") } }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
}

private class CollectionSearchBag(val items: List<String>) : Iterable<String> {
    override fun iterator(): Iterator<String> = items.iterator()
}
private class ObservedIterableListIndex(
    private val values: List<Int?>,
    private val trace: MutableList<String>,
    private val mode: Int = 0
) : AbstractList<Int?>() {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun get(index: Int): Int? {
        trace.add("get:$index")
        return values[index]
    }
    override fun iterator(): Iterator<Int?> {
        trace.add("iterator")
        return values.iterator()
    }
    override fun indexOf(element: Int?): Int {
        trace.add("indexOf:$element")
        if (mode == 1) error("index-stop")
        return values.indexOf(element)
    }
    override fun lastIndexOf(element: Int?): Int {
        trace.add("lastIndexOf:$element")
        if (mode == 2) error("last-index-stop")
        return values.lastIndexOf(element)
    }
}

private fun caseIndexSearchAndSetOperationsResolveThroughOverloads() {
    val limit = 4
    val set = setOf("x", "yy", "zzz")
    println(set.indexOfFirst { it.length == 2 })
    println(mutableSetOf(1, 2, 3).indexOfLast { it < limit })
    println((1..5).indexOfFirst { it > 2 })
    println(sequenceOf(1, 2, 3, 2).indexOfLast { it == 2 })
    println(CollectionSearchBag(listOf("p", "q", "p")).indexOfLast { it == "p" })
    val a = listOf(1, 2, 3, 4)
    val b = setOf(3, 4, 5)
    println(a intersect b)
    println(a union b)
    println(a subtract b)
    println(b.union(listOf(9)))
    println(CollectionSearchBag(listOf("p", "q")).subtract(listOf("q")))
    println((1..4).intersect(3..9))

    val trace = mutableListOf<String>()
    val listAsIterable: Iterable<Int?> = ObservedIterableListIndex(listOf(1, null, 2, 1), trace)
    println(listAsIterable.indexOf(1))
    println(listAsIterable.lastIndexOf(1))
    println(listAsIterable.indexOf(null))
    println(listAsIterable.lastIndexOf(99))
    println(trace)
    trace.clear()
    val failingIndex: Iterable<Int?> = ObservedIterableListIndex(listOf(1), trace, 1)
    try { println(failingIndex.indexOf(1)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingLast: Iterable<Int?> = ObservedIterableListIndex(listOf(1), trace, 2)
    try { println(failingLast.lastIndexOf(1)) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val plain: Iterable<Int?> = object : Iterable<Int?> {
        override fun iterator(): Iterator<Int?> {
            trace.add("plain.iterator")
            val inner = listOf<Int?>(1, null, 2, 1).iterator()
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean {
                    trace.add("hasNext")
                    return inner.hasNext()
                }
                override fun next(): Int? {
                    trace.add("next")
                    return inner.next()
                }
            }
        }
    }
    println(plain.indexOf(null))
    println(trace)
    trace.clear()
    println(plain.lastIndexOf(1))
    println(trace)
}

private fun case_list_indexed_helpers() {
    val values = listOf("a", "bb")
    values.forEachIndexed { index, value ->
        println(index)
        println(value)
    }
    println(values.mapIndexed { index, value -> index + value.length })
}











private fun caseMigratedListOfValuesPassJvmErasedMutableListChecks() {
    println(listOf(1) is MutableList<*>)
    println(listOf(1) as MutableList<*>)

    val erased: Any = listOf(1)
    println(erased is MutableList<*>)
    println(erased as MutableList<*>)
    println(mutableListOf(1) is List<*>)

    try {
        (erased as MutableList<Int>).add(2)
        println("mutable")
    } catch (_: UnsupportedOperationException) {
        println("read-only")
    }
}

// KUU-3668 / JetBrains compiler/testData/codegen/box/basics/kt7972.kt:
// an erased `MutableList<E>` `is` check lets a wrong-typed element into a
// `MutableList<Int>`. Kotlin/JVM then throws ClassCastException on the
// checkcast it emits where the typed `get` result is claimed, and throws
// UnsupportedOperationException when a frozen `listOf` result is mutated.
fun <E> List<E>.addAnything(element: E) {
    if (this is MutableList<E>) {
        this.add(element)
    }
}

fun box(): String {
    val list = arrayListOf(1, 2)
    list.addAnything("string")
    try {
        val x = list[2]
        return "FAIL: $x"
    } catch (e: ClassCastException) {
        return "OK"
    }
}

private fun caseMigratedIndexedGetOnPollutedListThrowsClassCastException() {
    println(box())

    val list = arrayListOf(1, 2)
    list.addAnything("string")
    try {
        val x = list.get(2)
        println("FAIL: $x")
    } catch (e: ClassCastException) {
        println("OK")
    }
    println(list[0])
    println(list.size)

    try {
        list[2] += 1
        println("FAIL: no throw")
    } catch (e: ClassCastException) {
        println("CCE")
    }

    val frozen = listOf(1, 2)
    try {
        frozen.addAnything("string")
        println("FAIL: no throw")
    } catch (e: UnsupportedOperationException) {
        println("UOE")
    }
    println(frozen is MutableList<*>)
    println(frozen[0])
}

class ReadOnlyListWrapper : List<String> by ArrayList<String>()
class MutableListWrapper : MutableList<String> by ArrayList<String>()

inline fun <reified T> isInstance(value: Any): Boolean = value is T
inline fun <reified T> cast(value: Any): T = value as T
inline fun <reified T> safeCast(value: Any): T? = value as? T

private fun caseMigratedMutableCollectionChecksAndCastsMatchKotlin() {
    val readOnly: Any = ReadOnlyListWrapper()
    val mutable: Any = MutableListWrapper()

    println(readOnly is MutableList<*>)
    println(mutable is MutableList<*>)
    println(isInstance<MutableList<*>>(readOnly))
    println(isInstance<MutableList<*>>(mutable))

    try {
        readOnly as MutableList<*>
        println("cast missed")
    } catch (e: ClassCastException) {
        println("cast caught")
    }
    try {
        cast<MutableList<*>>(readOnly)
        println("reified cast missed")
    } catch (e: ClassCastException) {
        println("reified cast caught")
    }
    println((mutable as MutableList<*>).size)
    println(cast<MutableList<*>>(mutable).size)

    println((readOnly as? MutableList<*>) == null)
    println((mutable as? MutableList<*>)?.size)
    println(safeCast<MutableList<*>>(readOnly) == null)
    println(safeCast<MutableList<*>>(mutable)?.size)

    val map = HashMap<String, String>()
    map["key"] = "value"
    val entry: Any = map.entries.first()
    println(entry is MutableMap.MutableEntry<*, *>)
    println(isInstance<MutableMap.MutableEntry<*, *>>(entry))
    println((entry as MutableMap.MutableEntry<String, String>).key)
    println(cast<MutableMap.MutableEntry<String, String>>(entry).key)
    println((entry as? MutableMap.MutableEntry<*, *>)?.value)
    println(safeCast<MutableMap.MutableEntry<*, *>>(entry)?.value)
}

private fun caseReadOnlyMapRejectsMutableMapCastAndFrozenMutation() {
    val m = mapOf("a" to 1)
    try {
        val mm = m as MutableMap<String, Int>
        mm.remove("a")
        println("mapOf-mutated size=" + m.size)
    } catch (e: ClassCastException) {
        println("mapOf-cce")
    } catch (e: UnsupportedOperationException) {
        println("mapOf-uoe")
    }
    println("mapOf-size=" + m.size)

    val bm = buildMap { put("x", 1) }
    try {
        (bm as MutableMap<String, Int>).clear()
        println("buildMap-mutated size=" + bm.size)
    } catch (e: ClassCastException) {
        println("buildMap-cce")
    } catch (e: UnsupportedOperationException) {
        println("buildMap-uoe")
    }
    println("buildMap-size=" + bm.size)

    val mutable = mutableMapOf("a" to 1)
    mutable["b"] = 2
    mutable.remove("a")
    println("mutable-size=" + mutable.size)
}

private class ForwardFoldDispatchProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        if (failure == 2) throw IllegalStateException("fold size")
        return count
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun iterator(): Iterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("fold iterator")
        val inner = (if (count == 0) emptyList<Int>() else listOf(1, 2)).iterator()
        return object : Iterator<Int> {
            override fun hasNext(): Boolean {
                calls += "H"
                return inner.hasNext()
            }
            override fun next(): Int {
                calls += "N"
                return inner.next()
            }
        }
    }
}

private fun case_list_indexed_ops() {
    val nums = listOf(10, 20, 30, 40, 50)

    // filterIndexed
    val evens = nums.filterIndexed { index, _ -> index % 2 == 0 }
    println(evens) // [10, 30, 50]

    // foldIndexed
    val weighted = nums.foldIndexed(0) { index, acc, value -> acc + value * index }
    println(weighted) // 0*10 + 1*20 + 2*30 + 3*40 + 4*50 = 0+20+60+120+200 = 400
    val setWeighted = setOf(10, 20, 30).foldIndexed(0) { index, acc, value -> acc + value * index }
    println(setWeighted) // 0*10 + 1*20 + 2*30 = 80

    val widened: Number = nums.foldIndexed<Int, Number>(initial = 0L, operation = { index, acc, value ->
        if (index == 0) value else acc
    })
    println(widened)

    // reduceIndexed
    val reduced = nums.reduceIndexed { index, acc, value -> acc + value * index }
    println(reduced) // 10 + 20*1 + 30*2 + 40*3 + 50*4 = 10+20+60+120+200 = 410

    // reduceIndexedOrNull on non-empty list
    val result = nums.reduceIndexedOrNull { index, acc, value -> acc + index }
    println(result) // 10 + 1 + 2 + 3 + 4 = 20

    // runningFoldIndexed
    val runFold = listOf(1, 2, 3).runningFoldIndexed(0) { index, acc, value -> acc + value * index }
    println(runFold) // [0, 0, 2, 8]

    // runningReduceIndexed
    val runReduce = listOf(1, 2, 3).runningReduceIndexed { index, acc, value -> acc + value * index }
    println(runReduce) // [1, 3, 9]

    // scanIndexed (alias of runningFoldIndexed)
    val scanned = listOf(1, 2, 3).scanIndexed(0) { index, acc, value -> acc + value * index }
    println(scanned) // [0, 0, 2, 8]

    for (mode in 0..1) {
        for (scenario in 0..3) {
            val probe = ForwardFoldDispatchProbe(if (scenario == 0 || scenario == 2) 0 else 2, if (scenario < 2) 0 else scenario - 1)
            val custom: List<Int> = probe
            try {
                val answer = if (mode == 0) {
                    custom.fold(0) { acc, value -> probe.calls += "C"; acc + value }
                } else {
                    custom.foldIndexed(0) { index, acc, value -> probe.calls += "C"; index + acc + value }
                }
                println(answer)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun caseCodegenCollectionRunningFoldIndexedUsesListRuntime() {
    val values = listOf(1, 2, 3)
    println(values.runningFoldIndexed(10) { index, acc, value -> acc + index + value })
    println(listOf<Int>().runningFoldIndexed(7) { index, acc, value -> acc + index + value })
}

private fun printRunningReductions(values: List<Int>) {
    println(values.runningReduce { acc, value -> acc + value })
}

private fun caseCodegenCollectionRunningReduceUsesListRuntimeForParameterReceiver() {
    printRunningReductions(listOf(1, 2, 3))
    println(listOf<Int>().runningReduce { acc, value -> acc + value })
}

private fun printIndexedRunningReductions(values: List<Int>) {
    println(values.runningReduceIndexed { index, acc, value -> acc + index + value })
}

private fun caseCodegenCollectionRunningReduceIndexedUsesListRuntimeForParameterReceiver() {
    printIndexedRunningReductions(listOf(1, 2, 3))
    println(listOf<Int>().runningReduceIndexed { index, acc, value -> acc + index + value })
}

class RunningReduceCountingIterator(private val limit: Int) : Iterator<Int> {
    private var current = 0

    override fun hasNext(): Boolean = current < limit

    override fun next(): Int {
        if (current >= limit) throw IllegalStateException("over-consumed")
        val value = current
        current += 1
        return value
    }
}

class RunningReduceCountingIterable(private val limit: Int) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = RunningReduceCountingIterator(limit)
}

fun runningReduceFailOnTwo(value: Int): Int {
    if (value == 2) throw IllegalStateException("stop")
    return value
}

private class RunningReduceDispatchProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        if (failure == 2) throw IllegalStateException("reduce size")
        return count
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun iterator(): Iterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("reduce iterator")
        val inner = (if (count == 0) emptyList<Int>() else listOf(1, 2)).iterator()
        return object : Iterator<Int> {
            override fun hasNext(): Boolean {
                calls += "H"
                return inner.hasNext()
            }
            override fun next(): Int {
                calls += "N"
                return inner.next()
            }
        }
    }
}

private fun caseIterableRunningReduceGenericOverloads() {
    val widened: Iterable<Int> = listOf(1, 2, 3)
    println(widened.runningReduce { acc, value -> acc + value })
    println(widened.runningReduceIndexed { index, acc, value -> acc + index + value })
    println(emptyList<Int>().runningReduce { acc, value -> acc + value })
    val singleton: Iterable<Int> = listOf(42)
    println(singleton.runningReduce { acc, value -> acc + value })

    val nullable: Iterable<String?> = listOf("a", null, "b")
    println(nullable.runningReduce { acc, value -> (acc ?: "") + (value ?: "") })

    val widenedAccumulator: Iterable<String> = listOf("a", "b")
    println(widenedAccumulator.runningReduce { acc: Any?, value -> acc.toString() + value })

    var calls = 0
    println(widened.runningReduce { acc, value ->
        calls += 1
        acc + value
    })
    println("calls=$calls")

    try {
        val oneShot: Iterable<Int> = RunningReduceCountingIterable(5)
        val stopped: List<Int> = oneShot.runningReduceIndexed { index, acc, value ->
            println("operation:$index:$value")
            acc + runningReduceFailOnTwo(value)
        }
        println(stopped)
    } catch (e: IllegalStateException) {
        println(e.message)
    }

    println(listOf(1, 2, 3).runningReduce { acc, value -> acc + value })
    println(listOf(1, 2, 3).asSequence().runningReduce { acc, value -> acc + value }.toList())

    for (mode in 0..3) {
        for (scenario in 0..3) {
            val probe = RunningReduceDispatchProbe(if (scenario == 0) 0 else 2, if (scenario < 2) 0 else scenario - 1)
            val list: List<Int> = probe
            val iterable: Iterable<Int> = probe
            try {
                val reduced = when (mode) {
                    0 -> list.runningReduce { acc, value -> probe.calls += "C"; acc + value }
                    1 -> list.runningReduceIndexed { index, acc, value -> probe.calls += "C"; index + acc + value }
                    2 -> iterable.runningReduce { acc, value -> probe.calls += "C"; acc + value }
                    else -> iterable.runningReduceIndexed { index, acc, value -> probe.calls += "C"; index + acc + value }
                }
                println(reduced)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun caseIterableRunningReductionsUseDeclaredOverloads() {
    val values: Iterable<Int> = listOf(1, 2, 3)
    val nullableValues: Iterable<Int?> = listOf(null, 2, 3)
    println(values.runningReduce(operation = { acc: Number, item: Int -> acc.toDouble() + item }))
    println(values.runningReduce<Number, Int>(operation = { acc, item -> acc.toDouble() + item }))
    println(nullableValues.runningReduceIndexed<Int?, Int?>(operation = { i, acc, item ->
        i + (acc ?: 0) + (item ?: 0)
    }))
}

private fun printScans(values: List<Int>) {
    println(values.scan(10) { acc, value -> acc + value })
}

private fun caseCodegenCollectionScanUsesListRuntimeForParameterReceiver() {
    printScans(listOf(1, 2, 3))
    println(listOf<Int>().scan(7) { acc, value -> acc + value })
}

private fun caseCodegenCollectionScanIndexedUsesListRuntime() {
    val empty = listOf<Int>().scanIndexed(100) { index, acc, value -> acc + index + value }
    println(empty)

    val single = listOf(5).scanIndexed(100) { index, acc, value -> acc + index + value }
    println(single)

}

private fun printShuffled(values: List<Int>) {
    println(values.shuffled().sorted())
    println(values.shuffled(kotlin.random.Random(42)).sorted())
}

private fun caseCodegenCollectionShuffledPreservesElementsForListReceivers() {
    printShuffled(listOf(3, 1, 2))
    println(listOf(6, 4, 5).shuffled().sorted())
    println(listOf<Int>().shuffled())
    val original = listOf<Int?>(4, null, 1, 4, 2)
    val copied = original.toMutableList()
    copied.shuffle(kotlin.random.Random(11))
    println(original.shuffled(kotlin.random.Random(11)) == copied)
    println(original)
    println(listOf("single").shuffled(kotlin.random.Random(11)))
}

private fun printSingleOrNull(values: List<Int>) {
    println(values.singleOrNull() ?: -1)
}

private fun caseCodegenListSingleOrNullUsesRuntimeHelper() {
    printSingleOrNull(listOf(42))
    printSingleOrNull(emptyList<Int>())
    printSingleOrNull(listOf(1, 2))

    println(listOf("only").singleOrNull() ?: "missing")
    println(emptyList<String>().singleOrNull() ?: "missing")
    println(listOf("a", "b").singleOrNull() ?: "missing")
}

private fun printSingle(values: List<Int>) {
    println(values.single())
}

private fun caseCodegenListSingleUsesRuntimeHelper() {
    printSingle(listOf(42))
    println(listOf("only").single())
}

private fun caseListDirectGetAndContainment() {
    val list = listOf(1, 2, 3)
    println(list.size)
    println(list.get(0))
    println(list.get(1))
    println(list.get(2))
    println(list.contains(2))
    println(list.contains(5))
    println(list.isEmpty())
}

private fun caseListDirectComponentAccessors() {
    val values = listOf("a", "b", "c", "d", "e")
    println(values.component1())
    println(values.component2())
    println(values.component3())
    println(values.component4())
    println(values.component5())
}

private fun case_list_ksp429_surface() {
    val values = listOf(1, 2, 3)
    println(listOf("a" to 1, "b" to 2, "a" to 3).toMap())
    println(values.toSet())
    for (count in listOf(0, 1)) {
        for (initial in listOf<Long?>(null, Long.MIN_VALUE)) {
            for (failure in listOf("", "size", "get", "iterator")) {
                val trace = mutableListOf<String>()
                val backing = mutableListOf<Long?>()
                if (count == 1) backing.add(initial)
                val source: List<Long?> = object : List<Long?> by backing {
                    override val size: Int get() { trace.add("size"); if (failure == "size") error(failure); return backing.size }
                    override fun get(index: Int): Long? { trace.add("get:$index"); if (failure == "get") error(failure); return backing[index] }
                    override fun iterator(): Iterator<Long?> { trace.add("iterator"); if (failure == "iterator") error(failure); return backing.iterator() }
                }
                try {
                    val copied = source.toSet()
                    backing.clear()
                    backing.add(7L)
                    println("${copied.size}:${copied.firstOrNull()}")
                } catch (e: IllegalStateException) { println(e.message) }
                println(trace)
            }
        }
    }
    val listSetMarker = Any()
    println(listOf(listSetMarker).toSet().first() === listSetMarker)
    println(listOf<Long?>(null, Long.MIN_VALUE, null, 7L).toSet())
    println(values.toHashSet())
    println(values.toMutableList())
    println(values.toMutableSet())

    val nullable: List<Int>? = null
    println(nullable.orEmpty())

    val (one, two, three, four, five) = listOf(10, 20, 30, 40, 50)
    println("$one,$two,$three,$four,$five")
    println(values.indices)
    println(values.lastIndex)
    println(values.isEmpty())
    println(values.isNotEmpty())
    println(emptyList<Int>().isEmpty())
    println(emptyList<Int>().isNotEmpty())

    val buffer = StringBuilder()
    println(values.joinTo(buffer, separator = "|", prefix = "<", postfix = ">"))
    println(values.joinToString(separator = ":", prefix = "[", postfix = "]"))
    println(values.joinToString("/") { (it * 2).toString() })
    fun observeJoin(limit: Int, transformed: Boolean, failOn: String?) {
        val events = mutableListOf<String>()
        val source = object : Iterable<Int?> {
            override fun iterator(): Iterator<Int?> {
                events.add("iterator")
                if (failOn == "iterator" || failOn == "<") throw IllegalStateException("iterator")
                val values = listOf<Int?>(1, null, 3)
                var index = 0
                return object : Iterator<Int?> {
                    override fun hasNext(): Boolean {
                        events.add("has:$index")
                        return index < values.size
                    }
                    override fun next(): Int? {
                        events.add("next:$index")
                        return values[index++]
                    }
                }
            }
        }
        val destination = object : Appendable {
            override fun append(value: CharSequence?): Appendable {
                val rendered = value?.toString() ?: "null"
                events.add("append:$rendered")
                if (rendered == failOn) throw IllegalStateException("append:$rendered")
                return this
            }
            override fun append(value: Char): Appendable = append(value.toString())
            override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable =
                append((value?.toString() ?: "null").substring(startIndex, endIndex))
        }
        try {
            val joined = if (transformed) {
                source.joinTo(destination, "|", "<", ">", limit, "..") {
                    events.add("transform:$it")
                    if (failOn == "transform-null" && it == null) throw IllegalStateException("transform-null")
                    "t:$it"
                }
            } else {
                source.joinTo(destination, "|", "<", ">", limit, "..")
            }
            println(joined === destination)
        } catch (error: IllegalStateException) {
            println(error.message)
        }
        println(events)
    }
    observeJoin(-1, false, null)
    observeJoin(0, false, null)
    observeJoin(1, false, null)
    observeJoin(1, true, null)
    observeJoin(1, false, "|")
    observeJoin(0, true, "..")
    observeJoin(2, true, "transform-null")
    observeJoin(-1, false, "iterator")
    observeJoin(-1, true, "<")
    val prefix = NativeJoinMarkedText("<")
    val observed = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> {
            println("iterator after " + prefix.reads + " prefix reads")
            return values.iterator()
        }
    }
    println(observed.joinToString("|", prefix, ">"))
    println(observed.joinToString("|", prefix, ">") { "t:$it" })
    println(prefix.reads)
}

private fun caseDeclaredMapCollectionDestinations() {
    val source: Map<out Number, String?> = linkedMapOf(2 to "ok", 7 to null, 11 to "keep")
    val observed = mutableListOf<Number>()
    val list = mutableListOf<Any?>("existing")
    val set = linkedSetOf<Any>("existing")
    val all = source.mapTo(transform = { observed.add(it.key); it.value?.length }, destination = list)
    val nonNull = source.mapNotNullTo(transform = { it.value?.length }, destination = set)
    println(all === list)
    println(nonNull === set)
    println(observed)
    println(all)
    println(nonNull)
    println(source.mapTo(mutableListOf()) { it.value?.length })
    println(source.mapNotNullTo(mutableListOf()) { it.value?.length })
    println(listOf(2,7,11).mapTo(mutableListOf()) { it + 1 })
    println(sequenceOf(2,7,11).mapNotNullTo(mutableListOf()) { if (it > 5) it else null })
}

private fun caseListSortExtremaPreserveComparatorSelectorAndEqualRankOrder() {
    val words = listOf("bbb", "a", "cc")
    println(words.sortedBy { it.length })
    println(words.sortedByDescending { it.length })
    println(words.sortedWith(compareBy { it.length }))
    println(words.maxBy { it.length })
    println(words.minBy { it.length })
    println(words.maxOf { it.length })
    println(words.minOf { it.length })
    println(words.maxWith(compareBy { it.length }))
    println(words.minWith(compareBy { it.length }))
    println(words.maxOfWith(naturalOrder()) { it.length })
    println(words.minOfWith(naturalOrder()) { it.length })

    val ties = listOf("b2", "a1", "a2", "b1")
    println(ties.sortedBy { it[0] })
    println(ties.sortedWith(compareBy { it[0] }))
    println(ties.sortedByDescending { it[0] })
    println(ties.maxBy { it[0] })
    println(ties.minBy { it[0] })
    println(ties.maxWith(compareBy { it[0] }))
    println(ties.minWith(compareBy { it[0] }))
}

private fun <T, R : Comparable<R>> List<T>.swA(keyFn: (T) -> R): List<T> =
    this.sortedBy { keyFn(it) }

private fun <T, R : Comparable<R>> List<T>.swC(keyFn: (T) -> R): List<R> =
    this.map { keyFn(it) }.sortedBy { it }

private fun <T> List<T>.swConcrete(keyFn: (T) -> Int): List<Int> =
    this.map { keyFn(it) }.sortedBy { it }

private fun caseGenericListSortingBoxesCallableReferenceKeys() {
    val words = listOf("bbb", "a", "cc")
    println(words.swA(String::length))
    println(words.swC(String::length))
    println(words.swC { it.length })
    println(words.swConcrete(String::length))
}

private fun case_migrated_list_sortedwith_standard_comparators() {
    val list = listOf(3, 1, 4, 1, 5, 9)
    println(list.sortedWith(naturalOrder()))
    println(list.sortedWith(reverseOrder()))
    val comparator = compareBy<Int> { it }
    println(list.sortedWith(comparator.reversed()))
}

private fun case_migrated_list_int_maxornull() {
    val values = listOf(3, 1, 4, 2)
    println(values.maxOrNull())
    println(emptyList<Int>().maxOrNull() == null)
}

private fun case_migrated_list_int_selector_maxofwithornull() {
    val values = listOf(-3, 1, 2)
    println(values.maxOfWithOrNull(naturalOrder<Int>()) { it * it })
    val missing = emptyList<Int>().maxOfWithOrNull(naturalOrder<Int>()) { it * it }
    println(missing == null)
}

private fun case_migrated_list_int_selector_minof() {
    println(listOf(5, 2, 3).minOf { it * 10 })
    try {
        emptyList<Int>().minOf { it * 10 }
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun case_migrated_list_int_selector_maxofwith() {
    val values = listOf(-3, 1, 2)
    println(values.maxOfWith(naturalOrder<Int>()) { it * it })
    try {
        emptyList<Int>().maxOfWith(naturalOrder<Int>()) { it * it }
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun caseMinMaxOfWithNaturalOrderBoxesPrimitiveCandidates() {
    println(minOf(3, 2, 1, comparator = naturalOrder<Int>()))
    println(maxOf(3, 2, 1, comparator = naturalOrder<Int>()))
    println(kotlin.comparisons.minOf(3, 2, 1, comparator = naturalOrder<Int>()))
    println(kotlin.comparisons.maxOf(3, 2, 1, comparator = naturalOrder<Int>()))
}

private fun caseListSortedByDescendingOrdersNullKeysLast() {
    val words = listOf("bb", "a", "ccc")
    println(words.sortedByDescending { if (it.length == 1) null else it.length })
}

private fun caseListMaxByNegatedIntAndEmpty() {
    val values = listOf(3, 1, 4, 2)
    println(values.maxBy { -it })
    try {
        emptyList<Int>().maxBy { -it }
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private class ObservedComparatorList<T>(
    private val backing: List<T>,
    private val trace: MutableList<String>
) : AbstractList<T>() {
    override val size: Int get() {
        trace.add("size")
        return backing.size
    }
    override fun get(index: Int): T {
        trace.add("get:$index")
        return backing[index]
    }
    override fun iterator(): Iterator<T> {
        trace.add("iterator")
        val underlying = backing.iterator()
        return object : Iterator<T> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return underlying.hasNext()
            }
            override fun next(): T {
                trace.add("next")
                return underlying.next()
            }
        }
    }
}

private class ExtremaIdentityEntry(val rank: Int, val label: String)

private fun caseListMaxWithIntNaturalOrderAndEmpty() {
    val values = listOf(3, 1, 4, 2)
    println(values.maxWith(naturalOrder<Int>()))
    try {
        emptyList<Int>().maxWith(naturalOrder<Int>())
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }

    val trace = mutableListOf<String>()
    val first = ExtremaIdentityEntry(2, "first")
    val maximum = ExtremaIdentityEntry(3, "max")
    val minimum = ExtremaIdentityEntry(1, "min")
    val tied = ExtremaIdentityEntry(3, "tie")
    val observed: List<ExtremaIdentityEntry> =
        ObservedComparatorList(listOf(first, maximum, minimum, tied), trace)
    val cmp = Comparator<ExtremaIdentityEntry> { left, right ->
        trace.add("compare:${left.label}:${right.label}")
        left.rank.compareTo(right.rank)
    }
    println(observed.maxWith(cmp) === maximum)
    println(trace)
    trace.clear()
    println(observed.minWith(cmp) === minimum)
    println(trace)
    trace.clear()
    println(observed.maxWithOrNull(cmp) === maximum)
    println(trace)
    trace.clear()
    println(observed.minWithOrNull(cmp) === minimum)
    println(trace)
    trace.clear()
    val singleton: List<ExtremaIdentityEntry> = ObservedComparatorList(listOf(first), trace)
    println(singleton.maxWith(cmp) === first)
    println(trace)
    trace.clear()
    val emptyObserved: List<ExtremaIdentityEntry> = ObservedComparatorList(emptyList(), trace)
    println(emptyObserved.minWithOrNull(cmp))
    println(trace)
    trace.clear()
    try { emptyObserved.maxWith(cmp) }
    catch (e: NoSuchElementException) { println(e.message) }
    println(trace)
    trace.clear()
    val failing = Comparator<ExtremaIdentityEntry> { left, right ->
        trace.add("compare:${left.label}:${right.label}")
        error("compare-stop")
    }
    try { observed.minWith(failing) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
}

private fun caseListMinByModuloAndEmpty() {
    val values = listOf(5, 2, 3)
    println(values.minBy { it % 3 })
    try {
        emptyList<Int>().minBy { it }
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun caseListMinIntAndEmpty() {
    val values = listOf(3, 1, 4, 2)
    println(values.min())
    try {
        emptyList<Int>().min()
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun caseIterableReversedSmallCollectionDispatch() {
    for (listReceiver in listOf(false, true)) {
        for (firstSize in listOf(-2, -1, 0, 1)) {
            for (secondSize in listOf(-2, 0, 1)) {
                for (emptyBacking in listOf(false, true)) {
                    val trace = mutableListOf<String>()
                    val backing = if (emptyBacking) emptyList<String?>() else listOf(null, "later")
                    var reads = 0
                    fun sizeProbe(): Int {
                        trace.add("size")
                        val reported = if (reads++ == 0) firstSize else secondSize
                        if (reported == -2) error("size failed")
                        return reported
                    }
                    fun observedIterator(): Iterator<String?> {
                        trace.add("iterator")
                        val cursor = backing.iterator()
                        return object : Iterator<String?> {
                            override fun hasNext(): Boolean {
                                trace.add("hasNext")
                                return cursor.hasNext()
                            }
                            override fun next(): String? {
                                trace.add("next")
                                return cursor.next()
                            }
                        }
                    }
                    val source: Iterable<String?> = if (listReceiver) {
                        object : List<String?> by backing {
                            override val size: Int get() = sizeProbe()
                            override fun get(index: Int): String? {
                                trace.add("get:$index")
                                return backing[index]
                            }
                            override fun iterator(): Iterator<String?> = observedIterator()
                        }
                    } else {
                        object : Collection<String?> by backing {
                            override val size: Int get() = sizeProbe()
                            override fun iterator(): Iterator<String?> = observedIterator()
                        }
                    }
                    try {
                        val result = source.reversed()
                        println(result)
                        if (result.isEmpty()) println(result === emptyList<String?>())
                        if (result.size == 1) {
                            try {
                                (result as MutableList<String?>).removeAt(0)
                                println("removed")
                            } catch (_: UnsupportedOperationException) {
                                println("read-only")
                            } catch (_: ClassCastException) {
                                println("not mutable")
                            }
                        }
                    } catch (failure: IllegalStateException) {
                        println(failure.message)
                    } catch (_: IndexOutOfBoundsException) {
                        println("index bounds")
                    } catch (_: NoSuchElementException) {
                        println("iterator exhausted")
                    }
                    println(trace)
                }
            }
        }
    }
    var used = false
    val source: Iterable<String?> = Iterable {
        if (used) error("second iterator")
        used = true
        listOf("a", null, "b").iterator()
    }
    println(source.reversed())
}

private fun caseListTransformsPrefixSuffixAndExceptions() {
    val list = listOf(3, 1, 2, 1)
    println(list.take(3))
    println(list.drop(2))
    println(list.reversed())
    val iterable: Iterable<Int?> = object : Iterable<Int?> {
        override fun iterator(): Iterator<Int?> = listOf(1, null, 1, 3).iterator()
    }
    println(iterable.reversed())
    println(iterable.toList())
    println(emptyList<Int>().reversed())
    println(listOf("only").reversed())
    println(list.sorted())
    println(list.distinct())
    println(list.takeWhile { it > 2 })
    println(list.dropLastWhile { it == 1 })
    renderListTransformPrefix(list)
    renderListTransformSuffix(list)
    try {
        println(list.take(-1))
        println("missing-take")
    } catch (e: IllegalArgumentException) {
        println("negative-take")
    }
    try {
        println(list.drop(-1))
        println("missing-drop")
    } catch (e: IllegalArgumentException) {
        println("negative-drop")
    }
    renderListTakeBounds(list)
}

private fun renderListTakeBounds(values: List<Int>) {
    try {
        println(values.take(-1))
        println("missing-param-take")
    } catch (e: IllegalArgumentException) {
        println("negative-param-take")
    }
}

private fun renderListTransformPrefix(values: List<Int>) {
    println(values.takeWhile { it > 2 })
    try {
        println(values.takeWhile {
            if (it == 3) {
                throw IllegalArgumentException("prefix")
            }
            true
        })
        println("missing-prefix")
    } catch (e: IllegalArgumentException) {
        println("negative-prefix")
    }
}

private fun renderListTransformSuffix(values: List<Int>) {
    println(values.dropLastWhile { it == 1 })
    try {
        println(values.dropLastWhile {
            if (it == 1) {
                throw IllegalArgumentException("suffix")
            }
            true
        })
        println("missing-suffix")
    } catch (e: IllegalArgumentException) {
        println("thrown-suffix")
    }
}

private fun caseListSortExtremaHandleEmptyInput() {
    val empty = emptyList<String>()
    println(empty.sorted())
    println(empty.maxOrNull())
    println(empty.minOrNull())
    println(empty.maxByOrNull { it.length })
    println(empty.minByOrNull { it.length })
    println(empty.maxOfOrNull { it.length })
    println(empty.minOfOrNull { it.length })
    println(empty.maxWithOrNull(naturalOrder()))
    println(empty.minWithOrNull(naturalOrder()))
    println(empty.maxOfWithOrNull(naturalOrder()) { it.length })
    println(empty.minOfWithOrNull(naturalOrder()) { it.length })
    try { empty.max(); println("max-no-throw") } catch (e: NoSuchElementException) { println("max-throws") }
    try { empty.min(); println("min-no-throw") } catch (e: NoSuchElementException) { println("min-throws") }
    try { empty.maxOf { it.length }; println("maxOf-no-throw") } catch (e: NoSuchElementException) { println("maxOf-throws") }
    try { empty.maxWith(naturalOrder()); println("maxWith-no-throw") } catch (e: NoSuchElementException) { println("maxWith-throws") }
}

private fun case_list_max_min_with() {
    val words = listOf("a", "bbb", "cc")

    // maxOf / minOf (non-OrNull, throws on empty)
    println(words.maxOf { it.length })
    println(words.minOf { it.length })

    // maxWith / minWith (comparator-based, throws on empty)
    println(words.maxWith(compareBy { it.length }))
    println(words.minWith(compareBy { it.length }))

    // maxWithOrNull / minWithOrNull (comparator-based, returns null on empty)
    println(words.maxWithOrNull(compareBy { it.length }))
    println(words.minWithOrNull(compareBy { it.length }))

    // maxOfWith / minOfWith (comparator + selector, throws on empty)
    println(words.maxOfWith(naturalOrder()) { it.length })
    println(words.minOfWith(naturalOrder()) { it.length })

    // maxOfWithOrNull / minOfWithOrNull (comparator + selector, returns null on empty)
    println(words.maxOfWithOrNull(naturalOrder()) { it.length })
    println(words.minOfWithOrNull(naturalOrder()) { it.length })

    // Empty list cases
    val empty = emptyList<String>()

    // OrNull variants return null on empty
    println(empty.maxWithOrNull(compareBy { it.length }))
    println(empty.minWithOrNull(compareBy { it.length }))
    println(empty.maxOfWithOrNull(naturalOrder()) { it.length })
    println(empty.minOfWithOrNull(naturalOrder()) { it.length })
}

private fun case_list_maxby_minby() {
    val words = listOf("a", "bbb", "cc")
    println(words.maxByOrNull { value: String -> value })
    println(words.minByOrNull { value: String -> value })
    println(words.maxOfOrNull { value: String -> value.length })
    println(words.minOfOrNull { value: String -> value.length })

    val emptyWords = emptyList<String>()
    println(emptyWords.maxByOrNull { value: String -> value })
    println(emptyWords.minByOrNull { value: String -> value })
    println(emptyWords.maxOfOrNull { value: String -> value.length })
    println(emptyWords.minOfOrNull { value: String -> value.length })
}

private fun case_list_minof_float_double_nan() {
    val d = listOf(1.0, Double.NaN, 2.0)
    val dNaNLast = listOf(1.0, 2.0, Double.NaN)
    val f = listOf(1.0f, Float.NaN, 2.0f)
    println(d.maxOf { it })
    println(d.minOf { it })
    println(dNaNLast.maxOf { it })
    println(dNaNLast.minOf { it })
    println(d.maxOfOrNull { it })
    println(d.minOfOrNull { it })
    println(dNaNLast.maxOfOrNull { it })
    println(dNaNLast.minOfOrNull { it })
    println(f.maxOf { it })
    println(f.minOf { it })
    println(f.maxOfOrNull { it })
    println(f.minOfOrNull { it })
    println(listOf(1.0, Double.NaN).minOf<Double, Double> { it })
    println(listOf(1.0, Double.NaN).maxOf<Double, Double> { it })
    println(listOf(1.0, Double.NaN).minOfOrNull<Double, Double> { it })
    println(listOf(1.0, Double.NaN).maxOfOrNull<Double, Double> { it })
    println(listOf(1.0f, Float.NaN).minOf<Float, Float> { it })
    println(listOf(1.0f, Float.NaN).maxOf<Float, Float> { it })
    println(listOf(1.0f, Float.NaN).minOfOrNull<Float, Float> { it })
    println(listOf(1.0f, Float.NaN).maxOfOrNull<Float, Float> { it })
    println(listOf(-0.0, 0.0).maxOf { it })
    println(listOf(-0.0, 0.0).minOf { it })
    println(listOf(-0.0f, 0.0f).maxOf { it })
    println(listOf(-0.0f, 0.0f).minOf { it })
}



private fun caseDeclaredToCollectionDestinations() {
    val list: List<Int> = listOf(3, 1, 3)
    val dest = mutableListOf<Any>("seed")
    println(list.toCollection(destination = dest) === dest)
    println(dest)
    val set = linkedSetOf<Number>(8)
    val seq: Sequence<Int> = sequenceOf(7, 2, 7)
    println(seq.toCollection(destination = set) === set)
    println(set)
    val iter: Iterable<Int> = list
    println(iter.toCollection(mutableListOf()))
    println(arrayOf("x", "y").toCollection(mutableSetOf()))
    println(intArrayOf(1, 9).toCollection(mutableListOf()))
    val nullable: List<Int>? = null
    println(nullable?.toCollection(mutableListOf<Any>()))
}

private fun caseLocalToCollectionDestinations() {
    fun List<Int>.toCollection(destination: String): String = destination + ":" + size
    fun Sequence<Int>.toCollection(destination: String): String = "seq:" + destination
    println(listOf(2, 3).toCollection(destination = "list"))
    println(sequenceOf(2, 3).toCollection(destination = "seq"))
}


private fun portableMaybeWord(index: Int, value: String): String? = if (index % 2 == 0) value + index else null
private fun portableMaybeInt(index: Int, value: Int): Int? = if (index + value > 2) index + value else null

private fun caseCodegenListMapIndexedNotNullUsesRuntimeHelper() {
    val words = listOf("a", "bb", "ccc").mapIndexedNotNull { index, value -> portableMaybeWord(index, value) }
    println(words)
    println(words.size)

    val numbers = listOf(0, 1, 2).mapIndexedNotNull { index, value -> portableMaybeInt(index, value) }
    println(numbers)
}

private fun caseCodegenListMapIndexedNotNullToUsesRuntimeHelper() {
    val dest = mutableListOf("seed")
    val returned = listOf("a", "bb", "ccc").mapIndexedNotNullTo(dest) { index, value ->
        portableMaybeWord(index, value)
    }
    println(dest)
    println(returned)
    println(dest.size)
    class NullableMapObservedList(
        val values: MutableList<Int?>, val trace: MutableList<String>, val fail: String?
    ) : AbstractList<Int?>() {
        override val size: Int get() { trace.add("size"); return values.size }
        override fun get(index: Int): Int? { trace.add("get:$index"); return values[index] }
        override fun iterator(): Iterator<Int?> {
            trace.add("iterator")
            if (fail == "iterator") error("iterator failure")
            var index = 0
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): Int? {
                    trace.add("next:$index")
                    if (fail == "next" && index == 1) error("next failure")
                    return values[index++]
                }
            }
        }
    }
    for (operation in 0..3) {
        for (fail in listOf(null, "iterator", "next", "transform")) {
            val trace = mutableListOf<String>()
            val input = mutableListOf<Int?>(0, null, 3)
            val source: List<Int?> = NullableMapObservedList(input, trace, fail)
            val destination = mutableListOf(99)
            fun transform(value: Int?): Int? {
                trace.add("transform:$value")
                if (value == 0) input[2] = 4
                if (fail == "transform" && value == null) error("transform failure")
                return value
            }
            try {
                when (operation) {
                    0 -> println(source.mapNotNull { transform(it) })
                    1 -> println(source.mapIndexedNotNull { index, value ->
                        trace.add("index:$index"); transform(value)
                    })
                    2 -> println(source.mapNotNullTo(destination) { transform(it) } === destination)
                    3 -> println(source.mapIndexedNotNullTo(destination) { index, value ->
                        trace.add("index:$index"); transform(value)
                    } === destination)
                }
            } catch (e: IllegalStateException) { println(e.message) }
            println(destination)
            println(trace)
        }
    }
    fun nonlocalNullableMap(
        source: List<Int?>, destination: MutableList<Int>, trace: MutableList<String>, operation: Int
    ): String {
        when (operation) {
            0 -> source.mapIndexedNotNull { index, value ->
                trace.add("escape-index:$index:$value")
                if (value == null) return "index:$index"
                value
            }
            1 -> source.mapIndexedNotNullTo(destination) { index, value ->
                trace.add("escape-index-dest:$index:$value")
                if (value == null) return "index-dest:$index"
                value
            }
            else -> source.mapNotNullTo(destination) {
                trace.add("escape-dest:$it")
                if (it == null) return "dest"
                it
            }
        }
        return "miss"
    }
    for (operation in 0..2) {
        for (empty in listOf(false, true)) {
            val trace = mutableListOf<String>()
            val input = if (empty) mutableListOf<Int?>() else mutableListOf<Int?>(0, null, 3)
            val source: List<Int?> = NullableMapObservedList(input, trace, null)
            val destination = mutableListOf(99)
            println(nonlocalNullableMap(source, destination, trace, operation))
            println(destination)
            println(trace)
        }
    }
}

private fun caseCodegenListMapUsesRuntimeHelper() {
    val values = listOf(1, 2, 3)
    val offset = 5
    val shifted = values.map { it + offset }
    println(shifted)
    println(shifted.size)

    val words = listOf("a", "bb").map { it + "!" }
    println(words)
    for (indexed in listOf(false, true)) {
        for (count in listOf(0, 2)) {
            for (failure in 0..5) {
                val probe = ForwardFoldDispatchProbe(count, failure)
                val source: List<Int> = probe
                val dest = BulkAddSet(failure == 5)
                dest.backing.add(7)
                fun transform(value: Int): Int {
                    probe.calls += "T$value;"
                    if (failure == 3 && value == 2) error("map transform stop")
                    if (failure == 4 && value == 2) return 99
                    return 1
                }
                try {
                    val returned = if (indexed) source.mapIndexedTo(dest) { index, value ->
                        probe.calls += "X$index;"
                        transform(value)
                    } else source.mapTo(dest) { transform(it) }
                    println(returned === dest)
                } catch (_: UnsupportedOperationException) { println("frozen") }
                catch (error: IllegalStateException) { println(error.message) }
                println(dest.backing.toList())
                println(dest.calls)
                println(probe.calls)
            }
        }
    }
    fun nonlocalMapDestination(
        source: List<Int>, dest: BulkAddSet, probe: ForwardFoldDispatchProbe, indexed: Boolean
    ): String {
        if (indexed) source.mapIndexedTo(dest) { index, value ->
            probe.calls += "escape-index:$index:$value;"
            if (value == 2) return "index:$index"
            value * 10
        } else source.mapTo(dest) { value ->
            probe.calls += "escape:$value;"
            if (value == 2) return "plain:$value"
            value * 10
        }
        return "miss"
    }
    for (indexed in listOf(false, true)) {
        for (count in listOf(0, 2)) {
            val probe = ForwardFoldDispatchProbe(count, 0)
            val dest = BulkAddSet()
            dest.backing.add(7)
            println(nonlocalMapDestination(probe, dest, probe, indexed))
            println(dest.backing.toList())
            println(dest.calls)
            println(probe.calls)
        }
    }
}

private fun portableConsume(values: List<Int>) {
    var trace = ""
    val returned = values.onEachIndexed { index, value -> trace += "$index:$value;" }
    println(trace)
    println(returned)
}

private fun caseCodegenCollectionOnEachIndexedRunsActionAndReturnsReceiver() {
    val values = listOf(10, 20, 30)
    var localTrace = ""
    val localReturned = values.onEachIndexed { index, value -> localTrace += "$index=${value / 10};" }
    println(localTrace)
    println(localReturned)
    portableConsume(values)
    class OnEachObservedList(
        val values: MutableList<Int>, val events: MutableList<String>, val fail: String?
    ) : AbstractList<Int>() {
        override val size: Int get() { events.add("size"); return values.size }
        override fun get(index: Int): Int { events.add("get:$index"); return values[index] }
        override fun iterator(): Iterator<Int> {
            events.add("iterator")
            if (fail == "iterator") error("iterator stop")
            var index = 0
            return object : Iterator<Int> {
                override fun hasNext(): Boolean { events.add("has:$index"); return index < values.size }
                override fun next(): Int {
                    events.add("next:$index")
                    if (fail == "next" && index == 1) error("next stop")
                    return values[index++]
                }
            }
        }
    }
    fun nonlocalPlain(source: List<Int>, events: MutableList<String>): String {
        source.onEach { value -> events.add("action:$value"); if (value == 2) return "plain:$value" }
        return "plain-miss"
    }
    fun nonlocalIndexed(source: List<Int>, events: MutableList<String>): String {
        source.onEachIndexed { index, value ->
            events.add("action:$index:$value")
            if (value == 2) return "indexed:$index:$value"
        }
        return "indexed-miss"
    }
    for (indexed in listOf(false, true)) {
        for (fail in listOf(null, "iterator", "next", "action")) {
            val events = mutableListOf<String>()
            val input = mutableListOf(1, 2, 3)
            val source: List<Int> = OnEachObservedList(input, events, fail)
            fun action(value: Int) {
                events.add("action:$value")
                if (value == 1) input[2] = 4
                if (fail == "action" && value == 2) error("action stop")
            }
            try {
                val returned = if (indexed) source.onEachIndexed { index, value ->
                    events.add("index:$index"); action(value)
                } else source.onEach { action(it) }
                println(returned === source)
            } catch (e: IllegalStateException) { println(e.message) }
            println(input)
            println(events)
        }
        for (input in listOf(mutableListOf(1, 2, 3), mutableListOf<Int>())) {
            val events = mutableListOf<String>()
            val source: List<Int> = OnEachObservedList(input, events, null)
            println(if (indexed) nonlocalIndexed(source, events) else nonlocalPlain(source, events))
            println(events)
        }
    }
}

private fun caseCodegenCollectionOrEmptyHandlesNullableListAndMapReceivers() {
    val missingList: List<Int>? = null
    val presentList: List<Int>? = listOf(1, 2, 3)
    val missingMap: Map<String, Int>? = null
    val presentMap: Map<String, Int>? = mapOf("a" to 1, "b" to 2)

    println(missingList.orEmpty())
    println(presentList.orEmpty())
    println(missingMap.orEmpty().count())
    println(presentMap.orEmpty().count())
}

private fun caseCodegenCollectionPartitionSplitsElementsAndHandlesEmptySources() {
    val values = listOf(1, 2, 3, 4, 5)
    val (evens, odds) = values.partition { it % 2 == 0 }
    println(evens)
    println(odds)

    val empty = emptyList<Int>()
    val (matchingEmpty, restEmpty) = empty.partition { it > 0 }
    println(matchingEmpty.size)
    println(restEmpty.size)

    val (allMatch, noneLeft) = listOf(2, 4, 6).partition { it % 2 == 0 }
    println(allMatch)
    println(noneLeft.size)
    for (count in listOf(0, 2)) {
        for (failure in 0..3) {
            val probe = ForwardFoldDispatchProbe(count, failure)
            val source: List<Int> = probe
            try {
                println(source.partition { value ->
                    probe.calls += "C$value"
                    if (failure == 3 && value == 2) error("partition predicate")
                    value % 2 == 0
                })
            } catch (e: IllegalStateException) { println(e.message) }
            println(probe.calls)
        }
    }
    fun nonlocalPartition(source: List<Int>): String {
        source.partition { value -> if (value == 2) return "partition:$value"; false }
        return "partition-miss"
    }
    val probe = ForwardFoldDispatchProbe(2, 0)
    println(nonlocalPartition(probe))
    println(probe.calls)
    println(nonlocalPartition(emptyList()))
    println(listOf<Int?>(null, 1, null, 2).partition { it == null })
}


private fun case_list_oneach() {
    val result = listOf(1, 2, 3).onEach { print("$it ") }
    println()
    println(result)
}

private fun case_list_orempty() {
    // Non-null list
    val list: List<Int>? = listOf(1, 2, 3)
    println(list.orEmpty())

    // Null list
    val nullList: List<Int>? = null
    println(nullList.orEmpty())

    // Empty non-null list
    val emptyList: List<String>? = listOf()
    println(emptyList.orEmpty())

    // orEmpty on direct null literal
    println((null as List<Int>?).orEmpty())

    // Chain with size
    val items: List<String>? = listOf("a", "b")
    println(items.orEmpty().size)

    // Null chain with size
    val noItems: List<String>? = null
    println(noItems.orEmpty().size)
}

private fun caseCodegenCollectionReduceReadsIterableReceivers() {
    println(setOf(1, 2, 3).reduce { acc, value -> acc + value })
    val values: Iterable<Int> = setOf(2, 3, 4)
    println(values.reduce { acc, value -> acc * value })
}

private fun product(values: List<Long>): Long = values.reduce(Long::times)
private fun iterableProduct(values: Iterable<Long>): Long = values.reduce(Long::times)
private fun iterableSum(values: Iterable<Long>): Long = values.reduce(Long::plus)

private fun caseCodegenIterableReducePrimitiveOperatorCallableReferences() {
    println(product(listOf(2L, 3L, 4L)))
    println(iterableProduct(listOf(2L, 3L, 4L)))
    println(iterableSum(listOf(2L, 3L, 4L)))
}

private fun caseCodegenCollectionReduceIndexedReadsIterableReceivers() {
    println(setOf(1, 2, 3).reduceIndexed { index, acc, value -> index + acc - acc + value - value })
    val values: Iterable<Int> = setOf(4, 5, 6)
    println(values.reduceIndexed { index, acc, value -> index + acc - acc + value - value })
}

private class ForwardReduceDispatchProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        if (failure == 2) throw IllegalStateException("reduce size")
        return count
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun iterator(): Iterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("reduce iterator")
        val inner = (if (count == 0) emptyList<Int>() else if (count == 1) listOf(1) else listOf(1, 2)).iterator()
        return object : Iterator<Int> {
            override fun hasNext(): Boolean {
                calls += "H"
                return inner.hasNext()
            }
            override fun next(): Int {
                calls += "N"
                return inner.next()
            }
        }
    }
}

private fun caseCodegenCollectionReduceIndexedOrNullUsesListRuntime() {
    val empty = listOf<Int>().reduceIndexedOrNull { index, acc, value -> acc + index * value }
    println(empty)

    val single = listOf(42).reduceIndexedOrNull { index, acc, value -> acc + index * value }
    println(single)

    val multi = listOf(1, 2, 3, 4).reduceIndexedOrNull { index, acc, value -> acc + index * value }
    println(multi)

    for (mode in 0..2) {
        for (scenario in 0..4) {
            val count = when (scenario) { 0, 3 -> 0; 1 -> 1; else -> 2 }
            val probe = ForwardReduceDispatchProbe(count, if (scenario < 3) 0 else scenario - 2)
            val custom: List<Int> = probe
            try {
                val reduced = when (mode) {
                    0 -> custom.reduceIndexed { index, acc, value -> probe.calls += "C"; index + acc + value }
                    1 -> custom.reduceOrNull { acc, value -> probe.calls += "C"; acc + value }
                    else -> custom.reduceIndexedOrNull { index, acc, value -> probe.calls += "C"; index + acc + value }
                }
                println(reduced)
            } catch (e: UnsupportedOperationException) {
                println(e.message)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private class ReduceRightDispatchProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        return count
    }
    override fun isEmpty(): Boolean {
        calls += "E"
        return count == 0
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun listIterator(index: Int): ListIterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("backward iterator")
        val inner = (if (count == 0) emptyList<Int>() else if (count == 1) listOf(1) else listOf(1, 2)).listIterator(index)
        return object : ListIterator<Int> {
            override fun hasPrevious(): Boolean {
                calls += "H"
                return inner.hasPrevious()
            }
            override fun previousIndex(): Int {
                calls += "X"
                if (failure == 2) throw IllegalStateException("previous index")
                return inner.previousIndex()
            }
            override fun previous(): Int {
                calls += "P"
                if (failure == 3) throw IllegalStateException("previous")
                return inner.previous()
            }
            override fun hasNext(): Boolean = inner.hasNext()
            override fun next(): Int = inner.next()
            override fun nextIndex(): Int = inner.nextIndex()
        }
    }
}

private fun case_list_reduce_indexed() {
    val list = listOf(1, 2, 3)
    val reduced = list.reduceIndexed { index, acc, value -> acc + index + value }
    println(reduced)

    val running = list.runningReduceIndexed { index, acc, value -> acc + index + value }
    var i = 0
    while (i < running.size) {
        println(running[i])
        i += 1
    }

    for (mode in 0..3) {
        for (scenario in 0..5) {
            val count = when (scenario) { 0, 3 -> 0; 1 -> 1; else -> 2 }
            val probe = ReduceRightDispatchProbe(count, if (scenario < 3) 0 else scenario - 2)
            val custom: List<Int> = probe
            try {
                val answer = when (mode) {
                    0 -> custom.reduceRight { item, acc -> probe.calls += "C"; item + acc }
                    1 -> custom.reduceRightIndexed { index, item, acc -> probe.calls += "C"; index + item + acc }
                    2 -> custom.reduceRightOrNull { item, acc -> probe.calls += "C"; item + acc }
                    else -> custom.reduceRightIndexedOrNull { index, item, acc -> probe.calls += "C"; index + item + acc }
                }
                println(answer)
            } catch (e: UnsupportedOperationException) {
                println(e.message)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}


private fun case_list_scan_reduce() {
    // Basic runningReduce on integers: cumulative sum
    val nums = listOf(1, 2, 3, 4, 5)
    val cumSum = nums.runningReduce { acc, element -> acc + element }
    println(cumSum)  // [1, 3, 6, 10, 15]

    // runningReduce on strings: progressive concatenation
    val words = listOf("a", "b", "c", "d")
    val concat = words.runningReduce { acc, element -> acc + element }
    println(concat)  // [a, ab, abc, abcd]

    // runningReduce with single element
    val single = listOf(42)
    val singleResult = single.runningReduce { acc, element -> acc + element }
    println(singleResult)  // [42]

    // runningReduce with multiplication
    val factors = listOf(1, 2, 3, 4)
    val products = factors.runningReduce { acc, element -> acc * element }
    println(products)  // [1, 2, 6, 24]

    // runningReduce cumulative sum again for comparison
    val runResult = nums.runningReduce { acc, element -> acc + element }
    println(runResult)  // [1, 3, 6, 10, 15]
    println(cumSum == runResult)  // true
}

private fun caseKUU539_MAP_TO_EMPTY_MUTABLE_LIST() {
    val dest: MutableList<Int> = listOf(1, 2).mapTo(mutableListOf()) { it * 2 }
    println(dest)
}

private fun caseKUU539_MAP_TO_EMPTY_MUTABLE_LIST_UNDECLARED() {
    val dest = listOf(1, 2).mapTo(mutableListOf()) { it * 2 }
    println(dest)
}

private fun caseKUU539_FILTER_TO_EMPTY_MUTABLE_LIST() {
    val dest = listOf(1, 2, 3).filterTo(mutableListOf()) { it > 1 }
    println(dest)
}

private fun caseKUU539_ASSOCIATE_TO_EMPTY_MUTABLE_MAP() {
    val dest = listOf(1, 2).associateTo(mutableMapOf()) { it to it * 3 }
    println(dest)
}

fun <T, C : MutableCollection<in T>> collectInto(dest: C, value: T): C {
    dest.add(value)
    return dest
}
private fun caseKUU539_GENERIC_DESTINATION() {
    val result = collectInto(mutableListOf(), 1)
    println(result)
}

fun <T, C : MutableCollection<in T>> List<T>.drainInto(dest: C): C {
    for (item in this) dest.add(item)
    return dest
}
private fun caseKUU539_DESTINATION_EXTENSION() {
    val result = listOf(1, 2).drainInto(mutableListOf())
    println(result)
}

private fun caseToCollectionPreservesDestinationIdentity() {
    val listDestination = mutableListOf(0)
    val listResult = listOf(1, 2).toCollection(listDestination)
    println(listResult === listDestination)
    listResult.add(3)
    println(listDestination)

    val setDestination = mutableSetOf(0)
    val setResult = setOf(1, 2).toCollection(setDestination)
    println(setResult === setDestination)
    setResult.add(3)
    println(setDestination.sorted())

    val arrayDestination = mutableListOf(0)
    val arrayResult = arrayOf(1, 2).toCollection(arrayDestination)
    println(arrayResult === arrayDestination)
    arrayResult.add(3)
    println(arrayDestination)

    val sequenceDestination = mutableSetOf(0)
    val sequenceResult = sequenceOf(1, 2).toCollection(sequenceDestination)
    println(sequenceResult === sequenceDestination)
    sequenceResult.add(3)
    println(sequenceDestination.sorted())
}

private fun caseKUU539_MAP_TO_EMPTY_MUTABLE_SET() {
    val dest = listOf(1, 2).mapTo(mutableSetOf()) { it * 2 }
    println(dest)
}

private fun caseCollectionPlusAssignEdgeCases() {
    val list = mutableListOf(1)
    list += 2
    list += listOf(3, 4)
    println(list)

    val set = mutableSetOf("a")
    set += "b"
    set += setOf("b", "c")
    println(set)

    val map = mutableMapOf("a" to 1)
    map += ("b" to 2)
    map += mapOf("a" to 9, "c" to 3)
    println(map)
}

private fun case_list_search_predicates() {
    val nums = listOf(2, 4, 3, 4, 5)

    // count / any / all / none
    println(nums.count())
    println(nums.count { it > 3 })
    println(nums.any { it > 4 })
    println(nums.all { it > 0 })
    println(nums.none { it > 10 })

    // find / findLast
    println(nums.find { it > 3 })
    println(nums.findLast { it > 3 })
    println(nums.firstOrNull { it > 4 })
    println(nums.lastOrNull { it > 4 })

    // indexOf / lastIndexOf / contains
    println(nums.indexOf(4))
    println(nums.lastIndexOf(4))
    println(nums.contains(3))
    println(nums.containsAll(listOf(2, 3)))
    println(nums.containsAll(listOf(2, 6)))

    // indexOfFirst / indexOfLast
    println(nums.indexOfFirst { it % 2 == 1 })
    println(nums.indexOfLast { it % 2 == 0 })

    // in / !in
    println(3 in nums)
    println(6 in nums)
    println(6 !in nums)
}

private fun caseMutableListRemoveAtChecksBounds() {
    val values = mutableListOf(1, 2)
    try {
        values.removeAt(5)
        println("not thrown")
    } catch (e: IndexOutOfBoundsException) {
        println("caught")
    }
}

private fun caseCodegenCollectionRemoveLastOrNullMutatesMutableList() {
    val values = mutableListOf(10, 20)
    println(values.removeLastOrNull() ?: -1)
    println(values)
    println(values.removeLastOrNull() ?: -1)
    println(values)
    println(values.removeLastOrNull() ?: -1)
    println(values)
}

private fun caseCodegenCollectionRequireNoNullsChecksIterableReceivers() {
    val values: Iterable<String?> = listOf("a", "b")
    val checked: Iterable<String> = values.requireNoNulls()
    println(checked.toList())
}

private class RunningFoldDispatchProbe(private val count: Int, private val failIterator: Boolean) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        return count
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun iterator(): Iterator<Int> {
        calls += "I"
        if (failIterator) throw IllegalStateException("fold iterator")
        return if (count == 0) emptyList<Int>().iterator() else listOf(1, 2).iterator()
    }
}

private fun caseCodegenCollectionRunningFoldUsesListRuntime() {
    val values = listOf(1, 2, 3)
    println(values.runningFold(10) { acc, value -> acc + value })
    println(listOf<Int>().runningFold(7) { acc, value -> acc + value })

    for (mode in 0..7) {
        for (scenario in 0..2) {
            val probe = RunningFoldDispatchProbe(if (scenario == 0) 0 else 2, scenario == 2)
            val list: List<Int> = probe
            val iterable: Iterable<Int> = probe
            try {
                val folded = when (mode) {
                    0 -> list.scan(0) { acc, value -> probe.calls += "C"; acc + value }
                    1 -> list.runningFold(0) { acc, value -> probe.calls += "C"; acc + value }
                    2 -> list.scanIndexed(0) { index, acc, value -> probe.calls += "C"; index + acc + value }
                    3 -> list.runningFoldIndexed(0) { index, acc, value -> probe.calls += "C"; index + acc + value }
                    4 -> iterable.scan(0) { acc, value -> probe.calls += "C"; acc + value }
                    5 -> iterable.runningFold(0) { acc, value -> probe.calls += "C"; acc + value }
                    6 -> iterable.scanIndexed(0) { index, acc, value -> probe.calls += "C"; index + acc + value }
                    else -> iterable.runningFoldIndexed(0) { index, acc, value -> probe.calls += "C"; index + acc + value }
                }
                println(folded)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun caseIterableBulkFilteringMaterialization() {
    for (retain in listOf(false, true)) {
        for (mode in listOf("empty", "singleton", "singleton-collection", "duplicates", "alias", "source-throws", "member-throws")) {
            val trace = mutableListOf<String>()
            val backing = mutableListOf<String?>("a", null, "b")
            val sourceValues = when (mode) {
                "empty" -> mutableListOf<String?>()
                "singleton", "singleton-collection" -> mutableListOf<String?>(null)
                "alias" -> backing
                else -> mutableListOf<String?>("a", "a", null)
            }
            var used = false
            val source: Iterable<String?> = if (mode == "singleton-collection") sourceValues else Iterable {
                if (used) error("second iterator")
                used = true
                trace.add("iterator")
                val cursor = sourceValues.iterator()
                object : Iterator<String?> {
                    var reads = 0
                    override fun hasNext(): Boolean {
                        trace.add("hasNext")
                        return cursor.hasNext()
                    }
                    override fun next(): String? {
                        trace.add("next")
                        if (mode == "source-throws" && reads++ == 1) error("source failed")
                        return cursor.next()
                    }
                }
            }
            fun inspect(values: Collection<String?>) {
                trace.add("member")
                println(values === sourceValues)
                println(values === emptyList<String?>())
                println(values)
                if (values.size == 1) {
                    try {
                        (values as MutableList<String?>).removeAt(0)
                        println("removed")
                    } catch (_: UnsupportedOperationException) {
                        println("read-only")
                    } catch (_: ClassCastException) {
                        println("not mutable")
                    }
                }
                if (mode == "member-throws") error("member failed")
            }
            val destination: MutableCollection<String?> = object : MutableCollection<String?> by backing {
                override fun removeAll(elements: Collection<String?>): Boolean {
                    inspect(elements)
                    return backing.removeAll(elements)
                }
                override fun retainAll(elements: Collection<String?>): Boolean {
                    inspect(elements)
                    return backing.retainAll(elements)
                }
            }
            try {
                println(if (retain) destination.retainAll(source) else destination.removeAll(source))
            } catch (failure: IllegalStateException) {
                println(failure.message)
            }
            println(backing)
            println(trace)
        }
    }
}

private fun caseCodegenCollectionRemoveAllMutatesListsAndSets() {
    val numbers = mutableListOf(1, 2, 3, 4)
    println(numbers.removeAll(listOf(2, 4)))
    println(numbers)
    println(numbers.removeAll(setOf(9)))
    println(numbers)

    val values = mutableSetOf(1, 2, 3, 4)
    println(values.removeAll(listOf(1, 4)))
    println(values)
    println(values.removeAll(setOf(9)))
    println(values)
}

private fun case_list_slice() {
    val list = listOf(0, 1, 2, 3, 4, 5)
    for (count in listOf(0, 2)) {
        for (failure in 0..2) {
            val probe = ForwardFoldDispatchProbe(count, failure)
            val indices: Iterable<Int> = probe
            try {
                println(list.slice(indices))
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
    for (elements in listOf(emptyList<Int>(), listOf(3, 0, 3), listOf(1, 9, 2))) {
        val probe = FixtureProbeIterable(elements)
        val indices: Iterable<Int> = probe
        try {
            println(list.slice(indices))
        } catch (e: IndexOutOfBoundsException) {
            println("slice indices bounds")
        }
        println(probe.iteratorCalls)
        println(probe.iteratorValue.nextCalls)
    }
    println(list.slice(1..3))   // [1, 2, 3]
    println(list.slice(0..0))   // [0]
    println(list.slice(2..5))   // [2, 3, 4, 5]
    println(list.slice(listOf(0, 2, 4)))  // [0, 2, 4]

    for (custom in listOf(false, true)) {
        val backing = mutableListOf(10, 20, 30, 40)
        val source: List<Int> = if (custom) DiffAbstractViewList(backing) else backing
        val snapshot = source.slice(1..2)
        val view = source.subList(1, 3)
        val singleton = source.slice(2..2)
        println(snapshot)
        backing[2] = 99
        println(snapshot)
        println(snapshot[1])
        println(singleton[0])
        println(view[1])
        println(source.slice(9..8))
        try {
            println(source.slice(1..4))
        } catch (e: IndexOutOfBoundsException) {
            println("slice bounds")
        }
        try {
            println(source.slice(-1..1))
        } catch (e: IndexOutOfBoundsException) {
            println("slice bounds")
        }
    }
}

private fun case_list_sort_max_min() {
    val nums = listOf(3, 1, 4, 1, 5, 9, 2, 6)
    println(nums.sorted().toString())
    println(nums.sortedDescending().toString())
    println(nums.sortedBy { it }.toString())
    println(nums.sortedByDescending { it }.toString())
    println(nums.sortedWith { a, b -> a - b }.toString())
    println(nums.max().toString())
    println(nums.min().toString())
    println(nums.maxOrNull().toString())
    println(nums.minOrNull().toString())
    println(nums.maxBy { it }.toString())
    println(nums.minBy { it }.toString())
    println(nums.maxOf { it * 2 }.toString())
    println(nums.minOf { it }.toString())
    println(nums.maxWith { a, b -> a - b }.toString())
    println(nums.minWith { a, b -> a - b }.toString())
    println(nums.maxOfWith({ a, b -> a - b }, { it * 2 }).toString())
    println(nums.minOfWith({ a, b -> a - b }, { it }).toString())

    val mutable = mutableListOf(3, 1, 4, 1, 5)
    mutable.sort()
    println(mutable.toString())
    mutable.sortDescending()
    println(mutable.toString())
    mutable.sortBy { it }
    println(mutable.toString())
    mutable.sortByDescending { it }
    println(mutable.toString())
    mutable.sortWith { a, b -> a - b }
    println(mutable.toString())
}

private fun caseTestCodegenListSortedByDescendingUsesPrimitiveAndObjectSelectorPaths() {
    println(listOf(21, 12, 22, 11).sortedByDescending { it % 10 })
    println(listOf("b", "a", "c").sortedByDescending { it })
}

private fun caseTestCodegenListSortedByUsesPrimitiveAndObjectSelectorPaths() {
    println(listOf(22, 12, 21, 11).sortedBy { it % 10 })
    println(listOf("b", "a", "c").sortedBy { it })
}

private fun caseTestCodegenListSortedDescendingUsesPrimitiveAndObjectPaths() {
    println(listOf(3, 1, 2).sortedDescending())
    println(listOf("b", "a", "c").sortedDescending())
}

private fun caseTestCodegenListSumByDoubleUsesListRuntime() {
    val values = listOf(1, 2, 3)
    println(values.sumByDouble { if (it == 2) 1.5 else 0.25 })
    println(emptyList<Int>().sumByDouble { 1.0 })

    fun escape(source: Iterable<Int>): String {
        val sum = source.sumByDouble { value: Int ->
            if (value == 2) return "sumByDouble exit"
            value.toDouble()
        }
        return "sumByDouble result:$sum"
    }
    for (elements in listOf(emptyList<Int>(), listOf(1, 3), listOf(1, 2, 3))) {
        val probe = FixtureProbeIterable(elements)
        val source: Iterable<Int> = probe
        println(escape(source))
        println(probe.iteratorCalls)
        println(probe.iteratorValue.nextCalls)
    }
}

private fun case_sum_by_double_named_local_extension() {
    val values: List<Int> = listOf(1, 2)
    fun List<Int>.sumByDouble(worker: (Int) -> String): String = worker(size)
    println(values.sumByDouble(worker = { n -> "selected:$n" }))
}

private fun case_sum_by_named_local_extension() {
    val values: List<Int> = listOf(1, 2)
    fun List<Int>.sumBy(worker: (Int) -> String): String = worker(size)
    println(values.sumBy(worker = { n -> "selected:$n" }))
}

private fun caseTestCodegenListSumByUsesListRuntime() {
    val values = listOf(1, 2, 3)
    println(values.sumBy { it * it })
    println(emptyList<Int>().sumBy { it * 10 })
}

private fun caseNaturalSortLexicalExtensions() {
    fun List<Int>.sorted(): String = "list-local"
    fun Set<Int>.sortedDescending(): String = "set-local"
    println(listOf(1, 2, 3).sorted())
    println(setOf(1, 2, 3).sortedDescending())
}

private fun caseSelectorSortResolutionAndNullableKeys() {
    fun List<String>.sortedBy(other: Int): String = "local:$other"
    val values = mutableListOf("b2", "a1", "b1", "a2", "c")
    println(values.sortedBy(7))
    println(values.sortedBy(selector = { if (it[0] == 'a') null else it.substring(0, 1) }))
    println(values.sortedBy { if (it[0] == 'a') null else it.length })
    val iterable: Iterable<String> = values
    println(iterable.sortedBy { if (it[0] == 'a') null else it.substring(0, 1) })
    val absent: List<String>? = null
    println(absent?.sortedBy { it })
    println(listOf("ax", "ay").sortedBy { if (it.startsWith("a")) null else it })
    println(values)
    try {
        values.sortedBy { if (it == "a1") throw IllegalStateException("selector") else it }
        println("missed")
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private fun case_list_sorted_variants() {
    val list = listOf(3, 1, 4, 1, 5, 9, 2, 6)

    val blocks = List(40) { 39 - it }
    val key: (Int) -> Int? = { if (it % 5 == 0) null else it % 4 }
    println(blocks.sortedBy(key))
    println(blocks.sortedBy { key(it) })
    println(blocks)

    // sortedDescending
    println(list.sortedDescending())

    // sortedByDescending
    println(list.sortedByDescending { it })

    // sortedWith lambda comparator (ascending)
    println(list.sortedWith { a, b -> a - b })
    // sortedWith lambda comparator (descending)
    println(list.sortedWith { a, b -> b - a })

    // sortedWith compareBy single key
    val strings = listOf("banana", "apple", "cherry", "date")
    println(strings.sortedWith(compareBy { it.length }))
    // sortedWith compareByDescending
    println(strings.sortedWith(compareByDescending { it.length }))

    // sortedWith reverseOrder()
    println(list.sortedWith(reverseOrder()))

    // sortedWith naturalOrder()
    println(list.sortedWith(naturalOrder()))

    // sortedWith compareBy with explicit type parameter
    val comp = compareBy<String> { it.length }
    println(strings.sortedWith(comp))

    // sortedWith on single element
    val single = listOf(42)
    println(single.sortedWith { a, b -> a - b })

    // sortedWith stability: equal elements keep original order
    val pairs = listOf("b2", "a1", "a2", "b1")
    println(pairs.sortedWith(compareBy { it[0] }))
}

private fun caseTopLevelGenericMaxOf() {
    println(maxOf("b", "a") == "b")
    println(maxOf("d", "b", "a", "c") == "d")
}

private fun caseIntListMaxOfOrNull() {
    val values = listOf(-3, 1, 2)
    println(values.maxOfOrNull { it * it })
    println(emptyList<Int>().maxOfOrNull { it * it })
}

private fun caseIterableFirstNotNullOfMiss() {
    val result: String = listOf(1, 2, 3).firstNotNullOf { if (it > 1) "hit" else null }
    println(result)
    try {
        listOf(1, 3, 5).firstNotNullOf { if (it % 2 == 0) it else null }
        println("missing")
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun case_list_sumof_maxby_minby() {
    val words = listOf("a", "bbb", "cc")
    println(words.sumOf { value: String -> value.length })
    println(words.maxByOrNull { value: String -> value.length })
    println(words.minByOrNull { value: String -> value.length })

    val empty = emptyList<String>()
    println(empty.sumOf { value: String -> value.length })
    println(empty.maxByOrNull { value: String -> value.length })
    println(empty.minByOrNull { value: String -> value.length })
}

private class ListSumSelectorProbe(private val count: Int, private val failure: Int) : AbstractList<Int>() {
    var calls = ""
    override val size: Int get() {
        calls += "S"
        if (failure == 2) throw IllegalStateException("sum size")
        return count
    }
    override fun get(index: Int): Int {
        calls += "G"
        return index + 1
    }
    override fun iterator(): Iterator<Int> {
        calls += "I"
        if (failure == 1) throw IllegalStateException("sum iterator")
        return (if (count == 0) emptyList<Int>() else listOf(1, 2)).iterator()
    }
}

private fun case_list_sumof_numeric() {
    val values = listOf(1, 2, 3)
    println(values.sumOf { it })
    println(values.sumOf { it.toLong() })
    println(values.sumOf { it.toDouble() })
    println(emptyList<Int>().sumOf { it.toLong() })
    println(emptyList<Int>().sumOf { it.toDouble() })

    // BUG-256 sibling: List<T>.sumOf has no concrete UInt/ULong overload
    // (only Int/Long/Double in ListAggregateHOF.kt), so these must fall
    // back to the generic Iterable<T>.sumOf family.
    println(values.sumOf { it.toUInt() })
    println(values.sumOf { it.toULong() })
    println(emptyList<Int>().sumOf { it.toUInt() })
    println(emptyList<Int>().sumOf { it.toULong() })
    println(listOf(Int.MAX_VALUE, 1).sumOf { it.toUInt() })

    fun intExit(list: List<Int>, probe: ListSumSelectorProbe): String {
        val sum: Int = list.sumOf { value: Int ->
            probe.calls += "C"
            if (value == 2) return "int exit"
            value
        }
        return "int sum:$sum"
    }
    fun longExit(list: List<Int>, probe: ListSumSelectorProbe): String {
        val sum: Long = list.sumOf { value: Int ->
            probe.calls += "C"
            if (value == 2) return "long exit"
            value.toLong()
        }
        return "long sum:$sum"
    }
    fun doubleExit(list: List<Int>, probe: ListSumSelectorProbe): String {
        val sum: Double = list.sumOf { value: Int ->
            probe.calls += "C"
            if (value == 2) return "double exit"
            value.toDouble()
        }
        return "double sum:$sum"
    }
    for (count in listOf(0, 2)) {
        for (mode in 0..2) {
            val probe = ListSumSelectorProbe(count, 0)
            val list: List<Int> = probe
            println(when (mode) {
                0 -> intExit(list, probe)
                1 -> longExit(list, probe)
                else -> doubleExit(list, probe)
            })
            println(probe.calls)
        }
    }

    for (mode in 0..1) {
        for (scenario in 0..3) {
            val probe = ListSumSelectorProbe(if (scenario == 0 || scenario == 2) 0 else 2, if (scenario < 2) 0 else scenario - 1)
            val list: List<Int> = probe
            val selectInt: (Int) -> Int = { value -> probe.calls += "C"; value + Int.MAX_VALUE }
            val selectLong: (Int) -> Long = { value -> probe.calls += "C"; value.toLong() + Long.MAX_VALUE }
            try {
                if (mode == 0) println(list.sumOf(selectInt)) else println(list.sumOf(selectLong))
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(probe.calls)
        }
    }
}

private fun case_list_to_array() {
    val ints = listOf(1, 2, 3)
    val arr = ints.toIntArray()
    println(arr.size)          // 3
    println(arr[0])            // 1
    println(arr.toList())      // [1, 2, 3]

    val longs = listOf(100L, 200L)
    val larr = longs.toLongArray()
    println(larr.size)         // 2

    val bytes = listOf<Byte>(10, 20, 30)
    val barr = bytes.toByteArray()
    println(barr.size)         // 3
}

// KSP-628: List → array conversions (object + signed primitive element types).
private fun case_list_to_array_basic() {
    val objs = listOf("a", "b", "c").toTypedArray()
    println(objs.size)
    println(objs[0])
    println(objs[2])

    val chars = listOf('x', 'y', 'z').toCharArray()
    println(chars.size)
    println(chars[0])
    println(chars[2])

    val bools = listOf(true, false, true).toBooleanArray()
    println(bools.size)
    println(bools[0])
    println(bools[1])

    val shorts = listOf<Short>(1, -2, 32767).toShortArray()
    println(shorts.size)
    println(shorts[1])
    println(shorts[2])

    val doubles = listOf(1.5, -2.25).toDoubleArray()
    println(doubles.size)
    println(doubles[0])
    println(doubles[1])

    val floats = listOf(1.5f, -2.25f).toFloatArray()
    println(floats.size)
    println(floats[0])
    println(floats[1])

    val ints = listOf(1, -2, 1000000).toIntArray()
    println(ints.size)
    println(ints[1])
    println(ints[2])

    val longs = listOf(1L, -2L, 10000000000L).toLongArray()
    println(longs.size)
    println(longs[1])
    println(longs[2])

    val bytes = listOf<Byte>(1, -2, 127).toByteArray()
    println(bytes.size)
    println(bytes[1])
    println(bytes[2])

    val empty = listOf<Int>().toIntArray()
    println(empty.size)

    println(ints.toList())
    println(bytes.toList())
}

private fun caseCollectionWindowedEdgeCases() {
    val numbers: Iterable<Int> = listOf(1, 2, 3, 4, 5)

    val defaultStep = numbers.windowed(3) { window ->
        window.sum()
    }
    println(defaultStep)

    val explicitStep = numbers.windowed(3, 2) { window ->
        window.sum()
    }
    println(explicitStep)

    val partialWindows = numbers.windowed(3, 2, true) { window ->
        window.sum()
    }
    println(partialWindows)
}

private fun caseCollectionChunkedEdgeCases() {
    val numbers = listOf(1, 2, 3, 4, 5)
    println(numbers.chunked(2))
    println(numbers.chunked(3) { chunk ->
        chunk.sum()
    })
    println(emptyList<Int>().chunked(2))
}

private fun case_list_windowed_invalid_size() {
    val list = listOf(1, 2, 3, 4)
    try {
        list.windowed(0).toList()
        println("list-size-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("list-size-zero:ok")
    }
    try {
        list.windowed(-1).toList()
        println("list-size-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("list-size-negative:ok")
    }
    try {
        list.windowed(2, 0).toList()
        println("list-step-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("list-step-zero:ok")
    }
    try {
        list.windowed(2, -1).toList()
        println("list-step-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("list-step-negative:ok")
    }

    val iterable: Iterable<Int> = list
    try {
        iterable.windowed(0).toList()
        println("iterable-size-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("iterable-size-zero:ok")
    }
    try {
        iterable.windowed(2, 0).toList()
        println("iterable-step-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("iterable-step-zero:ok")
    }

    try {
        list.windowed(0) { window -> window.size }
        println("transform-size-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("transform-size-zero:ok")
    }
}

private fun case_list_windowed_non_positive() {
    val list = listOf(1, 2, 3)
    val iterable: Iterable<Int> = list
    val array = arrayOf(1, 2, 3)

    try {
        list.windowed(0)
    } catch (e: IllegalArgumentException) {
        println("list-size")
    }
    try {
        list.windowed(2, step = 0)
    } catch (e: IllegalArgumentException) {
        println("list-step")
    }
    try {
        list.windowed(-1)
    } catch (e: IllegalArgumentException) {
        println("list-negative-size")
    }
    try {
        iterable.windowed(0)
    } catch (e: IllegalArgumentException) {
        println("iterable-size")
    }
    try {
        array.toList().windowed(2, step = 0)
    } catch (e: IllegalArgumentException) {
        println("array-backed-step")
    }
    try {
        list.windowed(0) { it.size }
    } catch (e: IllegalArgumentException) {
        println("transform-size")
    }
    try {
        list.windowed(2, step = 0) { it.size }
    } catch (e: IllegalArgumentException) {
        println("transform-step")
    }
}

private fun caseCollectionWindowedNonTransformOverloads() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.windowed(3))
    println(list.windowed(3, 2))
    println(list.windowed(3, 2, true))
}

private fun caseCollectionWindowedNamedPartialWindowsArguments() {
    val numbers = listOf(1, 2, 3, 4, 5)
    println(numbers.windowed(size = 3, partialWindows = true))
    println(numbers.windowed(size = 3, step = 2, partialWindows = true))
    println(numbers.windowed(size = 3, step = 2, partialWindows = false))
    println(listOf(1, 2).windowed(size = 3, partialWindows = true))
    println(emptyList<Int>().windowed(size = 3, partialWindows = true))
}

private fun caseCollectionWindowedCollectionReceivers() {
    val collection: Collection<Int> = setOf(1, 2, 3, 4)
    println(collection.windowed(2))
    println(collection.windowed(3, 2, true))

    val set = setOf(4, 5, 6)
    println(set.windowed(2))
}

private fun caseCollectionWindowedTransformEdgeCases() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.windowed(3, 2, true) { window -> window.size })
    println(list.windowed(3, 2, false) { window -> window.joinToString("-") })
}

private fun caseCollectionWindowedNamedArgumentsAndCallableValues() {
    val numbers: Iterable<Int> = listOf(1, 2, 3, 4, 5)
    val offset = 10
    val transform: (List<Int>) -> Int = { window -> window.sum() + offset }

    println(numbers.windowed(size = 3, partialWindows = true) { window ->
        window.sum() + offset
    })
    println(numbers.windowed(size = 3, step = 2, partialWindows = true) { window ->
        window.sum() + offset
    })
    printTransformedWindows(numbers, transform)
    println(numbers.windowed(size = 3) { window -> window.sum() })
    println(numbers.windowed(size = 3, transform = transform))
}

fun printTransformedWindows(numbers: Iterable<Int>, transform: (List<Int>) -> Int) {
    println(numbers.windowed(3, 1, false, transform))
}

private fun caseWindowChunkTransformBooleanCharTag() {
    val numbers = listOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)
    println(numbers.chunked(3) { chunk -> chunk.map { it % 2 == 0 } })
    println(numbers.chunked(3) { it.size == 3 })
    println(numbers.windowed(3) { it.sum() > 10 })
    println(listOf(1, 3, 2).zipWithNext { a, b -> a < b })
    println(listOf(1, 2, 3).zip(listOf(3, 2, 1)) { a, b -> a < b })
    println(listOf('a', 'b', 'c').windowed(2) { it[1] })
    println(numbers.asSequence().chunked(3) { it.size == 3 }.toList())
    val pred: (List<Int>) -> Boolean = { it.size == 2 }
    println(listOf(1, 2, 3, 4).chunked(2, pred))
}

private fun caseCollectionZipWithNextOverloads() {
    val values = listOf(1, 3, 6, 10)
    println(values.zipWithNext())
    println(values.zipWithNext { left, right -> right - left })
    println(listOf(1).zipWithNext())
    for (count in 0..3) {
        for (failure in listOf("", "has:1", "next:1")) {
            val trace = mutableListOf<String>()
            val backing = listOf<Long?>(null, Long.MIN_VALUE, 7L)
            val source = object : Iterable<Long?> {
                override fun iterator(): Iterator<Long?> {
                    trace.add("iterator")
                    return object : Iterator<Long?> {
                        var index = 0
                        override fun hasNext(): Boolean {
                            val event = "has:$index"
                            trace.add(event)
                            if (failure == event) error(event)
                            return index < count
                        }
                        override fun next(): Long? {
                            val event = "next:$index"
                            trace.add(event)
                            if (failure == event) error(event)
                            return backing[index++]
                        }
                    }
                }
            }
            try {
                val pairs: List<Pair<Long?, Long?>> = source.zipWithNext()
                println(pairs)
            } catch (e: IllegalStateException) { println(e.message) }
            println(trace)
        }
    }
}

private fun caseCollectionZipWithNextRangeReceiver() {
    println((1..5).zipWithNext())
    println((1..4).zipWithNext { a, b -> a + b })
    println((4 downTo 1).zipWithNext())
    println((1..9 step 3).zipWithNext())
    println((1 until 5).zipWithNext())
    println(('a'..'d').zipWithNext())
    println((1L..4L).zipWithNext())
    println((5..5).zipWithNext())
    println((3..0).zipWithNext())
    println((1..3).zip(listOf("a", "b")))
}

private fun returnFromZipWithNext(values: List<Int>): Int {
    values.zipWithNext { _, second ->
        if (second == 2) return 37
        second
    }
    return 0
}

private fun caseCollectionZipWithNextNonLocalReturn() {
    println(returnFromZipWithNext(listOf(1, 2, 3)))
}

private fun case_list_windowed_transform() {
    val values = listOf(1, 2, 3, 4, 5)
    println(values.windowed(3) { it.sum() })
    println(values.windowed(2, 2) { it.joinToString("-") })
    println(values.windowed(3, 2, true) { it.size })
}

private fun case_list_zip_unzip() {
    val left = listOf(1, 2, 3)
    val right = listOf("a", "b")
    val zipped = left.zip(right)
    println(zipped)
    println(zipped.unzip())
}

private fun case_list_zipwithnext_orempty() {
    // --- List.zipWithNext() ---
    val nums = listOf(1, 2, 3, 4, 5)
    println(nums.zipWithNext())

    // Single-element list
    val single = listOf(42)
    println(single.zipWithNext())

    // --- List.zipWithNext(transform) ---
    val diffs = nums.zipWithNext { a, b -> b - a }
    println(diffs)

    val words = listOf("a", "b", "c")
    val concat = words.zipWithNext { a, b -> a + b }
    println(concat)

    // --- List?.orEmpty() ---
    val nullList: List<Int>? = null
    println(nullList.orEmpty())
    println(nullList.orEmpty().size)

    val nonNullList: List<Int>? = listOf(1, 2, 3)
    println(nonNullList.orEmpty())
    println(nonNullList.orEmpty().size)

    // --- Map?.orEmpty() ---
    val nullMap: Map<String, Int>? = null
    println(nullMap.orEmpty())
    println(nullMap.orEmpty().size)

    val nonNullMap: Map<String, Int>? = mapOf("a" to 1)
    println(nonNullMap.orEmpty())
    println(nonNullMap.orEmpty().size)
    println(nullMap.orEmpty() === emptyMap<String, Int>())
    println(nonNullMap.orEmpty() === nonNullMap)

    // --- String?.orEmpty() ---
    val nullStr: String? = null
    println(nullStr.orEmpty())
    println(nullStr.orEmpty().length)

    val nonNullStr: String? = "hello"
    println(nonNullStr.orEmpty())
    println(nonNullStr.orEmpty().length)
}

private fun case_stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n() {
    val deque = ArrayDeque<Int>()
    println(deque.isEmpty())
    println(deque.add(1))
    deque.add(1, 2)
    deque.add(0, 0)
    deque.add(deque.size, 3)
    println(deque)

    println(deque.addAll(listOf(7, 8)))
    println(deque.addAll(2, listOf(4, 5)))
    println(deque)
    println(deque.contains(5))
    println(deque.contains(9))
    println(5 in deque)
    println(9 !in deque)
    println(deque.indexOf(7))
    deque.addLast(7)
    println(deque.lastIndexOf(7))

    println(deque.remove(4))
    println(deque.remove(9))
    println(deque.removeAt(0))
    println(deque.removeAt(deque.size - 1))
    println(deque.set(1, 40))
    println(deque.set(1, 41))
    deque[1] = 42
    println(deque[1])
    println(deque)
    println(deque.removeAll(listOf(40, 7)))
    println(deque)
    println(deque.retainAll(listOf(2, 3, 8)))
    println(deque)

    val array = deque.toArray()
    println(array.size)
    println(array[0])
    println(array[array.size - 1])

    val destination = arrayOfNulls<Int?>(5)
    destination[0] = 99
    destination[1] = 98
    destination[2] = 97
    destination[3] = 96
    destination[4] = 95
    val returned = deque.toArray(destination)
    println(returned === destination)
    println(destination[0])
    println(destination[deque.size])

    val smallDestination = arrayOfNulls<Int?>(1)
    val smallResult = deque.toArray(smallDestination)
    println(smallResult === smallDestination)
    println(smallResult.size)
    println(smallResult[0])
    val exactDestination = arrayOfNulls<Int?>(deque.size)
    println(deque.toArray(exactDestination) === exactDestination)
    println(exactDestination.toList())
    val emptyDeque = ArrayDeque<Int?>()
    val oversizedEmptyDestination = arrayOf<Int?>(7, 8)
    println(emptyDeque.toArray(oversizedEmptyDestination) === oversizedEmptyDestination)
    println(oversizedEmptyDestination.toList())
    val zeroDestination = arrayOfNulls<Int?>(0)
    println(emptyDeque.toArray(zeroDestination) === zeroDestination)

    try {
        deque.add(-1, 0)
    } catch (e: IndexOutOfBoundsException) {
        println(e.message)
    }
    try {
        deque.removeAt(deque.size)
    } catch (e: IndexOutOfBoundsException) {
        println(e.message)
    }

    val wrapped = ArrayDeque<Int>()
    var wrappedIndex = 0
    while (wrappedIndex < 8) {
        wrapped.addLast(wrappedIndex)
        wrappedIndex += 1
    }
    wrappedIndex = 0
    while (wrappedIndex < 3) {
        wrapped.removeFirst()
        wrappedIndex += 1
    }
    wrappedIndex = 8
    while (wrappedIndex < 11) {
        wrapped.addLast(wrappedIndex)
        wrappedIndex += 1
    }
    wrapped.add(2, 99)
    println(wrapped)
    println(wrapped.removeAt(4))
    println(wrapped)

    val nullable = ArrayDeque<String?>()
    nullable.add(null)
    nullable.addLast("value")
    println(nullable.contains(null))
    println(nullable.indexOf(null))
    println(nullable.toArray()[0])
    val membership = ArrayDeque<Int?>(listOf(null, 1, null, 2, 1))
    println(membership.removeAll(listOf(null, 2)))
    println(membership)
    println(membership.removeAll(emptyList<Int?>()))
    println(membership.retainAll(listOf(1, null)))
    println(membership)
    println(membership.retainAll(emptyList<Int?>()))
    println(membership)
    println(membership.removeAll(listOf(null)))
    val selfMembership = ArrayDeque<Int?>(listOf(1, null, 2))
    println(selfMembership.retainAll(selfMembership))
    println(selfMembership)
    println(selfMembership.removeAll(selfMembership))
    println(selfMembership)

    deque.clear()
    println(deque.isEmpty())
    println(deque.removeFirstOrNull())
    println(deque.removeLastOrNull())
}

private fun caseBundledArrayDequeEndpoints() {
    println("[bundled_arraydeque_endpoints]")
    val deque = ArrayDeque<Int>()
    println(deque.isEmpty())
    deque.addLast(2)
    deque.addFirst(1)
    deque.addLast(3)
    println(deque.size)
    println(deque.first())
    println(deque.last())
    println(deque[1])
    println(deque)
    println(deque.removeFirst())
    println(deque.removeLast())
    println(deque)
    try {
        ArrayDeque<Int>().first()
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        deque[5]
    } catch (e: IndexOutOfBoundsException) {
        println(e.message)
    }
}

private fun case_stdlib_kotlin_collections_ArrayDeque_n_n() {
    val copied = ArrayDeque(listOf(1, 2, 3))
    println(copied.size)
    println(copied.first())
    println(copied.last())

    val sized = ArrayDeque<Int>(4)
    sized.addLast(9)
    println(sized.size)
    println(sized.first())

    try {
        ArrayDeque<Int>(-1)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun case_stdlib_kotlin_collections_ArrayList_ArrayList_n() {
    val list = ArrayList<String?>()
    println(list.isEmpty())
    println(list.size)

    // Capacity hints are contract-only no-ops; the list stays usable.
    list.ensureCapacity(16)
    list.trimToSize()
    println(list.size)

    println(list.add("a"))
    list.add(0, "b")
    println(list.addAll(listOf("c", "d")))
    println(list.addAll(1, listOf("x")))
    println(list.size)
    println(list.toString())
    println(list)

    println(list.get(0))
    println(list[2])
    println(list.indexOf("d"))
    println(list.lastIndexOf("b"))
    println(list.indexOf("missing"))
    println(list.contains("x"))
    println(list.containsAll(listOf("b", "d")))

    println(list.set(0, "B"))
    println(list.removeAt(1))
    println(list.size)

    println(list.remove("d"))
    println(list.remove("missing"))
    println(list.removeAll(listOf("c")))
    list.add("z")
    println(list.retainAll(listOf("B", "a")))
    println(list.toString())

    // Structural equality/hashCode agree across list implementations.
    val same = ArrayList(list)
    println(list.equals(same))
    println(list == same)
    println(list.hashCode() == same.hashCode())
    val asMutable: MutableList<String?> = same
    println(list == asMutable)
    println(list.equals(hashSetOf("B", "a")))
    println(list.equals("not a list"))
    println(same.equals(same))

    val iter = list.iterator()
    println(iter.hasNext())
    println(iter.next())
    val listIter = list.listIterator()
    println(listIter.next())
    println(listIter.nextIndex())
    println(listIter.hasPrevious())
    println(listIter.previousIndex())
    println(listIter.previous())
    println(list.listIterator(1).next())

    val sub = list.subList(0, 1)
    println(sub.size)
    println(sub.get(0))

    list.clear()
    println(list.isEmpty())
    println(list.size)
}

private fun case_stdlib_kotlin_collections_HashMap_HashMap_n() {
    val map = HashMap<String, Int?>()
    println(map.isEmpty())
    println(map.size)
    println(map.put("a", 1))
    println(map.put("b", null))
    println(map.size)
    println(map.containsKey("b"))
    println(map.containsValue(null))
    println(map.containsValue(1))
    println(map["a"])
    println(map.remove("a"))
    println(map.remove("missing"))
    map.put("n", 1)
    println(map.keys.toList().joinToString(","))
    println(map.values.toList().joinToString(","))
    println(map.entries.toList().joinToString(";") { "${it.key}=${it.value}" })

    val copy = HashMap(map)
    println(map == copy)
    println(copy == map)
    println(map.hashCode() == copy.hashCode())
    println(map is Map<*, *>)
    println(map is MutableMap<*, *>)
    println(map.toString())

    val additional = HashMap<String, Int?>()
    additional.put("c", 3)
    map.putAll(additional)
    println(map.size)
    map.clear()
    println(map.isEmpty())
}

private fun caseLinkedSetFactoryMutability() {
    val set = linkedSetOf(1, 2, 2)
    println(set)
    println(set.add(3))
    println(set)

    val empty = linkedSetOf<String>()
    empty.add("x")
    println(empty)
}

private class staticSetDiffCustomSet : LinkedHashSet<Int>() {
    override val size: Int
        get() = 42
    override fun contains(element: Int): Boolean = true
}
private class staticSetDiffPlainHashSet : HashSet<Int>()

private fun staticSetDiffProbeLinked(value: LinkedHashSet<Int>) {
    println(value.size)
    println(value.contains(999))
}
private fun staticSetDiffProbeHash(value: HashSet<Int>) {
    println(value.size)
    println(value.contains(999))
}
private fun staticSetDiffProbeMutable(value: MutableSet<Int>) {
    println(value.size)
    println(value.contains(999))
}

private fun caseSetOverrideViaStaticSupertypes() {
    val custom = staticSetDiffCustomSet()
    staticSetDiffProbeLinked(custom)
    staticSetDiffProbeHash(custom)
    staticSetDiffProbeMutable(custom)

    val plainHash = staticSetDiffPlainHashSet()
    plainHash.add(1)
    staticSetDiffProbeHash(plainHash)

    val linked: LinkedHashSet<Int> = LinkedHashSet()
    linked.add(1)
    println(linked.size)
    println(linked.contains(1))

    val hash: HashSet<Int> = HashSet()
    hash.add(1)
    println(hash.size)
    println(hash.contains(1))

    val mutable: MutableSet<Int> = mutableSetOf(1)
    println(mutable.size)
    println(mutable.contains(1))
}

private fun case_stdlib_kotlin_collections_HashSet_HashSet_n() {
    val set = HashSet<String?>()
    println(set.isEmpty())
    println(set.size)
    println(set.add("a"))
    println(set.add("b"))
    println(set.add("a"))
    println(set.size)
    println(set.contains("a"))
    println(set.contains("c"))
    println(set.add(null))
    println(set.contains(null))

    val copy = HashSet(set)
    println(copy.size)
    println(copy == set)

    println(set.remove("b"))
    println(set.remove("missing"))
    println(set.size)

    val extra = HashSet<String?>()
    extra.add("x")
    extra.add("a")
    println(set.addAll(extra))
    println(set.addAll(extra))
    println(set.size)

    println(set.removeAll(listOf("x", "nope")))
    println(set.size)
    println(set.retainAll(listOf("a", null)))
    println(set.size)

    // HashSet iteration order is implementation-defined; sort for a stable oracle.
    val sorted = set.toList().sortedBy { it ?: "" }
    println(sorted.joinToString(","))

    val iter = set.iterator()
    var iterated = 0
    while (iter.hasNext()) {
        iter.next()
        iterated += 1
    }
    println(iterated)

    val viaInterface: MutableSet<String?> = set
    println(viaInterface.isEmpty())

    set.clear()
    println(set.isEmpty())
    println(set.size)
    println(set.isEmpty() && set.size == 0)
}

private class HashSetSizeSource(
    private val advertised: Int,
    private val values: List<Int?>,
    private val trace: MutableList<String>,
    private val failSize: Boolean,
    private val failNext: Boolean
) : AbstractCollection<Int?>() {
    override val size: Int get() {
        trace.add("size")
        if (failSize) throw IllegalStateException("size-stop")
        return advertised
    }
    override fun iterator(): Iterator<Int?> {
        trace.add("iterator")
        val cursor = values.iterator()
        return object : Iterator<Int?> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("has:$index")
                return cursor.hasNext()
            }
            override fun next(): Int? {
                trace.add("next:$index")
                if (failNext && index == 1) throw IllegalStateException("next-stop")
                index += 1
                return cursor.next()
            }
        }
    }
}

private fun caseIterableHashSetCapacityDispatch() {
    for (advertised in listOf(-1, 0, 1, 2, 12, 64)) {
        for (failSize in listOf(false, true)) {
            for (failNext in listOf(false, true)) {
                val trace = mutableListOf<String>()
                val source: Iterable<Int?> = HashSetSizeSource(
                    advertised, listOf(1, null, 2, 1), trace, failSize, failNext
                )
                try {
                    val result: HashSet<Int?> = source.toHashSet()
                    println("${result.size}:${result.contains(null)}:${result.contains(1)}:${result.contains(2)}:${result.contains(3)}")
                } catch (e: IllegalArgumentException) {
                    // Capacity diagnostic wording is platform-specific.
                    println("IllegalArgumentException")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace)
            }
        }
    }
    val trace = mutableListOf<String>()
    val source: Iterable<Int?> = object : Iterable<Int?> {
        override fun iterator(): Iterator<Int?> {
            trace.add("iterator")
            return listOf(1, null, 1).iterator()
        }
    }
    val result: HashSet<Int?> = source.toHashSet()
    println("${result.size}:${result.contains(null)}:${result.contains(1)}:${result.contains(2)}")
    println(trace)
}

private fun case_stdlib_kotlin_collections_HashSet_n_n() {
    val empty = HashSet<String>()
    println(empty.isEmpty())
    val sized = HashSet<String>(4)
    println(sized.add("one"))
    println(sized.contains("one"))
    val copied = HashSet(listOf("a", "b", "a"))
    println(copied.size)
    val tuned = HashSet<Int>(2, 0.5f)
    println(tuned.add(5))
    println(tuned.contains(5))
    try {
        HashSet<Int>(-1)
        println("unexpected capacity")
    } catch (e: IllegalArgumentException) {
        println("capacity rejected")
    }
    try {
        HashSet<Int>(2, 0.0f)
        println("unexpected load factor")
    } catch (e: IllegalArgumentException) {
        println("load factor rejected")
    }
}

private fun caseCodegenSetSortedByDirectCall() {
    val m = mapOf("b" to "2", "a" to "1")
    val sorted = m.entries.sortedBy { it.key }
    println(sorted.joinToString(",") { "${it.key}=${it.value}" })
}

private data class SafeSetSortChainHolder(val options: Map<String, String>)

private fun caseCodegenSetSortedByThroughSafeCallChain() {
    val holder: SafeSetSortChainHolder? = SafeSetSortChainHolder(mapOf("b" to "2", "a" to "1"))
    val sorted = holder?.options?.entries?.sortedBy { it.key }
    if (sorted != null) {
        println(sorted.joinToString(",") { "${it.key}=${it.value}" })
    } else {
        println("null")
    }
}

private data class SafeSetSortLetHolder(val options: Map<String, String>)

private fun caseCodegenSetSortedByInsideSafeCallLet() {
    val holder: SafeSetSortLetHolder? = SafeSetSortLetHolder(mapOf("b" to "2", "a" to "1"))
    val summary = holder?.options?.entries?.let { entries ->
        entries.sortedBy { it.key }.joinToString(",") { "${it.key}=${it.value}" }
    }
    println("options=$summary")
}

private fun case_stdlib_kotlin_collections_IndexedValue_IndexedValue_n() {
    val entry: IndexedValue<String> = IndexedValue(7, "x")
    println(entry.index)
    println(entry.value)
    println(entry.component1())
    println(entry.component2())
    println(entry.copy())
    println(entry.copy(index = 8))
    println(entry.copy(value = "y"))
    println(entry == IndexedValue(7, "x"))
    println(entry.hashCode() == IndexedValue(7, "x").hashCode())
    println(entry.toString())
}

private fun indexedText(x: IndexedValue<String>) {
    println(x.component1())
    println(x.component2().length)
    println(x.value[0].code)
    println(x.value[2].code)
    println(x.value == x.component2())
    println(x.hashCode())
}

private fun indexedAny(x: IndexedValue<*>) {
    println(x)
    println(x.value is Char)
    println(x.component2() is Int)
}

private fun caseIndexedPayloads() {
    val text = "\uD800A\uDC00\u0000"
    indexedText(listOf(text).withIndex().iterator().next())
    indexedText(sequenceOf(text).withIndex().iterator().next())
    val letter = listOf('A').withIndex().iterator().next()
    val number = listOf(65).withIndex().iterator().next()
    indexedAny(letter)
    indexedAny(number)
    println((letter as Any) == number)
    println(letter == IndexedValue(0, 'A'))
    println(letter.value.code)
    println(letter.component2().code)
    val signed = sequenceOf(-0.0).withIndex().iterator().next()
    println(signed)
    println(signed.hashCode())
    println(signed == IndexedValue(0, 0.0))
    val minimum = listOf(Long.MIN_VALUE).withIndex().iterator().next()
    println(minimum)
    println(minimum.hashCode())
    val absent = listOf<String?>(null).withIndex().iterator().next()
    println(absent)
    println(absent.component2() == null)
}

private fun caseBundledIterableIndexedZip() {
    println("[bundled_iterable_indexed_zip]")
    val values = listOf("a", "b").withIndex()
    println(values.toList())
    println(values.zip(listOf("a", "b")).toList())
}

private class ZipPullOrderIterator(
    private val values: Array<Int>,
    private val cursor: Array<Int>
) : Iterator<Int> {
    override fun hasNext(): Boolean = cursor[0] < values.size

    override fun next(): Int {
        if (!hasNext()) throw NoSuchElementException()
        val value = values[cursor[0]]
        cursor[0] = cursor[0] + 1
        return value
    }
}

private class ZipPullOrderIterable(
    private val values: Array<Int>,
    private val cursor: Array<Int>,
    private val iteratorCalls: Array<Int>
) : Iterable<Int> {
    override fun iterator(): Iterator<Int> {
        if (iteratorCalls[0] != 0) throw IllegalStateException("iterator called twice")
        iteratorCalls[0] = iteratorCalls[0] + 1
        return ZipPullOrderIterator(values, cursor)
    }
}

private fun caseBundledIterableZipPullOrder() {
    println("[bundled_iterable_zip_pull_order]")
    val emptyPairCursor = arrayOf(0)
    val emptyPairIteratorCalls = arrayOf(0)
    val emptyPairSource = ZipPullOrderIterable(arrayOf(10, 11), emptyPairCursor, emptyPairIteratorCalls)
    println(emptyPairSource.zip(emptyArray<String>()))
    println("empty-pair:${emptyPairCursor[0]}:${emptyPairIteratorCalls[0]}")

    val emptyTransformCursor = arrayOf(0)
    val emptyTransformIteratorCalls = arrayOf(0)
    var emptyTransformCalls = 0
    val emptyTransformSource = ZipPullOrderIterable(arrayOf(12, 13), emptyTransformCursor, emptyTransformIteratorCalls)
    println(emptyTransformSource.zip(emptyArray<String>()) { left, right ->
        emptyTransformCalls = emptyTransformCalls + 1
        "$left$right"
    })
    println("empty-transform:${emptyTransformCursor[0]}:${emptyTransformIteratorCalls[0]}:$emptyTransformCalls")

    val shortCursor = arrayOf(0)
    val shortIteratorCalls = arrayOf(0)
    val shortSource = ZipPullOrderIterable(arrayOf(14), shortCursor, shortIteratorCalls)
    println(shortSource.zip(arrayOf("s", "t")))
    println("short:${shortCursor[0]}:${shortIteratorCalls[0]}")

    val pairCursor = arrayOf(0)
    val pairIteratorCalls = arrayOf(0)
    val pairSource = ZipPullOrderIterable(arrayOf(1, 2, 3), pairCursor, pairIteratorCalls)
    println(pairSource.zip(arrayOf<String?>("a", null)))
    println("pair:${pairCursor[0]}:${pairIteratorCalls[0]}")

    val transformCursor = arrayOf(0)
    val transformIteratorCalls = arrayOf(0)
    var transformCalls = 0
    val transformSource = ZipPullOrderIterable(arrayOf(4, 5, 6), transformCursor, transformIteratorCalls)
    println(transformSource.zip(arrayOf("x", "y")) { left, right ->
        transformCalls = transformCalls + 1
        "$left$right"
    })
    println("transform:${transformCursor[0]}:${transformIteratorCalls[0]}:$transformCalls")

    val exceptionCursor = arrayOf(0)
    val exceptionIteratorCalls = arrayOf(0)
    var exceptionCalls = 0
    try {
        ZipPullOrderIterable(arrayOf(7, 8, 9), exceptionCursor, exceptionIteratorCalls)
            .zip(arrayOf("p", "q", "r")) { left, right ->
                exceptionCalls = exceptionCalls + 1
                if (left == 8) throw IllegalStateException("stop")
                "$left$right"
            }
    } catch (e: IllegalStateException) {
        println("exception:${exceptionCursor[0]}:${exceptionIteratorCalls[0]}:$exceptionCalls")
    }
}

private fun case_stdlib_kotlin_collections_Iterable_minus() {
    val values: Iterable<Int> = listOf(1, 2, 2, 3, 4)
    println(values.minus(sequenceOf(2, 4)))
    println(values.minus(arrayOf(2, 4)))
    println(values.minus(2))
    println(values.minus(listOf(2, 4)))
    println(values)

    val nullable: Iterable<String?> = listOf("x", null, "x", "y")
    val nullableArray: Array<out String?> = arrayOf(null)
    val nullableSequence: Sequence<String?> = sequenceOf("x", null)
    println(nullable.minus(nullableArray))
    println(nullable.minus(nullableSequence))

    val emptyArrayOf: Array<Int> = emptyArray()
    println(emptyArray<Int>().let { values.minus(it) })
    println(values.minus(emptySequence<Int>()))
    println(values.minus(emptyArrayOf))

    fun arrayIsEmptyBranch(elements: Array<out Int>): Int {
        return if (elements.isEmpty()) 1 else 2
    }
    println(arrayIsEmptyBranch(arrayOf(1)))
    println(arrayIsEmptyBranch(emptyArray<Int>()))
}

// KSP-1001: List-specific overloads must preserve the Kotlin stdlib return
// type while keeping the generic Iterable overload available.
private fun case_stdlib_kotlin_collections_List_n() {
    val values: List<String?> = listOf("a", "b")
    val checked: List<String> = values.requireNoNulls()
    println(checked)

    val iterable: Iterable<String?> = listOf("x", "y")
    val iterableChecked: Iterable<String> = iterable.requireNoNulls()
    println(iterableChecked)

    val indexed = listOf(0, 1, 2, 3)
    println(indexed.slice(1..2))
    println(indexed.slice(listOf(3, 1, 3)))

    try {
        listOf<String?>("a", null).requireNoNulls()
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("null")
    }
}

private fun case_migrated_mutable_map_basic_mutations() {
    val map = mutableMapOf("a" to 1)
    map["b"] = 2
    println(map)
    println(map.containsKey("a"))
    println(map.put("a", 3))
    println(map)
    println(map.remove("b"))
    println(map)
    println(map.getOrPut("a") { 7 })
    println(map.getOrPut("c") { 7 })
    println(map)
    println(emptyMap<String, Int>().isEmpty())
}

private fun case_migrated_mutable_map_get_or_put_existing_double() {
    val fromPairs = mutableMapOf("pair" to 2.5)
    println(fromPairs.getOrPut("pair") { 9.5 })

    val fromAssignment = mutableMapOf<String, Double>()
    fromAssignment["assigned"] = 3.25
    println(fromAssignment.getOrPut("assigned") { 9.5 })
}

private fun case_migrated_mutable_map_entry_set_value() {
    val map = mutableMapOf("a" to 1, "b" to 2)
    val entry = map.entries.first()
    entry.setValue(99)
    println(map)
    println(map.values)
    println(map.entries)
    println(entry.value)
}

private fun case_migrated_linked_map_of_factory_mutations() {
    val map = linkedMapOf("a" to 1)
    map["b"] = 2
    println(map)
    println(map.put("a", 3))
    println(map)

    val empty = linkedMapOf<String, Int>()
    empty["z"] = 9
    println(empty)
}

private fun case_migrated_map_with_default_get_value() {
    val factor = 100
    val values = mapOf(1 to 10).withDefault { it * factor }
    println(values.getValue(1))
    println(values.getValue(2))
    println(values[2])
}

private fun caseMapGetOrDefaultKeyPresent() {
    val map = mapOf("a" to 1, "b" to 2)
    println(map.getOrDefault("a", 99))
    println(map.getOrDefault("b", 99))
}

private fun caseMapGetOrDefaultKeyAbsent() {
    val map = mapOf("a" to 1, "b" to 2)
    println(map.getOrDefault("z", 99))
}

private fun caseMapGetOrDefaultEmptyMap() {
    val empty = emptyMap<String, Int>()
    println(empty.getOrDefault("key", 42))
}

private fun lexicalMapAsSequenceControl(mutable: Map<Int, String?>): String {
    fun Map<Int, String?>.asSequence(tag: String): String = tag + ":" + size
    return mutable.asSequence("custom")
}

private class SequenceViewTraceMap(private val backing: MutableMap<Int, String?>) : Map<Int, String?> by backing {
    var reads: Int = 0
    override val entries: Set<Map.Entry<Int, String?>>
        get() {
            reads += 1
            return backing.entries
        }
}

private fun caseDeclaredMapSequenceEntryReads() {
    val backing: MutableMap<Int, String?> = linkedMapOf(7 to null)
    val source = SequenceViewTraceMap(backing)
    val sequence = source.asSequence()
    println(source.reads)
    backing[8] = "eight"
    val first = sequence.iterator()
    println("${first.next().key}:${first.next().value}")
    val second = sequence.iterator()
    println("${second.next().key}:${source.reads}")
    for (failEntries in listOf(false, true)) {
        val trace = StringBuilder()
        val live = linkedMapOf<Int, String?>(1 to null)
        var attempts = 0
        val captured: Set<Map.Entry<Int, String?>> = object : Set<Map.Entry<Int, String?>> by live.entries {
            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                trace.append("I;")
                attempts += 1
                if (attempts == 1) throw IllegalStateException("iterator")
                return live.entries.iterator()
            }
        }
        val observed: Map<Int, String?> = object : Map<Int, String?> by live {
            override val entries: Set<Map.Entry<Int, String?>>
                get() {
                    trace.append("E;")
                    if (failEntries) throw IllegalStateException("entries")
                    return captured
                }
        }
        try {
            val view = observed.asSequence()
            println(trace.toString())
            live[2] = "two"
            try { view.iterator() } catch (e: IllegalStateException) { println(e.message) }
            println(view.map { it.key to it.value }.toList())
            live[3] = null
            println(view.map { it.key to it.value }.toList())
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(trace.toString())
    }
}

private fun caseDeclaredMapAsSequence() {
    val mutable = linkedMapOf<Int, String?>(1 to "one")
    val map: Map<out Number, String?> = mutable
    val seq: Sequence<Map.Entry<Number, String?>> = map.asSequence()
    mutable[2] = null
    println(seq.map { it.key.toInt() to it.value }.toList())
    mutable[3] = "three"
    println(seq.map { it.key.toInt() to it.value }.toList())
    println(lexicalMapAsSequenceControl(mutable))
    val empty: Map<Int, String?> = emptyMap()
    println(empty.asSequence().toList())
    val absent: Map<out Number, String?>? = null
    println(absent?.asSequence()?.count())
    println(listOf(3, 7).asSequence().toList())
}

private fun caseMapFlatMapTransformsAllEntries() {
    val map = mapOf("a" to 1, "b" to 2)
    val result = map.flatMap { listOf("${it.key}:${it.value}") }
    println(result)
}

private fun caseMapFlatMapEmptyMap() {
    val empty = emptyMap<String, Int>()
    val result = empty.flatMap { listOf("${it.key}:${it.value}") }
    println(result)
    println(result.size)
}

private fun lexicalMapAsIterableControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.asIterable(tag: String): String = tag + ":" + size
    return source.asIterable("custom")
}

private fun caseDeclaredMapAsIterable() {
    val map = linkedMapOf<Int, String?>(1 to "one", 2 to null)
    val projected: Map<out Number, String?> = map
    val view: Iterable<Map.Entry<Number, String?>> = projected.asIterable()
    println(view.map { it.key.toInt() to it.value })
    map[3] = "three"
    println(view.map { it.key.toInt() })
    println(lexicalMapAsIterableControl(map))
    val empty: Map<out Number, String?> = emptyMap<Int, String?>()
    println(empty.asIterable().toList())
    val missing: Map<out Number, String?>? = null
    println(missing?.asIterable()?.toList())
    println(listOf(3, 7).asIterable().toList())
}

private fun caseMapMapNotNullFiltersNulls() {
    val map = mapOf("a" to 1, "b" to 2, "c" to 3)
    val result = map.mapNotNull { if (it.value > 1) "${it.key}:${it.value}" else null }
    println(result)
}

private fun case_projected_map_nullable_mapping() {
    val source: Map<out Number, String?> = linkedMapOf(7 to null, 8 to "eight", 9 to "n")
    val order = mutableListOf<Number>()
    val mapped: List<Int> = source.mapNotNull(transform = { order.add(it.key); it.value?.length })
    println(mapped)
    println(order)
    println(exit_map_nullable_mapping(source))
}

private fun exit_map_nullable_mapping(source: Map<out Number, String?>): String {
    source.mapNotNull { if (it.value == null) return "nonlocal:${it.key}"; it.value?.length }
    return "ordinary"
}

private fun caseMapMapNotNullEmptyMap() {
    val empty = emptyMap<String, Int>()
    val result = empty.mapNotNull { "${it.key}:${it.value}" }
    println(result)
}

private fun lexicalMapContainsControl(source: Map<Int, String?>): Boolean {
    fun Map<Int, String?>.contains(marker: Pair<String, Int>): Boolean = marker.second == size
    return source.contains("existing" to 2)
}

private fun caseDeclaredMapContains() {
    val raw = linkedMapOf<Int, String?>(2 to null, 7 to "seven")
    val projected: Map<out Number, String?> = raw
    println(projected.contains(key = 2))
    println(projected.contains(key = 9))
    println(7 in projected)
    println(4 !in projected)
    val nullable: Map<Number?, String?> = mapOf(null to null, 3 to "three")
    println(nullable.contains(key = null))
    println(nullable.contains(key = 3))
    val missing: Map<out Number, String?>? = null
    println(missing?.contains(key = 3))
    println(lexicalMapContainsControl(raw))
    println(listOf(2, 7).contains(7))
}

private fun lexicalMapMinusControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.minus(marker: Pair<Int, String>): String = marker.second + size
    return source.minus(7 to "local")
}

private fun caseDeclaredMapMinus() {
    val raw = linkedMapOf<Int, String?>(2 to null, 7 to "seven", 11 to "eleven")
    val projected: Map<out Number, String?> = raw
    val result: Map<Number, String?> = projected.minus(key = 7)
    println(result.entries.map { "${it.key}:${it.value}" })
    println((projected - 2).keys.toList())
    println(projected.minus(keys = listOf(2, 11)).keys.toList())
    println(projected.minus(keys = arrayOf<Number>(7, 11)).keys.toList())
    println(projected.minus(keys = sequenceOf<Number>(2, 7)).keys.toList())
    println(raw.keys.toList())
    val absent: Map<out Number, String?>? = null
    println(absent?.minus(key = 7))
    println(lexicalMapMinusControl(raw))
    println(listOf(2, 7, 11).minus(7))

    for (removed in listOf(1, 2, 9)) {
        for (failure in listOf("", "K1", "V1", "V2")) {
            val trace = mutableListOf<String>()
            val backing = linkedMapOf<Int, String?>(1 to null, 2 to "two", 3 to "three")
            val observed: Map<out Number, String?> = object : Map<Int, String?> by backing {
                override val entries: Set<Map.Entry<Int, String?>>
                    get() {
                        trace.add("E")
                        return object : Set<Map.Entry<Int, String?>> by backing.entries {
                            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                trace.add("I")
                                val source = backing.entries.iterator()
                                return object : Iterator<Map.Entry<Int, String?>> {
                                    override fun hasNext(): Boolean = source.hasNext()
                                    override fun next(): Map.Entry<Int, String?> {
                                        val entry = source.next()
                                        val id = entry.key
                                        return object : Map.Entry<Int, String?> {
                                            override val key: Int get() {
                                                trace.add("K$id")
                                                if (failure == "K$id") error(failure)
                                                return entry.key
                                            }
                                            override val value: String? get() {
                                                trace.add("V$id")
                                                if (failure == "V$id") error(failure)
                                                if (id == 1) backing[3] = "changed-in-getter"
                                                return entry.value
                                            }
                                            override fun equals(other: Any?): Boolean = entry == other
                                            override fun hashCode(): Int = entry.hashCode()
                                        }
                                    }
                                }
                            }
                        }
                    }
            }
            try {
                val copied: Map<Number, String?> = observed.minus(key = removed)
                backing[3] = "changed-after-copy"
                println(copied)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println("map-minus-single:$removed:$failure:$trace")
        }
    }
}

private fun lexicalMapPlusControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.plus(marker: String): String = marker + size
    return source.plus("local")
}

private fun caseDeclaredMapPlus() {
    val raw = linkedMapOf<Int, String?>(2 to null, 7 to "seven")
    val projected: Map<out Number, String?> = raw
    val result: Map<Number, String?> = projected.plus(pair = 7 to "updated")
    println(result.entries.map { "${it.key}:${it.value}" })
    println((projected + (9 to "nine")).keys.toList())
    println(projected.plus(map = mapOf<Number, String?>(7 to null, 9 to "nine")).values.toList())
    println(projected.plus(pairs = listOf(11 to "eleven")).keys.toList())
    println(projected.plus(pairs = arrayOf<Pair<Number, String?>>(11 to "eleven")).keys.toList())
    println(projected.plus(pairs = sequenceOf(11 to "eleven")).keys.toList())
    for (empty in listOf(false, true)) {
        for (fail in listOf(false, true)) {
            val trace = StringBuilder()
            val backing = mutableMapOf("existing" to 1)
            val rhsBacking: Map<String, Int> = if (empty) emptyMap() else linkedMapOf("a" to 2, "b" to 3)
            val rhs: Map<String, Int> = ObservedEntriesMap(rhsBacking, fail)
            val destination: MutableMap<String, Int> = object : MutableMap<String, Int> {
                override val size: Int get() = backing.size
                override val keys: MutableSet<String> get() = backing.keys
                override val values: MutableCollection<Int> get() = backing.values
                override val entries: MutableSet<MutableMap.MutableEntry<String, Int>> get() = backing.entries
                override fun isEmpty(): Boolean = backing.isEmpty()
                override fun containsKey(key: String): Boolean = backing.containsKey(key)
                override fun containsValue(value: Int): Boolean = backing.containsValue(value)
                override fun get(key: String): Int? = backing[key]
                override fun put(key: String, value: Int): Int? {
                    trace.append("P;")
                    return backing.put(key, value)
                }
                override fun putAll(from: Map<out String, Int>) {
                    trace.append("B;")
                    println(from === rhs)
                    if (fail) throw IllegalStateException("bulk")
                    backing.putAll(from)
                }
                override fun remove(key: String): Int? = backing.remove(key)
                override fun clear() { backing.clear() }
            }
            try {
                destination.plusAssign(rhs)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(trace.toString())
            println(backing)
        }
    }
    val assigned = linkedMapOf<String, Int?>("old" to 1, "replace" to 2)
    assigned.plusAssign(linkedMapOf("replace" to null, "new" to 3))
    println(assigned)
    println(raw.values.toList())
    val absent: Map<out Number, String?>? = null
    println(absent?.plus(pair = 7 to null))

    for (count in listOf(0, 2)) {
        for (failure in listOf("", "isEmpty", "entries")) {
            val trace = mutableListOf<String>()
            val backing = linkedMapOf<Int, String?>()
            if (count != 0) {
                backing[2] = null
                backing[7] = "seven"
            }
            val input: Map<out Number, String?> = object : Map<Int, String?> by backing {
                override fun isEmpty(): Boolean {
                    trace.add("empty")
                    if (failure == "isEmpty") error("isEmpty")
                    return backing.isEmpty()
                }
                override val entries: Set<Map.Entry<Int, String?>>
                    get() {
                        trace.add("entries")
                        if (failure == "entries") error("entries")
                        return backing.entries
                    }
            }
            try {
                val result: Map<Number, String?> = input.plus(pair = 7 to null)
                backing[7] = "changed"
                println(result)
                if (count == 0) {
                    fun addOutcome(map: Map<Number, String?>): String {
                        return try {
                            (map as MutableMap<Number, String?>)[9] = "extra"
                            "added"
                        } catch (_: UnsupportedOperationException) { "unsupported" }
                        catch (_: ClassCastException) { "cast" }
                    }
                    println(addOutcome(result) == addOutcome(mapOf<Number, String?>(7 to null)))
                }
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println("map-plus-pair:$count:$failure:$trace")
        }
    }
    println(lexicalMapPlusControl(raw))
    println(listOf(2, 7) + 11)

    for (count in listOf(0, 1)) {
        for (failure in listOf("", "S2", "E", "I", "H", "N")) {
            val backing = linkedMapOf<Int, String?>()
            if (count == 1) backing[7] = null
            val trace = mutableListOf<String>()
            var reads = 0
            val input: Map<out Number, String?> = object : Map<Int, String?> by backing {
                override val size: Int
                    get() {
                        reads++
                        trace.add("S$reads")
                        if (failure == "S2" && reads == 2) error("S2")
                        return backing.size
                    }
                override val entries: Set<Map.Entry<Int, String?>>
                    get() {
                        trace.add("E")
                        if (failure == "E") error("E")
                        return object : Set<Map.Entry<Int, String?>> by backing.entries {
                            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                trace.add("I")
                                if (failure == "I") error("I")
                                val iterator = backing.entries.iterator()
                                return object : Iterator<Map.Entry<Int, String?>> {
                                    override fun hasNext(): Boolean {
                                        trace.add("H")
                                        if (failure == "H") error("H")
                                        return iterator.hasNext()
                                    }
                                    override fun next(): Map.Entry<Int, String?> {
                                        trace.add("N")
                                        if (failure == "N") error("N")
                                        return iterator.next()
                                    }
                                }
                            }
                        }
                    }
            }
            try {
                val copy: Map<Number, String?> = input.toMap()
                backing[7] = "changed"
                println(copy)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println("map-tomap:$count:$failure:$trace")
        }
    }
    val large = linkedMapOf<Int, String?>(7 to null, 2 to "two")
    val largeCopy = large.toMap()
    large[7] = "changed"
    println(largeCopy)
}

private fun lexicalMapToListControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.toList(marker: String): String = marker + size
    return source.toList("local")
}

private fun caseDeclaredMapToList() {
    val input = linkedMapOf<Int, String?>(7 to "seven", 2 to null)
    val projected: Map<out Number, String?> = input
    val snapshot: List<Pair<Number, String?>> = projected.toList()
    input[11] = "eleven"
    println(snapshot)
    println(projected.toList())
    val optional: Map<out Number, String?>? = null
    println(optional?.toList())
    println(emptyMap<Int, String>().toList())
    for (empty in listOf(false, true)) {
        for (failure in 0..2) {
            // The ordinary successful nonempty conversions above remain unchanged.
            if (!empty && failure == 0) continue
            val trace = StringBuilder()
            val backing: Map<Int, String?> = if (empty) emptyMap() else linkedMapOf(1 to null, 2 to "two")
            val observed: Map<Int, String?> = object : Map<Int, String?> by backing {
                override val size: Int get() {
                    trace.append("S;")
                    if (failure == 1) throw IllegalStateException("toList size")
                    return backing.size
                }
                override val entries: Set<Map.Entry<Int, String?>> get() {
                    trace.append("E;")
                    if (failure == 2) throw IllegalStateException("toList entries")
                    return backing.entries
                }
            }
            try {
                println(observed.toList())
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(trace.toString())
        }
    }

    for (count in listOf(0, 1, 2)) {
        for (failure in listOf("", "H2", "N2", "K1", "V1")) {
            val backing = linkedMapOf<Int, String?>()
            for (key in 1..count) backing[key] = if (key == 1) null else "two"
            val trace = mutableListOf<String>()
            val observed: Map<Int, String?> = object : Map<Int, String?> by backing {
                override val entries: Set<Map.Entry<Int, String?>>
                    get() {
                        trace.add("E")
                        return object : Set<Map.Entry<Int, String?>> by backing.entries {
                            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                trace.add("I")
                                val iterator = backing.entries.iterator()
                                var probes = 0
                                var pulled = 0
                                fun event(label: String) {
                                    trace.add(label)
                                    if (label == failure) error(label)
                                }
                                return object : Iterator<Map.Entry<Int, String?>> {
                                    override fun hasNext(): Boolean {
                                        probes++
                                        event("H$probes")
                                        return iterator.hasNext()
                                    }
                                    override fun next(): Map.Entry<Int, String?> {
                                        pulled++
                                        val position = pulled
                                        event("N$position")
                                        val entry = iterator.next()
                                        return object : Map.Entry<Int, String?> {
                                            override val key: Int get() { event("K$position"); return entry.key }
                                            override val value: String? get() { event("V$position"); return entry.value }
                                            override fun equals(other: Any?): Boolean = entry == other
                                            override fun hashCode(): Int = entry.hashCode()
                                        }
                                    }
                                }
                            }
                        }
                    }
            }
            try {
                val result: List<Pair<Int, String?>> = observed.toList()
                if (count > 0) backing[1] = "changed"
                println(result)
                if (count == 1) {
                    fun addOutcome(values: List<Pair<Int, String?>>): String {
                        return try {
                            (values as MutableList<Pair<Int, String?>>).add(9 to "extra")
                            "added"
                        } catch (_: UnsupportedOperationException) { "unsupported" }
                        catch (_: ClassCastException) { "cast" }
                    }
                    println(addOutcome(result) == addOutcome(listOf(1 to null)))
                }
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            // Larger allocation/size probing remains a separate verification scope.
            println("map-tolist-cursor:$count:$failure:$trace")
        }
    }
    println(lexicalMapToListControl(input))
    println(listOf(2, 7).toList())
}

private fun lexicalMapGetValueControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.getValue(marker: Pair<Int, String>): String = marker.second + size
    return source.getValue(7 to "local")
}

private fun caseDeclaredMapGetValue() {
    val input = linkedMapOf<Int, String?>(7 to "seven", 2 to null)
    val result: String? = input.getValue(key = 7)
    println(result)
    println(input.getValue(key = 2))
    val optional: Map<Int, String?>? = null
    println(optional?.getValue(key = 7))
    try {
        input.getValue(key = 9)
    } catch (failure: NoSuchElementException) {
        println(failure.message)
    }
    val defaulted: Map<Int, String?> = input.withDefault { key -> "default:" + key }
    println(defaulted.getValue(key = 9))
    println(defaulted.getValue(key = 2))
    println(lexicalMapGetValueControl(input))
}

private fun lexicalMapGetOrDefaultControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.getOrDefault(marker: Pair<Int, String>): String = marker.second + size
    return source.getOrDefault(7 to "local")
}

private fun caseDeclaredMapGetOrDefault() {
    val input: Map<Int, String?> = linkedMapOf(7 to "seven", 2 to null)
    var evaluations = 0
    fun fallback(): String { evaluations += 1; return "fallback" }
    println(input.getOrDefault(7, fallback()))
    println(input.getOrDefault(2, fallback()))
    println(input.getOrDefault(9, fallback()))
    val optional: Map<Int, String?>? = null
    println(optional?.getOrDefault(7, fallback()))
    println(evaluations)
    println(lexicalMapGetOrDefaultControl(input))
    println(Result.success("original").getOrDefault("fallback"))
}

private fun lexicalMapContainsKeyControl(source: Map<Int, String?>): Boolean {
    fun Map<Int, String?>.containsKey(marker: Pair<String, Int>): Boolean = marker.second == size
    return source.containsKey("local" to 2)
}

private fun caseDeclaredMapContainsKey() {
    val raw = linkedMapOf<Int, String?>(2 to null, 7 to "seven")
    val projected: Map<out Number, String?> = raw
    println(projected.containsKey(key = 2))
    println(projected.containsKey(key = 9))
    val nullable: Map<Number?, String?> = mapOf(null to null, 3 to "three")
    println(nullable.containsKey(key = null))
    val missing: Map<Int, String?>? = null
    println(missing?.containsKey(key = 3))
    println(lexicalMapContainsKeyControl(raw))
    println(raw.containsValue("seven"))
}

private fun lexicalMapGetOrElseControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.getOrElse(marker: Pair<Int, String>): String = marker.second + size
    return source.getOrElse(7 to "local")
}

private fun caseDeclaredMapGetOrElse() {
    val input: Map<Int, String?> = linkedMapOf(7 to "seven", 2 to null)
    var evaluations = 0
    fun fallback(): String { evaluations += 1; return "fallback" }
    println(input.getOrElse(key = 7, defaultValue = ::fallback))
    println(input.getOrElse(defaultValue = { fallback() }, key = 2))
    println(input.getOrElse(9) { fallback() })
    val optional: Map<Int, String?>? = null
    println(optional?.getOrElse(7) { fallback() })
    println(evaluations)
    println(lexicalMapGetOrElseControl(input))
    println(listOf(2, 7).getOrElse(5) { it + 1 })
}

private fun lexicalMutableMapGetOrPutControl(source: MutableMap<Int, String?>): String {
    fun MutableMap<Int, String?>.getOrPut(marker: Pair<Int, String>): String = marker.second + size
    return source.getOrPut(7 to "local")
}

private fun caseDeclaredMapGetOrPut() {
    val input = linkedMapOf<Int, String?>(7 to "seven", 2 to null)
    var evaluations = 0
    fun fallback(): String { evaluations += 1; return "fallback" }
    println(input.getOrPut(key = 7, defaultValue = ::fallback))
    println(input.getOrPut(defaultValue = { fallback() }, key = 2))
    println(input.getOrPut(9) { fallback() })
    println(input.getOrPut(9) { "unused" })
    val optional: MutableMap<Int, String?>? = null
    println(optional?.getOrPut(7) { fallback() })
    println(evaluations)
    println(input.values.toList())
    println(lexicalMutableMapGetOrPutControl(input))
}

private fun lexicalMutableMapPutAllControl(source: MutableMap<Number, Any?>): String {
    fun MutableMap<Number, Any?>.putAll(marker: String): String = marker + size
    return source.putAll("local")
}

private fun caseDeclaredMapPutAll() {
    val input = linkedMapOf<Number, Any?>(7 to "seven", 2 to null)
    val projected: MutableMap<in Int, in String?> = input
    projected.putAll(from = mapOf(2 to "updated", 9 to "nine"))
    projected.putAll(pairs = listOf(5 to "five", 7 to "changed"))
    projected.putAll(pairs = sequenceOf(8 to null))
    projected.putAll(pairs = arrayOf(3 to "three"))
    val optional: MutableMap<in Int, in String?>? = null
    println(optional?.putAll(pairs = listOf(13 to "irrelevant")))
    println(input.entries.map { "${it.key}:${it.value}" })
    println(lexicalMutableMapPutAllControl(input))
}

private fun lexicalMapFilterControl(source: Map<Int, String?>): String {
    fun Map<Int, String?>.filter(marker: Pair<Int, String>): String = marker.second + size
    return source.filter(7 to "local")
}

private fun caseDeclaredMapFilter() {
    val raw = linkedMapOf<Int, String?>(7 to "seven", 2 to null, 9 to "nine")
    val projected: Map<out Number, String?> = raw
    val seen = mutableListOf<Number>()
    val filtered: Map<Number, String?> = projected.filter(predicate = { entry ->
        seen.add(entry.key)
        entry.key != 7
    })
    println(filtered.entries.map { "${it.key}:${it.value}" })
    println(seen)
    println(raw.keys.toList())
    val predicate: (Map.Entry<Int, String?>) -> Boolean = { it.value == null }
    println(raw.filter(predicate).keys.toList())
    val missing: Map<Int, String?>? = null
    println(missing?.filter(predicate))
    println(lexicalMapFilterControl(raw))
    println(listOf(2, 7, 9).filter { it > 2 })
    println(sequenceOf(2, 7, 9).filter { it > 2 }.toList())

    for (negated in listOf(false, true)) {
        for (failure in listOf("", "P2", "V1", "V2")) {
            val trace = mutableListOf<String>()
            val backing = linkedMapOf<Int, String?>(1 to null, 2 to "two", 3 to "three")
            val source: Map<Int, String?> = object : Map<Int, String?> by backing {
                override val entries: Set<Map.Entry<Int, String?>>
                    get() {
                        trace.add("E")
                        return object : Set<Map.Entry<Int, String?>> by backing.entries {
                            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                trace.add("I")
                                val iterator = backing.entries.iterator()
                                return object : Iterator<Map.Entry<Int, String?>> {
                                    override fun hasNext(): Boolean = iterator.hasNext()
                                    override fun next(): Map.Entry<Int, String?> {
                                        val entry = iterator.next()
                                        val id = entry.key
                                        return object : Map.Entry<Int, String?> {
                                            override val key: Int get() { trace.add("K$id"); return entry.key }
                                            override val value: String? get() {
                                                trace.add("V$id")
                                                if (failure == "V$id") error(failure)
                                                return entry.value
                                            }
                                            override fun equals(other: Any?): Boolean = entry == other
                                            override fun hashCode(): Int = entry.hashCode()
                                        }
                                    }
                                }
                            }
                        }
                    }
            }
            val select: (Map.Entry<Int, String?>) -> Boolean = { entry ->
                val key = entry.key
                trace.add("P$key")
                if (failure == "P$key") error(failure)
                if (key == 1) backing[1] = "changed-in-predicate"
                key % 2 == 1
            }
            try {
                val result = if (negated) source.filterNot(select) else source.filter(select)
                backing[1] = "changed-after-copy"
                println(result)
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println("map-filter-result:$negated:$failure:$trace")
        }
    }
    fun filterNonlocal(negated: Boolean): String {
        val input = linkedMapOf<Int, String?>(1 to "first", 2 to null, 3 to "tail")
        if (negated) input.filterNot { entry ->
            if (entry.value == null) return "map-filterNot-nonlocal"
            false
        } else input.filter { entry ->
            if (entry.value == null) return "map-filter-nonlocal"
            true
        }
        return "missed"
    }
    println(filterNonlocal(false))
    println(filterNonlocal(true))
}

private fun lexicalIteratorChoice(values: Map<Int, String?>): Int {
    fun Map<Int, String?>.iterator(): Iterator<Int> = listOf(size).iterator()
    return values.iterator().next()
}

private fun caseDeclaredMapIterator() {
    val input = linkedMapOf<Int, String?>(7 to "seven", 2 to null, 9 to "nine")
    val view: Map<out Number, String?> = input
    val iterator: Iterator<Map.Entry<Number, String?>> = view.iterator()
    println(iterator.next().key)
    var count = 0
    for (entry in view) if (entry.value == null) count++
    println(count)
    val mutable: MutableIterator<MutableMap.MutableEntry<Int, String?>> = input.iterator()
    println(mutable.next().setValue("changed"))
    println(input.values.toList())
    val missing: Map<out Number, String?>? = null
    println(missing?.iterator())
    println((1..3).reduce { a, b -> a + b })
    println((1..3).reduceIndexed { index, acc, value -> acc + index * value })
    val iterable: Iterable<Int> = 1..3
    println(iterable.iterator().next())
    println(iterable.reduce { acc, value -> acc + value })
    println(iterable.reduceIndexed { index, acc, value -> acc + index * value })
    println(lexicalIteratorChoice(input))
    println(listOf(4, 5).iterator().next())
}

private fun caseMapFloatingMinimum() {
    println(mapOf("a" to 2.5, "b" to 1.5).minOf { it.value })
    println(mapOf("a" to 1.5, "b" to Double.NaN, "c" to 0.5).minOf { it.value })
    println(mapOf("a" to 0.0, "b" to -0.0).minOfOrNull { it.value }?.toBits())
    println(mapOf("a" to -0.0f, "b" to 0.0f).minOf { it.value }.toBits())
    println(mapOf("a" to Float.NaN, "b" to 0.5f).minOfOrNull { it.value })
    println(mapOf("a" to 1.25f).minOf { it.value })
    println(emptyMap<String, Float>().minOfOrNull { it.value })
    println(emptyMap<String, Double>().minOfOrNull { it.value })
}

private fun caseDeclaredMapEntryExtrema() {
    val empty: Map<Int, String?> = emptyMap()
    val one: Map<Int, String?> = mapOf(5 to null)
    var calls = 0
    val selectors: (Map.Entry<Number, String?>) -> Int = { entry ->
        calls += 1
        entry.value?.length ?: 0
    }
    println(empty.maxByOrNull(selector = selectors))
    println(one.minByOrNull(selector = selectors)?.key)
    println(calls)
    val entries: Map<out Number, String?> = linkedMapOf(
        8 to "aaa", 6 to "bbb", 4 to null, 2 to null,
    )
    println(entries.maxByOrNull(selector = selectors)?.key)
    println(entries.minByOrNull { it.value?.length ?: 0 }?.key)
    println(calls)
    val optional: Map<Int, String?>? = null
    println(optional?.maxByOrNull(selector = selectors))
    println(listOf("a", "bbb").maxByOrNull { it.length })
}

private fun caseDeclaredMapComparatorExtrema() {
    val empty: Map<Int, String?> = emptyMap()
    val one: Map<Int, String?> = mapOf(5 to null)
    var calls = 0
    val order = Comparator<Map.Entry<Number, String?>> { left, right ->
        calls += 1
        (left.value?.length ?: 0).compareTo(right.value?.length ?: 0)
    }
    println(empty.maxWithOrNull(comparator = order))
    println(one.minWithOrNull(comparator = order)?.key)
    println(calls)
    val entries: Map<out Number, String?> = linkedMapOf(
        8 to "aaa", 6 to "bbb", 4 to null, 2 to null,
    )
    println(entries.maxWithOrNull(comparator = order)?.key)
    println(entries.minWithOrNull(comparator = order)?.key)
    println(calls)
    val supertype = Comparator<Any?> { _, _ -> 0 }
    println(entries.maxWithOrNull(comparator = supertype)?.key)
    val optional: Map<Int, String?>? = null
    println(optional?.minWithOrNull(comparator = order))
    println(listOf(1, 2).maxWithOrNull(Comparator { a, b -> a.compareTo(b) }))
}

private fun caseDeclaredMapComparatorRequiringEntry() {
    val empty: Map<Int, String?> = emptyMap()
    val one: Map<Int, String?> = mapOf(5 to null)
    var calls = 0
    val order = Comparator<Map.Entry<Number, String?>> { left, right ->
        calls += 1
        (left.value?.length ?: 0).compareTo(right.value?.length ?: 0)
    }
    try { empty.maxWith(comparator = order) } catch (_: NoSuchElementException) { println("empty:max") }
    try { empty.minWith(comparator = order) } catch (_: NoSuchElementException) { println("empty:min") }
    println(one.minWith(comparator = order).key)
    println(calls)
    val entries: Map<out Number, String?> = linkedMapOf(
        8 to "aaa", 6 to "bbb", 4 to null, 2 to null,
    )
    println(entries.maxWith(comparator = order).key)
    println(entries.minWith(comparator = order).key)
    println(calls)
    val supertype = Comparator<Any?> { _, _ -> 0 }
    println(entries.maxWith(comparator = supertype).key)
    val optional: Map<Int, String?>? = null
    println(optional?.minWith(comparator = order))
    println(listOf(1, 2).maxWith(Comparator { a, b -> a.compareTo(b) }))

    for (count in listOf(0, 1, 3)) {
        val backing = linkedMapOf<Int, String?>()
        for (key in 0 until count) backing[key] = if (key == 0) null else "x"
        val stableEntries = backing.entries.toList()
        for (mode in 0..3) {
            for (failure in listOf("", "H2", "N2", "C")) {
                val trace = StringBuilder()
                val input: Map<Int, String?> = object : Map<Int, String?> by backing {
                    override val entries: Set<Map.Entry<Int, String?>>
                        get() {
                            trace.append("E")
                            return object : Set<Map.Entry<Int, String?>> by backing.entries {
                                override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                    trace.append("I")
                                    var index = 0
                                    var probes = 0
                                    return object : Iterator<Map.Entry<Int, String?>> {
                                        override fun hasNext(): Boolean {
                                            probes++
                                            trace.append("H").append(probes)
                                            if (failure == "H2" && probes == 2) throw IllegalStateException(failure)
                                            return index < stableEntries.size
                                        }
                                        override fun next(): Map.Entry<Int, String?> {
                                            trace.append("N").append(index + 1)
                                            if (failure == "N2" && index == 1) throw IllegalStateException(failure)
                                            return stableEntries[index++]
                                        }
                                    }
                                }
                            }
                        }
                }
                val cmp = Comparator<Map.Entry<Int, String?>> { left, right ->
                    trace.append("C").append(left.key).append(right.key)
                    if (failure == "C") throw IllegalStateException(failure)
                    (left.value?.length ?: 0).compareTo(right.value?.length ?: 0)
                }
                try {
                    val result = when (mode) {
                        0 -> input.maxWith(cmp)
                        1 -> input.minWith(cmp)
                        2 -> input.maxWithOrNull(cmp)
                        else -> input.minWithOrNull(cmp)
                    }
                    println("map-entry-comparator:$count:$mode:$failure:${result?.key}:${result != null && result === stableEntries[result.key]}:$trace")
                } catch (e: NoSuchElementException) {
                    println("map-entry-comparator:$count:$mode:$failure:empty:${e.message}:$trace")
                } catch (e: IllegalStateException) {
                    println("map-entry-comparator:$count:$mode:$failure:${e.message}:$trace")
                }
            }
        }
    }
}

private fun caseDeclaredMapSelectorComparator() {
    var selects = 0
    var compares = 0
    val selector: (Map.Entry<Number, String?>) -> String = {
        selects += 1
        it.value ?: "?"
    }
    val comparator = Comparator<String> { a, b ->
        compares += 1
        a.length.compareTo(b.length)
    }
    val empty: Map<out Number, String?> = emptyMap<Int, String?>()
    println(empty.maxOfWithOrNull(selector = selector, comparator = comparator))
    println(empty.minOfWithOrNull(comparator = comparator, selector = selector))
    try {
        empty.maxOfWith(comparator = comparator, selector = selector)
    } catch (_: NoSuchElementException) { println("empty:max") }
    try {
        empty.minOfWith(comparator = comparator, selector = selector)
    } catch (_: NoSuchElementException) { println("empty:min") }
    println("$selects:$compares")
    val singleton: Map<out Number, String?> = mapOf(2 to null)
    println(singleton.maxOfWith(comparator = comparator, selector = selector))
    println("$selects:$compares")
    val values: Map<out Number, String?> = linkedMapOf(7 to "first", 2 to "equal", 9 to null)
    println(values.maxOfWith(selector = selector, comparator = comparator))
    println(values.minOfWith(comparator = comparator, selector = selector))
    println(values.maxOfWithOrNull(comparator) { it.value ?: "?" })
    println(values.minOfWithOrNull(comparator) { it.value ?: "?" })
    println("$selects:$compares")
    val absent: Map<out Number, String?>? = null
    println(absent?.maxOfWith(selector = selector, comparator = comparator))

    for (mode in 0..3) {
        for (count in listOf(0, 1, 3)) {
            for (failure in 0..3) {
                val trace = StringBuilder()
                val backing: Map<Int, String?> = when (count) {
                    0 -> emptyMap()
                    1 -> mapOf(1 to null)
                    else -> linkedMapOf(1 to "aa", 2 to null, 3 to "bb")
                }
                val source: Map<Int, String?> = object : Map<Int, String?> by backing {
                    override val entries: Set<Map.Entry<Int, String?>> get() {
                        trace.append("E;")
                        val base = backing.entries
                        return object : Set<Map.Entry<Int, String?>> by base {
                            override fun iterator(): Iterator<Map.Entry<Int, String?>> {
                                trace.append("I;")
                                val inner = base.iterator()
                                var probes = 0
                                return object : Iterator<Map.Entry<Int, String?>> {
                                    override fun hasNext(): Boolean {
                                        trace.append("H;")
                                        probes += 1
                                        if ((failure == 1 || failure == 3) && probes == 2)
                                            throw IllegalStateException("value probe")
                                        return inner.hasNext()
                                    }
                                    override fun next(): Map.Entry<Int, String?> {
                                        trace.append("N;")
                                        return inner.next()
                                    }
                                }
                            }
                        }
                    }
                }
                val select: (Map.Entry<Int, String?>) -> String? = { selected ->
                    trace.append("S${selected.key};")
                    if (failure == 2 || failure == 3) throw IllegalStateException("value selector")
                    selected.value
                }
                val order = Comparator<String?> { a, b ->
                    trace.append("C;")
                    (a?.length ?: -1).compareTo(b?.length ?: -1)
                }
                try {
                    val result = when (mode) {
                        0 -> source.maxOfWith(order, select)
                        1 -> source.minOfWith(order, select)
                        2 -> source.maxOfWithOrNull(order, select)
                        else -> source.minOfWithOrNull(order, select)
                    }
                    println(result)
                } catch (e: NoSuchElementException) {
                    println("empty value extrema")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace.toString())
            }
        }
    }
}

private fun caseMapMaxByOrNullEmptyMap() {
    val empty = emptyMap<String, Int>()
    val result = empty.maxByOrNull { it.value }
    println(result)
}

private fun caseMapMaxByOrNullNonEmpty() {
    val map = mapOf("a" to 1, "b" to 3, "c" to 2)
    val entry = map.maxByOrNull { it.value }
    println(entry?.key)
    println(entry?.value)

    for (mode in 0..3) {
        for (count in listOf(0, 1, 3)) {
            for (failProbe in listOf(false, true)) {
                val trace = StringBuilder()
                val backing: Map<String, Int> = when (count) {
                    0 -> emptyMap()
                    1 -> mapOf("single" to 2)
                    else -> linkedMapOf("a" to 2, "b" to 1, "c" to 2)
                }
                val source: Map<String, Int> = object : Map<String, Int> by backing {
                    override val entries: Set<Map.Entry<String, Int>> get() {
                        trace.append("E;")
                        val base = backing.entries
                        return object : Set<Map.Entry<String, Int>> by base {
                            override fun iterator(): Iterator<Map.Entry<String, Int>> {
                                trace.append("I;")
                                val delegate = base.iterator()
                                var probes = 0
                                return object : Iterator<Map.Entry<String, Int>> {
                                    override fun hasNext(): Boolean {
                                        trace.append("H;")
                                        probes += 1
                                        if (failProbe && probes == 3) throw IllegalStateException("entry probe")
                                        return delegate.hasNext()
                                    }
                                    override fun next(): Map.Entry<String, Int> {
                                        trace.append("N;")
                                        return delegate.next()
                                    }
                                }
                            }
                        }
                    }
                }
                val selector: (Map.Entry<String, Int>) -> Int = { selected ->
                    trace.append("S${selected.key};")
                    selected.value
                }
                try {
                    val result = when (mode) {
                        0 -> source.maxBy(selector)
                        1 -> source.minBy(selector)
                        2 -> source.maxByOrNull(selector)
                        else -> source.minByOrNull(selector)
                    }
                    println(result?.key)
                } catch (e: NoSuchElementException) {
                    println("empty extrema")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace.toString())
            }
        }
    }
}

private fun caseMapMinByOrNullEmptyMap() {
    val empty = emptyMap<String, Int>()
    val result = empty.minByOrNull { it.value }
    println(result)

    for (mode in 0..3) {
        for (count in listOf(0, 1, 3)) {
            for (failure in 0..3) {
                val trace = StringBuilder()
                val backing: Map<Int, Int> = when (count) {
                    0 -> emptyMap()
                    1 -> mapOf(1 to 2)
                    else -> linkedMapOf(1 to 2, 2 to 1, 3 to 2)
                }
                val base = backing.entries
                val source: Map<Int, Int> = object : Map<Int, Int> by backing {
                    override val entries: Set<Map.Entry<Int, Int>> =
                        object : Set<Map.Entry<Int, Int>> by base {
                            override fun iterator(): Iterator<Map.Entry<Int, Int>> {
                                trace.append("I;")
                                val inner = base.iterator()
                                var probes = 0
                                return object : Iterator<Map.Entry<Int, Int>> {
                                    override fun hasNext(): Boolean {
                                        trace.append("H;")
                                        probes += 1
                                        if ((failure == 1 || failure == 3) && probes == 2)
                                            throw IllegalStateException("fp value probe")
                                        return inner.hasNext()
                                    }
                                    override fun next(): Map.Entry<Int, Int> {
                                        trace.append("N;")
                                        return inner.next()
                                    }
                                }
                            }
                        }
                }
                fun select(item: Map.Entry<Int, Int>): Int {
                    trace.append("S${item.key};")
                    if (failure == 2 || failure == 3) throw IllegalStateException("fp value selector")
                    return item.value
                }
                val doubles: (Map.Entry<Int, Int>) -> Double = { select(it).toDouble() }
                val floats: (Map.Entry<Int, Int>) -> Float = { select(it).toFloat() }
                try {
                    when (mode) {
                        0 -> println(source.minOf(doubles))
                        1 -> println(source.minOfOrNull(doubles))
                        2 -> println(source.minOf(floats))
                        else -> println(source.minOfOrNull(floats))
                    }
                } catch (e: NoSuchElementException) {
                    println("empty fp extrema")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace.toString())
            }
        }
    }
}

private fun caseMapMinByOrNullNonEmpty() {
    val map = mapOf("a" to 3, "b" to 1, "c" to 2)
    val entry = map.minByOrNull { it.value }
    println(entry?.key)
    println(entry?.value)

    for (mode in 0..3) {
        for (count in listOf(0, 1, 3)) {
            for (failure in 0..3) {
                val trace = StringBuilder()
                val backing: Map<Int, String> = when (count) {
                    0 -> emptyMap()
                    1 -> mapOf(1 to "single")
                    else -> linkedMapOf(1 to "z", 2 to "a", 3 to "z")
                }
                val base = backing.entries
                val source: Map<Int, String> = object : Map<Int, String> by backing {
                    override val entries: Set<Map.Entry<Int, String>> =
                        object : Set<Map.Entry<Int, String>> by base {
                            override fun iterator(): Iterator<Map.Entry<Int, String>> {
                                trace.append("I;")
                                val inner = base.iterator()
                                var probes = 0
                                return object : Iterator<Map.Entry<Int, String>> {
                                    override fun hasNext(): Boolean {
                                        trace.append("H;")
                                        probes += 1
                                        if ((failure == 1 || failure == 3) && probes == 2)
                                            throw IllegalStateException("generic value probe")
                                        return inner.hasNext()
                                    }
                                    override fun next(): Map.Entry<Int, String> {
                                        trace.append("N;")
                                        return inner.next()
                                    }
                                }
                            }
                        }
                }
                val selector: (Map.Entry<Int, String>) -> String = { item ->
                    trace.append("S${item.key};")
                    if (failure == 2 || failure == 3) throw IllegalStateException("generic value selector")
                    item.value
                }
                try {
                    val result = when (mode) {
                        0 -> source.maxOf<Int, String, String>(selector)
                        1 -> source.minOf<Int, String, String>(selector)
                        2 -> source.maxOfOrNull<Int, String, String>(selector)
                        else -> source.minOfOrNull<Int, String, String>(selector)
                    }
                    println(result)
                } catch (e: NoSuchElementException) {
                    println("empty generic extrema")
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace.toString())
            }
        }
    }
}

private fun case_stdlib_kotlin_collections_Map_any() {
    val empty = emptyMap<String?, Int?>()
    val nonEmpty = mapOf<String?, Int?>(null to null, "value" to 1)

    println(empty.any())
    println(nonEmpty.any())
    println(nonEmpty.any { entry -> entry.key == null && entry.value == null })
    println(nonEmpty.any { false })
}

private fun case_stdlib_kotlin_collections_Map_count() {
    val empty: Map<String?, Int?> = emptyMap()
    val values: Map<String?, Int?> = mapOf(null to null, "a" to 1, "b" to null)
    println(empty.count())
    println(values.count())
    println(values.count { it.key == null })
    println(values.count { it.value == null })

    for (mode in 0..3) {
        for (isEmpty in listOf(false, true)) {
            for (failure in 0..3) {
                val trace = StringBuilder()
                val backing: Map<String, Int> = if (isEmpty) emptyMap() else linkedMapOf("a" to 1, "b" to 2)
                val source: Map<String, Int> = object : Map<String, Int> by backing {
                    override fun isEmpty(): Boolean {
                        trace.append("E;")
                        if (failure == 1) throw IllegalStateException("map empty")
                        return backing.isEmpty()
                    }
                    override val entries: Set<Map.Entry<String, Int>> get() {
                        trace.append("I;")
                        if (failure == 2) throw IllegalStateException("map entries")
                        return backing.entries
                    }
                }
                val predicate: (Map.Entry<String, Int>) -> Boolean = { entry ->
                    trace.append("P${entry.key};")
                    if (failure == 3) throw IllegalStateException("map predicate")
                    entry.value == 1
                }
                try {
                    when (mode) {
                        0 -> println(source.any(predicate))
                        1 -> println(source.all(predicate))
                        2 -> println(source.none(predicate))
                        else -> println(source.count(predicate))
                    }
                } catch (e: IllegalStateException) {
                    println(e.message)
                }
                println(trace.toString())
            }
        }
    }
}

private fun case_stdlib_kotlin_collections_Map_filter() {
    val source = mapOf("a" to 1, "b" to 2, "c" to 3)

    val filterDestination = mutableMapOf<Any?, Any?>("a" to 99, "seed" to 0)
    val filterResult: MutableMap<Any?, Any?> = source.filterTo(filterDestination) { it.value >= 2 }
    println("filterTo identity=${filterResult === filterDestination} value=$filterDestination")

    val filterNotDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val filterNotResult: MutableMap<Any?, Any?> = source.filterNotTo(filterNotDestination) { it.value >= 2 }
    println("filterNotTo identity=${filterNotResult === filterNotDestination} value=$filterNotDestination")

    val emptyDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val emptyResult = emptyMap<String, Int>().filterTo(emptyDestination) { true }
    println("empty identity=${emptyResult === emptyDestination} value=$emptyDestination")

    val nullableSource = mapOf<String?, Int?>(null to null, "value" to 2)
    val nullableDestination = mutableMapOf<Any?, Any?>("seed" to 0)
    val nullableResult: MutableMap<Any?, Any?> = nullableSource.filterNotTo(nullableDestination) { it.value == null }
    println("nullable identity=${nullableResult === nullableDestination} value=$nullableDestination")

    val interrupted = mutableMapOf<Any?, Any?>("seed" to 0)
    try {
        source.filterTo(interrupted) {
            if (it.key == "b") throw IllegalStateException("stop")
            true
        }
    } catch (exception: IllegalStateException) {
        println("exception=${exception.message} partial=$interrupted")
    }
}

private fun case_stdlib_kotlin_collections_Map_get() {
    val map: Map<String, Int?> = mapOf("present" to null, "number" to 7)
    println(map["present"])
    println(map["missing"])
    println(map.getOrElse("present") { 11 })
    println(map.getOrElse("missing") { 13 })
    println(map.getValue("present"))

    var defaultCalls = 0
    val withNullDefault = map.withDefault {
        defaultCalls += 1
        null
    }
    println(withNullDefault.getValue("missing"))
    println(defaultCalls)

    try {
        map.getValue("missing")
    } catch (error: NoSuchElementException) {
        println(error.message)
    }

    val delegateMap: Map<String, Int> = mapOf("delegatedValue" to 42)
    val delegatedValue: Int by delegateMap
    println(delegatedValue)
}

private fun case_stdlib_kotlin_collections_Map_none() {
    val empty = emptyMap<String?, Int?>()
    val nonEmpty = mapOf<String?, Int?>(null to null, "value" to 1)
    val projected: Map<Any?, Number> = mapOf<Any?, Number>(null to 1, "value" to 2.0)

    println(empty.none())
    println(nonEmpty.none())
    println(projected.none())
    println(nonEmpty.none { entry -> entry.key == null && entry.value == null })
    println(nonEmpty.none { false })
    println(nonEmpty.isEmpty())
    println(emptyList<Int>().none())
    println(emptySet<Int>().none())
    println(emptySequence<Int>().none())
}

private fun caseBundledIterableFactoryLaziness() {
    println("[bundled_iterable_factory_laziness]")
    var calls = 0
    val values: Iterable<Int> = Iterable(iterator = {
        calls++
        listOf(1, 2).iterator()
    })
    println(calls)
    val first = values.iterator()
    val second = values.iterator()
    println(first.next())
    println(second.next())
    println(first.next())
    println(second.next())
    println(first.hasNext())
    println(second.hasNext())
    println(values.toList())
    println(values.toList())
    println(calls)
    val empty = Iterable<String>(iterator = { emptyList<String>().iterator() })
    println(empty.toList())
    println(Iterable<Int>({ listOf(7).iterator() }).toList())
    println(Iterable { listOf(8).iterator() }.toList())
}

// KSP-1070: MutableIterable.iterator is source-backed and must preserve the
// mutable iterator contract for the runtime-backed LinkedHashSet implementation.

private fun case_stdlib_kotlin_collections_MutableIterable_MutableIterable_n() {
    val set: LinkedHashSet<Int> = linkedSetOf(1, 2, 3)
    val iterable: MutableIterable<Int> = set
    val iterator: MutableIterator<Int> = iterable.iterator()

    println(iterator.next())
    iterator.remove()
    println(set)
}

private class PredicateTrackingIterator(private val values: ArrayList<Int>) : MutableIterator<Int> {
    private var index = 0

    override fun hasNext(): Boolean = index < values.size

    override fun next(): Int = values[index++]

    override fun remove() {
        values.removeAt(--index)
    }
}

private class PredicateTrackingIterable(private val values: ArrayList<Int>) : MutableIterable<Int> {
    override fun iterator(): MutableIterator<Int> = PredicateTrackingIterator(values)
}

private fun caseCodegenMutableIterablePredicateOperationsMutateRuntimeCollections() {
    val list = mutableListOf(1, 2, 3)
    val listIterable: MutableIterable<Int> = list
    println(listIterable.removeAll { it == 2 })
    println(list)

    val set = mutableSetOf(1, 2, 3)
    val setIterable: MutableIterable<Int> = set
    println(setIterable.retainAll { it != 2 })
    println(set)

    val customValues = arrayListOf(1, 2, 3)
    println(PredicateTrackingIterable(customValues).removeAll { it == 2 })
    println(customValues)

    val pairs = mutableSetOf(Pair(1, "a"), Pair(2, "b"), Pair(3, "c"))
    val seen = mutableListOf<Int>()
    println(pairs.retainAll { seen.add(it.first); it.second != "b" })
    println(pairs)
    println(seen)

    val optional: MutableSet<Int>? = mutableSetOf(1, 2, 3)
    println(optional?.retainAll(predicate = { it % 2 == 1 }))
    println(optional)

    val bulk: MutableSet<Int?> = linkedSetOf(1, null, 2)
    println(bulk.removeAll(elements = sequenceOf(1, null)))
    println(bulk.addAll(elements = arrayOf(3, null)))
    println(bulk.retainAll(elements = sequenceOf(2, 3)))
    println(bulk.removeAll(elements = listOf(2)))
    println(bulk)
}

private fun caseCodegenMutableMapEntriesPredicateOperationsMutateMap() {
    val retained = mutableMapOf(1 to "a", 2 to "b", 3 to "c")
    println(retained.entries.retainAll { it.key == 2 })
    println(retained)

    val removed = mutableMapOf(1 to "a", 2 to "b", 3 to "c")
    println(removed.entries.removeAll { it.value != "b" })
    println(removed)
}

private fun case_stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n() {
    val map: MutableMap<String, Int> = mutableMapOf("key" to 1)
    val entry = map.iterator().next()
    println(entry.setValue(42))
    println(entry.value)
    val (key, value) = entry
    println(key)
    println(value)
    println(map["key"])
}

private fun case_map_filter_values_preserves_entry_order() {
    val values = mapOf("a" to 1, "b" to 2, "c" to 3)
    println(values.filterValues { it % 2 == 0 })
}

private fun case_map_hofs_and_entry_to_pair() {
    val values = mapOf("a" to 1, "b" to 2)
    values.forEach {
        println("${it.key}=${it.value}")
    }
    println(values.map { it.key + ":" + (it.value * 10) })
    println(values.filter { it.value % 2 == 0 })
    println(values.mapValues { it.value * 10 })
    println(values.mapKeys { it.key + "!" })
    println(values.filterKeys { it == "b" })
    println(values.toList())
    println(values.map { it.toPair().first + ":" + (it.toPair().second + 1) })
}

private fun case_map_keys_values_entries_order() {
    val values = mapOf("a" to 1, "b" to 2)
    println(values.keys)
    println(values.values)
    println(values.entries)
}

private fun case_mutable_to_readonly_map_cast() {
    val m = mutableMapOf<Int, String>()
    m[1] = "one"
    val n: Map<Int, String> = m as Map<Int, String>
    println(n[1])
}

private fun case_stdlib_kotlin_collections_MutableMap_n() {
    val map: MutableMap<String, Int?> = mutableMapOf("a" to 1, "nullable" to null)

    println(map.getOrPut("nullable") { 2 })
    println(map.getOrPut("missing") { null })

    map -= "a"
    map -= listOf("missing")
    map -= sequenceOf("none")
    map -= arrayOf("none2")

    map += ("x" to 10)
    map += listOf("x" to 11, "y" to 12)
    map += sequenceOf("y" to 13, "z" to 14)
    map += arrayOf("z" to 15, "w" to 16)
    map += mapOf("w" to 17, "v" to 18)

    map.putAll(listOf("v" to 19, "u" to 20))
    map.putAll(sequenceOf("u" to 21, "t" to 22))
    map.putAll(arrayOf("t" to 23, "s" to 24))

    map["set"] = 25
    println(map.remove("nullable"))
    println(map.remove("absent"))

    val delegatedMap: MutableMap<String, Int> = mutableMapOf()
    var delegated: Int by delegatedMap
    delegated = 31
    println(delegated)

    val defaulted = map.withDefault { key -> if (key == "null") null else key.length }
    println(defaulted.getValue("null"))
    defaulted["wrapper"] = 26
    println(map["wrapper"])

    val iterator = map.iterator()
    if (iterator.hasNext()) {
        val entry = iterator.next()
        println(entry.key)
        entry.setValue(999)
        iterator.remove()
    }
    println(map)
}

private fun case_set_hof_filter() {
    val s = setOf(1, 2, 3, 4)
    println(s.filter { it % 2 == 0 })
}

private fun case_set_hof_filter_empty() {
    val s = setOf<Int>()
    println(s.filter { it > 0 })
}

private fun case_set_hof_filter_not() {
    val s = setOf(1, 2, 3, 4)
    println(s.filterNot { it % 2 == 0 })

    val seen = mutableListOf<String?>()
    fun escape(mode: Int): String {
        val input: Set<String?> = linkedSetOf("first", null, "tail")
        when (mode) {
            0 -> input.filter { value ->
                seen.add(value)
                if (value == null) return "set-filter-nonlocal"
                true
            }
            1 -> input.filterNot { value ->
                seen.add(value)
                if (value == null) return "set-filterNot-nonlocal"
                false
            }
            else -> input.mapNotNull { value ->
                seen.add(value)
                if (value == null) return "set-mapNotNull-nonlocal"
                value
            }
        }
        return "missed"
    }
    for (mode in 0..2) {
        seen.clear()
        println(escape(mode))
        println(seen)
    }
    class FilterBox(var label: String)
    for (mode in 0..2) {
        val first = FilterBox("first")
        val second = FilterBox("second")
        val boxes: Set<FilterBox> = linkedSetOf(first, second)
        val labels = mutableListOf<String>()
        fun observe(value: FilterBox): String {
            labels.add(value.label)
            if (value === first) second.label = "changed"
            return value.label
        }
        when (mode) {
            0 -> println(boxes.filter { observe(it) == "changed" }.map { it.label })
            1 -> println(boxes.filterNot { observe(it) == "first" }.map { it.label })
            else -> println(boxes.mapNotNull { observe(it).takeIf { label -> label != "first" } })
        }
        println(labels)
    }
    for (mode in 0..2) {
        val observed = mutableListOf<String?>()
        val source: Set<String?> = linkedSetOf("first", null, "tail")
        fun observe(value: String?): String? {
            observed.add(value)
            if (value == null) error("set-filter-stop")
            return value
        }
        try {
            when (mode) {
                0 -> source.filter { observe(it) != null }
                1 -> source.filterNot { observe(it) == null }
                else -> source.mapNotNull { observe(it) }
            }
        } catch (e: IllegalStateException) { println(e.message) }
        println(observed)
    }
    val empty: Set<String?> = emptySet()
    println(empty.filter { error("empty callback") })
    println(empty.filterNot { error("empty callback") })
    println(empty.mapNotNull<String?, String> { error("empty callback") })
}

private fun case_set_hof_map() {
    val s = setOf(1, 2, 3)
    println(s.map { it * 2 })
}

private fun List<Int>.union(other: String): String = other

private fun caseDeclaredIterableSetOperations() {
    val left: List<Int> = listOf(3, 1, 3, 2)
    val two: Number = 2
    val one: Number = 1
    val seven: Number = 7L
    val right: Set<Number?> = linkedSetOf(two, null, seven, one)
    val joined: Set<Number?> = left.union(other = right)
    val common: Set<Number?> = left intersect right
    val remaining: Set<Number?> = right.subtract(other = left)
    println(joined)
    println(common)
    println(remaining)
    println(left.union(other = "lexical"))
    val absent: Set<Number?>? = null
    println(absent?.subtract(other = left))

    for (subtract in listOf(false, true)) {
        for (leftEmpty in listOf(false, true)) {
            for (collectionRhs in listOf(false, true)) {
                for (failure in listOf("", "RI", "RN1", "LI", "C2")) {
                    val trace = mutableListOf<String>()
                    fun event(label: String) {
                        trace.add(label)
                        if (label == failure) error(label)
                    }
                    val base: Set<Int?> = if (leftEmpty) emptySet() else linkedSetOf(2, null, 3)
                    val setLeft: Set<Int?> = object : Set<Int?> by base {
                        override fun iterator(): Iterator<Int?> {
                            event("LI")
                            val iterator = base.iterator()
                            return object : Iterator<Int?> {
                                override fun hasNext(): Boolean { event("LH"); return iterator.hasNext() }
                                override fun next(): Int? { event("LN"); return iterator.next() }
                            }
                        }
                    }
                    val values = listOf<Int?>(null, 2, 2)
                    val rhs: Iterable<Int?> = if (collectionRhs) {
                        object : Collection<Int?> by values {
                            override fun contains(element: Int?): Boolean {
                                event("C$element")
                                return values.contains(element)
                            }
                            override fun iterator(): Iterator<Int?> = error("collection membership iterator")
                        }
                    } else {
                        object : Iterable<Int?> {
                            private var acquired = false
                            override fun iterator(): Iterator<Int?> {
                                if (acquired) error("rhs second iterator")
                                acquired = true
                                event("RI")
                                val iterator = values.iterator()
                                var pulls = 0
                                return object : Iterator<Int?> {
                                    override fun hasNext(): Boolean { event("RH"); return iterator.hasNext() }
                                    override fun next(): Int? {
                                        pulls++
                                        event("RN$pulls")
                                        return iterator.next()
                                    }
                                }
                            }
                        }
                    }
                    try {
                        val result: Set<Int?> = if (subtract) setLeft.subtract(rhs) else setLeft.intersect(rhs)
                        println(result)
                    } catch (e: IllegalStateException) { println(e.message) }
                    println("set-membership:$subtract:$leftEmpty:$collectionRhs:$failure:$trace")
                }
            }
        }
    }
}

private fun case_set_hof_flat_map() {
    val s = setOf(1, 2)
    println(s.flatMap { listOf(it, it * 10) })

    fun observedInner(value: String?, trace: MutableList<String>, failure: String): Iterable<Long?> {
        return object : Iterable<Long?> {
            private var acquired = false
            override fun iterator(): Iterator<Long?> {
                if (acquired) error("second nested iterator")
                acquired = true
                val name = "I$value"
                trace.add(name)
                if (failure == name) error(name)
                var index = 0
                return object : Iterator<Long?> {
                    override fun hasNext(): Boolean {
                        val event = "H$value:$index"
                        trace.add(event)
                        if (failure == event) error(event)
                        return index < (if (value == null) 0 else 2)
                    }
                    override fun next(): Long? {
                        val event = "N$value:$index"
                        trace.add(event)
                        if (failure == event) error(event)
                        return if (index++ == 0) Long.MIN_VALUE else null
                    }
                }
            }
        }
    }
    val source: Set<String?> = linkedSetOf("first", null, "tail")
    fun escape(trace: MutableList<String>): String {
        source.flatMap { value ->
            trace.add("T$value")
            if (value == null) return "set-flatMap-nonlocal"
            observedInner(value, trace, "")
        }
        return "missed"
    }
    val escapingTrace = mutableListOf<String>()
    println(escape(escapingTrace))
    println(escapingTrace)
    for (failure in listOf("", "Tnull", "Ifirst", "Hfirst:1", "Nfirst:1")) {
        val trace = mutableListOf<String>()
        val transform: (String?) -> Iterable<Long?> = { value ->
            val event = "T$value"
            trace.add(event)
            if (failure == event) error(event)
            observedInner(value, trace, failure)
        }
        try { println(source.flatMap(transform)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(trace)
    }
    val emptyTransform: (String?) -> Iterable<Long?> = { error("empty transform") }
    println(emptySet<String?>().flatMap(emptyTransform))
}

private fun case_set_hof_all() {
    println(setOf(2, 4, 6).all { it % 2 == 0 })
    println(setOf(1, 2, 3).all { it % 2 == 0 })
}

private fun case_set_hof_any() {
    println(setOf(1, 2, 3).any { it > 2 })
    println(setOf(1, 2, 3).any { it > 10 })
}

private fun case_set_hof_for_each() {
    var sum = 0
    setOf(1, 2, 3).forEach { sum += it }
    println(sum)
}

private class HashSetIdentityKey(val value: Int)

private fun case_set_factory_deduplication_and_mutation() {
    val set = setOf(1, 2, 2, 3)
    println(set)
    println(set.size)
    println(set.contains(2))
    println(set.isEmpty())

    val mutable = mutableSetOf(1, 2)
    println(mutable.add(2))
    println(mutable.add(3))
    println(mutable.remove(1))
    println(mutable)
    val keys = HashSet<HashSetIdentityKey>()
    val first = HashSetIdentityKey(7)
    println(keys.add(first))
    println(keys.add(first))
    println(keys.add(HashSetIdentityKey(7)))
    println(keys.size)

    println(emptySet<Int>().isEmpty())
}

private fun case_set_of_not_null_deduplication() {
    val values = setOfNotNull("a", null, "b", null, "a")
    println(values)
    println(values.size)

    val empty = setOfNotNull<String>(null)
    println(empty)
    println(empty.isEmpty())
}

private var singletonSetFactoryEvaluations = 0

private fun nextSingletonSetFactoryValue(): String {
    singletonSetFactoryEvaluations += 1
    return "a"
}

private fun case_singleton_set_factory_evaluation() {
    val singleton = setOf(nextSingletonSetFactoryValue())
    val nullable: Set<String?> = setOf(null)
    val nonNull = setOfNotNull(nextSingletonSetFactoryValue())
    val empty = setOfNotNull<String>(null)

    println(singleton)
    println(singleton.contains("a"))
    println(singleton.size)
    println(nullable.contains(null))
    println(nonNull)
    println(empty.isEmpty())
    println(singletonSetFactoryEvaluations)

    for (count in listOf(0, 1)) {
        for (initial in listOf<Long?>(null, Long.MIN_VALUE)) {
            for (failure in listOf("", "size", "iterator", "H", "N")) {
                val trace = mutableListOf<String>()
                val backing = linkedSetOf<Long?>()
                if (count == 1) backing.add(initial)
                val source: Set<Long?> = object : Set<Long?> by backing {
                    override val size: Int get() {
                        trace.add("size")
                        if (failure == "size") error(failure)
                        return backing.size
                    }
                    override fun iterator(): Iterator<Long?> {
                        trace.add("iterator")
                        if (failure == "iterator") error(failure)
                        val iterator = backing.iterator()
                        return object : Iterator<Long?> {
                            override fun hasNext(): Boolean {
                                trace.add("H")
                                if (failure == "H") error(failure)
                                return iterator.hasNext()
                            }
                            override fun next(): Long? {
                                trace.add("N")
                                if (failure == "N") error(failure)
                                return iterator.next()
                            }
                        }
                    }
                }
                try {
                    val copied: Set<Long?> = source.toSet()
                    backing.clear()
                    backing.add(7L)
                    println("${copied.size}:${copied.firstOrNull()}")
                    val canonical: Set<Long?> = if (count == 0) emptySet() else setOf(initial)
                    if (count == 0) println(copied === canonical)
                    fun addOutcome(values: Set<Long?>): String {
                        return try {
                            (values as MutableSet<Long?>).add(9L)
                            "added"
                        } catch (_: UnsupportedOperationException) { "unsupported" }
                        catch (_: ClassCastException) { "cast" }
                    }
                    println(addOutcome(copied) == addOutcome(canonical))
                } catch (e: IllegalStateException) { println(e.message) }
                println("set-toset-small:$count:$initial:$failure:$trace")
            }
        }
    }
    val marker = Any()
    val markerSet: Set<Any?> = setOf(marker)
    println(markerSet.toSet().first() === marker)
    val many = linkedSetOf<Long?>(null, Long.MIN_VALUE, 7L)
    val manyCopy = many.toSet()
    many.clear()
    println(manyCopy)
}

private fun case_mutable_set_add_all_collections() {
    val values = mutableSetOf(1, 2)
    println(values.addAll(listOf(2, 3, 4)))
    println(values)
    println(values.addAll(setOf(4, 5)))
    println(values)
    values.clear()
    println(values)
}

private fun case_stdlib_kotlin_collections_Set_n() {
    val values: Set<Int?> = setOf(1, null, 2, 3)
    val iterable: Iterable<Int?> = listOf(2, null, 9, 9)
    val sequence: Sequence<Int?> = sequenceOf(3, 9, 3)
    val array: Array<Int?> = arrayOf(1, null, 8, 8)

    println(values)
    println(values - 2)
    println(values - iterable)
    println(values - sequence)
    println(values - array)
    println(values.minusElement(null))
    println((null as Set<Int?>?).orEmpty())
    println(values + 4)
    println(values + iterable)
    println(values + sequence)
    println(values + array)
    println(values.plusElement(8))
    println(values)
}

private fun case_set_hof_max_or_null() {
    println(setOf(3, 1, 4, 2).maxOrNull())
}

private fun case_set_hof_max_or_null_empty() {
    println(setOf<Int>().maxOrNull())
}

private fun case_set_hof_min_or_null() {
    println(setOf(3, 1, 4, 2).minOrNull())
}

private fun case_set_hof_min_or_null_empty() {
    println(setOf<Int>().minOrNull())
}

private fun case_set_hof_sorted() {
    println(setOf(3, 1, 4, 2).sorted())
}

private fun case_set_hof_sorted_descending() {
    println(setOf(3, 1, 4, 2).sortedDescending())
}

private fun case_set_hof_count_predicate() {
    println(setOf(1, 2, 3, 4).count { it % 2 == 0 })
}

private fun case_set_hof_first() {
    println(setOf(10, 20, 30).first())
}

private fun case_set_hof_first_empty() {
    try {
        setOf<Int>().first()
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun case_set_hof_last() {
    println(setOf(10, 20, 30).last())
}

private fun case_set_hof_last_empty() {
    try {
        setOf<Int>().last()
    } catch (e: NoSuchElementException) {
        println("empty")
    }
}

private fun case_set_hof_last_or_null_empty() {
    println(setOf<Int>().lastOrNull())
}

private fun case_set_hof_last_or_null_non_empty() {
    println(setOf(10, 20, 30).lastOrNull())
}

private fun case_set_hof_single_or_null() {
    println(setOf(42).singleOrNull())
}

private fun case_set_hof_single_or_null_multiple() {
    println(setOf(1, 2).singleOrNull())

    for (shape in 0..4) {
        for (failure in listOf("", "I", "H1", "N1", "H2", "N2")) {
            val marker = Any()
            val backing: Set<Any?> = when (shape) {
                0 -> emptySet()
                1 -> setOf(null)
                2 -> setOf(marker)
                3 -> linkedSetOf(marker, null)
                else -> linkedSetOf(null, marker)
            }
            val trace = mutableListOf<String>()
            var acquired = false
            fun event(label: String) {
                trace.add(label)
                if (label == failure) error(label)
            }
            val input: Set<Any?> = object : Set<Any?> by backing {
                override fun iterator(): Iterator<Any?> {
                    if (acquired) error("second iterator")
                    acquired = true
                    event("I")
                    val iterator = backing.iterator()
                    var probes = 0
                    var pulls = 0
                    return object : Iterator<Any?> {
                        override fun hasNext(): Boolean {
                            probes++
                            event("H$probes")
                            return iterator.hasNext()
                        }
                        override fun next(): Any? {
                            pulls++
                            event("N$pulls")
                            return iterator.next()
                        }
                    }
                }
            }
            try {
                val result = input.singleOrNull()
                println(if (result === marker) "same" else if (result == null) "null" else "other")
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println("set-single-cursor:$shape:$failure:$trace")
        }
    }
}

private fun case_set_hof_empty_edge_cases() {
    val empty = setOf<Int>()
    println(empty.filter { it > 0 })
    println(empty.filterNot { it > 0 })
    println(empty.map { it * 2 })
    println(empty.flatMap { listOf(it, it * 10) })
    println(empty.all { it > 0 })
    println(empty.any())
    var visited = 0
    empty.forEach { visited += 1 }
    println(visited)
    println(empty.sorted())
    println(empty.sortedDescending())
    println(empty.count { it > 0 })
    println(empty.maxOrNull())
    println(empty.minOrNull())
    try {
        empty.first()
        println("missing")
    } catch (e: NoSuchElementException) {
        println("first-empty")
    }
    try {
        empty.last()
        println("missing")
    } catch (e: NoSuchElementException) {
        println("last-empty")
    }
    println(empty.lastOrNull())
    println(empty.singleOrNull())

    for (count in listOf(0, 1, 3)) {
        for (mode in 0..4) {
            for (failure in listOf("", "empty", "iterator", "H2", "N1", "predicate")) {
                val backing = linkedSetOf<Int?>()
                if (count > 0) backing.add(null)
                if (count > 1) { backing.add(2); backing.add(3) }
                val trace = mutableListOf<String>()
                val source: Set<Int?> = object : Set<Int?> by backing {
                    override val size: Int get() { trace.add("size"); return backing.size }
                    override fun isEmpty(): Boolean {
                        trace.add("empty")
                        if (failure == "empty") error(failure)
                        return backing.isEmpty()
                    }
                    override fun iterator(): Iterator<Int?> {
                        trace.add("iterator")
                        if (failure == "iterator") error(failure)
                        val iterator = backing.iterator()
                        var probes = 0
                        var pulled = 0
                        return object : Iterator<Int?> {
                            override fun hasNext(): Boolean {
                                probes++
                                val event = "H$probes"
                                trace.add(event)
                                if (failure == event) error(event)
                                return iterator.hasNext()
                            }
                            override fun next(): Int? {
                                pulled++
                                val event = "N$pulled"
                                trace.add(event)
                                if (failure == event) error(event)
                                return iterator.next()
                            }
                        }
                    }
                }
                val predicate: (Int?) -> Boolean = { value ->
                    trace.add("P$value")
                    if (failure == "predicate") error(failure)
                    value == null
                }
                try {
                    when (mode) {
                        0 -> println(source.any(predicate))
                        1 -> println(source.all(predicate))
                        2 -> println(source.none(predicate))
                        3 -> println(source.count(predicate))
                        else -> println(source.none())
                    }
                } catch (e: IllegalStateException) { println(e.message) }
                println("set-quantifier:$count:$mode:$failure:$trace")
            }
        }
    }

    fun escapeQuantifier(source: Set<String?>, mode: Int, seen: MutableList<String?>): String {
        when (mode) {
            0 -> source.any { value ->
                seen.add(value)
                if (value == null) return "set-any-nonlocal"
                false
            }
            1 -> source.all { value ->
                seen.add(value)
                if (value == null) return "set-all-nonlocal"
                true
            }
            2 -> source.none { value ->
                seen.add(value)
                if (value == null) return "set-none-nonlocal"
                false
            }
            else -> source.count { value ->
                seen.add(value)
                if (value == null) return "set-count-nonlocal"
                true
            }
        }
        return "completed"
    }
    val nonemptyInlineSet: Set<String?> = linkedSetOf("first", null, "tail")
    val emptyInlineSet: Set<String?> = object : Set<String?> by emptySet<String?>() {
        override fun isEmpty(): Boolean = true
        override fun iterator(): Iterator<String?> = error("empty inline iterator")
    }
    for (mode in 0..3) {
        val seen = mutableListOf<String?>()
        println(escapeQuantifier(nonemptyInlineSet, mode, seen))
        println(seen)
        seen.clear()
        println(escapeQuantifier(emptyInlineSet, mode, seen))
        println(seen)
    }
}

private fun case_set_hof_single_edge_cases() {
    val single = setOf(7)
    println(single.first())
    println(single.last())
    println(single.lastOrNull())
    println(single.maxOrNull())
    println(single.minOrNull())
    println(single.sorted())
    println(single.sortedDescending())
    println(single.singleOrNull())
    println(single.count { it > 0 })
    println(single.any())
    println(single.all { it == 7 })
    println(single.map { it * 2 })
    println(single.flatMap { listOf(it, it * 10) })
    var order = ""
    single.forEach { order += it }
    println(order)
}

private fun case_set_hof_match_extremes() {
    val allMatch = setOf(2, 4, 6)
    println(allMatch.filter { it % 2 == 0 })
    println(allMatch.filterNot { it % 2 == 0 })
    println(allMatch.all { it % 2 == 0 })
    println(allMatch.any { it % 2 == 0 })

    val noMatch = setOf(1, 3, 5)
    println(noMatch.filter { it % 2 == 0 })
    println(noMatch.filterNot { it % 2 == 0 })
    println(noMatch.all { it % 2 == 0 })
    println(noMatch.any { it % 2 == 0 })
}

private fun case_stdlib_kotlin_collections_n_ArrayList() {
    val input: Collection<Int> = listOf(1, 2, 3)
    val empty = ArrayList<Int>()
    val capacity = ArrayList<Int>(4)
    val copied = ArrayList(input)
    val fromFactory = arrayListOf(4, 5)

    empty.add(0)
    val mutable: MutableList<Int> = empty
    mutable.add(6)

    println(empty.size)
    println(capacity.size)
    println(copied.size)
    println(fromFactory.size)
    println(empty is ArrayList<*>)
    println(empty is MutableList<*>)
    println(empty is RandomAccess)

    // BUG-247 regression: clear() on an empty ArrayList used to crash
    // (kk_array_get_inbounds), because the inherited AbstractMutableList
    // default routed through listIterator(), which reads the modCount field.
    val toClear = ArrayList<Int>()
    val emptyIterator = toClear.listIterator()
    println(emptyIterator.hasNext())
    val emptySubList = toClear.subList(0, 0)
    println(emptySubList.size)
    toClear.clear()
    println(toClear.isEmpty())
    toClear.add(1)
    toClear.add(2)
    toClear.clear()
    println(toClear.isEmpty())
}

private fun nullableCollectionList(value: List<Int>?) = value.isNullOrEmpty()
private fun nullableCollectionSet(value: Set<Int>?) = value.isNullOrEmpty()
private fun nullableCollectionMap(value: Map<String, Int>?) = value.isNullOrEmpty()
private fun nullableCollectionArray(value: Array<Int>?) = value.isNullOrEmpty()
private fun nullableCollectionCollection(value: Collection<Int>?) = value.isNullOrEmpty()

private fun caseNullableCollectionsIsNullOrEmptyAtRuntime() {
    println(nullableCollectionList(null))
    println(nullableCollectionList(emptyList()))
    println(nullableCollectionList(listOf(1)))
    println(nullableCollectionSet(null))
    println(nullableCollectionSet(emptySet()))
    println(nullableCollectionSet(setOf(1)))
    println(nullableCollectionMap(null))
    println(nullableCollectionMap(emptyMap()))
    println(nullableCollectionMap(mapOf("entry" to 1)))
    println(nullableCollectionArray(null))
    println(nullableCollectionArray(emptyArray()))
    println(nullableCollectionArray(arrayOf(1)))
    println(nullableCollectionCollection(null))
    println(nullableCollectionCollection(emptySet()))
    println(nullableCollectionCollection(setOf(1)))
}

private fun casePrimitiveArgumentBoxedWhenAddedToMutableCollections() {
    // Reported bug: literal-built list seeds boxed Chars, add('d') must match.
    val chars = mutableListOf('a', 'b', 'c')
    chars.add('d')
    println(chars)

    // Generalization: an empty MutableList<Char>.
    val fresh = mutableListOf<Char>()
    fresh.add('x')
    fresh.add('y')
    println(fresh)

    // add(index, element) insertion.
    val ins = mutableListOf('a', 'c')
    ins.add(1, 'b')
    println(ins)

    // nullableCollectionSet(index, element) via indexed assignment.
    val seq = mutableListOf('a', 'b', 'c')
    seq[1] = 'z'
    println(seq)

    // MutableSet.add(Char).
    val set = mutableSetOf<Char>()
    set.add('m')
    println(set)

    // Boolean elements must render as true/false, not 0/1.
    val flags = mutableListOf<Boolean>()
    flags.add(true)
    flags.add(false)
    println(flags)

    // Double elements must render as their value, not the raw bit pattern.
    val reals = mutableListOf<Double>()
    reals.add(1.5)
    println(reals)

    // Regression: Int elements still render as their decimal value.
    val nums = mutableListOf<Int>()
    nums.add(100)
    println(nums)
}

private fun case_stdlib_kotlin_collections_n_HashMap() {
    val map = HashMap<String, Int>()
    map["a"] = 1
    map["b"] = 2
    val typed: HashMap<String, Int> = HashMap<String, Int>()
    typed["typed"] = 4

    val mutable: MutableMap<String, Int> = map
    mutable["c"] = 3
    println(map["a"])
    println(map.remove("b"))
    println(map["missing"])
    println(map.size)
    println(map.entries.toList().joinToString(",") { "${it.key}=${it.value}" })

    val copy = HashMap(map)
    println(copy == map)
    println(map == copy)
    println(map is HashMap<*, *>)
    println(map is MutableMap<*, *>)

    val withCapacity = HashMap<String, Int>(8)
    val withLoadFactor = HashMap<String, Int>(8, 0.75f)
    withCapacity["capacity"] = 8
    withLoadFactor["load"] = 75
    println(withCapacity.size + withLoadFactor.size + typed.size)
}

// KSP-936: source-backed kotlin.collections.HashSet keeps its nominal class
// identity while reusing the shared mutable-set storage and operation bridges.

// Call the Kotlin extension explicitly via aliases, not the Java 21
// SequencedCollection member with a different empty exception message.
private fun caseMutableListEndpointExtensionContract() {
    for (last in listOf(false, true)) {
        for (empty in listOf(false, true)) {
            val backing = if (empty) mutableListOf<String?>() else mutableListOf<String?>(null, "center", null)
            val trace = mutableListOf<String>()
            val observed: MutableList<String?> = object : MutableList<String?> by backing {
                override val size: Int
                    get() { trace.add("size"); return backing.size }
                override fun isEmpty(): Boolean {
                    trace.add("empty")
                    return backing.isEmpty()
                }
                override fun removeAt(index: Int): String? {
                    trace.add("remove:$index")
                    return backing.removeAt(index)
                }
            }
            try {
                println(if (last) observed.removeLastKotlinExtension() else observed.removeFirstKotlinExtension())
            } catch (failure: NoSuchElementException) {
                println(failure.message)
            }
            println(trace)
            println(backing)
        }
        val nullable: MutableList<String?> = mutableListOf(null, "middle", null)
        println(if (last) nullable.removeLastOrNull() else nullable.removeFirstOrNull())
        println(nullable)
        val emptyList: MutableList<String?> = mutableListOf()
        println(if (last) emptyList.removeLastOrNull() else emptyList.removeFirstOrNull())
        println(emptyList)
    }
}

private fun caseCodegenCollectionRemoveFirstMutatesMutableList() {
    val values = mutableListOf(10, 20, 30)
    println(values.removeFirst())
    println(values)
    val typed: MutableList<Int> = mutableListOf(40, 50)
    println(typed.removeFirst())
    println(typed)
}

private fun caseCodegenCollectionRemoveFirstOrNullMutatesMutableList() {
    val values = mutableListOf(10, 20)
    println(values.removeFirstOrNull() ?: -1)
    println(values)
    println(values.removeFirstOrNull() ?: -1)
    println(values)
    println(values.removeFirstOrNull() ?: -1)
    println(values)
}

private fun caseCodegenCollectionRemoveLastMutatesMutableList() {
    val values = mutableListOf(10, 20, 30)
    println(values.removeLast())
    println(values)
    val typed: MutableList<Int> = mutableListOf(40, 50)
    println(typed.removeLast())
    println(typed)
}

private class IterableSetKey(val group: Int, val label: String) {
    override fun equals(other: Any?): Boolean =
        other is IterableSetKey && other.group == group
    override fun hashCode(): Int = group
}

private fun caseNonCollectionToSetCanonicalSmallResults() {
    val first = IterableSetKey(1, "first")
    val duplicate = IterableSetKey(1, "duplicate")
    val second = IterableSetKey(2, "second")
    for (values in listOf(
        emptyList<IterableSetKey?>(),
        listOf<IterableSetKey?>(null, null),
        listOf<IterableSetKey?>(first),
        listOf<IterableSetKey?>(first, duplicate),
        listOf<IterableSetKey?>(first, duplicate, second, null)
    )) {
        val trace = mutableListOf<String>()
        val source: Iterable<IterableSetKey?> = object : Iterable<IterableSetKey?> {
            override fun iterator(): Iterator<IterableSetKey?> {
                trace.add("iterator")
                val cursor = values.iterator()
                return object : Iterator<IterableSetKey?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return cursor.hasNext()
                    }
                    override fun next(): IterableSetKey? {
                        trace.add("next:$index")
                        index += 1
                        return cursor.next()
                    }
                }
            }
        }
        val result = source.toSet()
        println(trace)
        println(result.map { it?.label })
        println(result === emptySet<IterableSetKey?>())
        if (values.isNotEmpty()) println(result.first() === values[0])
        try {
            val cursor = result.iterator() as MutableIterator<IterableSetKey?>
            if (cursor.hasNext()) {
                cursor.next()
                cursor.remove()
                println("removed")
            } else {
                println("mutable empty iterator")
            }
        } catch (e: ClassCastException) {
            println("ClassCastException")
        } catch (e: UnsupportedOperationException) {
            println("UnsupportedOperationException")
        }
        println(result.map { it?.label })
        println(values.map { it?.label })
    }
}

private fun case_stdlib_kotlin_collections_n_HashSet() {
    val source: HashSet<Int> = HashSet<Int>()
    source.add(1)
    source.add(1)
    source.add(2)

    val sized = HashSet<Int>(8)
    sized.add(6)
    println(sized.size)

    val copied = HashSet(source)
    source.add(3)
    copied.add(4)

    println(source.size)
    println(copied.size)
    println(copied is HashSet<*>)
    println(copied is MutableSet<*>)

    val mutable: MutableSet<Int> = copied
    mutable.add(5)
    println(copied.size)
    println(copied.contains(3))
    println(source.contains(4))

    val expected = HashSet(listOf(1, 2, 4, 5))
    println(copied == expected)
    println(copied.hashCode() == expected.hashCode())

    var iterated = ""
    for (value in copied) {
        iterated += "$value,"
    }
    println(iterated)
}

private interface BridgeFixtureCustomList : List<Int>

private class BridgeFixtureCustomListImpl(private val backing: List<Int>, private val declaredSize: Int = 42) : BridgeFixtureCustomList {
    override val size: Int get() = declaredSize
    override fun isEmpty(): Boolean = false
    override fun iterator(): Iterator<Int> = backing.iterator()
    override fun contains(element: Int): Boolean = backing.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = backing.containsAll(elements)
    override fun get(index: Int): Int = backing[index]
    override fun indexOf(element: Int): Int = backing.indexOf(element)
    override fun lastIndexOf(element: Int): Int = backing.lastIndexOf(element)
    override fun listIterator(): ListIterator<Int> = backing.listIterator()
    override fun listIterator(index: Int): ListIterator<Int> = backing.listIterator(index)
    override fun subList(fromIndex: Int, toIndex: Int): List<Int> = backing.subList(fromIndex, toIndex)
}

private fun caseListMembersDispatchToKotlinImplementation() {
    val concrete: BridgeFixtureCustomList = BridgeFixtureCustomListImpl(listOf(1, 2, 3))
    val list: List<Int> = concrete
    val collection: Collection<Int> = concrete
    println(concrete.size)
    println(list.size)
    println(collection.size)
    println(concrete.isEmpty())
    println(list.isEmpty())
    println(collection.isEmpty())
    println(concrete[1])
    println(list[1])
    println(concrete.listIterator(1).next())
    println(list.listIterator(2).next())
    val zeroSize: Collection<Int> = BridgeFixtureCustomListImpl(listOf(1), 0)
    println(zeroSize.size)
    println(zeroSize.isEmpty())
}

private class TrackedMutableList : AbstractMutableList<Int>() {
    val backing = mutableListOf(1, 2, 3)
    var calls = ""
    override val size: Int get() = backing.size
    override fun get(index: Int): Int = backing[index]
    override fun set(index: Int, element: Int): Int { calls += "s"; return backing.set(index, element) }
    override fun add(element: Int): Boolean { calls += "a"; return backing.add(element) }
    override fun add(index: Int, element: Int) { calls += "i"; backing.add(index, element) }
    override fun addAll(elements: Collection<Int>): Boolean { calls += "A"; return backing.addAll(elements) }
    override fun addAll(index: Int, elements: Collection<Int>): Boolean { calls += "B"; return backing.addAll(index, elements) }
    override fun removeAt(index: Int): Int {
        calls += "d"
        if (index == 99) throw IllegalStateException("removeAt-override")
        return backing.removeAt(index)
    }
    override fun remove(element: Int): Boolean { calls += "r"; return backing.remove(element) }
    override fun clear() { calls += "c"; backing.clear() }
    override fun removeAll(elements: Collection<Int>): Boolean { calls += "R"; return backing.removeAll(elements) }
    override fun retainAll(elements: Collection<Int>): Boolean { calls += "T"; return backing.retainAll(elements) }
    override fun iterator(): MutableIterator<Int> { calls += "j"; return backing.iterator() }
    override fun listIterator(): MutableListIterator<Int> { calls += "l"; return backing.listIterator() }
    override fun listIterator(index: Int): MutableListIterator<Int> { calls += "L"; return backing.listIterator(index) }
    override fun subList(fromIndex: Int, toIndex: Int): MutableList<Int> { calls += "u"; return backing.subList(fromIndex, toIndex) }
}

private fun <T> exerciseListMutations(
    list: MutableList<T>,
    group: Collection<T>,
    array: Array<T>,
    sequence: Sequence<T>,
    predicate: (T) -> Boolean
) {
    println(list.removeAll(elements = group))
    println(list)
    println(list.retainAll(array))
    println(list)
    println(list.removeAll(sequence))
    println(list)
    println(list.retainAll(predicate = predicate))
    println(list)
}

private fun caseMutableListOverloadOwnership() {
    val values = mutableListOf<Int?>(1, null, 2, 3, 2, 4)
    exerciseListMutations(values, listOf(4), arrayOf(null, 2, 3), sequenceOf(3, 8)) { value ->
        println(value)
        value != null
    }
    val more = mutableListOf<Int?>(1, null, 2, 3, 2, 4)
    println(more.retainAll(elements = listOf(1, null, 2, 4)))
    println(more.removeAll(elements = arrayOf(1, 4)))
    println(more.retainAll(sequenceOf(null, 2)))
    println(more.removeAll { value ->
        println(value)
        value == null
    })
    println(more)
}

@Suppress("DEPRECATION_ERROR")
private fun caseMutableListMutationDispatch() {
    val concrete = TrackedMutableList()
    val list: MutableList<Int> = concrete
    println(list.set(0, 10))
    println(list.add(4))
    list.add(1, 9)
    println(list.addAll(listOf(5, 6)))
    println(list.addAll(emptyList<Int>()))
    println(list.addAll(2, listOf(7, 8)))
    println(list.addAll(0, emptyList<Int>()))
    println(list.removeAt(1))
    println(list.remove(3))
    println(list.remove(99))
    println(list.removeAll(listOf(2, 7)))
    println(list.removeAll(listOf(2, 7)))
    println(list.retainAll(listOf(10, 8, 5, 6)))
    println(list.retainAll(listOf(10, 8, 5, 6)))
    println(concrete.backing)
    val iterator = list.iterator()
    println(iterator.next())
    iterator.remove()
    val fromStart = list.listIterator()
    println(fromStart.next())
    fromStart.set(80)
    val fromIndex = list.listIterator(1)
    println(fromIndex.next())
    fromIndex.add(55)
    val sub = list.subList(1, 3)
    sub[0] = 50
    println(concrete.backing)
    try { list.add(-1, 0) } catch (e: IndexOutOfBoundsException) { println("addAt-oob") }
    try { list.addAll(-1, listOf(0)) } catch (e: IndexOutOfBoundsException) { println("addAllAt-oob") }
    try { list.removeAt(99) } catch (e: IllegalStateException) { println(e.message) }
    println(list.remove(index = 2))
    list.clear()
    println(concrete.backing)
    println(concrete.calls)
    val predicates = mutableListOf(80, 50, 55, 6)
    println(predicates.removeAll { it == 50 })
    println(predicates.retainAll { it == 80 })
    println(predicates)
    for (mode in 0..1) {
        for (scenario in 0..3) {
            val observed = TrackedMutableList()
            val values: MutableList<Int> = observed
            val predicate: (Int) -> Boolean = { value ->
                observed.calls += "p$value"
                if (scenario == 0 && value == 2) throw IllegalStateException("list predicate")
                val remove = when (scenario) {
                    1 -> false
                    2 -> true
                    else -> value == 1
                }
                if (mode == 0) remove else !remove
            }
            try {
                println(if (mode == 0) values.removeAll(predicate) else values.retainAll(predicate))
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(observed.calls)
            println(observed.backing)
        }
    }
    val arrayList = ArrayList<Int>()
    arrayList.addAll(listOf(1, 2, 2))
    println(arrayList.remove(2))
    println(arrayList.remove(99))
    println(arrayList)
}





private fun case_stdlib_kotlin_collections_n_List_interface() {
    var calls = 0
    val values = List(4) { index ->
        calls += 1
        index * 3
    }

    println(values.size)
    println(calls)
    println(values[1])
    println(values.getOrNull(8))
    println(values.getOrElse(8) { -1 })
    println(values.elementAt(2))

    try {
        List(-1) { 0 }
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

// KSP-944: source-backed MutableList shell and initializer factory.
interface NestedGenericCollectionReader<T> {
    fun read(values: List<List<T>>): String = "default"
}
class NestedGenericCollectionIntReader : NestedGenericCollectionReader<Int> {
    fun read(values: Set<List<Int>>): String = "wrong"
    override fun read(values: List<List<Int>>): String = "nested"
}
class NestedGenericCollectionDefaultReader : NestedGenericCollectionReader<Int> {
    fun read(values: Set<List<Int>>): String = "wrong"
}
private fun case_migrated_nested_generic_collection_override() {
    val reader: NestedGenericCollectionReader<Int> = NestedGenericCollectionIntReader()
    val inherited: NestedGenericCollectionReader<Int> = NestedGenericCollectionDefaultReader()
    println(reader.read(listOf(listOf(1))))
    println(inherited.read(listOf(listOf(1))))
}


class CollectionThrowingOverrideProbe : MutableCollection<Int> {
    val failure = IllegalStateException("override")
    override val size: Int get() = 0
    override fun isEmpty(): Boolean = true
    override fun contains(element: Int): Boolean = false
    override fun containsAll(elements: Collection<Int>): Boolean = elements.isEmpty()
    override fun iterator(): MutableIterator<Int> = mutableListOf<Int>().iterator()
    override fun add(element: Int): Boolean { throw failure }
    override fun addAll(elements: Collection<Int>): Boolean { throw failure }
    override fun remove(element: Int): Boolean { throw failure }
    override fun removeAll(elements: Collection<Int>): Boolean { throw failure }
    override fun retainAll(elements: Collection<Int>): Boolean { throw failure }
    override fun clear() { throw failure }
}

private fun case_migrated_mutable_collection_override_throws() {
    val concrete = CollectionThrowingOverrideProbe()
    val collection: MutableCollection<Int> = concrete
    try { collection.remove(1); println("missed-remove") }
    catch (e: IllegalArgumentException) { println("wrong-type") }
    catch (e: IllegalStateException) { println("remove:" + (e === concrete.failure)) }
    try { collection.clear(); println("missed-clear") }
    catch (e: IllegalStateException) { println("clear:" + e.message) }
    try { collection.add(1); println("missed-add") }
    catch (e: IllegalStateException) { println("add:" + e.message) }
    try { collection.addAll(emptyList<Int>()); println("missed-addAll") }
    catch (e: IllegalStateException) { println("addAll:" + e.message) }
    try { collection.removeAll(emptyList<Int>()); println("missed-removeAll") }
    catch (e: IllegalStateException) { println("removeAll:" + e.message) }
    try {
        try { collection.retainAll(emptyList<Int>()) }
        catch (e: IllegalStateException) { throw e }
    } catch (e: IllegalStateException) { println("retainAll:" + (e === concrete.failure)) }
    println("continued")
}


private class BulkMutationInput(private val items: List<Int>, private val trace: MutableList<String>) : Collection<Int> {
    override val size: Int get() { trace.add("size"); return items.size }
    override fun isEmpty(): Boolean { trace.add("empty"); return items.isEmpty() }
    override fun contains(element: Int): Boolean { trace.add("contains:$element"); return items.contains(element) }
    override fun containsAll(elements: Collection<Int>): Boolean = items.containsAll(elements)
    override fun iterator(): Iterator<Int> { trace.add("iterator"); return items.iterator() }
}

private fun caseCustomCollectionBulkMutation() {
    val trace = mutableListOf<String>()
    val input = BulkMutationInput(listOf(2), trace)
    val list = mutableListOf<Int>()
    println(list.addAll(input)); println(list); println(trace); trace.clear()
    println(list.addAll(0, input)); println(list); println(trace); trace.clear()
    println(list.removeAll(input)); println(list); println(trace); trace.clear()
    val set = linkedSetOf(1, 2, 3)
    println(set.removeAll(input)); println(set); println(trace); trace.clear()
    println(set.addAll(input)); println(set); println(trace); trace.clear()
    println(set.removeAll(BulkMutationInput(listOf(1, 2, 3, 4), trace)))
    println(set); println(trace); trace.clear()
    val map = mutableMapOf(1 to 1, 2 to 2, 3 to 3)
    println(map.keys.removeAll(input)); println(map); println(trace); trace.clear()
    println(map.keys.retainAll(BulkMutationInput(listOf(3), trace)))
    println(map); println(trace)
}

class CollectionCustomDispatchProbe : MutableCollection<Int> {
    val backing = mutableListOf(1, 2, 2, 3)
    var calls: String = ""
    override val size: Int get() = backing.size
    override fun isEmpty(): Boolean = backing.isEmpty()
    override fun contains(element: Int): Boolean = backing.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = backing.containsAll(elements)
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun add(element: Int): Boolean { calls += "a"; return backing.add(element) }
    override fun remove(element: Int): Boolean { calls += "r"; return backing.remove(element) }
    override fun addAll(elements: Collection<Int>): Boolean { calls += "A"; return backing.addAll(elements) }
    override fun removeAll(elements: Collection<Int>): Boolean { calls += "R"; return backing.removeAll(elements) }
    override fun retainAll(elements: Collection<Int>): Boolean { calls += "T"; return backing.retainAll(elements) }
    override fun clear() { calls += "c"; backing.clear() }
}

private fun case_migrated_mutable_collection_custom_dispatch() {
    val concrete = CollectionCustomDispatchProbe()
    val values: MutableCollection<Int> = concrete
    println(values.add(4))
    println(values.remove(2))
    println(concrete.backing)
    println(values.remove(99))
    println(values.addAll(listOf(5, 6)))
    println(values.addAll(emptyList<Int>()))
    println(values.removeAll(listOf(2, 5)))
    println(values.removeAll(listOf(99)))
    println(concrete.backing)
    println(values.retainAll(listOf(1, 6)))
    println(values.retainAll(listOf(1, 6)))
    println(concrete.backing)
    val iterator = values.iterator()
    println(iterator.next())
    iterator.remove()
    println(concrete.backing)
    values.clear()
    println(concrete.backing)
    println(concrete.calls)
}

class ListThrowingRemoveProbe : AbstractMutableList<Int>() {
    override val size: Int get() = 0
    override fun get(index: Int): Int = throw IndexOutOfBoundsException()
    override fun set(index: Int, element: Int): Int = throw IndexOutOfBoundsException()
    override fun add(index: Int, element: Int) { throw IndexOutOfBoundsException() }
    override fun removeAt(index: Int): Int = throw IndexOutOfBoundsException()
    override fun remove(element: Int): Boolean { throw IllegalStateException("remove-override") }
}
private fun case_migrated_mutable_list_remove_override_throws() {
    val list: MutableList<Int> = ListThrowingRemoveProbe()
    try { list.remove(1); println("accepted") }
    catch (e: IllegalStateException) { println(e.message) }
}

open class ArrayListGetProbeBase : ArrayList<String>()

class ArrayListGetProbeList : ArrayListGetProbeBase() {
    public override fun get(index: Int): String = "ArrayListGetProbeList.get()"
}

fun arrayListGetProbeBox(): String {
    val myStringList = ArrayListGetProbeList()
    myStringList.add("first element")
    if (myStringList.get(0) != "ArrayListGetProbeList.get()") return "Fail #1"
    val base: ArrayListGetProbeBase = myStringList
    val arrayList: ArrayList<String> = myStringList
    if (base.get(0) != "ArrayListGetProbeList.get()") return "Fail #2"
    if (arrayList.get(0) != "ArrayListGetProbeList.get()") return "Fail #3"
    return "OK"
}

private fun case_migrated_array_list_get_intermediate_override() {
    println(arrayListGetProbeBox())
}


class CustomMutableSetBulkProbe : MutableSet<Int> {
    val backing = mutableSetOf(1, 2, 3)
    var calls = ""
    override val size: Int get() = backing.size
    override fun isEmpty(): Boolean = backing.isEmpty()
    override fun contains(element: Int): Boolean = backing.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = backing.containsAll(elements)
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun add(element: Int): Boolean = backing.add(element)
    override fun addAll(elements: Collection<Int>): Boolean = backing.addAll(elements)
    override fun clear() { backing.clear() }
    override fun remove(element: Int): Boolean = backing.remove(element)
    override fun removeAll(elements: Collection<Int>): Boolean {
        calls += "R"
        if (elements.contains(99)) throw IllegalStateException("removeAll-override")
        return backing.removeAll(elements)
    }
    override fun retainAll(elements: Collection<Int>): Boolean {
        calls += "T"
        if (elements.contains(99)) throw IllegalStateException("retainAll-override")
        return backing.retainAll(elements)
    }
}

fun exerciseMutableSetBulkProbe(set: MutableSet<Int>) {
    println(set.removeAll(listOf(2, 2, 7)))
    println(set.removeAll(listOf(2)))
    println(set.removeAll(emptyList<Int>()))
    println(set.contains(1))
    println(set.contains(2))
    println(set.contains(3))
    println(set.size)
    println(set.retainAll(listOf(3, 3, 7)))
    println(set.retainAll(listOf(3)))
    println(set.contains(1))
    println(set.contains(3))
    println(set.size)
    try { set.removeAll(listOf(99)); println("removeAll-bypassed") }
    catch (e: IllegalStateException) { println(e.message) }
    try { set.retainAll(listOf(99)); println("retainAll-bypassed") }
    catch (e: IllegalStateException) { println(e.message) }
    println(set.size)
    println(set.retainAll(emptyList<Int>()))
    println(set.retainAll(emptyList<Int>()))
    println(set.size)
}

private fun case_migrated_mutable_set_custom_bulk_throws() {
    val source = CustomMutableSetBulkProbe()
    exerciseMutableSetBulkProbe(source)
    println(source.calls)
    val box = mutableSetOf(1, 2, 3)
    println(box.removeAll(listOf(2, 2)))
    println(box.removeAll(listOf(2)))
    println(box.retainAll(listOf(3)))
    println(box.retainAll(listOf(3)))
    println(box.size)
}

class InheritedMutableSetBulkProbe : AbstractMutableSet<Int>() {
    val backing = mutableSetOf(1, 2, 3)
    override val size: Int get() = backing.size
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun add(element: Int): Boolean = backing.add(element)
}
private fun case_migrated_mutable_set_inherited_bulk() {
    val source = InheritedMutableSetBulkProbe()
    val set: MutableSet<Int> = source
    println(set.removeAll(listOf(2, 2)))
    println(set.removeAll(listOf(2)))
    println(set.retainAll(listOf(3)))
    println(set.retainAll(listOf(3)))
    println(set.size)
    println(set.contains(3))
}

private fun caseMutableCollectionEdgeCases() {
    val zipped = listOf(1, 2, 3).zip(listOf("a", "b"))
    println(zipped)
    println(zipped.unzip().first)
    println(zipped.unzip().second)

    val map = mutableMapOf("a" to 1)
    map.putAll(mutableMapOf("b" to 2, "c" to 3))
    println(map.keys.toList())
    println(map.values.toList())

    val numbers = mutableListOf(1, 2, 3, 4, 5)
    numbers.removeAll(listOf(2, 5))
    println(numbers)

    numbers.retainAll(listOf(1, 4))
    println(numbers)

    val subtractable = mutableListOf(1, 2, 2, 3)
    subtractable -= 2
    subtractable -= listOf(3)
    println(subtractable)

    val mutableSet = mutableSetOf(1, 2, 3)
    mutableSet -= 2
    mutableSet -= listOf(3)
    println(mutableSet)
}

class RegressionMutableList : MutableList<Int> {
    private val backing = mutableListOf(7, 8, 9)
    override val size: Int get() = backing.size
    override fun get(index: Int): Int = backing[index]
    override fun isEmpty(): Boolean = backing.isEmpty()
    override fun contains(element: Int): Boolean = backing.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = backing.containsAll(elements)
    override fun indexOf(element: Int): Int = backing.indexOf(element)
    override fun lastIndexOf(element: Int): Int = backing.lastIndexOf(element)
    override fun iterator(): MutableIterator<Int> = backing.iterator()
    override fun listIterator(): MutableListIterator<Int> = backing.listIterator()
    override fun listIterator(index: Int): MutableListIterator<Int> = backing.listIterator(index)
    override fun subList(fromIndex: Int, toIndex: Int): MutableList<Int> = backing.subList(fromIndex, toIndex)
    override fun set(index: Int, element: Int): Int = backing.set(index, element)
    override fun add(index: Int, element: Int) = backing.add(index, element)
    override fun removeAt(index: Int): Int = backing.removeAt(index)
    override fun add(element: Int): Boolean = backing.add(element)
    override fun remove(element: Int): Boolean = backing.remove(element)
    override fun addAll(elements: Collection<Int>): Boolean = backing.addAll(elements)
    override fun addAll(index: Int, elements: Collection<Int>): Boolean = backing.addAll(index, elements)
    override fun removeAll(elements: Collection<Int>): Boolean = backing.removeAll(elements)
    override fun retainAll(elements: Collection<Int>): Boolean = backing.retainAll(elements)
    override fun clear() = backing.clear()
}

fun describe(list: MutableList<Int>): String {
    val parts = mutableListOf<String>()
    for (value in list) {
        parts.add(value.toString())
    }
    return "[" + parts.joinToString(", ") + "]"
}

private fun caseMutableListCovarianceRegression() {
    val list = RegressionMutableList()
    println(describe(list))

    val it: MutableIterator<Int> = list.iterator()
    var sum = 0
    while (it.hasNext()) sum += it.next()
    println(sum)

    val sub: MutableList<Int> = list.subList(0, 2)
    println(describe(sub))

    list.add(1, 100)
    println(describe(list))

    println(list.addAll(2, listOf(200, 300)))
    println(describe(list))
}

private fun caseMigratedCollectionCountEdgeCases() {
    val values = listOf(1, 2, 3, 4)
    println(values.count())
    println(values.count { it % 2 == 0 })

    val array = arrayOf(1, 2, 3, 4)
    println(array.count())
    println(array.count { it > 2 })

    val map = mapOf("a" to 1, "b" to 2, "c" to 3)
    println(map.count())
    println(map.count { it.value >= 2 })
}

private fun caseMigratedCollectionDistinctByEdgeCases() {
    val values = listOf(1, 2, 3, 4, 5)
    println(values.distinctBy { it % 2 })
}

data class Ver(val n: Int) : Comparable<Ver> {
    override fun compareTo(other: Ver): Int = n.compareTo(other.n)
}
class Bag(val items: List<String>) : Iterable<String> {
    override fun iterator(): Iterator<String> = items.iterator()
}
private fun caseMigratedExtremaResolveThroughOverloads() {
    val bonus = 1
    val words = listOf("aa", "b", "cccc")
    println(listOf(3, 9, 1).max())
    println(listOf(2.5, -1.0, 7.25).minOrNull())
    println(setOf(1.5f, 0.5f).max())
    println(listOf(Ver(2), Ver(5)).max())
    println(Bag(listOf("b", "c", "a")).minOrNull())
    println(sequenceOf(5, 1, 4).max())
    println((1..5).max())
    println(words.maxBy { it.length + bonus })
    println(emptyList<String>().minByOrNull { it.length })
    println(sequenceOf("x", "yyy").maxBy { it.length })
    println(Bag(listOf("p", "qq")).maxBy { it.length })
    println((1..6).maxBy { it % 4 })
    println(mapOf("a" to 3, "b" to 7).minByOrNull { it.value }?.key)
    try { println(emptyList<Int>().max()) } catch (e: NoSuchElementException) { println("NSEE") }
println(listOf(1.0, Double.NaN, 3.0).min())
println(setOf(1.0, Double.NaN).minOrNull())
println(listOf(1.0f, Float.NaN).min())
println(sequenceOf(1.0, Double.NaN).min())
}

private fun caseMigratedIterableLastFamilyMatchesKotlinSemantics() {
    val values: Iterable<Int> = listOf(1, 2, 2, 4)
    println(values.last())
    println(values.last { it % 2 == 0 })
    println(values.lastIndexOf(2))
    println(values.lastOrNull())
    println(values.lastOrNull { it > 10 } ?: -1)
}

private fun caseMigratedListSumOfUsesListRuntime() {
    val values = listOf(1, 2, 3)
    println(values.sumOf { it * 2 })
    println(emptyList<Int>().sumOf { it * 10 })
    println(values.sumOf { it.toLong() })
    println(values.sumOf { it.toDouble() })
    println(emptyList<Int>().sumOf { it.toLong() })
    println(emptyList<Int>().sumOf { it.toDouble() })
}

private fun caseMutableCollectionIteratorCovariance() {
    val list: MutableList<Int> = mutableListOf(1, 2, 3)
    val listIter: MutableIterator<Int> = list.iterator()
    var listSum = 0
    while (listIter.hasNext()) listSum += listIter.next()
    println(listSum)

    val set: MutableSet<Int> = mutableSetOf(10, 20, 30)
    val setIter: MutableIterator<Int> = set.iterator()
    var setSum = 0
    while (setIter.hasNext()) setSum += setIter.next()
    println(setSum)

    var forSum = 0
    for (x in list) forSum += x
    println(forSum)
}


class DiffAbstractOpenList : AbstractList<Int>() {
    override val size: Int get() = 1
    override fun get(index: Int): Int = 7
    override fun indexOf(element: Int): Int = 101
    override fun lastIndexOf(element: Int): Int = 202
    override fun subList(fromIndex: Int, toIndex: Int): List<Int> = listOf(303)
}
fun <L : List<Int>> diffAbstractOpenBoundedIndex(list: L): Int = list.indexOf(7)
fun <L : List<Int>> diffAbstractOpenBoundedLastIndex(list: L): Int = list.lastIndexOf(7)
fun <L : List<Int>> diffAbstractOpenBoundedSubList(list: L): Int = list.subList(0, 1)[0]
private fun caseAbstractListOpenDispatch() {
    val abstract: AbstractList<Int> = DiffAbstractOpenList()
    val list: List<Int> = abstract
    println(abstract.indexOf(7))
    println(abstract.lastIndexOf(7))
    println(abstract.subList(0, 1)[0])
    println(list.indexOf(7))
    println(list.lastIndexOf(7))
    println(list.subList(0, 1)[0])
    println(diffAbstractOpenBoundedIndex(list))
    println(diffAbstractOpenBoundedLastIndex(list))
    println(diffAbstractOpenBoundedSubList(list))
    println(listOf(7, 8, 7).indexOf(7))
    println(listOf(7, 8, 7).lastIndexOf(7))
    val strings: List<String?> = listOf("a", null, "a")
    println(strings.indexOf("a"))
    println(strings.lastIndexOf("a"))
    println(strings.indexOf(null))
    println(strings.lastIndexOf("missing"))
    val builtin: List<Int> = mutableListOf(7, 8, 7)
    println(builtin.indexOf(7))
    println(builtin.lastIndexOf(7))
}

class DiffAbstractOverrideList : AbstractList<Int>() {
    override val size: Int get() = 1
    override fun get(index: Int): Int = 7
    override fun indexOf(element: Int): Int = 101
    override fun lastIndexOf(element: Int): Int = 202
    override fun subList(fromIndex: Int, toIndex: Int): List<Int> = listOf(303)
}

class DiffAbstractViewList<T>(private val backing: MutableList<T>) : AbstractList<T>() {
    override val size: Int get() = backing.size
    override fun get(index: Int): T = backing[index]
}

fun <L : List<Int>> diffAbstractViewBoundedIndex(list: L): Int = list.indexOf(7)
fun <L : List<Int>> diffAbstractViewBoundedLastIndex(list: L): Int = list.lastIndexOf(7)
fun <L : List<Int>> diffAbstractViewBoundedSubList(list: L): Int = list.subList(0, 1)[0]

private class DiffAbstractMutableViewList(private val backing: MutableList<Int?>) : AbstractMutableList<Int?>() {
    override val size: Int get() = backing.size
    override fun get(index: Int): Int? = backing[index]
    override fun add(index: Int, element: Int?) { backing.add(index, element); modCount++ }
    override fun removeAt(index: Int): Int? { val old = backing.removeAt(index); modCount++; return old }
    override fun set(index: Int, element: Int?): Int? = backing.set(index, element)
}

private fun caseAbstractListSemantics() {
    val abstract: AbstractList<Int> = DiffAbstractOverrideList()
    val list: List<Int> = abstract
    println(abstract.indexOf(7))
    println(abstract.lastIndexOf(7))
    println(abstract.subList(0, 1)[0])
    println(list.indexOf(7))
    println(list.lastIndexOf(7))
    println(list.subList(0, 1)[0])
    println(diffAbstractViewBoundedIndex(list))
    println(diffAbstractViewBoundedLastIndex(list))
    println(diffAbstractViewBoundedSubList(list))

    val backing = mutableListOf<Int?>(1, null, 1, 3)
    val values: AbstractList<Int?> = DiffAbstractViewList(backing)
    val widened: List<Int?> = values
    println(values.indexOf(1))
    println(values.lastIndexOf(1))
    println(widened.indexOf(null))
    println(widened.lastIndexOf(null))
    println(widened.indexOf(9))
    println(widened.lastIndexOf(9))
    println(values.equals(listOf(1, null, 1, 3)))
    println(values.equals(listOf(3, null, 1, 1)))
    println(values.equals(listOf(1)))
    println(values.equals(setOf(1, null, 3)))
    println(values.equals(null))
    println(values.hashCode())
    val empty: AbstractList<Int?> = DiffAbstractViewList(mutableListOf<Int?>())
    println(empty.indexOf(null))
    println(empty.lastIndexOf(null))
    println(empty.hashCode())
    println(empty.equals(emptyList<Int?>()))
    println(empty.subList(0, 0).size)

    val iterator = empty.iterator()
    println(iterator.hasNext())
    try { iterator.next() } catch (e: NoSuchElementException) { println("iterator-end") }
    val cursor = values.listIterator()
    println(cursor.nextIndex())
    println(cursor.previousIndex())
    println(cursor.hasPrevious())
    try { cursor.previous() } catch (e: NoSuchElementException) { println("iterator-start") }
    println(cursor.next())
    println(cursor.previous())
    val end = values.listIterator(values.size)
    println(end.hasNext())
    println(end.hasPrevious())
    println(end.nextIndex())
    println(end.previousIndex())
    try { end.next() } catch (e: NoSuchElementException) { println("list-iterator-end") }
    println(end.previous())
    try { values.listIterator(-1) } catch (e: IndexOutOfBoundsException) { println("iterator-negative") }
    try { values.listIterator(5) } catch (e: IndexOutOfBoundsException) { println("iterator-past-end") }
    try { values.subList(-1, 1) } catch (e: IndexOutOfBoundsException) { println("sub-negative") }
    try { widened.subList(0, 5) } catch (e: IndexOutOfBoundsException) { println("sub-past-end") }
    try { widened.subList(2, 1) } catch (e: IllegalArgumentException) { println("sub-reversed") }

    val view = widened.subList(1, 4)
    val nested = view.subList(1, 3)
    println(view.size)
    println(view[0])
    println(nested[0])
    backing[1] = 42
    backing[2] = 99
    println(view[0])
    println(view[1])
    println(nested[0])
    println(nested[1])
    try { view[-1] } catch (e: IndexOutOfBoundsException) { println("view-negative") }
    try { view[3] } catch (e: IndexOutOfBoundsException) { println("view-past-end") }
    println(widened.subList(4, 4).size)

    val mutable: AbstractMutableList<Int?> = DiffAbstractMutableViewList(mutableListOf(1, null, 1, 3))
    val equal: AbstractList<Int?> = DiffAbstractViewList(mutableListOf(1, null, 1, 3))
    println(mutable.equals(equal))
    println(equal.equals(mutable))
    println(mutable.hashCode() == equal.hashCode())
    println(mutable.equals(listOf(3, null, 1, 1)))
    println(mutable.equals(listOf(1)))
    println(mutable.equals(null))
    val mutableView = mutable.subList(1, 4)
    println(mutableView[0])
    println(mutableView[2])
    println(mutable.listIterator(4).hasNext())
    try { mutable.listIterator(-1) } catch (e: IndexOutOfBoundsException) { println("mutable-iterator-negative") }
    try { mutable.listIterator(5) } catch (e: IndexOutOfBoundsException) { println("mutable-iterator-past-end") }
    try { mutable.addAll(5, emptyList<Int?>()) } catch (e: IndexOutOfBoundsException) { println("mutable-addAll-past-end") }
    try { mutable.subList(-1, 1) } catch (e: IndexOutOfBoundsException) { println("mutable-sub-negative") }
    try { mutable.subList(0, 5) } catch (e: IndexOutOfBoundsException) { println("mutable-sub-past-end") }
    try { mutable.subList(2, 1) } catch (e: IllegalArgumentException) { println("mutable-sub-reversed") }
    try { mutableView[-1] } catch (e: IndexOutOfBoundsException) { println("mutable-view-negative") }
    try { mutableView[3] } catch (e: IndexOutOfBoundsException) { println("mutable-view-past-end") }
    println(mutable.subList(4, 4).size)
}

private fun caseListIteratorAtIndexAndAddAllAtIndex() {
    val backing = mutableListOf(1, 2, 3)
    val mutIter: MutableListIterator<Int> = backing.listIterator(1)
    println(mutIter.next())
    println(mutIter.hasPrevious())

    val readOnly: List<Int> = listOf(1, 2, 3)
    val roIter: ListIterator<Int> = readOnly.listIterator(2)
    println(roIter.next())

    val changed = backing.addAll(1, listOf(100, 200))
    println(changed)
    println(backing)
}

private fun caseArrayListRuntimeBacking() {
    val list = ArrayList<Int>()
    list.add(1)
    list.add(2)

    val iterator = list.listIterator()
    println(iterator.hasNext())
    println(iterator.next())

    val sub = list.subList(0, 1)
    sub.add(9)
    println(sub)
    println(list)

    val items = arrayListOf(0, 7)
    val cursor = items.listIterator()
    try { println(cursor.previous()) } catch (_: NoSuchElementException) { println("start") }
    println(cursor.next())
    println(cursor.next())
    println(cursor.previous())
    items.add(9)
    try { println(cursor.previous()) } catch (_: ConcurrentModificationException) { println("modified") }
    val empty = arrayListOf<Int>().listIterator()
    try { println(empty.previous()) } catch (_: NoSuchElementException) { println("empty") }
}

private fun caseMutableListIteratorSetAddRemove() {
    val backing = mutableListOf(1, 2, 3)
    val mutIter: MutableListIterator<Int> = backing.listIterator()
    mutIter.next()
    mutIter.set(99)
    println(backing)
    mutIter.next()
    mutIter.add(50)
    println(backing)
    mutIter.next()
    mutIter.remove()
    println(backing)
}

private fun caseKuu1394MutableListEnds() {
    println("[kuu1394_mutable_list_ends]")
    val l = mutableListOf(2, 3)
    l.addFirst(1)
    l.addLast(4)
    println(l)
    val e = mutableListOf<Int>()
    e.addLast(5)
    e.addFirst(0)
    println(e)
    val d = ArrayDeque<Int>()
    d.addFirst(1)
    d.addLast(2)
    println(d)
}

private fun case_stdlib_kotlin_collections_n_MutableList() {
    var calls = 0
    val values = MutableList(4) { index ->
        calls++
        index * 2
    }

    println(values)
    println("calls=$calls")

    values[1] = 99
    values.add(2, 7)
    val removed = values.removeAt(0)
    val throughInterface: MutableList<Int> = values
    println("removed=$removed values=$throughInterface")
    println("indexed=${throughInterface[1]} size=${throughInterface.size}")

    try {
        MutableList(-1) {
            calls += 100
            it
        }
        println("negative-not-thrown")
    } catch (e: IllegalArgumentException) {
        println("negative=${e.message}")
    }
    println("calls=$calls")

    val empty = MutableList(0) {
        calls += 1000
        it
    }
    println("empty=$empty calls=$calls")
}

private fun caseKuu1394MutableMapRemoveKeyValue() {
    println("[kuu1394_mutable_map_remove_key_value]")
    val m = mutableMapOf(1 to "a", 2 to "b")
    println(m.remove(1, "a"))
    println(m.remove(1, "a"))
    println(m.remove(2, "x"))
    println(m.remove(9, "a"))
    val n = mutableMapOf<String, Int?>("a" to null, "b" to 2)
    println(n.remove("a", null))
    println(n.remove("b", null))
    val p: MutableMap<out Int, String> = mutableMapOf(5 to "v")
    println(p.remove(5, "v"))
    println(m)
}

// KSP-946: source-backed MutableMap with residual mutation and view dispatch.
private data class PutIfAbsentDiffVertex(val value: Int)
private fun casePutIfAbsentUsesCustomDataClassKeyEquality() {
    val adjacency: MutableMap<PutIfAbsentDiffVertex, MutableList<Int>> = linkedMapOf()
    val original = mutableListOf(2)
    println(adjacency.putIfAbsent(PutIfAbsentDiffVertex(1), original) == null)
    println(adjacency.putIfAbsent(PutIfAbsentDiffVertex(1), mutableListOf(3)) === original)
    println(adjacency[PutIfAbsentDiffVertex(1)] === original)
}

private class PutIfAbsentDiffPutFailureMap : AbstractMutableMap<String, String>() {
    override val entries: MutableSet<MutableMap.MutableEntry<String, String>>
        get() = mutableSetOf()
    override fun put(key: String, value: String): String? {
        throw IllegalStateException("put failed")
    }
}
private fun casePutIfAbsentPropagatesPutException() {
    try {
        PutIfAbsentDiffPutFailureMap().putIfAbsent("key", "value")
        println("missing exception")
    } catch (error: IllegalStateException) {
        println(error.message)
    }
}

// KUU-1860: Match Kotlin/JVM MutableMap.putIfAbsent for absent, present, and null mappings.
// Pinned upstream program: https://github.com/DmitryTsyvtsyn/Kotlin-Algorithms-and-Design-Patterns/blob/1f89f062a056e24cc289ffdd0c6e23cadf8df887/src/main/kotlin/structures/Graph.kt

private fun caseKuu1860MutableMapPutIfAbsentNative() {
    val values = linkedMapOf<String, String?>("null" to null, "present" to "old")
    println(values.putIfAbsent("new", "first"))
    println(values.putIfAbsent("present", "replacement"))
    println(values.putIfAbsent("null", "filled"))
    println(values.entries.joinToString(",") { "${it.key}=${it.value}" })
}

private fun case_stdlib_kotlin_collections_n_MutableMap() {
    val map: MutableMap<String, Int?> = mutableMapOf("present" to 1, "nullable" to null)
    map["present"] = 2
    println(map.put("present", null) ?: -1)
    println(map.put("missing", 3) ?: -2)
    println(map.remove("missing") ?: -3)
    println(map.remove("missing") ?: -4)
    map.putAll(mapOf("from" to 4))
    println(map.keys.sorted())
    println(map.values.toList().map { it ?: -5 }.sorted())
    println(map.entries.map { "${it.key}:${it.value ?: -6}" }.sorted())
    map.clear()
    println(map.isEmpty())
}


private fun caseCodegenListMinusElementRemovesFirstMatchingValue() {
    val values = listOf(1, 2, 2, 3)
    println(values.minusElement(2))
    println(values.minusElement(element = 9))
}

private fun case_stdlib_kotlin_collections_n_hash() {
    val emptyMap = hashMapOf<String?, String?>()
    emptyMap[null] = null
    println(emptyMap.size)
    println(emptyMap.containsKey(null))

    val map = hashMapOf("a" to 1, "a" to 2, "b" to 3)
    println(map.size)
    println(map["a"])
    println(map["b"])

    val pairs = arrayOf("c" to 4, "d" to 5)
    val spreadMap = hashMapOf<String, Int>(*pairs)
    println(spreadMap.size)
    println(spreadMap["d"])
    val nominal: HashMap<String?, Int?> = hashMapOf()
    val mutable: MutableMap<String?, Int?> = nominal
    mutable[null] = 5
    println("${nominal[null]}:${nominal is LinkedHashMap<*, *>}")
    val fromPairs: HashMap<String?, Int?> = hashMapOf(null to 1, "a" to null, null to 2)
    println("${fromPairs.size}:${fromPairs[null]}:${fromPairs.containsKey("a")}:${fromPairs["a"]}:${fromPairs is LinkedHashMap<*, *>}")
    val other = hashMapOf<String?, Int?>()
    println("${other.isEmpty()}:${nominal.size}")

    val emptySet = hashSetOf<String?>()
    emptySet.add(null)
    emptySet.add(null)
    println(emptySet.size)

    val set = hashSetOf(1, 2, 2)
    println(set.size)
    println(set.contains(2))

    val elements = arrayOf(3, 4, 4)
    val spreadSet = hashSetOf<Int>(*elements)
    println(spreadSet.size)
    println(emptyMap !== hashMapOf<String?, String?>())
    println(emptySet !== hashSetOf<String?>())
}

private data class CollectionExtremaPoint(val n: Int)
private class CollectionExtremaBag(val items: List<String>) : Iterable<String> {
    override fun iterator(): Iterator<String> = items.iterator()
}
private fun caseMaxOfFamilyResolvesThroughLambdaReturnTypeOverloads() {
    val bonus = 2
    val words = listOf("aa", "b", "cccc")
    println(words.maxOf { it.length + bonus })
    println(words.minOf { it })
    println(emptyList<String>().minOfOrNull { it.length })
    println(listOf(1.0, Double.NaN, 3.0).minOf { it })
    println(listOf(1.0, Double.NaN).minOfOrNull { it })
    println(listOf(1, 2).minOf { if (it == 1) Double.NaN else 0.5 })
    println(listOf(2, 7).minOf { it.toFloat() / 4 })
    println(setOf(3, 1, 2).maxOf { -it })
    println(CollectionExtremaBag(listOf("x", "yyy")).maxOf { it.length })
    println(sequenceOf(1.5, Double.NaN).maxOf { it })
    println(sequenceOf<Int>().maxOfOrNull { it })
    println(listOf(CollectionExtremaPoint(1), CollectionExtremaPoint(3)).maxOf(CollectionExtremaPoint::n))
    println(words.minOf(String::length))
    try { println(emptyList<Int>().maxOf { it }) } catch (e: NoSuchElementException) { println("NSEE") }
}

private class ObservedIterableEmptinessCollection(
    private val values: List<Int>,
    private val trace: MutableList<String>,
    private val mode: Int = 0
) : Collection<Int> {
    override val size: Int get() {
        trace.add("size")
        return values.size
    }
    override fun isEmpty(): Boolean {
        trace.add("isEmpty")
        if (mode == 1) error("empty-stop")
        return values.isEmpty()
    }
    override fun contains(element: Int): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = values.containsAll(elements)
    override fun iterator(): Iterator<Int> {
        trace.add("iterator")
        if (mode == 2) error("iterator-stop")
        val inner = values.iterator()
        return object : Iterator<Int> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return inner.hasNext()
            }
            override fun next(): Int {
                trace.add("next")
                return inner.next()
            }
        }
    }
}

private class ObservedPlainIterable(
    private val values: List<Int>,
    private val trace: MutableList<String>,
    private val failNext: Boolean = false
) : Iterable<Int> {
    override fun iterator(): Iterator<Int> {
        trace.add("iterator")
        val inner = values.iterator()
        return object : Iterator<Int> {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return inner.hasNext()
            }
            override fun next(): Int {
                trace.add("next")
                if (failNext) error("next-stop")
                return inner.next()
            }
        }
    }
}

private fun caseCodegenCollectionNoneEdgeCases() {
    val values = listOf(1, 2, 3)
    println(values.none())
    println(values.none { it > 3 })
    println(values.none { it == 2 })

    val emptyValues = emptyList<Int>()
    println(emptyValues.none())

    val array = arrayOf(1, 2, 3)
    println(array.none())
    println(array.none { it < 0 })

    val map = mapOf("a" to 1, "b" to 2)
    println(map.none { it.value > 2 })
    println(map.none { it.key == "a" })

    val set = setOf(1, 2, 3)
    println(set.none())
    println(set.none { it == 4 })

    val trace = mutableListOf<String>()
    val empty: Iterable<Int> = ObservedIterableEmptinessCollection(emptyList(), trace, 2)
    val predicate: (Int) -> Boolean = {
        trace.add("predicate:$it")
        it > 1
    }
    println(empty.any())
    println(empty.any(predicate))
    println(empty.all(predicate))
    println(trace)
    trace.clear()
    val nonEmpty: Iterable<Int> = ObservedIterableEmptinessCollection(listOf(1, 2, 3), trace)
    println(nonEmpty.any())
    println(nonEmpty.any(predicate))
    println(trace)
    trace.clear()
    println(nonEmpty.all(predicate))
    println(trace)
    trace.clear()
    val plain: Iterable<Int> = ObservedPlainIterable(listOf(1, 2, 3), trace)
    println(plain.any())
    println(plain.any(predicate))
    println(trace)
    trace.clear()
    println(plain.all(predicate))
    println(trace)
    trace.clear()
    val emptyPlain: Iterable<Int> = ObservedPlainIterable(emptyList(), trace)
    println(emptyPlain.any())
    println(trace)
    trace.clear()
    val failingNext: Iterable<Int> = ObservedPlainIterable(listOf(1), trace, true)
    try { println(failingNext.any()) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingEmpty: Iterable<Int> = ObservedIterableEmptinessCollection(listOf(1), trace, 1)
    try { failingEmpty.any(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
    trace.clear()
    val failingIterator: Iterable<Int> = ObservedIterableEmptinessCollection(listOf(1), trace, 2)
    try { failingIterator.all(predicate) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)
}

private fun consumeCollectionOnEachTrace(values: List<Int>) {
    var trace = ""
    val returned = values.onEach { trace += "$it;" }
    println(trace)
    println(returned)
}

private fun caseCodegenCollectionOnEachRunsActionAndReturnsReceiver() {
    val values = listOf(1, 2, 3)
    var localTrace = ""
    val localReturned = values.onEach { localTrace += "${it * 10};" }
    println(localTrace)
    println(localReturned)
    consumeCollectionOnEachTrace(values)
}

private fun returnFromCollectionZip(values: List<Int>): Int {
    values.zip(listOf(7, 8, 9)) { value, _ ->
        if (value == 2) return 36
        value
    }
    return 0
}

private fun caseIterableZipTransformPreservesNonLocalReturn() {
    println(returnFromCollectionZip(listOf(1, 2, 3)))
}

private fun caseComparableMaxOfThroughNativeArtifact() {
    println(maxOf("banana", "apple"))
    println(maxOf("cherry", "apple", "banana"))
    println(maxOf("date", "banana", "apple", "cherry"))
}

private fun case_comparable_string_min_of_two_inferred_locals() {
    val a = "banana"
    val b = "apple"
    println(minOf(a, b))
}

private fun case_comparable_string_min_of_three_inferred_locals() {
    val a = "banana"
    val b = "apple"
    val c = "cherry"
    println(minOf(a, b, c))
}

private fun caseCodegenCompilesComparableMinOfEdgeCases() {
    // 2-arg Comparable minOf
    println(minOf("banana", "apple"))

    // 3-arg Comparable minOf
    println(minOf("cherry", "apple", "banana"))

    // vararg Comparable minOf (4 args)
    println(minOf("date", "banana", "apple", "cherry"))

    // vararg with winner at start
    println(minOf("ant", "zebra", "cat"))

    // vararg with winner at end
    println(minOf("zebra", "cat", "ant"))
}

private fun case_stdlib_kotlin_collections_n_linked() {
    val firstEmpty = linkedSetOf<String>()
    val secondEmpty = linkedSetOf<String>()
    firstEmpty.add("only-first")
    println(secondEmpty)

    val setElements = arrayOf(1, 2, 1)
    println(linkedSetOf(*setElements))
    println(linkedSetOf<String?>(null, "a", null))

    val pairs = arrayOf("x" to 3, "y" to 4, "x" to 5)
    val spreadMap = linkedMapOf(*pairs)
    println(spreadMap)
    println(linkedMapOf<String?, Int?>(null to null, "a" to 1, "a" to 2))
    println(spreadMap.keys.toList())
}

// KSP-957: exercise generic Iterable and Map on-family APIs, including action
// order and the identity-preserving return contract.
private fun case_stdlib_kotlin_collections_n_on() {
    val iterable: Iterable<Int> = listOf(10, 20, 30)

    var iterableTrace = ""
    val iterableResult = iterable.onEach { value -> iterableTrace += "$value;" }
    println(iterableTrace)
    println(iterableResult === iterable)

    var iterableIndexedTrace = ""
    val iterableIndexedResult = iterable.onEachIndexed { index, value ->
        iterableIndexedTrace += "$index:$value;"
    }
    println(iterableIndexedTrace)
    println(iterableIndexedResult === iterable)

    val map: Map<String, Int> = linkedMapOf("a" to 1, "b" to 2)

    var mapTrace = ""
    val mapResult = map.onEach { entry -> mapTrace += "${entry.key}=${entry.value};" }
    println(mapTrace)
    println(mapResult === map)

    var mapIndexedTrace = ""
    val mapIndexedResult = map.onEachIndexed { index, entry ->
        mapIndexedTrace += "$index:${entry.key}=${entry.value};"
    }
    println(mapIndexedTrace)
    println(mapIndexedResult === map)
}

// Preserves source regression list_chunked_invalid_size.kt.
fun case_codegen_list_chunked_invalid_size() {
    val list = listOf(1, 2, 3)
    try {
        list.chunked(0)
        println("list-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("list-zero:ok")
    }
    try {
        list.chunked(-2)
        println("list-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("list-negative:ok")
    }

    val iterable: Iterable<Int> = list
    try {
        iterable.chunked(0)
        println("iterable-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("iterable-zero:ok")
    }
    try {
        iterable.chunked(-2)
        println("iterable-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("iterable-negative:ok")
    }

    val array: Iterable<Int> = arrayOf(1, 2, 3).toList()
    try {
        array.chunked(0)
        println("array-iterable-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("array-iterable-zero:ok")
    }
    try {
        array.chunked(-2)
        println("array-iterable-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("array-iterable-negative:ok")
    }

    try {
        list.chunked(0) { chunk -> chunk.sum() }
        println("transform-zero:missing")
    } catch (e: IllegalArgumentException) {
        println("transform-zero:ok")
    }
    try {
        list.chunked(-2) { chunk -> chunk.sum() }
        println("transform-negative:missing")
    } catch (e: IllegalArgumentException) {
        println("transform-negative:ok")
    }
}

private fun case_codegen_list_index_of_first_duplicate() {
    val values = listOf(10, 20, 10)
    println(values.indexOf(10))
    println(values.indexOf(20))
    println(values.indexOf(30))
}

private fun case_codegen_list_char_index_operator() {
    val chars = listOf('h', 'i')
    println(chars[0])
    println(chars[1])
    // A List<Char> obtained via String.toList() must behave the same.
    println("hi".toList()[0])
    // The member forms already worked and must keep working alongside the operator.
    println(chars.get(0))
    println(chars.first())
    println(chars.last())
}

private fun case_list_access_get_nullable_default() {
    val nums = listOf(10, 20, 30)
    println(nums.getOrNull(1))
    println(nums.getOrNull(5))
    println(nums.getOrElse(1) { -1 })
    println(nums.getOrElse(5) { it * 10 })
}

private fun case_list_access_element_at() {
    val nums = listOf(10, 20, 30)
    println(nums.elementAt(1))
    println(nums.elementAtOrNull(1))
    println(nums.elementAtOrNull(5))
    println(nums.elementAtOrElse(1) { -1 })
    println(nums.elementAtOrElse(5) { it * 10 })
    for (count in listOf(0, 2)) {
        for (failure in listOf(0, 2)) {
            for (index in listOf(0, 3)) {
                val probe = ForwardFoldDispatchProbe(count, failure)
                val source: List<Int> = probe
                try { println(source.elementAtOrNull(index)) }
                catch (e: IllegalStateException) { println(e.message) }
                println(probe.calls)
            }
        }
    }
    val nullable: List<Long?> = listOf(null, Long.MIN_VALUE)
    println(nullable.elementAtOrNull(0))
    println(nullable.elementAtOrNull(1))
    println(nullable.elementAtOrNull(2))
}

private fun case_list_access_element_at_bounds() {
    val nums = listOf(10, 20, 30)
    try {
        println(nums.elementAt(5))
    } catch (e: IndexOutOfBoundsException) {
        println("caught")
    }
}

private fun case_list_access_get_bounds() {
    try {
        val values: List<Int> = listOf(1, 2, 3)
        println(values[5])
        println("missing-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-list")
    }

    try {
        val values = arrayListOf("x")
        println(values[9])
        println("missing-array-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-array-list")
    }
}

private class ObservedSinglePredicateList(private val values: List<String?>) : AbstractList<String?>() {
    val events = mutableListOf<String>()
    override val size: Int get() = values.size
    override fun get(index: Int): String? {
        events.add("get:$index")
        return values[index]
    }
}

private fun escapeListPredicateSingle(values: List<Int>): Int {
    values.single { if (it > 1) return it; false }
    return -1
}

private fun case_list_access_single_nullable() {
    val one = listOf(42)
    println(one.single())
    println(one.singleOrNull())
    val nums = listOf(10, 20, 30)
    println(nums.singleOrNull())
    println(nums.single { it > 25 })
    println(nums.singleOrNull { it > 25 })
    val changed = mutableListOf(1, 2, 3)
    println(changed.single { if (it == 2) changed[0] = 99; it == 1 })
    println(changed)
    val changedNullable = mutableListOf<String?>(null, "later")
    println(changedNullable.singleOrNull { if (it == "later") changedNullable[0] = "changed"; it == null })
    println(changedNullable)
    val observed = ObservedSinglePredicateList(listOf("a", null, "b"))
    println(observed.single { it == "a" })
    println(observed.events)
    observed.events.clear()
    println(observed.singleOrNull { it == null })
    println(observed.events)
    observed.events.clear()
    try { observed.single { it != null } } catch (e: IllegalArgumentException) { println("${e.message}:${observed.events}") }
    observed.events.clear()
    try { observed.single { it == "absent" } } catch (e: NoSuchElementException) { println("${e.message}:${observed.events}") }
    println(escapeListPredicateSingle(listOf(1, 2, 3)))
}

private class SharedRequiredEndsList(private val values: List<String?>) : AbstractList<String?>() {
    val trace = StringBuilder()
    override val size: Int get() { trace.append("S;"); return values.size }
    override fun isEmpty(): Boolean { trace.append("E;"); return values.isEmpty() }
    override fun get(index: Int): String? { trace.append("G$index;"); return values[index] }
    override fun iterator(): Iterator<String?> { trace.append("I;"); return values.iterator() }
}

private class SharedRequiredEndsIterable(private val values: List<String?>) : Iterable<String?> {
    val trace = StringBuilder()
    private var used = false
    override fun iterator(): Iterator<String?> {
        if (used) throw IllegalStateException("second")
        used = true
        trace.append("I;")
        val delegate = values.iterator()
        return object : Iterator<String?> {
            override fun hasNext(): Boolean { trace.append("H;"); return delegate.hasNext() }
            override fun next(): String? { trace.append("N;"); return delegate.next() }
        }
    }
}

private fun sharedRequiredObserve(trace: StringBuilder, block: () -> String?) {
    try { println("${block()}:$trace") }
    catch (e: NoSuchElementException) { println("${e.message}:$trace") }
    trace.clear()
}

private fun sharedRequiredEndsProbe() {
    for (values in listOf(emptyList<String?>(), listOf(null), listOf("a", null, "b"))) {
        val list = SharedRequiredEndsList(values)
        val typed: List<String?> = list
        sharedRequiredObserve(list.trace) { typed.first() }
        sharedRequiredObserve(list.trace) { typed.last() }
        val erased: Iterable<String?> = list
        sharedRequiredObserve(list.trace) { erased.first() }
        sharedRequiredObserve(list.trace) { erased.last() }
        val first = SharedRequiredEndsIterable(values)
        sharedRequiredObserve(first.trace) { first.first() }
        val last = SharedRequiredEndsIterable(values)
        sharedRequiredObserve(last.trace) { last.last() }
    }
}

private fun case_list_access_first_last() {
    sharedRequiredEndsProbe()
    val nums = listOf(10, 20, 30)
    println(nums.first())
    println(nums.last())
    println(nums.first { it > 15 })
    println(nums.last { it < 25 })
}

private fun case_list_minus_values() {
    val values = listOf(1, 2, 2, 3)
    println(values - 2)
    println(values - listOf(2, 4))
    println(values)
}

private fun case_iterable_minus_sequence_array() {
    val values: Iterable<Int> = listOf(1, 2, 2, 3, 4)
    println(values - sequenceOf(2, 4))
    println(values - arrayOf(2, 4))
    println(values - 2)
    println(values - listOf(2, 4))
    println(values)
}

private class SharedTakeLastTrace(private val values: List<Int?>) : AbstractList<Int?>() {
    val trace = StringBuilder()
    override val size: Int get() { trace.append("S;"); return values.size }
    override fun isEmpty(): Boolean { trace.append("E;"); return values.isEmpty() }
    override fun get(index: Int): Int? { trace.append("G$index;"); return values[index] }
    override fun listIterator(index: Int): ListIterator<Int?> {
        trace.append("I$index;")
        val delegate = values.listIterator(index)
        return object : ListIterator<Int?> {
            override fun hasNext(): Boolean { trace.append("H;"); return delegate.hasNext() }
            override fun hasPrevious(): Boolean { trace.append("P;"); return delegate.hasPrevious() }
            override fun next(): Int? { trace.append("N;"); return delegate.next() }
            override fun previous(): Int? { trace.append("V;"); return delegate.previous() }
            override fun nextIndex(): Int { trace.append("J;"); return delegate.nextIndex() }
            override fun previousIndex(): Int = delegate.previousIndex()
        }
    }
}

private fun sharedTakeLastTraceProbe() {
    for (values in listOf(emptyList<Int?>(), listOf(7), listOf(null, 2), listOf(7, 3, null, 1))) {
        val source = SharedTakeLastTrace(values)
        val callbacks = mutableListOf<Int?>()
        val result = source.takeLastWhile { callbacks.add(it); it == null || it < 3 }
        println("$result:$callbacks:${source.trace}")
    }
    val source = mutableListOf(7, 3, 2, 1)
    val result = source.takeLastWhile { it < 3 }
    source[3] = 99
    println(result)
    println(source)
}

private fun sharedTakeLastExit(values: List<Int>): Int {
    values.takeLastWhile { if (it == 2) return 42; it < 3 }
    return -1
}

private fun caseIterableTakeSmallCollectionDispatch() {
    for (listReceiver in listOf(false, true)) {
        for (mode in listOf("negative", "zero", "first-size-throws", "second-size-throws", "empty-copy", "single-copy", "single-first", "first-empty", "first-isEmpty-throws")) {
            for (emptyBacking in listOf(false, true)) {
                val trace = mutableListOf<String>()
                val backing = if (emptyBacking) emptyList<String?>() else listOf(null, "later")
                val n = when (mode) {
                    "negative" -> -1
                    "zero" -> 0
                    "single-first", "first-empty", "first-isEmpty-throws" -> 1
                    else -> 2
                }
                var reads = 0
                fun sizeProbe(): Int {
                    trace.add("size")
                    reads++
                    if (mode == "negative" || mode == "zero" || mode == "first-size-throws" || (mode == "second-size-throws" && reads == 2)) {
                        error("size failed")
                    }
                    if (mode == "single-first" || mode == "first-empty" || mode == "first-isEmpty-throws") return 2
                    return if (reads == 1 || mode == "empty-copy") 0 else 1
                }
                fun observedIterator(): Iterator<String?> {
                    trace.add("iterator")
                    val cursor = backing.iterator()
                    return object : Iterator<String?> {
                        override fun hasNext(): Boolean {
                            trace.add("hasNext")
                            return cursor.hasNext()
                        }
                        override fun next(): String? {
                            trace.add("next")
                            return cursor.next()
                        }
                    }
                }
                val source: Iterable<String?> = if (listReceiver) {
                    object : List<String?> by backing {
                        override val size: Int get() = sizeProbe()
                        override fun isEmpty(): Boolean {
                            trace.add("isEmpty")
                            if (mode == "first-isEmpty-throws") error("isEmpty failed")
                            return mode == "first-empty" || emptyBacking
                        }
                        override fun get(index: Int): String? {
                            trace.add("get:$index")
                            return backing[index]
                        }
                        override fun iterator(): Iterator<String?> = observedIterator()
                    }
                } else {
                    object : Collection<String?> by backing {
                        override val size: Int get() = sizeProbe()
                        override fun iterator(): Iterator<String?> = observedIterator()
                    }
                }
                try {
                    val result = source.take(n)
                    println(result)
                    if (result.isEmpty()) println(result === emptyList<String?>())
                    if (result.size == 1) {
                        try {
                            (result as MutableList<String?>).removeAt(0)
                            println("removed")
                        } catch (_: UnsupportedOperationException) {
                            println("read-only")
                        } catch (_: ClassCastException) {
                            println("not mutable")
                        }
                    }
                } catch (failure: IllegalArgumentException) {
                    println(failure.message)
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                } catch (_: IndexOutOfBoundsException) {
                    println("index bounds")
                } catch (_: NoSuchElementException) {
                    println("iterator exhausted")
                }
                println(trace)
            }
        }
    }
}

private fun case_codegen_list_slice_take_drop_family() {
    for (last in listOf(false, true)) {
        for (items in listOf(listOf<String?>(null, "tail"), listOf<String?>("head", null, null))) {
            for (count in listOf(-1, 0, 1)) {
                val observed = SharedNullableEndsList(items)
                val source: List<String?> = observed
                try {
                    println(if (last) source.takeLast(count) else source.take(count))
                } catch (e: IllegalArgumentException) {
                    println(e.message)
                }
                println(observed.trace.toString())
            }
        }
    }
    for (items in listOf(emptyList<Int?>(), listOf(null, 1), listOf(7, null, 1))) {
        for (fail in listOf(false, true)) {
            val observed = SharedTakeLastTrace(items)
            val source: List<Int?> = observed
            val seen = mutableListOf<Int?>()
            try {
                println(source.dropLastWhile {
                    seen.add(it)
                    if (fail && it == 1) throw IllegalStateException("dropLastWhile predicate")
                    it == null || it < 3
                })
            } catch (e: IllegalStateException) {
                println(e.message)
            }
            println(seen)
            println(observed.trace.toString())
        }
    }
    val mutablePrefix = mutableListOf(7, 3, 1)
    val prefix = mutablePrefix.dropLastWhile { it < 3 }
    mutablePrefix[1] = 99
    println(prefix)
    println(mutablePrefix)

    fun escapeDropLast(source: List<Int?>, seen: MutableList<Int?>): Int {
        source.dropLastWhile {
            seen.add(it)
            if (it == 2) return 42
            true
        }
        return -1
    }
    for (items in listOf(emptyList<Int?>(), listOf(9, 2, 1))) {
        val observed = SharedTakeLastTrace(items)
        val seen = mutableListOf<Int?>()
        println(escapeDropLast(observed, seen))
        println(seen)
        println(observed.trace.toString())
    }

    sharedTakeLastTraceProbe()
    println(sharedTakeLastExit(listOf(7, 3, 2, 1)))
    val list = listOf(1, 2, 3, 4, 5)
    println(list.take(3))
    println(list.drop(2))
    println(list.takeLast(2))
    println(list.dropLast(2))
    for (count in listOf(-1, 1, 2, 9)) {
        val trace = StringBuilder()
        val values = listOf<String?>(null, "tail")
        val source: List<String?> = object : AbstractList<String?>() {
            override val size: Int get() { trace.append("S;"); return values.size }
            override fun isEmpty(): Boolean { trace.append("E;"); return values.isEmpty() }
            override fun get(index: Int): String? { trace.append("G$index;"); return values[index] }
            override fun subList(fromIndex: Int, toIndex: Int): List<String?> {
                trace.append("V;")
                return super.subList(fromIndex, toIndex)
            }
        }
        try {
            val result = source.dropLast(count)
            println(result)
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        println(trace.toString())
    }
    val backing = mutableListOf<String?>(null, "middle", "tail")
    val dropped = backing.dropLast(1)
    val unchangedCount = backing.dropLast(0)
    backing[0] = "changed"
    println(dropped)
    println(unchangedCount)
    println(backing)
    println(list.takeWhile { it < 3 })
    println(list.dropWhile { it < 3 })
    class ForwardWhileObservedList(
        val values: MutableList<Int>, val trace: MutableList<String>, val fail: String?
    ) : AbstractList<Int>() {
        override val size: Int get() { trace.add("size"); return values.size }
        override fun get(index: Int): Int { trace.add("get:$index"); return values[index] }
        override fun subList(fromIndex: Int, toIndex: Int): List<Int> {
            trace.add("subList:$fromIndex:$toIndex")
            if (fail == "subList") error("subList stop")
            return values.subList(fromIndex, toIndex)
        }
        override fun iterator(): Iterator<Int> {
            trace.add("iterator")
            if (fail == "iterator") error("iterator stop")
            var index = 0
            return object : Iterator<Int> {
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): Int {
                    trace.add("next:$index")
                    if (fail == "next" && index == 2) error("next stop")
                    return values[index++]
                }
            }
        }
    }
    fun exitPrefix(source: List<Int>, dropping: Boolean, trace: MutableList<String>): String {
        if (dropping) source.dropWhile {
            trace.add("exit:$it"); if (it == 2) return "drop:$it"; true
        } else source.takeWhile {
            trace.add("exit:$it"); if (it == 2) return "take:$it"; true
        }
        return "miss"
    }
    for (dropping in listOf(false, true)) {
        for (fail in listOf(null, "iterator", "next", "predicate", "subList")) {
            for (mode in 0..2) {
                val input = if (mode == 2) mutableListOf<Int>() else mutableListOf(1, 2, 3, 4)
                val trace = mutableListOf<String>()
                val source: List<Int> = ForwardWhileObservedList(input, trace, fail)
                fun predicate(value: Int): Boolean {
                    trace.add("predicate:$value")
                    if (value == 1 && input.size == 4) input[3] = 5
                    if (fail == "predicate" && value == 2) error("predicate stop")
                    return mode == 1 || value < 3
                }
                try {
                    val result = if (dropping) source.dropWhile { predicate(it) }
                        else source.takeWhile { predicate(it) }
                    println(result)
                    if (input.isNotEmpty()) input[input.size - 1] = 99
                    println(result)
                } catch (e: IllegalStateException) { println(e.message) }
                println(trace)
            }
        }
        val trace = mutableListOf<String>()
        val source: List<Int> = ForwardWhileObservedList(mutableListOf(1, 2, 3), trace, null)
        println(exitPrefix(source, dropping, trace))
        println(trace)
    }
    println(list.takeLastWhile { it > 3 })
    println(list.dropLastWhile { it > 3 })
    println(list.slice(1..3))
    println(list.slice(listOf(0, 2, 4)))
    println(list.subList(1, 4))
}


private fun caseIterableSliceNonCollectionResultShape() {
    for (take in listOf(true, false)) {
        for (count in listOf(-1, 1, 2, 4)) {
            for (backing in listOf(mutableListOf<String?>(), mutableListOf<String?>(null), mutableListOf<String?>("a", null, "b"))) {
                val trace = mutableListOf<String>()
                var used = false
                val source = Iterable {
                    if (used) error("second iterator")
                    used = true
                    trace.add("iterator")
                    val cursor = backing.iterator()
                    object : Iterator<String?> {
                        override fun hasNext(): Boolean {
                            trace.add("hasNext")
                            return cursor.hasNext()
                        }
                        override fun next(): String? {
                            trace.add("next")
                            return cursor.next()
                        }
                    }
                }
                try {
                    val result = if (take) source.take(count) else source.drop(count)
                    backing.clear()
                    println(result)
                    if (result.isEmpty()) println(result === emptyList<String?>())
                    if (result.size == 1) {
                        try {
                            val mutable = result as MutableList<String?>
                            mutable.removeAt(0)
                            println("removed")
                        } catch (failure: UnsupportedOperationException) {
                            println("read-only")
                        } catch (failure: ClassCastException) {
                            println("not mutable")
                        }
                    }
                } catch (failure: IllegalArgumentException) {
                    println(failure.message)
                }
                println(trace)
            }
        }
    }
}

private class ZipParityFixedItems<Marker>(private val pulls: IntArray) : Iterable<String?> {
    override fun iterator(): Iterator<String?> = object : Iterator<String?> {
        private var index = 0
        override fun hasNext(): Boolean = index < 3
        override fun next(): String? {
            pulls[0] = pulls[0] + 1
            val value = if (index == 0) null else if (index == 1) "s" else "end"
            index = index + 1
            return value
        }
    }
}

private fun caseZipCustomIteratorStopsAtShorterInput() {
    val pulls = intArrayOf(0)
    val lhs = listOf(10, 20)
    val rhs = ZipParityFixedItems<Boolean>(pulls)
    val result: List<Pair<Int, String?>> = lhs.zip(rhs)
    println(result)
    println(pulls[0])
}

private fun caseZipStdlibOverloadsResolveNormally() {
    val a = listOf(1, 2, 3)
    println(a.zip(listOf("x", "y")))
    println(a.zip(arrayOf('p', 'q', 'r')))
    println(a.zip(listOf(10, 20)) { x, y -> x + y })
    println(setOf(1, 2).let { it.zip(it) })
    val pairs: List<Pair<Int, String>> = a.zip(listOf("u"))
    println(pairs)
    println(mutableListOf("m").zip(1..3) { x, y -> x + y })
    println((1..3).zip(listOf(7, 8)) { x, y -> x * y })
}

private fun <T> List<T>.zip(f: () -> Int): Int = f() + size
private fun <T> Iterable<T>.zip(f: () -> Int): Int = f() + count()

private fun caseZipUserExtensionsAreNotShadowed() {
    val a = listOf(1, 2, 3)
    println(a.zip { 5 })
    println((1..4).zip { 5 })
}

private fun explodeInCollectionZipTransform(): Int { throw IllegalStateException("boom") }

private fun caseCollectionZip() {
    val values = listOf(1, 2, 3)
    val zipped = values.zip(listOf("a", "b"))
    println(zipped)
    println(values.zip(arrayOf("x", "y")))
    println(zipped.unzip().second)
    println(values.zip(arrayOf(6, 7)) { left, right -> left + right })
    val mappedWithoutCapture = values.zip(listOf(4, 5)) { left, right -> left to right }
    println(mappedWithoutCapture)
    fun traced(label: String, data: List<Long?>, fail: String, trace: MutableList<String>): Iterable<Long?> =
        object : Iterable<Long?> {
            override fun iterator(): Iterator<Long?> {
                trace.add("$label.iterator")
                return object : Iterator<Long?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        val event = "$label.has:$index"
                        trace.add(event)
                        if (event == fail) error(event)
                        return index < data.size
                    }
                    override fun next(): Long? {
                        val event = "$label.next:$index"
                        trace.add(event)
                        if (event == fail) error(event)
                        return data[index++]
                    }
                }
            }
        }
    for (fail in listOf("", "left.next:1", "right.has:1", "right.next:0")) {
        val trace = mutableListOf<String>()
        val left = traced("left", listOf(null, Long.MIN_VALUE, 7L), fail, trace)
        val right = traced("right", listOf(1L, null), fail, trace)
        try { println(left.zip(right)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(trace)
    }
    for (right in listOf(emptyArray<Long?>(), arrayOf<Long?>(null), arrayOf<Long?>(Long.MIN_VALUE, 2L))) {
        val trace = mutableListOf<String>()
        val left = traced("left", listOf(null, Long.MIN_VALUE, 7L), "", trace)
        println(left.zip(right))
        println(trace)
    }
    val offset = 1
    val mapped = values.zip(listOf(4, 5)) { left, right -> (left + offset) to right }
    println(mapped.unzip().second)
    val adjacent = values.zipWithNext()
    println(adjacent)
    println(adjacent.unzip().first)
    val sums = values.zipWithNext { left, right -> left + right + offset }
    println(sums.zip(listOf("p", "q")))
    try {
        values.zip(listOf(1, 2)) { _, _ -> explodeInCollectionZipTransform() }
    } catch (_: IllegalStateException) {
        println("caught zip")
    }
    try {
        values.zipWithNext { _, _ -> explodeInCollectionZipTransform() }
    } catch (_: IllegalStateException) {
        println("caught zipWithNext")
    }
}

@OptIn(ExperimentalStdlibApi::class)
private fun mapNullAwareNativeEarlyReturn(values: Map<String, Int?>): Int {
    values.getOrElseIfMissing("missing") { return 9 }
    return 10
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseMapNullAwareNativeDirect() {
    val values: MutableMap<String, Int?> = mutableMapOf("null" to null, "present" to 5)
    var calls = 0
    println(values.getOrElseIfNull("null") { calls++; 11 })
    println(values.getOrElseIfMissing("null") { calls++; 12 })
    println(values.getOrElseIfMissing("present") { calls++; 13 })
    println(values.getOrElseIfMissing("missing") { calls++; 14 })
    println(values.getOrPutIfMissing("null") { calls++; 15 })
    println(values.getOrPutIfMissing("missing") { calls++; null })
    println(values.containsKey("missing"))
    println(values.getOrPutIfNull("null") { calls++; 16 })
    println(values.getOrPutIfNull("present") { calls++; 17 })
    println(values.getOrPutIfNull("missing") { calls++; 18 })
    println(values)
    println(calls)
    println(mapNullAwareNativeEarlyReturn(emptyMap()))
}

private fun toList(values: List<Int>): Int = 91 + values.size
private fun toList(values: Sequence<Int>): Int = 41 + values.count()
private fun toList(values: IntRange): Int = 71 + values.first
private fun caseDeclaredTopLevelToListCalls() {
    println(toList(listOf(1, 2)))
    println(toList((1..5).filter { it > 3 }))
    println(toList(sequenceOf(1, 2, 3)))
    println(toList(1..4))
    println((1..4).toList())
}

private fun asSequence(values: List<Int>): Int = 100 + values.size
private fun map(values: Sequence<Int>, transform: (Int) -> Int): Int = transform(20) + values.count()
private fun filter(values: List<Int>, predicate: (Int) -> Boolean): Int =
    if (predicate(7)) 39 + values.size else -1
private fun constrainOnce(values: Sequence<Int>): Int = 60 + values.count()
private fun contains(values: IntRange, value: Int): String = if (value in values) "yes" else "no"
private fun caseExplicitCollectionArguments() {
    println(asSequence(listOf(1, 2)))
    println(map(sequenceOf(1, 2, 3)) { it * 2 })
    println(filter(listOf(4, 5)) { it == 7 })
    println(constrainOnce(sequenceOf(1, 2)))
    println(contains(1..5, 4))
    println(listOf(1, 2).asSequence().map { it + 1 }.toList())
}

private fun iterator(values: List<Int>): String = "user:" + values.size
private fun listIterator(values: List<Int>): Int = 700 + values.size
private fun hasPrevious(values: ListIterator<Int>): String = "user:" + values.nextIndex()
private fun iterator(values: UIntRange): UInt = values.last
private fun caseExplicitIteratorArguments() {
    println(iterator(listOf(1, 2)))
    println(listIterator(listOf(1, 2, 3)))
    println(hasPrevious(listOf(1, 2).listIterator()))
    println(iterator(2u..5u))
    val values = listOf(4, 5).listIterator(1)
    println(values.previous())
    println(values.next())
}

private class MapValueLookupKey(val value: Int) {
    var calls = 0
    override fun hashCode(): Int = value
    override fun equals(other: Any?): Boolean {
        calls++
        return other is MapValueLookupKey && value == other.value
    }
}

private class MapValueLookupAbstract(private val backing: Map<Int, MapValueLookupKey>) :
    AbstractMap<Int, MapValueLookupKey>() {
    override val entries: Set<Map.Entry<Int, MapValueLookupKey>>
        get() = backing.entries
}

private fun caseMapContainsValueEqualityReceiver() {
    for (needleValue in listOf(2, 3)) {
        for (kind in listOf("hash", "linked", "tree", "abstract", "identity")) {
            val first = MapValueLookupKey(1)
            val second = MapValueLookupKey(2)
            val duplicate = MapValueLookupKey(2)
            val needle = MapValueLookupKey(needleValue)
            val seed = linkedMapOf(1 to first, 2 to second, 3 to duplicate)
            fun resetCalls() {
                first.calls = 0
                second.calls = 0
                duplicate.calls = 0
                needle.calls = 0
            }
            // Use each concrete authored member, not a generic Map-only call.
            val found = when (kind) {
                "hash" -> HashMap(seed).also { resetCalls() }.containsValue(needle)
                "linked" -> LinkedHashMap(seed).also { resetCalls() }.containsValue(needle)
                "tree" -> java.util.TreeMap(seed).also { resetCalls() }.containsValue(needle)
                "abstract" -> MapValueLookupAbstract(seed).also { resetCalls() }.containsValue(needle)
                else -> java.util.IdentityHashMap(seed).also { resetCalls() }.containsValue(needle)
            }
            println("$kind|$needleValue|$found|${needle.calls},${first.calls},${second.calls},${duplicate.calls}")
        }
    }
    val nullable = HashMap<Int, MapValueLookupKey?>()
    nullable[1] = null
    println(nullable.containsValue(null))
}

private fun caseMapContainsValueThroughDeclaration() {
    val seven: Number = 7
    val eight: Number = 8L
    val values: Map<Int, Number?> = linkedMapOf(1 to seven, 2 to null, 3 to eight)
    val projected: Map<Int, out Number?> = values
    println(projected.containsValue(value = 7))
    println(projected.containsValue(value = null))
    println(projected.containsValue(value = 9))
    val optional: Map<Int, Number?>? = null
    println(optional?.containsValue(value = 7))
}

private fun caseListFilterMapOutput() {
    val result = listOf(1, 2, 3, 4)
        .filter { it > 1 }
        .map { it * 2 }
        .joinToString("-")
    println(result)
}

private fun caseListSortedOutput() {
    val result = listOf(3, 1, 4, 1, 5)
        .sorted()
        .joinToString(",")
    println(result)
}

private fun caseListIntJoinTransformOutput() {
    println(listOf(1, 2, 3).joinToString("-", "[", "]") { it.toString() })
}

private class CollectionMarkerImpl : RandomAccess
private class CollectionMarkerPlain
private fun acceptsCollectionMarker(value: RandomAccess): Boolean = value is CollectionMarkerImpl
private fun isCollectionMarker(value: Any): Boolean = value is RandomAccess

private open class IterableDropObservedList(
    private val backing: List<String?>,
    private val trace: MutableList<String>,
    private val mode: String
) : List<String?> by backing {
    private var sizeReads = 0
    override val size: Int
        get() {
            trace.add("size")
            sizeReads++
            if (sizeReads == 1) return 4
            if (mode == "size-throws") error("size failed")
            return when (mode) {
                "shrunk" -> 3
                "empty-after-size" -> 2
                "grow" -> 5
                else -> backing.size
            }
        }
    override fun get(index: Int): String? {
        trace.add("get:$index")
        if (mode == "get-throws") error("get failed")
        return backing[index]
    }
    override fun iterator(): Iterator<String?> = error("unexpected iterator")
    override fun listIterator(index: Int): ListIterator<String?> {
        trace.add("listIterator:$index")
        if (mode == "iterator-throws") error("listIterator failed")
        val cursor = backing.listIterator(index)
        return object : ListIterator<String?> by cursor {
            override fun hasNext(): Boolean {
                trace.add("hasNext")
                return cursor.hasNext()
            }
            override fun next(): String? {
                trace.add("next")
                if (mode == "next-throws") error("next failed")
                return cursor.next()
            }
        }
    }
}

private class IterableDropObservedRandomList(
    backing: List<String?>,
    trace: MutableList<String>,
    mode: String
) : IterableDropObservedList(backing, trace, mode), RandomAccess

private fun caseIterableDropLargerListDispatch() {
    for (randomAccess in listOf(false, true)) {
        for (mode in listOf("plain", "shrunk", "empty-after-size", "grow", "size-throws", "get-throws", "iterator-throws", "next-throws")) {
            val trace = mutableListOf<String>()
            val backing = listOf("a", "b", null, "c")
            val source: Iterable<String?> = if (randomAccess) IterableDropObservedRandomList(backing, trace, mode)
                else IterableDropObservedList(backing, trace, mode)
            try {
                val result = source.drop(2)
                println(result)
                (result as MutableList<String?>).add("added")
                println(result)
            } catch (failure: IllegalStateException) {
                println(failure.message)
            } catch (_: IndexOutOfBoundsException) {
                println("index bounds")
            }
            println(trace)
        }
    }
}

private fun caseRandomAccessMarkerNominalDeclaration() {
    println(acceptsCollectionMarker(CollectionMarkerImpl()))
    println(isCollectionMarker(CollectionMarkerImpl()))
    println(isCollectionMarker(CollectionMarkerPlain()))
    println(isCollectionMarker(arrayListOf(1, 2)))
}

private fun caseMigratedDeferredStdlibInline() {
    println(lazy { 5 }.value)
    println(listOf(1, 2, 3).map { it * 2 })
    println(run { 7 })
}

private class DeclaredIteratorSet(private val backing: Set<Int>, private val fail: Boolean = false) : Set<Int> by backing {
    override fun iterator(): Iterator<Int> {
        if (fail) throw IllegalStateException("custom iterator")
        return listOf(9, 7).iterator()
    }
}

private fun declaredSetIteratorValues(set: Set<Int>): List<Int> {
    val cursor = set.iterator()
    val result = mutableListOf<Int>()
    while (cursor.hasNext()) result.add(cursor.next())
    return result
}

private fun caseDeclaredSetIterator() {
    println(declaredSetIteratorValues(setOf(1, 2, 3)))
    println(declaredSetIteratorValues(emptySet<Int>()))
    println(declaredSetIteratorValues(DeclaredIteratorSet(setOf(1, 2))))
    try {
        declaredSetIteratorValues(DeclaredIteratorSet(setOf(1), true))
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

private fun caseDeclaredMapFlatMap() {
    val source: Map<out Number, String?> = linkedMapOf(7 to "seven", 2 to null)
    val seen = mutableListOf<Number>()
    val list: List<String?> = source.flatMap(transform = {
        seen.add(it.key)
        listOf(it.value)
    })
    val seq: List<String?> = source.flatMap(transform = { sequenceOf(it.value, "tail") })
    val typed: (Map.Entry<Number, String?>) -> Sequence<Number> = { sequenceOf(it.key) }
    println(list)
    println(seq)
    println(source.flatMap(typed))
    println(seen)
    val absent: Map<out Number, String?>? = null
    println(absent?.flatMap { listOf(it.value) })

    for (failure in listOf("", "T2", "I7", "H7:1", "N7:1")) {
        val trace = mutableListOf<String>()
        fun event(label: String) {
            trace.add(label)
            if (failure == label) error(label)
        }
        val transform: (Map.Entry<Number, String?>) -> Sequence<Long?> = { entry ->
            val key = entry.key
            event("T$key")
            var acquired = false
            object : Sequence<Long?> {
                override fun iterator(): Iterator<Long?> {
                    if (acquired) error("second nested iterator")
                    acquired = true
                    event("I$key")
                    var index = 0
                    return object : Iterator<Long?> {
                        override fun hasNext(): Boolean {
                            event("H$key:$index")
                            return index < if (entry.value == null) 0 else 2
                        }
                        override fun next(): Long? {
                            event("N$key:$index")
                            return if (index++ == 0) Long.MIN_VALUE else null
                        }
                    }
                }
            }
        }
        try {
            val result: List<Long?> = source.flatMap(transform)
            println(result)
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(trace)
    }
    val noTransform: (Map.Entry<Int, String?>) -> Sequence<Long?> = { error("empty transform") }
    println(emptyMap<Int, String?>().flatMap(noTransform))
    fun mapSequenceNonlocal(): String {
        val input: Map<Int, String?> = linkedMapOf(1 to "first", 2 to null, 3 to "tail")
        input.flatMap { entry ->
            if (entry.value == null) return "flatMap-sequence-nonlocal"
            sequenceOf<Long?>(Long.MIN_VALUE, null)
        }
        return "missed"
    }
    println(mapSequenceNonlocal())
}

private class RejectingTypedDestination : MutableCollection<Any?> {
    val values = mutableListOf<Any?>()
    override val size: Int get() = values.size
    override fun isEmpty(): Boolean = values.isEmpty()
    override fun contains(element: Any?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Any?>): Boolean = throw UnsupportedOperationException()
    override fun iterator(): MutableIterator<Any?> = throw UnsupportedOperationException()
    override fun add(element: Any?): Boolean {
        if (element == "stop") throw IllegalStateException("destination stop")
        return values.add(element)
    }
    override fun addAll(elements: Collection<Any?>): Boolean = values.addAll(elements)
    override fun clear() { values.clear() }
    override fun remove(element: Any?): Boolean = values.remove(element)
    override fun removeAll(elements: Collection<Any?>): Boolean = values.removeAll(elements)
    override fun retainAll(elements: Collection<Any?>): Boolean = values.retainAll(elements)
}
private fun caseSharedReifiedFilterDestinations() {
    val values: List<Any?> = listOf("a", 1, null, "b", 2L, true)
    val iterableDest = mutableListOf<Any?>("prefix")
    println(values.filterIsInstanceTo<String?, MutableList<Any?>>(iterableDest) === iterableDest)
    println(iterableDest)
    val sequenceDest = mutableListOf<Any?>("prefix")
    println(values.asSequence().filterIsInstanceTo<Number, MutableList<Any?>>(sequenceDest) === sequenceDest)
    println(sequenceDest)
    println(emptyList<Any?>().filterIsInstanceTo<String, MutableList<Any?>>(mutableListOf("only")))
    println(emptySequence<Any?>().filterIsInstanceTo<String, MutableList<Any?>>(mutableListOf("only")))
    val input = listOf<Any?>("a", 5, "stop", "after")
    val dest1 = RejectingTypedDestination()
    try { input.filterIsInstanceTo<String, RejectingTypedDestination>(dest1) } catch (e: IllegalStateException) { println(e.message) }
    println(dest1.values)
    val dest2 = RejectingTypedDestination()
    try { input.asSequence().filterIsInstanceTo<String, RejectingTypedDestination>(dest2) } catch (e: IllegalStateException) { println(e.message) }
    println(dest2.values)
}

// KUU-1941: preserve inherited HashMap storage and virtual member dispatch.
class MyStrMap : HashMap<String, Int>()

open class NamedMap(val name: String) : HashMap<String, Int>() {
    init { put("initial", 1) }
}

class ChildMap : NamedMap("child")

class TrackingMap : HashMap<String, Int>() {
    var writes = 0
    var reads = 0
    override fun put(key: String, value: Int): Int? {
        writes++
        return super.put(key, value)
    }
    override fun get(key: String): Int? {
        reads++
        return super.get(key)
    }
}

class NoStorageMap : HashMap<String, Int>() {
    var writes = 0
    var reads = 0
    override fun put(key: String, value: Int): Int? {
        writes++
        return null
    }
    override fun get(key: String): Int? {
        reads++
        return null
    }
    override val size: Int get() = 123
}

class VisibleEntriesMap : HashMap<String, Int>() {
    override val size: Int get() = 1
    override val entries: MutableSet<MutableMap.MutableEntry<String, Int>>
        get() = hashMapOf("visible" to 11).entries
}

fun putThroughMutableMap(map: MutableMap<String, Int>) {
    map.put("tracked", 9)
}

fun getThroughMap(map: Map<String, Int>): Int? = map["tracked"]

fun sizeThroughMap(map: Map<String, Int>): Int = map.size

private fun caseHashMapSubclassMembers() {
    val minimal = MyStrMap()
    minimal["k"] = 5
    println(minimal["k"])

    val mm = ChildMap()
    println(mm.name)
    println(mm["initial"])
    println(mm.put("k", 5))
    println(mm.put("k", 7))
    val map: Map<String, Int> = mm
    val mutable: MutableMap<String, Int> = mm
    println(map["k"])
    mutable["second"] = 2
    println(mm.size)
    println(mm.containsKey("second"))
    println(mm.containsValue(7))
    println(mm.entries.size)
    println(mm.keys.contains("k"))
    println(mm.values.contains(2))
    println(mm.remove("k"))
    println(mm["k"])
    mm.putAll(mapOf("third" to 3))
    println(mm["third"])
    mm.clear()
    println(mm.isEmpty())
    println(mm.size)
    val separate = ChildMap()
    println(separate["initial"])
    val erased: Any = separate
    println(erased is HashMap<*, *>)

    val tracking = TrackingMap()
    putThroughMutableMap(tracking)
    println(tracking.writes)
    println(getThroughMap(tracking))
    println(tracking.reads)

    val noStorage = NoStorageMap()
    putThroughMutableMap(noStorage)
    println(noStorage.writes)
    println(getThroughMap(noStorage))
    println(noStorage.reads)
    println(sizeThroughMap(noStorage))

    val copied = hashMapOf<String, Int>()
    copied.putAll(VisibleEntriesMap())
    println(copied["visible"])
}

// KUU-4043: vararg/projected Array<Pair> toMap and destination identity.
fun named(vararg n: Pair<String, Int>) = n.toMap()

fun <K, V> copyPairs(source: Array<out Pair<K, V>>): Map<K, V> = source.toMap()

fun <K, V, M : MutableMap<in K, in V>> copyPairsInto(
    source: Array<out Pair<K, V>>,
    destination: M,
): M = source.toMap(destination)

private fun caseVarargArrayToMap() {
    println(named("a" to 1))
    println(named("a" to 1, "b" to 2))
    println(named())

    val arr: Array<Pair<String, Int>> = arrayOf("x" to 3, "y" to 4)
    println(arr.toMap())
    val out: Array<out Pair<String, Int>> = arr
    println(out.toMap())
    println(arrayOf("z" to 5).toMap())

    println(mapOf("k" to 9).toMap())
    println(listOf("l" to 8).toMap())

    println(arrayOf("a" to 1, "a" to 2).toMap())
    println(copyPairs(arr))
    println(emptyArray<Pair<String, Int>>().toMap())

    val destination = mutableMapOf<String, Int>("seed" to -1)
    println(arr.toMap(destination) === destination)
    println(destination)
    println(copyPairsInto(out, mutableMapOf()))
}

private class ThrowingListEqualityElement(val failure: IllegalStateException) {
    var calls = 0
    override fun equals(other: Any?): Boolean {
        calls++
        throw failure
    }
    override fun hashCode(): Int = 0
}

private fun caseCheckedListEqualityThrows() {
    val failure = IllegalStateException("original list element equals")
    val a = ThrowingListEqualityElement(failure)
    val b = ThrowingListEqualityElement(failure)
    val later = ThrowingListEqualityElement(failure)
    val left = listOf(a, later)
    val right = listOf(b, later)
    try { println(left == right) }
    catch (caught: IllegalStateException) { println("ordered:${caught === failure}:${a.calls}:${later.calls}") }
    println(left == left)
    try { println(listOf(a) == listOf(a)) }
    catch (caught: IllegalStateException) { println("same-element:${caught === failure}:${a.calls}") }
    try { println(listOf(a) == listOf<Any?>(null)) }
    catch (caught: IllegalStateException) { println("right-null:${caught === failure}:${a.calls}") }
    println(listOf<Any?>(null) == listOf(a))
    try { println(left.equals(right)) }
    catch (caught: IllegalStateException) { println("explicit:${caught === failure}:${a.calls}") }
    try { println(listOf(left) == listOf(right)) }
    catch (caught: IllegalStateException) { println("nested:${caught === failure}:${a.calls}:${later.calls}") }
    val erasedLeft: Any = left
    val erasedRight: Any = right
    try { println(erasedLeft == erasedRight) }
    catch (caught: IllegalStateException) { println("erased:${caught === failure}:${a.calls}") }
    try { println(left != right) }
    catch (caught: IllegalStateException) { println("not-equal:${caught === failure}:${a.calls}") }
    println(b.calls)
    println(later.calls)
    println(listOf(1, 2) == listOf(1, 2))
    println(listOf(1, 2) == listOf(2, 1))
    println(listOf(1) == listOf(1, 2))
}

fun main() {
    println("[checked_list_equality_throws]")
    caseCheckedListEqualityThrows()
    println("[custom_collection_bulk_mutation]")
    caseCustomCollectionBulkMutation()
    println("[hashmap_subclass_members]")
    caseHashMapSubclassMembers()
    println("[kuu_4043_vararg_array_tomap]")
    caseVarargArrayToMap()
    println("[shared_reified_filter_destinations]")
    caseSharedReifiedFilterDestinations()
    println("[private_nested_contains_fold]")
    casePrivateNestedContainsInFold()
    println("[migrated_deferred_stdlib_inline]")
    caseMigratedDeferredStdlibInline()

    println("[random_access_marker_nominal_declaration]")
    caseRandomAccessMarkerNominalDeclaration()
    println("[iterable_drop_larger_list_dispatch]")
    caseIterableDropLargerListDispatch()
    println("[map_null_aware_lookup_2_4]")
    caseMapNullAwareNativeDirect()
    println("[list_binary_search_overloads]")
    caseListBinarySearchOverloads()
    println("[list_binary_search_generic_selectors]")
    caseListBinarySearchGenericSelectors()
    println("[declared_top_level_to_list_calls]")
    caseDeclaredTopLevelToListCalls()
    println("[explicit_collection_arguments]")
    caseExplicitCollectionArguments()
    println("[explicit_iterator_arguments]")
    caseExplicitIteratorArguments()
    println("[declared_set_iterator]")
    caseDeclaredSetIterator()
    println("[declared_map_entries_getter]")
    caseDeclaredMapEntriesGetter()
    println("[declared_map_keys_getter]")
    caseDeclaredMapKeysGetter()
    caseDeclaredMapValuesGetter()
    println("[declared_map_size_getter]")
    caseDeclaredMapSizeGetter()
    println("[stdlib_list_filter_map_output]")
    caseListFilterMapOutput()
    println("[stdlib_list_sort_output]")
    caseListSortedOutput()
    println("[stdlib_list_int_join_transform_output]")
    caseListIntJoinTransformOutput()
    println("[fixture_collections_iterable_reduce_family]")
    caseFixtureCollectionsIterableReduceFamily()
    println("[fixture_collections_iterator_reassignment]")
    caseFixtureCollectionsIteratorReassignment()
    println("[fixture_collections_ksp701_iterable_registry]")
    caseFixtureCollectionsKsp701IterableRegistry()
    println("[iterable_drop_small_collection_dispatch]")
    caseIterableDropSmallCollectionDispatch()
    println("[fixture_collections_list_index_of_first]")
    caseFixtureCollectionsListIndexOfFirst()
    println("[fixture_collections_list_is_not_empty]")
    caseFixtureCollectionsListIsNotEmpty()
    println("[fixture_collections_list_subtract]")
    caseFixtureCollectionsListSubtract()
    println("[iterable_minus_bulk_membership_order]")
    caseIterableMinusBulkMembershipOrder()
    println("[fixture_collections_list_sum]")
    caseFixtureCollectionsListSum()
    println("[declared_collection_numeric_aggregates]")
    caseDeclaredCollectionNumericAggregates()
    println("[iterable_minus_element_virtual_size]")
    caseIterableMinusElementVirtualSize()
    println("[fixture_collections_map_hof]")
    caseFixtureCollectionsMapHof()
    println("[fixture_collections_set_hof]")
    caseFixtureCollectionsSetHof()
    println("[declared_set_numeric_aggregates]")
    caseDeclaredSetNumericAggregates()
    println("[iterable_set_algebra_membership_order]")
    caseIterableSetAlgebraMembershipOrder()
    println("[fixture_stdlib_ksp781_lazy]")
    caseFixtureStdlibKsp781Lazy()

    println("[collection_zip]")
    caseCollectionZip()
    println("[zip_custom_iterator_stops_at_shorter_input]")
    caseZipCustomIteratorStopsAtShorterInput()
    println("[zip_stdlib_overloads_resolve_normally]")
    caseZipStdlibOverloadsResolveNormally()
    println("[zip_user_extensions_are_not_shadowed]")
    caseZipUserExtensionsAreNotShadowed()
    println("[list_chunked_invalid_size]")
    case_codegen_list_chunked_invalid_size()
    println("[list_index_of_first_duplicate]")
    case_codegen_list_index_of_first_duplicate()
    println("[list_char_index_operator]")
    case_codegen_list_char_index_operator()
    println("[list_access_get_nullable_default]")
    case_list_access_get_nullable_default()
    println("[list_access_element_at]")
    case_list_access_element_at()
    println("[list_access_element_at_bounds]")
    case_list_access_element_at_bounds()
    println("[list_access_get_bounds]")
    case_list_access_get_bounds()
    println("[list_access_single_nullable]")
    case_list_access_single_nullable()
    println("[list_access_first_last]")
    case_list_access_first_last()
    println("[list_minus_values]")
    case_list_minus_values()
    println("[iterable_minus_sequence_array]")
    case_iterable_minus_sequence_array()
    println("[iterable_take_small_collection_dispatch]")
    caseIterableTakeSmallCollectionDispatch()
    println("[list_slice_take_drop_family]")
    case_codegen_list_slice_take_drop_family()
    println("[iterable_slice_non_collection_result_shape]")
    caseIterableSliceNonCollectionResultShape()

    println("[generic_collection_hof] ${caseGenericCollectionHof()}")
    println("[user_comparable_sorting] ${caseUserComparableSorting()}")

    println("[list_access_basic]")
    case_list_access_basic()
    println("[codegen_list_first_and_last_predicate_use_source_implementation]")
    caseCodegenListFirstAndLastPredicateUseSourceImplementation()
    println("[list_max_by_or_null_with_negated_key]")
    case_list_max_by_or_null_with_negated_key()
    println("[iterable_first_not_null_of_or_null_match_and_miss]")
    case_iterable_first_not_null_of_or_null_match_and_miss()
    println("[list_min_of_or_null_with_scaled_key]")
    case_list_min_of_or_null_with_scaled_key()
    println("[codegen_iterable_first_family_uses_source_implementation]")
    caseCodegenIterableFirstFamilyUsesSourceImplementation()
    println("[first_not_null_of_declared_transforms]")
    caseFirstNotNullOfDeclaredTransforms()
    println("[codegen_list_any_none_count_use_source_implementation]")
    caseCodegenListAnyNoneCountUseSourceImplementation()
    println("[lexical_aggregate_extensions]")
    caseLexicalAggregateExtensions()
    println("[codegen_mutable_list_sort_by_descending_mutates_primitive_and_object_selector_lists_in_place]")
    caseCodegenMutableListSortByDescendingMutatesPrimitiveAndObjectSelectorListsInPlace()
    println("[codegen_mutable_list_sort_by_mutates_primitive_and_object_selector_lists_in_place]")
    caseCodegenMutableListSortByMutatesPrimitiveAndObjectSelectorListsInPlace()
    println("[codegen_mutable_list_sort_mutates_primitive_and_object_lists_in_place]")
    caseCodegenMutableListSortMutatesPrimitiveAndObjectListsInPlace()
    println("[reified_inline_generic_sort_on_locally_created_mutable_list]")
    caseReifiedInlineGenericSortOnLocallyCreatedMutableList()
    caseTripleComponents()
    println("[migrated_mutable_list_fill_uses_runtime_helper]")
    case_migrated_mutable_list_fill_uses_runtime_helper()
    println("[migrated_list_element_at_or_null_uses_runtime_helper]")
    case_migrated_list_element_at_or_null_uses_runtime_helper()
    println("[migrated_list_average_uses_runtime_helper]")
    case_migrated_list_average_uses_runtime_helper()
    println("[migrated_list_average_supports_double_elements]")
    case_migrated_list_average_supports_double_elements()
    println("[declared_list_numeric_average_widths]")
    caseDeclaredListNumericAverageWidths()
    println("[migrated_list_min_or_null_smallest_or_empty]")
    case_migrated_list_min_or_null_smallest_or_empty()
    println("[migrated_list_min_by_or_null_selected_or_empty]")
    case_migrated_list_min_by_or_null_selected_or_empty()
    println("[list_associate_duplicate_key_order]")
    case_list_associate_duplicate_key_order()
    println("[list_associate_with_integer_values]")
    case_list_associate_with_integer_values()
    println("[list_associate_by_integer_overloads]")
    case_list_associate_by_integer_overloads()
    println("[list_group_by_length_and_value_transform]")
    case_list_group_by_length_and_value_transform()
    println("[list_grouping_captured_selectors_duplicates_and_empty_inputs]")
    caseListGroupingCapturedSelectorsDuplicatesAndEmptyInputs()
    println("[list_partition_and_with_index_traversal]")
    case_list_partition_and_with_index_traversal()
    println("[list_associate_group_hofs]")
    case_list_associate_group_hofs()
    println("[map_keys_collapses_duplicate_transformed_keys_keeping_the_last_write]")
    caseMapKeysCollapsesDuplicateTransformedKeysKeepingTheLastWrite()
    println("[declared_map_transforms_on_projected_receiver]")
    caseDeclaredMapTransformsOnProjectedReceiver()
    println("[declared_map_filters_on_projected_receiver]")
    caseDeclaredMapFiltersOnProjectedReceiver()
    println("[declared_map_entry_transform_on_projected_receiver]")
    caseDeclaredMapEntryTransformOnProjectedReceiver()
    println("[filter_and_transform_preserve_insertion_order]")
    caseFilterAndTransformPreserveInsertionOrder()
    println("[declared_map_filter_destinations]")
    caseDeclaredMapFilterDestinations()
    println("[map_and_flat_map_return_lists_in_iteration_order_while_filter_and_transform_return_maps]")
    caseMapAndFlatMapReturnListsInIterationOrderWhileFilterAndTransformReturnMaps()
    println("[declared_map_count]")
    caseDeclaredMapCount()
    println("[lambda_exceptions_propagate_out_of_map_values_and_filter]")
    caseLambdaExceptionsPropagateOutOfMapValuesAndFilter()
    println("[declared_map_transform_destinations]")
    caseDeclaredMapTransformDestinations()
    println("[list_binary_search]")
    case_list_binary_search()
    println("[throwing_collection_alias_overrides]")
    caseThrowingCollectionAliasOverrides()
    println("[codegen_list_to_map_keeps_last_value_for_duplicate_keys]")
    caseCodegenListToMapKeepsLastValueForDuplicateKeys()
    println("[codegen_list_k_s_p429_surface_uses_bundled_implementations]")
    caseCodegenListKSP429SurfaceUsesBundledImplementations()
    caseJoinDeclarationOwnership()
    println("[list_plus_set_appends_members]")
    case_list_plus_set_appends_members()
    println("[codegen_list_union_uses_runtime_set_operation]")
    caseCodegenListUnionUsesRuntimeSetOperation()
    println("[codegen_collection_and_iterable_to_mutable_list_return_independent_copies]")
    caseCodegenCollectionAndIterableToMutableListReturnIndependentCopies()
    println("[codegen_collection_to_list_copies_list_and_set_receivers]")
    caseCodegenCollectionToListCopiesListAndSetReceivers()
    println("[iterable_to_list_small_collection_dispatch]")
    caseIterableToListSmallCollectionDispatch()
    println("[codegen_collection_to_typed_array_copies_list_and_set_receivers]")
    caseCodegenCollectionToTypedArrayCopiesListAndSetReceivers()
    println("[codegen_iterable_to_mutable_set_deduplicates_and_returns_independent_copy]")
    caseCodegenIterableToMutableSetDeduplicatesAndReturnsIndependentCopy()
    println("[MutableSetBulkAddSourceDispatch]")
    caseMutableSetBulkAddSourceDispatch()
    println("[list_binary_search_comparator]")
    case_list_binary_search_comparator()
    println("[declared_list_binary_search_by]")
    caseDeclaredListBinarySearchBy()
    println("[CompareByStringSelector]")
    caseCompareByStringSelector()
    println("[migrated_implicit_selectors_resolve]")
    caseMigratedImplicitSelectorsResolve()
    println("[migrated_test_codegen_compiles_compare_by_descending_selector]")
    caseMigratedTestCodegenCompilesCompareByDescendingSelector()
    println("[migrated_test_codegen_list_min_with_returns_comparator_minimum_and_throws_on_empty]")
    caseMigratedTestCodegenListMinWithReturnsComparatorMinimumAndThrowsOnEmpty()
    println("[CompareBySelectorExceptions]")
    caseCompareBySelectorExceptions()
    println("[CompareByVarargSelectors]")
    caseCompareByVarargSelectors()
    println("[bundled_comparator_factories_preserve_function_captures]")
    caseBundledComparatorFactoriesPreserveFunctionCaptures()
    println("[then_comparing_binary_lambda]")
    caseThenComparingBinaryLambda()
    println("[compare_by_data_class_direct_compare]")
    caseCompareByDataClassDirectCompare()
    println("[compare_by_spread_selectors]")
    caseCompareBySpreadSelectors()
    println("[compare_values_by_vararg_captured_primitive_selector]")
    caseCompareValuesByVarargCapturedPrimitiveSelector()
    println("[CompareByFixedTwoSelectors]")
    caseCompareByFixedTwoSelectors()
    println("[CompareByFixedThreeSelectors]")
    caseCompareByFixedThreeSelectors()
    println("[CompareValuesByVarargSelectors]")
    caseCompareValuesByVarargSelectors()
    println("[CompareValuesByFixedOneSelectorCapturingVariable]")
    caseCompareValuesByFixedOneSelectorCapturingVariable()
    println("[ComparatorThenByComparatorSelector]")
    caseComparatorThenByComparatorSelector()
    println("[CompareValuesByComparatorSelector]")
    caseCompareValuesByComparatorSelector()
    println("[ComparatorThenByDescendingComparatorSelector]")
    caseComparatorThenByDescendingComparatorSelector()
    println("[CompareByDescendingComparatorSelector]")
    caseCompareByDescendingComparatorSelector()
    println("[CompareByComparatorSelector]")
    caseCompareByComparatorSelector()
    println("[ComparatorThenByDescendingSelector]")
    caseComparatorThenByDescendingSelector()
    println("[ComparatorThenComparator]")
    caseComparatorThenComparator()
    println("[CompareByVarargMultiCaptureSelector]")
    caseCompareByVarargMultiCaptureSelector()
    println("[CompareValuesByVarargMultiCaptureSelector]")
    caseCompareValuesByVarargMultiCaptureSelector()
    println("[CompareValuesByComparatorMultiCaptureSelector]")
    caseCompareValuesByComparatorMultiCaptureSelector()
    println("[compare_by_stored_primitive_selectors]")
    caseCompareByStoredPrimitiveSelectors()
    println("[list_comparator_consumers]")
    case_list_comparator_consumers()
    println("[iterator_next_past_end]")
    caseIteratorNextPastEnd()
    println("[forward_declared_interface_iterator_dispatch]")
    caseForwardDeclaredInterfaceIteratorDispatch()
    println("[nullable_comparator_method_reference]")
    caseNullableComparatorMethodReference()
    println("[list_filter_is_instance_accumulates_destination]")
    case_list_filter_is_instance_accumulates_destination()
    println("[list_and_set_membership_and_subsets]")
    case_list_and_set_membership_and_subsets()
    println("[list_contains_all]")
    case_list_contains_all()
    println("[list_flat_map_plain]")
    case_list_flat_map_plain()
    println("[list_flat_map_empty_input]")
    case_list_flat_map_empty_input()
    println("[list_flat_map_conditional_empty]")
    case_list_flat_map_conditional_empty()
    println("[list_flat_map_indexed]")
    case_list_flat_map_indexed()
    println("[list_flat_map_non_list_transforms]")
    case_list_flat_map_non_list_transforms()
    println("[list_null_transform_preserves_zero]")
    case_list_null_transform_preserves_zero()
    println("[list_filter_not_even]")
    case_list_filter_not_even()
    println("[list_indexed_foreach_map_filter]")
    case_list_indexed_foreach_map_filter()
    println("[list_filter_is_instance]")
    case_list_filter_is_instance()
    println("[filter_destination_uses_declared_reified_type]")
    caseReifiedFilterDestinationUsesDeclaredTypeArguments()
    println("[list_fold_right]")
    case_list_fold_right()
    println("[codegen_collection_plus_handles_list_and_map_variants]")
    caseCodegenCollectionPlusHandlesListAndMapVariants()
    println("[codegen_collection_plus_element_appends_element_to_iterable_as_list]")
    caseCodegenCollectionPlusElementAppendsElementToIterableAsList()
    println("[declared_mutable_list_shuffle]")
    caseDeclaredMutableListShuffle()
    println("[codegen_collection_random_reads_collection_receivers]")
    caseCodegenCollectionRandomReadsCollectionReceivers()
    println("[codegen_collection_random_or_null_reads_collection_receivers]")
    caseCodegenCollectionRandomOrNullReadsCollectionReceivers()
    println("[list_get_or_null]")
    case_list_get_or_null()
    println("[list_hof_transform_type_tag]")
    case_list_hof_transform_type_tag()
    println("[list_index_of]")
    case_list_index_of()
    println("[codegen_list_last_index_of_uses_runtime_helper]")
    caseCodegenListLastIndexOfUsesRuntimeHelper()
    println("[codegen_list_last_or_null_uses_runtime_helper]")
    caseCodegenListLastOrNullUsesRuntimeHelper()
    println("[codegen_map_values_first_and_last]")
    caseCodegenMapValuesFirstAndLast()
    println("[list_indexed]")
    case_list_indexed()
    println("[list_indexed_helpers]")
    case_list_indexed_helpers()
    println("[codegen_collection_generic_members_use_bundled_source]")
    caseCodegenCollectionGenericMembersUseBundledSource()
    println("[codegen_list_index_of_last_uses_runtime_helper]")
    caseCodegenListIndexOfLastUsesRuntimeHelper()
    println("[index_search_and_set_operations_resolve_through_overloads]")
    caseIndexSearchAndSetOperationsResolveThroughOverloads()
    println("[list_indexed_ops]")
    case_list_indexed_ops()
    println("[collection_and_map_values_for_each]")
    caseCollectionAndMapValuesForEach()
    caseListForEachDeclaration()
    println("[collection_compound_assignment_in_companion_and_locals]")
    caseCollectionCompoundAssignmentInCompanionAndLocals()
    println("[read_only_map_rejects_mutable_map_cast_and_frozen_mutation]")
    caseReadOnlyMapRejectsMutableMapCastAndFrozenMutation()
    println("[migrated_list_of_values_pass_jvm_erased_mutable_list_checks]")
    caseMigratedListOfValuesPassJvmErasedMutableListChecks()
    println("[migrated_indexed_get_on_polluted_list_throws_class_cast_exception]")
    caseMigratedIndexedGetOnPollutedListThrowsClassCastException()
    println("[migrated_mutable_collection_checks_and_casts_match_kotlin]")
    caseMigratedMutableCollectionChecksAndCastsMatchKotlin()
    println("[list_ksp429_surface]")
    case_list_ksp429_surface()
    println("[ListDirectGetAndContainment]")
    caseListDirectGetAndContainment()
    println("[ListDirectComponentAccessors]")
    caseListDirectComponentAccessors()
    println("[codegen_collection_running_fold_indexed_uses_list_runtime]")
    caseCodegenCollectionRunningFoldIndexedUsesListRuntime()
    println("[codegen_collection_running_reduce_uses_list_runtime_for_parameter_receiver]")
    caseCodegenCollectionRunningReduceUsesListRuntimeForParameterReceiver()
    println("[codegen_collection_running_reduce_indexed_uses_list_runtime_for_parameter_receiver]")
    caseCodegenCollectionRunningReduceIndexedUsesListRuntimeForParameterReceiver()
    println("[iterable_running_reduce_generic_overloads]")
    caseIterableRunningReduceGenericOverloads()
    println("[iterable_running_reductions_use_declared_overloads]")
    caseIterableRunningReductionsUseDeclaredOverloads()
    println("[codegen_collection_scan_uses_list_runtime_for_parameter_receiver]")
    caseCodegenCollectionScanUsesListRuntimeForParameterReceiver()
    println("[codegen_collection_scan_indexed_uses_list_runtime]")
    caseCodegenCollectionScanIndexedUsesListRuntime()
    println("[codegen_collection_shuffled_preserves_elements_for_list_receivers]")
    caseCodegenCollectionShuffledPreservesElementsForListReceivers()
    println("[codegen_list_single_or_null_uses_runtime_helper]")
    caseCodegenListSingleOrNullUsesRuntimeHelper()
    println("[codegen_list_single_uses_runtime_helper]")
    caseCodegenListSingleUsesRuntimeHelper()
    println("[list_max_min_with]")
    case_list_max_min_with()
    println("[list_sort_extrema_preserve_comparator_selector_and_equal_rank_order]")
    caseListSortExtremaPreserveComparatorSelectorAndEqualRankOrder()
    println("[declared_map_collection_destinations]")
    caseDeclaredMapCollectionDestinations()
    println("[AbstractCollectionIsEmptyDispatch]")
    caseAbstractCollectionIsEmptyDispatch()
    println("[generic_list_sorting_boxes_callable_reference_keys]")
    caseGenericListSortingBoxesCallableReferenceKeys()
    println("[migrated_list_sortedwith_standard_comparators]")
    case_migrated_list_sortedwith_standard_comparators()
    println("[migrated_list_int_maxornull]")
    case_migrated_list_int_maxornull()
    println("[migrated_list_int_selector_maxofwithornull]")
    case_migrated_list_int_selector_maxofwithornull()
    println("[migrated_list_int_selector_minof]")
    case_migrated_list_int_selector_minof()
    println("[migrated_list_int_selector_maxofwith]")
    case_migrated_list_int_selector_maxofwith()
    println("[min_max_of_with_natural_order_boxes_primitive_candidates]")
    caseMinMaxOfWithNaturalOrderBoxesPrimitiveCandidates()
    println("[list_sorted_by_descending_orders_null_keys_last]")
    caseListSortedByDescendingOrdersNullKeysLast()
    println("[list_sort_extrema_handle_empty_input]")
    caseListSortExtremaHandleEmptyInput()
    println("[list_max_by_negated_int_and_empty]")
    caseListMaxByNegatedIntAndEmpty()
    println("[list_max_with_int_natural_order_and_empty]")
    caseListMaxWithIntNaturalOrderAndEmpty()
    println("[list_min_by_modulo_and_empty]")
    caseListMinByModuloAndEmpty()
    println("[list_min_int_and_empty]")
    caseListMinIntAndEmpty()
    println("[list_transforms_prefix_suffix_and_exceptions]")
    caseListTransformsPrefixSuffixAndExceptions()
    println("[iterable_reversed_small_collection_dispatch]")
    caseIterableReversedSmallCollectionDispatch()
    println("[list_maxby_minby]")
    case_list_maxby_minby()
    println("[list_minof_float_double_nan]")
    case_list_minof_float_double_nan()

    println("[declared_to_collection_destinations]")
    caseDeclaredToCollectionDestinations()
    println("[scoped_to_collection_destinations]")
    caseLocalToCollectionDestinations()
    println("[codegen_list_map_indexed_not_null_uses_runtime_helper]")
    caseCodegenListMapIndexedNotNullUsesRuntimeHelper()
    println("[codegen_list_map_indexed_not_null_to_uses_runtime_helper]")
    caseCodegenListMapIndexedNotNullToUsesRuntimeHelper()
    println("[codegen_list_map_uses_runtime_helper]")
    caseCodegenListMapUsesRuntimeHelper()
    println("[codegen_collection_on_each_indexed_runs_action_and_returns_receiver]")
    caseCodegenCollectionOnEachIndexedRunsActionAndReturnsReceiver()
    println("[codegen_collection_or_empty_handles_nullable_list_and_map_receivers]")
    caseCodegenCollectionOrEmptyHandlesNullableListAndMapReceivers()
    println("[codegen_collection_partition_splits_elements_and_handles_empty_sources]")
    caseCodegenCollectionPartitionSplitsElementsAndHandlesEmptySources()
    println("[list_oneach]")
    case_list_oneach()
    println("[list_orempty]")
    case_list_orempty()
    println("[list_reduce_indexed]")
    case_list_reduce_indexed()
    println("[codegen_collection_reduce_reads_iterable_receivers]")
    caseCodegenCollectionReduceReadsIterableReceivers()
    println("[codegen_iterable_reduce_primitive_operator_callable_references]")
    caseCodegenIterableReducePrimitiveOperatorCallableReferences()
    println("[codegen_collection_reduce_indexed_reads_iterable_receivers]")
    caseCodegenCollectionReduceIndexedReadsIterableReceivers()
    println("[codegen_collection_reduce_indexed_or_null_uses_list_runtime]")
    caseCodegenCollectionReduceIndexedOrNullUsesListRuntime()
    println("[list_scan_reduce]")
    case_list_scan_reduce()
    println("[KUU539_MAP_TO_EMPTY_MUTABLE_LIST]")
    caseKUU539_MAP_TO_EMPTY_MUTABLE_LIST()
    println("[KUU539_MAP_TO_EMPTY_MUTABLE_LIST_UNDECLARED]")
    caseKUU539_MAP_TO_EMPTY_MUTABLE_LIST_UNDECLARED()
    println("[KUU539_FILTER_TO_EMPTY_MUTABLE_LIST]")
    caseKUU539_FILTER_TO_EMPTY_MUTABLE_LIST()
    println("[KUU539_ASSOCIATE_TO_EMPTY_MUTABLE_MAP]")
    caseKUU539_ASSOCIATE_TO_EMPTY_MUTABLE_MAP()
    println("[KUU539_GENERIC_DESTINATION]")
    caseKUU539_GENERIC_DESTINATION()
    println("[KUU539_DESTINATION_EXTENSION]")
    caseKUU539_DESTINATION_EXTENSION()
    println("[to_collection_preserves_destination_identity]")
    caseToCollectionPreservesDestinationIdentity()
    println("[KUU539_MAP_TO_EMPTY_MUTABLE_SET]")
    caseKUU539_MAP_TO_EMPTY_MUTABLE_SET()
    println("[CollectionPlusAssignEdgeCases]")
    caseCollectionPlusAssignEdgeCases()
    println("[list_search_predicates]")
    case_list_search_predicates()
    println("[list_slice]")
    case_list_slice()
    println("[codegen_collection_remove_last_or_null_mutates_mutable_list]")
    caseCodegenCollectionRemoveLastOrNullMutatesMutableList()
    println("[mutable_list_remove_at_checks_bounds]")
    caseMutableListRemoveAtChecksBounds()
    println("[codegen_collection_require_no_nulls_checks_iterable_receivers]")
    caseCodegenCollectionRequireNoNullsChecksIterableReceivers()
    println("[codegen_collection_running_fold_uses_list_runtime]")
    caseCodegenCollectionRunningFoldUsesListRuntime()
    println("[codegen_collection_remove_all_mutates_lists_and_sets]")
    caseCodegenCollectionRemoveAllMutatesListsAndSets()
    println("[iterable_bulk_filtering_materialization]")
    caseIterableBulkFilteringMaterialization()
    println("[list_sort_max_min]")
    case_list_sort_max_min()
    println("[list_sorted_variants]")
    case_list_sorted_variants()
    println("[natural_sort_lexical_extensions]")
    caseNaturalSortLexicalExtensions()
    caseSelectorSortResolutionAndNullableKeys()
    println("[codegen_list_sorted_by_descending_uses_primitive_and_object_selector_paths]")
    caseTestCodegenListSortedByDescendingUsesPrimitiveAndObjectSelectorPaths()
    println("[codegen_list_sorted_by_uses_primitive_and_object_selector_paths]")
    caseTestCodegenListSortedByUsesPrimitiveAndObjectSelectorPaths()
    println("[codegen_list_sorted_descending_uses_primitive_and_object_paths]")
    caseTestCodegenListSortedDescendingUsesPrimitiveAndObjectPaths()
    println("[codegen_list_sum_by_double_uses_list_runtime]")
    caseTestCodegenListSumByDoubleUsesListRuntime()
    case_sum_by_double_named_local_extension()
    println("[codegen_list_sum_by_uses_list_runtime]")
    caseTestCodegenListSumByUsesListRuntime()
    case_sum_by_named_local_extension()
    println("[list_sumof_maxby_minby]")
    case_list_sumof_maxby_minby()
    println("[TopLevelGenericMaxOf]")
    caseTopLevelGenericMaxOf()
    println("[IntListMaxOfOrNull]")
    caseIntListMaxOfOrNull()
    println("[IterableFirstNotNullOfMiss]")
    caseIterableFirstNotNullOfMiss()
    println("[CollectionWindowedEdgeCases]")
    caseCollectionWindowedEdgeCases()
    println("[CollectionChunkedEdgeCases]")
    caseCollectionChunkedEdgeCases()
    println("[list_sumof_numeric]")
    case_list_sumof_numeric()
    println("[list_to_array]")
    case_list_to_array()
    println("[list_to_array_basic]")
    case_list_to_array_basic()
    println("[list_windowed_invalid_size]")
    case_list_windowed_invalid_size()
    println("[list_windowed_non_positive]")
    case_list_windowed_non_positive()
    println("[CollectionWindowedNonTransformOverloads]")
    caseCollectionWindowedNonTransformOverloads()
    println("[CollectionWindowedNamedPartialWindowsArguments]")
    caseCollectionWindowedNamedPartialWindowsArguments()
    println("[CollectionWindowedCollectionReceivers]")
    caseCollectionWindowedCollectionReceivers()
    println("[CollectionWindowedTransformEdgeCases]")
    caseCollectionWindowedTransformEdgeCases()
    println("[CollectionWindowedNamedArgumentsAndCallableValues]")
    caseCollectionWindowedNamedArgumentsAndCallableValues()
    println("[WindowChunkTransformBooleanCharTag]")
    caseWindowChunkTransformBooleanCharTag()
    println("[CollectionZipWithNextOverloads]")
    caseCollectionZipWithNextOverloads()
    println("[CollectionZipWithNextRangeReceiver]")
    caseCollectionZipWithNextRangeReceiver()
    println("[CollectionZipWithNextNonLocalReturn]")
    caseCollectionZipWithNextNonLocalReturn()
    println("[list_windowed_transform]")
    case_list_windowed_transform()
    println("[list_zip_unzip]")
    case_list_zip_unzip()
    println("[list_zipwithnext_orempty]")
    case_list_zipwithnext_orempty()

    println("[stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n]")
    case_stdlib_kotlin_collections_ArrayDeque_ArrayDeque_n()
    println("[stdlib_kotlin_collections_ArrayDeque_n_n]")
    case_stdlib_kotlin_collections_ArrayDeque_n_n()
    caseBundledArrayDequeEndpoints()
    println("[stdlib_kotlin_collections_ArrayList_ArrayList_n]")
    case_stdlib_kotlin_collections_ArrayList_ArrayList_n()
    println("[stdlib_kotlin_collections_HashMap_HashMap_n]")
    case_stdlib_kotlin_collections_HashMap_HashMap_n()
    println("[stdlib_kotlin_collections_HashSet_HashSet_n]")
    case_stdlib_kotlin_collections_HashSet_HashSet_n()
    println("[LinkedSetFactoryMutability]")
    caseLinkedSetFactoryMutability()
    println("[SetOverrideViaStaticSupertypes]")
    caseSetOverrideViaStaticSupertypes()
    println("[stdlib_kotlin_collections_HashSet_n_n]")
    case_stdlib_kotlin_collections_HashSet_n_n()
    println("[iterable_hashset_capacity_dispatch]")
    caseIterableHashSetCapacityDispatch()
    println("[codegen_set_sorted_by_direct_call]")
    caseCodegenSetSortedByDirectCall()
    println("[codegen_set_sorted_by_through_safe_call_chain]")
    caseCodegenSetSortedByThroughSafeCallChain()
    println("[codegen_set_sorted_by_inside_safe_call_let]")
    caseCodegenSetSortedByInsideSafeCallLet()
    println("[stdlib_kotlin_collections_IndexedValue_IndexedValue_n]")
    case_stdlib_kotlin_collections_IndexedValue_IndexedValue_n()
    caseIndexedPayloads()
    caseBundledIterableIndexedZip()
    caseBundledIterableZipPullOrder()
    println("[stdlib_kotlin_collections_Iterable_minus]")
    case_stdlib_kotlin_collections_Iterable_minus()
    println("[stdlib_kotlin_collections_List_n]")
    case_stdlib_kotlin_collections_List_n()
    println("[migrated_mutable_map_basic_mutations]")
    case_migrated_mutable_map_basic_mutations()
    println("[migrated_mutable_map_get_or_put_existing_double]")
    case_migrated_mutable_map_get_or_put_existing_double()
    println("[migrated_mutable_map_entry_set_value]")
    case_migrated_mutable_map_entry_set_value()
    println("[migrated_linked_map_of_factory_mutations]")
    case_migrated_linked_map_of_factory_mutations()
    println("[migrated_map_with_default_get_value]")
    case_migrated_map_with_default_get_value()
    println("[MapGetOrDefaultKeyPresent]")
    caseMapGetOrDefaultKeyPresent()
    println("[MapGetOrDefaultKeyAbsent]")
    caseMapGetOrDefaultKeyAbsent()
    println("[MapGetOrDefaultEmptyMap]")
    caseMapGetOrDefaultEmptyMap()
    println("[declared_map_as_sequence]")
    caseDeclaredMapAsSequence()
    println("[declared_map_sequence_entry_reads]")
    caseDeclaredMapSequenceEntryReads()
    println("[MapFlatMapTransformsAllEntries]")
    caseMapFlatMapTransformsAllEntries()
    println("[MapFlatMapEmptyMap]")
    caseMapFlatMapEmptyMap()
    println("[declared_map_as_iterable]")
    caseDeclaredMapAsIterable()
    println("[MapMapNotNullFiltersNulls]")
    caseMapMapNotNullFiltersNulls()
    println("[projected_map_nullable_mapping]")
    case_projected_map_nullable_mapping()
    println("[MapMapNotNullEmptyMap]")
    caseMapMapNotNullEmptyMap()
    println("[declared_map_contains]")
    caseDeclaredMapContains()
    println("[declared_map_minus]")
    caseDeclaredMapMinus()
    println("[declared_map_plus]")
    caseDeclaredMapPlus()
    println("[declared_map_to_list]")
    caseDeclaredMapToList()
    println("[declared_map_get_value]")
    caseDeclaredMapGetValue()
    println("[declared_map_get_or_default]")
    caseDeclaredMapGetOrDefault()
    println("[declared_map_contains_key]")
    caseDeclaredMapContainsKey()
    println("[declared_map_get_or_else]")
    caseDeclaredMapGetOrElse()
    println("[declared_map_get_or_put]")
    caseDeclaredMapGetOrPut()
    println("[declared_map_put_all]")
    caseDeclaredMapPutAll()
    println("[declared_map_filter]")
    caseDeclaredMapFilter()
    println("[declared_map_iterator]")
    caseDeclaredMapIterator()
    println("[declared_map_entry_extrema]")
    caseDeclaredMapEntryExtrema()
    println("[map_floating_minimum]")
    caseMapFloatingMinimum()
    println("[declared_map_comparator_extrema]")
    caseDeclaredMapComparatorExtrema()
    println("[declared_map_comparator_requiring_entry]")
    caseDeclaredMapComparatorRequiringEntry()
    println("[declared_map_selector_comparator]")
    caseDeclaredMapSelectorComparator()
    println("[MapMaxByOrNullEmptyMap]")
    caseMapMaxByOrNullEmptyMap()
    println("[MapMaxByOrNullNonEmpty]")
    caseMapMaxByOrNullNonEmpty()
    println("[MapMinByOrNullEmptyMap]")
    caseMapMinByOrNullEmptyMap()
    println("[MapMinByOrNullNonEmpty]")
    caseMapMinByOrNullNonEmpty()
    println("[stdlib_kotlin_collections_Map_any]")
    case_stdlib_kotlin_collections_Map_any()
    println("[stdlib_kotlin_collections_Map_count]")
    case_stdlib_kotlin_collections_Map_count()
    println("[stdlib_kotlin_collections_Map_filter]")
    case_stdlib_kotlin_collections_Map_filter()
    println("[stdlib_kotlin_collections_Map_get]")
    case_stdlib_kotlin_collections_Map_get()
    println("[map_contains_value_declared_member]")
    caseMapContainsValueThroughDeclaration()
    println("[map_contains_value_equality_receiver]")
    caseMapContainsValueEqualityReceiver()
    println("[stdlib_kotlin_collections_Map_none]")
    case_stdlib_kotlin_collections_Map_none()
    caseBundledIterableFactoryLaziness()
    println("[stdlib_kotlin_collections_MutableIterable_MutableIterable_n]")
    case_stdlib_kotlin_collections_MutableIterable_MutableIterable_n()
    println("[codegen_mutable_iterable_predicate_operations_mutate_runtime_collections]")
    caseCodegenMutableIterablePredicateOperationsMutateRuntimeCollections()
    println("[codegen_mutable_map_entries_predicate_operations_mutate_map]")
    caseCodegenMutableMapEntriesPredicateOperationsMutateMap()
    println("[stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n]")
    case_stdlib_kotlin_collections_MutableMap_MutableEntry_MutableEntry_n()
    println("[map_filter_values_preserves_entry_order]")
    case_map_filter_values_preserves_entry_order()
    println("[map_hofs_and_entry_to_pair]")
    case_map_hofs_and_entry_to_pair()
    println("[map_keys_values_entries_order]")
    case_map_keys_values_entries_order()
    println("[mutable_to_readonly_map_cast]")
    case_mutable_to_readonly_map_cast()
    println("[stdlib_kotlin_collections_MutableMap_n]")
    case_stdlib_kotlin_collections_MutableMap_n()
    println("[set_factory_deduplication_and_mutation]")
    case_set_factory_deduplication_and_mutation()
    println("[set_of_not_null_deduplication]")
    case_set_of_not_null_deduplication()
    println("[singleton_set_factory_evaluation]")
    case_singleton_set_factory_evaluation()
    println("[mutable_set_add_all_collections]")
    case_mutable_set_add_all_collections()
    println("[stdlib_kotlin_collections_Set_n]")
    case_stdlib_kotlin_collections_Set_n()
    println("[set_hof_filter]")
    case_set_hof_filter()
    println("[set_hof_filter_empty]")
    case_set_hof_filter_empty()
    println("[set_hof_filter_not]")
    case_set_hof_filter_not()
    println("[set_hof_map]")
    case_set_hof_map()
    println("[set_hof_flat_map]")
    case_set_hof_flat_map()
    println("[declared_iterable_set_operations]")
    caseDeclaredIterableSetOperations()
    println("[set_hof_all]")
    case_set_hof_all()
    println("[set_hof_any]")
    case_set_hof_any()
    println("[set_hof_for_each]")
    case_set_hof_for_each()
    println("[set_hof_max_or_null]")
    case_set_hof_max_or_null()
    println("[set_hof_max_or_null_empty]")
    case_set_hof_max_or_null_empty()
    println("[set_hof_min_or_null]")
    case_set_hof_min_or_null()
    println("[set_hof_min_or_null_empty]")
    case_set_hof_min_or_null_empty()
    println("[set_hof_sorted]")
    case_set_hof_sorted()
    println("[set_hof_sorted_descending]")
    case_set_hof_sorted_descending()
    println("[set_hof_count_predicate]")
    case_set_hof_count_predicate()
    println("[set_hof_first]")
    case_set_hof_first()
    println("[set_hof_first_empty]")
    case_set_hof_first_empty()
    println("[set_hof_last]")
    case_set_hof_last()
    println("[set_hof_last_empty]")
    case_set_hof_last_empty()
    println("[set_hof_last_or_null_empty]")
    case_set_hof_last_or_null_empty()
    println("[set_hof_last_or_null_non_empty]")
    case_set_hof_last_or_null_non_empty()
    println("[set_hof_single_or_null]")
    case_set_hof_single_or_null()
    println("[set_hof_single_or_null_multiple]")
    case_set_hof_single_or_null_multiple()
    println("[set_hof_empty_edge_cases]")
    case_set_hof_empty_edge_cases()
    println("[set_hof_single_edge_cases]")
    case_set_hof_single_edge_cases()
    println("[set_hof_match_extremes]")
    case_set_hof_match_extremes()
    println("[stdlib_kotlin_collections_n_ArrayList]")
    case_stdlib_kotlin_collections_n_ArrayList()
    println("[nullable_collections_is_null_or_empty_at_runtime]")
    caseNullableCollectionsIsNullOrEmptyAtRuntime()
    println("[primitive_argument_boxed_when_added_to_mutable_collections]")
    casePrimitiveArgumentBoxedWhenAddedToMutableCollections()
    println("[stdlib_kotlin_collections_n_HashMap]")
    case_stdlib_kotlin_collections_n_HashMap()
    println("[codegen_collection_remove_first_mutates_mutable_list]")
    caseCodegenCollectionRemoveFirstMutatesMutableList()
    println("[mutable_list_endpoint_extension_contract]")
    caseMutableListEndpointExtensionContract()
    println("[codegen_collection_remove_first_or_null_mutates_mutable_list]")
    caseCodegenCollectionRemoveFirstOrNullMutatesMutableList()
    println("[codegen_collection_remove_last_mutates_mutable_list]")
    caseCodegenCollectionRemoveLastMutatesMutableList()
    println("[stdlib_kotlin_collections_n_HashSet]")
    case_stdlib_kotlin_collections_n_HashSet()
    println("[noncollection_to_set_canonical_small_results]")
    caseNonCollectionToSetCanonicalSmallResults()
    println("[list_members_dispatch_to_kotlin_implementation]")
    caseListMembersDispatchToKotlinImplementation()
    println("[mutable_list_mutation_dispatch]")
    caseMutableListMutationDispatch()
    caseMutableListOverloadOwnership()
    println("[stdlib_kotlin_collections_n_List_interface]")
    case_stdlib_kotlin_collections_n_List_interface()
    println("[MutableCollectionEdgeCases]")
    caseMutableCollectionEdgeCases()
    println("[migrated_nested_generic_collection_override]")
    case_migrated_nested_generic_collection_override()
    println("[migrated_mutable_collection_override_throws]")
    case_migrated_mutable_collection_override_throws()
    println("[migrated_mutable_collection_custom_dispatch]")
    case_migrated_mutable_collection_custom_dispatch()
    println("[migrated_mutable_list_remove_override_throws]")
    case_migrated_mutable_list_remove_override_throws()
    println("[migrated_array_list_get_intermediate_override]")
    case_migrated_array_list_get_intermediate_override()
    println("[migrated_mutable_set_custom_bulk_throws]")
    case_migrated_mutable_set_custom_bulk_throws()
    println("[migrated_mutable_set_inherited_bulk]")
    case_migrated_mutable_set_inherited_bulk()
    println("[MutableListCovarianceRegression]")
    caseMutableListCovarianceRegression()
    println("[MutableCollectionIteratorCovariance]")
    caseMutableCollectionIteratorCovariance()
    println("[migrated_collection_count_edge_cases]")
    caseMigratedCollectionCountEdgeCases()
    println("[migrated_collection_distinct_by_edge_cases]")
    caseMigratedCollectionDistinctByEdgeCases()
    println("[migrated_extrema_resolve_through_overloads]")
    caseMigratedExtremaResolveThroughOverloads()
    println("[migrated_iterable_last_family_matches_kotlin_semantics]")
    caseMigratedIterableLastFamilyMatchesKotlinSemantics()
    println("[migrated_list_sum_of_uses_list_runtime]")
    caseMigratedListSumOfUsesListRuntime()
    println("[AbstractListOpenDispatch]")
    caseAbstractListOpenDispatch()
    println("[AbstractListSemantics]")
    caseAbstractListSemantics()
    println("[ListIteratorAtIndexAndAddAllAtIndex]")
    caseListIteratorAtIndexAndAddAllAtIndex()
    println("[ArrayListRuntimeBacking]")
    caseArrayListRuntimeBacking()
    println("[MutableListIteratorSetAddRemove]")
    caseMutableListIteratorSetAddRemove()
    caseKuu1394MutableListEnds()
    caseKuu1394MutableMapRemoveKeyValue()
    println("[PutIfAbsentUsesCustomDataClassKeyEquality]")
    casePutIfAbsentUsesCustomDataClassKeyEquality()
    println("[PutIfAbsentPropagatesPutException]")
    casePutIfAbsentPropagatesPutException()
    println("[kuu1860_mutable_map_put_if_absent_native]")
    caseKuu1860MutableMapPutIfAbsentNative()
    println("[stdlib_kotlin_collections_n_MutableList]")
    case_stdlib_kotlin_collections_n_MutableList()
    println("[stdlib_kotlin_collections_n_MutableMap]")
    case_stdlib_kotlin_collections_n_MutableMap()
    println("[codegen_list_minus_element_removes_first_matching_value]")
    caseCodegenListMinusElementRemovesFirstMatchingValue()
    println("[stdlib_kotlin_collections_n_hash]")
    case_stdlib_kotlin_collections_n_hash()
    println("[max_of_family_resolves_through_lambda_return_type_overloads]")
    caseMaxOfFamilyResolvesThroughLambdaReturnTypeOverloads()
    println("[codegen_collection_none_edge_cases]")
    caseCodegenCollectionNoneEdgeCases()
    println("[codegen_collection_on_each_runs_action_and_returns_receiver]")
    caseCodegenCollectionOnEachRunsActionAndReturnsReceiver()
    println("[iterable_zip_transform_preserves_non_local_return]")
    caseIterableZipTransformPreservesNonLocalReturn()
    println("[comparable_string_min_of_two_inferred_locals]")
    case_comparable_string_min_of_two_inferred_locals()
    println("[comparable_string_min_of_three_inferred_locals]")
    case_comparable_string_min_of_three_inferred_locals()
    println("[codegen_compiles_comparable_min_of_edge_cases]")
    caseCodegenCompilesComparableMinOfEdgeCases()
    println("[comparable_max_of_through_native_artifact]")
    caseComparableMaxOfThroughNativeArtifact()
    println("[stdlib_kotlin_collections_n_linked]")
    case_stdlib_kotlin_collections_n_linked()
    println("[stdlib_kotlin_collections_n_on]")
    case_stdlib_kotlin_collections_n_on()
    println("[llvm_array_list_member_throwing]")
    caseLLVMArrayListMemberThrowing()
    println("[llvm_first_not_null_control_flow]")
    caseLLVMFirstNotNullControlFlow()
    println("[llvm_char_sequence_associate_address]")
    caseLLVMCharSequenceAssociateAddress()
}

private fun caseDeclaredMapFilterDestinations() {
    val source: Map<out Number, String?> = linkedMapOf(2 to "ok", 7 to null, 11 to "keep")
    val keep = linkedMapOf<Any, Any?>("existing" to "x")
    val rejected = linkedMapOf<Any, Any?>("existing" to "x")
    val kept = source.filterTo(predicate = { it.value != null }, destination = keep)
    val dropped = source.filterNotTo(predicate = { it.value != null }, destination = rejected)
    println(kept === keep)
    println(dropped === rejected)
    println(kept)
    println(dropped)
    println(source.filterTo(mutableMapOf()) { it.key.toInt() >= 7 })
    println(source.filterNotTo(mutableMapOf()) { it.value == null })
}

private fun caseMapKeysCollapsesDuplicateTransformedKeysKeepingTheLastWrite() {
    val m = mapOf(11 to "eleven", 1 to "one", 2 to "two")
    val collapsed = m.mapKeys { it.key % 10 }
    println(collapsed.size)
    println(collapsed[1])
}

private fun caseDeclaredMapTransformsOnProjectedReceiver() {
    val values: Map<out Int, String> = mapOf(1 to "one", -2 to "two", 11 to "eleven")
    println(values.mapKeys(transform = { entry -> entry.key % 10 }))
    println(values.mapValues(transform = { entry -> if (entry.key < 0) null else entry.value.length }))
}

private fun caseDeclaredMapFiltersOnProjectedReceiver() {
    val values: Map<out Int, String?> = mapOf(1 to "one", -2 to null, 11 to "eleven")
    println(values.filterKeys(predicate = { key -> key > 0 }))
    println(values.filterValues(predicate = { value -> value == null || value.length == 3 }))
}

private fun caseDeclaredMapEntryTransformOnProjectedReceiver() {
    val values: Map<out Int, String?> = mapOf(1 to "one", -2 to null, 11 to "eleven")
    println(values.map(transform = { entry -> if (entry.key > 0) entry.value?.length else null }))
}

private fun caseFilterAndTransformPreserveInsertionOrder() {
    val m = linkedMapOf(3 to "c", 1 to "a", 2 to "b", 4 to "d")
    println(m.filterKeys { it != 1 }.keys.joinToString(","))
    println(m.filterValues { it != "a" }.keys.joinToString(","))
    println(m.mapValues { it.value.uppercase() }.keys.joinToString(","))
}

private fun positiveMapCountEntry(entry: Map.Entry<Number, String?>): Boolean = entry.key.toInt() > 0 && entry.value != null
private fun caseDeclaredMapCount() {
    val source: Map<out Number, String?> = linkedMapOf(2 to "ok", -1 to "negative", 7 to null, 11 to "keep")
    println(source.count())
    val observed = mutableListOf<Number>()
    println(source.count(predicate = { observed.add(it.key); positiveMapCountEntry(it) }))
    println(observed)
    println(source.count(::positiveMapCountEntry))
    println(emptyMap<Int, String>().count())
    val custom = object : AbstractMap<Int, String>() {
        override val entries: Set<Map.Entry<Int, String>> get() = emptySet()
        override val size: Int get() = 41
    }
    println(custom.count())
    val widened: Map<Int, String> = custom
    println(widened.count())
    println(listOf(2,7,11).count { it > 5 })
    println(sequenceOf(2,7,11).count { it > 5 })
}

private fun caseMapAndFlatMapReturnListsInIterationOrderWhileFilterAndTransformReturnMaps() {
    val m = linkedMapOf(1 to "a", 2 to "bb", 3 to "ccc")
    val mapped: List<Int> = m.map { it.value.length }
    println(mapped)
    val flatMapped: List<Int> = m.flatMap { listOf(it.key, it.value.length) }
    println(flatMapped)
    val filtered: Map<Int, String> = m.filter { it.key > 1 }
    println(filtered.size)
    println(filtered[2])
    val transformed: Map<Int, Int> = m.mapValues { it.value.length }
    println(transformed.size)
    println(transformed[3])
}

private fun caseLambdaExceptionsPropagateOutOfMapValuesAndFilter() {
    val m = mapOf("a" to 1, "b" to 2, "c" to 3)
    try {
        m.mapValues { if (it.key == "b") throw RuntimeException("mapValues-boom") else it.value }
        println("mapValues-no-throw")
    } catch (e: RuntimeException) {
        println("mapValues-caught: ${e.message}")
    }
    try {
        m.filter { if (it.key == "c") throw RuntimeException("filter-boom") else it.value > 0 }
        println("filter-no-throw")
    } catch (e: RuntimeException) {
        println("filter-caught: ${e.message}")
    }
}


open class FixtureReduceBase(val value: Int) {
    override fun toString(): String = value.toString()
}

class FixtureReduceChild(value: Int) : FixtureReduceBase(value)

class FixtureReduceChildIterator(private val values: List<FixtureReduceChild>) : Iterator<FixtureReduceChild> {
    private var index = 0

    override fun hasNext(): Boolean = index < values.size

    override fun next(): FixtureReduceChild = values[index++]
}

class FixtureReduceChildIterable(private val values: List<FixtureReduceChild>) : Iterable<FixtureReduceChild> {
    override fun iterator(): Iterator<FixtureReduceChild> = FixtureReduceChildIterator(values)
}

class FixtureProbeIterator(private val values: List<Int>) : Iterator<Int> {
    private var index = 0
    var nextCalls = 0

    override fun hasNext(): Boolean = index < values.size

    override fun next(): Int {
        nextCalls += 1
        return values[index++]
    }
}

class FixtureProbeIterable(private val values: List<Int>) : Iterable<Int> {
    val iteratorValue = FixtureProbeIterator(values)
    var iteratorCalls = 0

    override fun iterator(): Iterator<Int> {
        iteratorCalls += 1
        return iteratorValue
    }
}

private fun caseFixtureCollectionsIterableReduceFamily() {
    val values: Iterable<Int> = listOf(1, 2, 3, 4)
    println(values.reduce { acc, value -> acc + value })
    println(values.reduceIndexed { index, acc, value -> acc + index * value })

    val empty: Iterable<Int> = emptyList()
    println(empty.reduceOrNull { acc, value -> acc + value })
    println(empty.reduceIndexedOrNull { index, acc, value -> acc + index + value })
    try {
        empty.reduce { acc, value -> acc + value }
        println("missing empty reduce exception")
    } catch (e: UnsupportedOperationException) {
        println("empty reduce")
    }
    try {
        empty.reduceIndexed { index, acc, value -> acc + index + value }
        println("missing empty reduceIndexed exception")
    } catch (e: UnsupportedOperationException) {
        println("empty reduceIndexed")
    }

    val singleton: Iterable<Int> = listOf(42)
    println(singleton.reduce { acc, value -> acc + value })
    println(singleton.reduceIndexed { index, acc, value -> acc + index + value })
    var operationCalls = 0
    println(singleton.reduceOrNull { acc, value -> operationCalls += 1; acc + value })
    println(operationCalls)
    println(singleton.reduceIndexedOrNull { index, acc, value -> operationCalls += index; acc + value })
    println(operationCalls)

    val nullable: Iterable<String?> = listOf(null, "x", null)
    println(nullable.reduceOrNull { acc, value -> acc ?: value })

    val polymorphic: Iterable<FixtureReduceChild> = FixtureReduceChildIterable(
        listOf(FixtureReduceChild(1), FixtureReduceChild(2), FixtureReduceChild(3), FixtureReduceChild(4))
    )
    val widenOperation: (FixtureReduceBase, FixtureReduceChild) -> FixtureReduceBase = { acc, value ->
        FixtureReduceBase(acc.value + value.value)
    }
    val widened: FixtureReduceBase = polymorphic.reduce(widenOperation)
    val widenIndexedOperation: (Int, FixtureReduceBase, FixtureReduceChild) -> FixtureReduceBase = { index, acc, value ->
        FixtureReduceBase(acc.value + index + value.value)
    }
    val widenedIndexed: FixtureReduceBase? = polymorphic.reduceIndexedOrNull(widenIndexedOperation)
    println(widened)
    println(widenedIndexed)

    // Explicit S/T arguments widen the accumulator, not the input type.
    val explicitList: List<String> = listOf("", "a", "b")
    val explicitSet: Set<String> = mutableSetOf("", "a", "b")
    val explicitCollection: MutableCollection<String> = mutableSetOf("", "a", "b")
    println(explicitList.reduce<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitList.reduceOrNull<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitList.reduceIndexed<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())
    println(explicitList.reduceIndexedOrNull<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())
    println(explicitSet.reduce<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitSet.reduceOrNull<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitSet.reduceIndexed<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())
    println(explicitSet.reduceIndexedOrNull<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())
    println(explicitCollection.reduce<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitCollection.reduceOrNull<Any,String> { acc, item -> if (item == "") acc else 42 }.toString())
    println(explicitCollection.reduceIndexed<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())
    println(explicitCollection.reduceIndexedOrNull<Any,String> { index, acc, item -> if (item == "") acc else index }.toString())

    val probe = FixtureProbeIterable(listOf(1, 2, 3, 4))
    try {
        probe.reduce { acc: Int, value: Int ->
            if (value == 3) throw IllegalStateException("stop")
            acc + value
        }
        println("missing exception")
    } catch (e: IllegalStateException) {
        println("stopped")
    }
    println(probe.iteratorCalls)
    println(probe.iteratorValue.nextCalls)
}

class FixtureThrowingIterator : Iterator<Int> {
    override fun hasNext(): Boolean = true
    override fun next(): Int = throw IllegalStateException("changed iterator")
}

private fun caseFixtureCollectionsIteratorReassignment() {
    var iterator: Iterator<Int> = listOf(1, 2).iterator()
    println(iterator.next())
    val original = iterator
    iterator = FixtureThrowingIterator()
    try {
        iterator.next()
    } catch (e: IllegalStateException) {
        println("caught")
    }
    println(original.next())
    iterator = listOf(3).iterator()
    println(iterator.next())
}

private fun caseFixtureCollectionsKsp701IterableRegistry() {
    val listValues: Iterable<Int> = listOf(1, 2, 3, 4)
    println(listValues.filter { it % 2 == 0 })
    println(listValues.reduce { acc, value -> acc + value })
    println(listValues.reduceIndexed { index, acc, value -> acc + index + value })

    val setValues: Iterable<Int> = setOf(1, 2, 3)
    println(setValues.filter { it > 1 }.size)
    println(setValues.reduce { acc, value -> acc + value })

    val rangeValues: Iterable<Int> = 1..3
    println(rangeValues.reduceIndexed { index, acc, value -> acc * 10 + value + index })
}

private fun caseIterableDropSmallCollectionDispatch() {
    for (listReceiver in listOf(false, true)) {
        for (mode in listOf("negative", "size-throws", "empty-result", "negative-size", "single-result", "wrap-single", "last-empty", "last-size-throws", "last-isEmpty-throws")) {
            for (emptyBacking in listOf(false, true)) {
                val trace = mutableListOf<String>()
                val backing = if (emptyBacking) emptyList<String?>() else listOf("a", null)
                val n = when (mode) {
                    "negative" -> -1
                    "wrap-single" -> Int.MAX_VALUE
                    else -> 2
                }
                var reads = 0
                fun sizeProbe(): Int {
                    trace.add("size")
                    reads++
                    if (mode == "negative" || mode == "size-throws" || (mode == "last-size-throws" && reads == 2)) {
                        error("size failed")
                    }
                    if (reads != 1) return backing.size
                    return when (mode) {
                        "empty-result" -> 2
                        "negative-size" -> -1
                        "wrap-single" -> Int.MIN_VALUE
                        else -> 3
                    }
                }
                fun observedIterator(): Iterator<String?> {
                    trace.add("iterator")
                    val cursor = backing.iterator()
                    return object : Iterator<String?> {
                        override fun hasNext(): Boolean {
                            trace.add("hasNext")
                            return cursor.hasNext()
                        }
                        override fun next(): String? {
                            trace.add("next")
                            return cursor.next()
                        }
                    }
                }
                val source: Iterable<String?> = if (listReceiver) {
                    object : List<String?> by backing {
                        override val size: Int get() = sizeProbe()
                        override fun isEmpty(): Boolean {
                            trace.add("isEmpty")
                            if (mode == "last-isEmpty-throws") error("isEmpty failed")
                            return mode == "last-empty" || emptyBacking
                        }
                        override fun get(index: Int): String? {
                            trace.add("get:$index")
                            return backing[index]
                        }
                        override fun iterator(): Iterator<String?> = observedIterator()
                    }
                } else {
                    object : Collection<String?> by backing {
                        override val size: Int get() = sizeProbe()
                        override fun iterator(): Iterator<String?> = observedIterator()
                    }
                }
                try {
                    val result = source.drop(n)
                    println(result)
                    if (result.isEmpty()) println(result === emptyList<String?>())
                    if (result.size == 1) {
                        try {
                            (result as MutableList<String?>).removeAt(0)
                            println("removed")
                        } catch (_: UnsupportedOperationException) {
                            println("read-only")
                        } catch (_: ClassCastException) {
                            println("not mutable")
                        }
                    }
                } catch (failure: IllegalArgumentException) {
                    println(failure.message)
                } catch (failure: IllegalStateException) {
                    println(failure.message)
                } catch (_: IndexOutOfBoundsException) {
                    println("index bounds")
                } catch (_: NoSuchElementException) {
                    println("iterator exhausted")
                }
                println(trace)
            }
        }
    }
}

private fun caseFixtureCollectionsListIndexOfFirst() {
    println(listOf(1, 3, 4, 6).indexOfFirst { it % 2 == 0 })
    println(listOf(1, 3, 5).indexOfFirst { it % 2 == 0 })
}

private fun caseFixtureCollectionsListIsNotEmpty() {
    println(listOf(1).isNotEmpty())
    println(emptyList<Int>().isNotEmpty())
}

private fun caseIterableMinusBulkMembershipOrder() {
    for (mode in listOf("one-shot", "empty-left", "empty-right", "singleton-left", "rhs-throws", "lhs-throws", "custom-empty", "custom-false", "custom-alternating", "custom-empty-throws", "custom-contains-throws")) {
        val trace = mutableListOf<String>()
        val leftValues = when (mode) {
            "empty-left" -> emptyList<String?>()
            "singleton-left" -> listOf<String?>(null)
            else -> listOf("b", null, "a", "b")
        }
        val rightValues = if (mode == "empty-right" || mode == "singleton-left") emptyList<String?>() else listOf<String?>(null, "b")
        fun observed(role: String, data: List<String?>): Iterable<String?> {
            var used = false
            return Iterable {
                trace.add("$role:iterator")
                if (used) error("$role:second")
                used = true
                val cursor = data.iterator()
                object : Iterator<String?> {
                    var count = 0
                    override fun hasNext(): Boolean {
                        trace.add("$role:hasNext")
                        return cursor.hasNext()
                    }
                    override fun next(): String? {
                        trace.add("$role:next")
                        if (((mode == "rhs-throws" && role == "rhs") || (mode == "lhs-throws" && role == "lhs")) && count++ == 1) {
                            error("$role:failed")
                        }
                        return cursor.next()
                    }
                }
            }
        }
        val left = observed("lhs", leftValues)
        val right: Iterable<String?> = if (mode.startsWith("custom")) {
            object : Collection<String?> by rightValues {
                var calls = 0
                override val size: Int get() = error("unexpected size")
                override fun isEmpty(): Boolean {
                    trace.add("isEmpty")
                    if (mode == "custom-empty-throws") error("isEmpty failed")
                    return mode == "custom-empty"
                }
                override fun iterator(): Iterator<String?> = error("unexpected rhs iterator")
                override fun contains(element: String?): Boolean {
                    trace.add("contains:$element")
                    calls++
                    if (mode == "custom-contains-throws" && calls == 2) error("contains failed")
                    return mode != "custom-false" && calls % 2 == 1
                }
            }
        } else observed("rhs", rightValues)
        try {
            val result = left.minus(elements = right)
            println(result)
            if (result.isEmpty()) println(result === emptyList<String?>())
            if (result.size == 1) {
                try {
                    (result as MutableList<String?>).removeAt(0)
                    println("removed")
                } catch (_: UnsupportedOperationException) {
                    println("read-only")
                } catch (_: ClassCastException) {
                    println("not mutable")
                }
            }
        } catch (failure: IllegalStateException) {
            println(failure.message)
        }
        println(trace)
    }
}

private fun caseFixtureCollectionsListSubtract() {
    println(listOf(1, 2, 2, 3, 4).subtract(listOf(2, 4, 2)))
}

private fun caseIterableMinusElementVirtualSize() {
    for (collection in listOf(false, true)) {
        for (reported in listOf(-2, -1, 0, 1, 4)) {
            val trace = mutableListOf<String>()
            val backing = listOf<String?>(null, "a", null, "b")
            var used = false
            fun observedIterator(): Iterator<String?> {
                trace.add("iterator")
                if (used) error("second iterator")
                used = true
                val cursor = backing.iterator()
                return object : Iterator<String?> {
                    override fun hasNext(): Boolean {
                        trace.add("hasNext")
                        return cursor.hasNext()
                    }
                    override fun next(): String? {
                        trace.add("next")
                        return cursor.next()
                    }
                }
            }
            val source: Iterable<String?> = if (collection) {
                object : Collection<String?> by backing {
                    override val size: Int
                        get() {
                            trace.add("size")
                            if (reported == -2) error("size failed")
                            return reported
                        }
                    override fun iterator(): Iterator<String?> = observedIterator()
                }
            } else Iterable { observedIterator() }
            try {
                println(source.minus(element = null))
            } catch (_: IllegalArgumentException) {
                println("illegal capacity")
            } catch (failure: IllegalStateException) {
                println(failure.message)
            }
            println(trace)
        }
    }
}

private fun caseFixtureCollectionsListSum() {
    println(listOf(1, 2, 3, 4).sum())
    println(emptyList<Int>().sum())
}

private fun declaredCollectionSafeAverage(xs: MutableCollection<Long>?): Double? = xs?.average()
private fun caseDeclaredCollectionNumericAggregates() {
    val bytes = mutableListOf<Byte>()
    bytes.add(1)
    bytes.add(2)
    val byteView: Collection<Byte> = bytes
    println(byteView.sum())
    println(byteView.average())
    val shorts: MutableCollection<Short> = mutableListOf<Short>()
    shorts.add(1)
    shorts.add(2)
    println(shorts.sum())
    println(shorts.average())
    val ints = mutableListOf<Int>()
    ints.add(1)
    ints.add(2)
    val intView: Collection<Int> = ints
    println(intView.sum())
    println(intView.average())
    val longs: MutableCollection<Long> = mutableListOf<Long>()
    longs.add(4294967297L)
    longs.add(4294967299L)
    println(longs.sum())
    println(longs.average())
    val floats = mutableListOf<Float>()
    floats.add(1.0f)
    floats.add(2.5f)
    val floatView: Collection<Float> = floats
    println(floatView.sum())
    println(floatView.average())
    val doubles: MutableCollection<Double> = mutableListOf<Double>()
    doubles.add(1.0)
    doubles.add(2.5)
    println(doubles.sum())
    println(doubles.average())
    val uints = mutableListOf<UInt>()
    uints.add(4294967295u)
    uints.add(2u)
    val uintView: Collection<UInt> = uints
    println(uintView.sum().toString())
    val ulongs: MutableCollection<ULong> = mutableListOf<ULong>()
    ulongs.add(18446744073709551615uL)
    ulongs.add(2uL)
    println(ulongs.sum().toString())
    println(if (declaredCollectionSafeAverage(null) == null) "null" else "unexpected")
    println(declaredCollectionSafeAverage(longs)!!)
    val empty: Collection<Int> = mutableListOf<Int>()
    println(empty.average())
    println(empty.sum())
}

private fun caseFixtureCollectionsMapHof() {
    val m = mapOf(1 to "one", 2 to "two", 3 to "three")
    println(m.map { it.value.uppercase() })
    println(m.filter { it.key > 1 })
    println(m.filterKeys { it > 1 })
    println(m.filterValues { it.startsWith("t") })
    println(m.any { it.key == 2 })
    println(m.all { it.key > 0 })
    println(m.none { it.key == 5 })
    println(m.count { it.key > 1 })
    m.forEach { println(it.key) }
    println(m + (4 to "four"))
    println(m - 2)
    println(m.mapValues { it.value + "!" })
    println(m.mapKeys { it.key * 10 })
    println(m.flatMap { listOf(it.key, it.value.length) })
    println(m.maxByOrNull { it.value.length })
    println(m.minByOrNull { it.key })
    println(m.mapNotNull { if (it.key > 1) it.value else null })
}

private fun caseIterableSetAlgebraMembershipOrder() {
    for (intersection in listOf(false, true)) {
        for (mode in listOf("one-shot", "empty-left", "rhs-throws", "lhs-throws", "custom-false", "custom-alternating", "custom-throws")) {
            val trace = mutableListOf<String>()
            val values = if (mode == "empty-left") emptyList<String?>() else listOf("b", null, "a", "b")
            val rightValues = listOf<String?>(null, "b", "b")
            fun observed(role: String, data: List<String?>): Iterable<String?> {
                var used = false
                return Iterable {
                    trace.add("$role:iterator")
                    if (used) error("$role:second")
                    used = true
                    val cursor = data.iterator()
                    object : Iterator<String?> {
                        var count = 0
                        override fun hasNext(): Boolean {
                            trace.add("$role:hasNext")
                            return cursor.hasNext()
                        }
                        override fun next(): String? {
                            trace.add("$role:next")
                            if (((mode == "rhs-throws" && role == "rhs") || (mode == "lhs-throws" && role == "lhs")) && count++ == 1) {
                                error("$role:failed")
                            }
                            return cursor.next()
                        }
                    }
                }
            }
            val left = observed("lhs", values)
            val right: Iterable<String?> = if (mode.startsWith("custom")) {
                object : Collection<String?> by rightValues {
                    var calls = 0
                    override val size: Int get() = error("unexpected size")
                    override fun iterator(): Iterator<String?> = error("unexpected rhs iterator")
                    override fun contains(element: String?): Boolean {
                        trace.add("contains:$element")
                        calls++
                        if (mode == "custom-throws" && calls == 2) error("contains failed")
                        return mode != "custom-false" && calls % 2 == 1
                    }
                }
            } else observed("rhs", rightValues)
            try {
                println(if (intersection) left.intersect(right) else left.subtract(right))
            } catch (failure: IllegalStateException) {
                println(failure.message)
            }
            println(trace)
        }
    }
}

private fun declaredSetSafeAverage(xs: MutableSet<Long>?): Double? = xs?.average()
private fun caseDeclaredSetNumericAggregates() {
    val bytes: Set<Byte> = mutableSetOf<Byte>(1, 2)
    println(bytes.sum())
    println(bytes.average())
    val shorts: MutableSet<Short> = mutableSetOf<Short>(1, 2)
    println(shorts.sum())
    println(shorts.average())
    val ints: Set<Int> = mutableSetOf(1, 2)
    println(ints.sum())
    println(ints.average())
    val longs: MutableSet<Long> = mutableSetOf(4294967297L, 4294967299L)
    println(longs.sum())
    println(longs.average())
    val floats: Set<Float> = mutableSetOf(1.0f, 2.5f)
    println(floats.sum())
    println(floats.average())
    val doubles: MutableSet<Double> = mutableSetOf(1.0, 2.5)
    println(doubles.sum())
    println(doubles.average())
    val uints: Set<UInt> = mutableSetOf(4294967295u, 2u)
    println(uints.sum().toString())
    val ulongs: MutableSet<ULong> = mutableSetOf(18446744073709551615uL, 2uL)
    println(ulongs.sum().toString())
    println(if (declaredSetSafeAverage(null) == null) "null" else "unexpected")
    println(declaredSetSafeAverage(longs)!!)
    val empty: Set<Int> = mutableSetOf<Int>()
    println(empty.average())
    println(empty.sum())
}

private fun caseFixtureCollectionsSetHof() {
    val ints = setOf(3, 1, 4, 1, 5)
    val other = setOf(4, 5, 6)
    println(ints.map { it * 2 })
    println(ints.filter { it > 2 })
    println(ints.filterNot { it > 2 })
    println(ints.mapNotNull { if (it > 2) it else null })
    println(ints.flatMap { listOf(it, it * 10) })
    var first = true
    ints.forEach { if (!first) print(" "); first = false; print(it) }
    println()
    println(ints.count { it > 2 })
    println("${ints.any { it > 4 }} ${ints.all { it > 0 }} ${ints.none { it > 9 }}")
    println("${ints.first()} ${ints.firstOrNull()} ${ints.last()} ${ints.lastOrNull()}")
    println("${ints.singleOrNull()} ${setOf(9).singleOrNull()}")
    println("${ints.containsAll(listOf(1, 3))} ${ints.containsAll(listOf(1, 9))} ${ints.isEmpty()}")
    println(ints.intersect(other))
    println(ints.union(other))
    println(ints.subtract(other))
    println(ints.sorted())
    println(ints.sortedDescending())
    println("${ints.maxOrNull()} ${ints.minOrNull()}")
    println(ints.toList())
    println(ints.toMutableList())
    println(ints.toSet())
    println(ints.toMutableSet())

    val words = setOf("beta", "alpha", "beta", "gamma")
    println(words.intersect(setOf("gamma", "beta")))
    println(words.union(listOf("delta", "alpha")))
    println(words.subtract(listOf("beta")))
    println(words.sorted())
    println(words.sortedDescending())
    println("${words.maxOrNull()} ${words.minOrNull()}")
    println("${words.size} ${words.contains("alpha")} $words")
}

private fun caseFixtureStdlibKsp781Lazy() {
    val initialized = lazyOf(42)
    println(initialized.isInitialized())
    println(initialized.value)

    val deferred = lazy { 7 }
    println(deferred.isInitialized())
    println(deferred.value)
    println(deferred.value)
    println(deferred.isInitialized())

    val locked = lazy(null) { "locked" }
    println(locked.value)

    val mode = lazy(LazyThreadSafetyMode.NONE) { "none" }
    println(mode.value)
}

private class ObservedSizeMap(private val content: Map<String, Int>, private val fail: Boolean) : Map<String, Int> {
    override val size: Int
        get() {
            if (fail) throw IllegalStateException("size")
            return 7
        }
    override val entries: Set<Map.Entry<String, Int>> get() = content.entries
    override val keys: Set<String> get() = content.keys
    override val values: Collection<Int> get() = content.values
    override fun isEmpty(): Boolean = content.isEmpty()
    override fun containsKey(key: String): Boolean = content.containsKey(key)
    override fun containsValue(value: Int): Boolean = content.containsValue(value)
    override fun get(key: String): Int? = content[key]
}
private fun readExplicit(map: Map<String, Int>): Int = map.size
private fun readSafe(map: Map<String, Int>?): Int? = map?.size
private fun Map<String, Int>.readImplicit(): Int = size
private fun readBound(map: Map<String, Int>): Int {
    val getter: () -> Int = map::size
    return getter()
}
private class OrdinarySize(val size: Int)

private fun caseDeclaredMapSizeGetter() {
    val builtIn: Map<String, Int> = mapOf("a" to 1, "b" to 2)
    val custom: Map<String, Int> = ObservedSizeMap(builtIn, false)
    println(readExplicit(builtIn))
    println(readSafe(builtIn))
    println(builtIn.readImplicit())
    println(readBound(builtIn))
    println(readSafe(null))
    println(readExplicit(custom))
    println(readSafe(custom))
    println(custom.readImplicit())
    println(readBound(custom))
    println(OrdinarySize(12).size)
    val throwing: Map<String, Int> = ObservedSizeMap(builtIn, true)
    try { readExplicit(throwing); println("unexpected") } catch (e: IllegalStateException) { println("explicit:${e.message}") }
    try { readSafe(throwing); println("unexpected") } catch (e: IllegalStateException) { println("safe:${e.message}") }
    try { throwing.readImplicit(); println("unexpected") } catch (e: IllegalStateException) { println("implicit:${e.message}") }
    try { readBound(throwing); println("unexpected") } catch (e: IllegalStateException) { println("bound:${e.message}") }
}

private fun caseDeclaredMapTransformDestinations() {
    val source: Map<out Number, Int> = linkedMapOf(2 to 3, 7 to 11)
    val keys = linkedMapOf<Any, Number>("old" to 0)
    val values = linkedMapOf<Number, Any>(0 to "old")
    val names = source.mapKeysTo(transform = { "key:${it.key}" }, destination = keys)
    val mapped = source.mapValuesTo(transform = { it.value.toString() }, destination = values)
    println(names === keys)
    println(mapped === values)
    println(names)
    println(mapped)

    val nullable: Map<Int, String?> = linkedMapOf(2 to "ok", 7 to null)
    println(nullable.mapKeysTo(transform = { "key:${it.key}" }, destination = mutableMapOf()))
    println(nullable.mapValuesTo(mutableMapOf()) { it.value?.length })
}

private class ObservedEntriesMap(
    private val content: Map<String, Int>,
    private val fail: Boolean,
    private val failKeys: Boolean = false,
    private val failValues: Throwable? = null
) : Map<String, Int> {
    override val size: Int get() = content.size
    override val keys: Set<String>
        get() {
            if (failKeys) throw IllegalStateException("keys")
            return content.keys
        }
    override val values: Collection<Int>
        get() {
            if (failValues != null) throw failValues
            return content.values
        }
    override fun isEmpty(): Boolean = content.isEmpty()
    override fun containsKey(key: String): Boolean = content.containsKey(key)
    override fun containsValue(value: Int): Boolean = content.containsValue(value)
    override fun get(key: String): Int? = content[key]
    override val entries: Set<Map.Entry<String, Int>>
        get() {
            if (fail) throw IllegalStateException("entries")
            return content.entries
        }
}

private class ObservedMutableEntriesMap(
    private val content: MutableMap<String, Int>,
    private val fail: Boolean,
    private val failKeys: Boolean = false,
    private val failValues: Throwable? = null
) : MutableMap<String, Int> {
    override val size: Int get() = content.size
    override val keys: MutableSet<String>
        get() {
            if (failKeys) throw IllegalStateException("mutable keys")
            return content.keys
        }
    override val values: MutableCollection<Int>
        get() {
            if (failValues != null) throw failValues
            return content.values
        }
    override fun isEmpty(): Boolean = content.isEmpty()
    override fun containsKey(key: String): Boolean = content.containsKey(key)
    override fun containsValue(value: Int): Boolean = content.containsValue(value)
    override fun get(key: String): Int? = content[key]
    override fun put(key: String, value: Int): Int? = content.put(key, value)
    override fun putAll(from: Map<out String, Int>) { content.putAll(from) }
    override fun remove(key: String): Int? = content.remove(key)
    override fun clear() { content.clear() }
    override val entries: MutableSet<MutableMap.MutableEntry<String, Int>>
        get() {
            if (fail) throw IllegalStateException("mutable entries")
            return content.entries
        }
}

private fun readEntries(map: Map<String, Int>): Int = map.entries.size
private fun readSafeEntries(map: Map<String, Int>?): Int? = map?.entries?.size
private fun Map<String, Int>.readImplicitEntries(): Int = entries.size
private fun readMutableEntries(map: MutableMap<String, Int>): Int = map.entries.size
private fun MutableMap<String, Int>.readImplicitMutableEntries(): Int = entries.size
private fun readBoundEntries(map: Map<String, Int>): Int {
    val getter: () -> Set<Map.Entry<String, Int>> = map::entries
    return getter().size
}

private fun caseDeclaredMapEntriesGetter() {
    val backing = mutableMapOf("a" to 1, "b" to 2)
    val custom: Map<String, Int> = ObservedEntriesMap(backing, false)
    val mutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, false)
    println(readEntries(backing))
    println(readEntries(custom))
    println(readSafeEntries(custom))
    println(readSafeEntries(null))
    println(custom.readImplicitEntries())
    println(readMutableEntries(mutable))
    println(mutable.readImplicitMutableEntries())
    println(readBoundEntries(custom))
    val entry = mutable.entries.first { it.key == "a" }
    entry.setValue(5)
    println(backing["a"])
    println(entry.value)
    val throwing: Map<String, Int> = ObservedEntriesMap(backing, true)
    val throwingMutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, true)
    try { readEntries(throwing); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { readSafeEntries(throwing); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { throwing.readImplicitEntries(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { readBoundEntries(throwing); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { readMutableEntries(throwingMutable); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { throwingMutable.readImplicitMutableEntries(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
}


private fun readKeys(map: Map<String, Int>): Set<String> = map.keys
private fun readSafeKeys(map: Map<String, Int>?): Set<String>? = map?.keys
private fun Map<String, Int>.readImplicitKeys(): Set<String> = keys
private fun readMutableKeys(map: MutableMap<String, Int>): MutableSet<String> = map.keys
private fun MutableMap<String, Int>.readImplicitMutableKeys(): MutableSet<String> = keys
private fun readBoundKeys(map: Map<String, Int>): Set<String> {
    val getter: () -> Set<String> = map::keys
    return getter()
}

private fun caseDeclaredMapKeysGetter() {
    val backing = linkedMapOf("a" to 1, "b" to 2)
    val custom: Map<String, Int> = ObservedEntriesMap(backing, false)
    val mutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, false)
    println(readKeys(backing).size)
    println(readKeys(custom).contains("a"))
    println(readSafeKeys(custom)?.size)
    println(readSafeKeys(null))
    println(custom.readImplicitKeys().size)
    println(readBoundKeys(custom).contains("b"))
    val keys = readMutableKeys(mutable)
    println(keys.remove("a"))
    println(backing.containsKey("a"))
    backing["c"] = 3
    println(keys.contains("c"))
    println(mutable.readImplicitMutableKeys().size)
    val throwing: Map<String, Int> = ObservedEntriesMap(backing, false, true)
    val throwingMutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, false, true)
    try { readKeys(throwing); println("unexpected") } catch (e: IllegalStateException) { println("explicit:${e.message}") }
    try { readSafeKeys(throwing); println("unexpected") } catch (e: IllegalStateException) { println("safe:${e.message}") }
    try { throwing.readImplicitKeys(); println("unexpected") } catch (e: IllegalStateException) { println("implicit:${e.message}") }
    try { readBoundKeys(throwing); println("unexpected") } catch (e: IllegalStateException) { println("bound:${e.message}") }
    try { readMutableKeys(throwingMutable); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
    try { throwingMutable.readImplicitMutableKeys(); println("unexpected") } catch (e: IllegalStateException) { println(e.message) }
}

private fun readValues(map: Map<String, Int>): Collection<Int> = map.values
private fun readSafeValues(map: Map<String, Int>?): Collection<Int>? = map?.values
private fun Map<String, Int>.readImplicitValues(): Collection<Int> = values
private fun readMutableValues(map: MutableMap<String, Int>): MutableCollection<Int> = map.values
private fun MutableMap<String, Int>.readImplicitMutableValues(): MutableCollection<Int> = values
private fun readBoundValues(map: Map<String, Int>): Collection<Int> {
    val getter: () -> Collection<Int> = map::values
    return getter()
}

private fun caseDeclaredMapValuesGetter() {
    val backing = linkedMapOf("a" to 10, "b" to 10)
    val custom: Map<String, Int> = ObservedEntriesMap(backing, false)
    val mutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, false)
    println(readValues(custom).toList())
    println(readSafeValues(null))
    println(custom.readImplicitValues().toList())
    println(readBoundValues(custom).toList())
    val values = readMutableValues(mutable)
    backing["c"] = 30
    println(values.toList())
    println(values.remove(10))
    println(backing.keys.toList())
    println(mutable.readImplicitMutableValues().toList())

    val failure = IllegalStateException("values")
    val throwing: Map<String, Int> = ObservedEntriesMap(backing, false, failValues = failure)
    val throwingMutable: MutableMap<String, Int> = ObservedMutableEntriesMap(backing, false, failValues = failure)
    try { readValues(throwing); println(false) } catch (e: Throwable) { println(e === failure) }
    try { readSafeValues(throwing); println(false) } catch (e: Throwable) { println(e === failure) }
    try { throwing.readImplicitValues(); println(false) } catch (e: Throwable) { println(e === failure) }
    try { readBoundValues(throwing); println(false) } catch (e: Throwable) { println(e === failure) }
    try { readMutableValues(throwingMutable); println(false) } catch (e: Throwable) { println(e === failure) }
    try { throwingMutable.readImplicitMutableValues(); println(false) } catch (e: Throwable) { println(e === failure) }
}

private fun caseLLVMArrayListMemberThrowing() {
    val list = ArrayList<Int>()
    list.add(1)
    println(list)
    println(list.toString())
    println(list.isEmpty())

    try {
        list.clear()
        println(list.isEmpty())
        println(list.toString())
    } catch (e: Exception) {
        println("unexpected exception")
    }

    try {
        println(list[0])
        println("missing exception")
    } catch (e: IndexOutOfBoundsException) {
        println("out of bounds")
    }

    list.add(2)
    println(list[0])
    println(list)
    list.clear()
    println(list.isEmpty())
}






private fun caseLLVMFirstNotNullControlFlow() {
    val values: Iterable<Int> = listOf(1, 2, 3)

    println(values.firstNotNullOf { value ->
        if (value == 2) "two" else null
    })
    try {
        println(values.firstNotNullOf { value ->
            if (value == 9) "nine" else null
        })
    } catch (e: NoSuchElementException) {
        println("missing")
    }
}

private fun caseLLVMCharSequenceAssociateAddress() {
    val associated = ("abca" as CharSequence).associate { ch -> ch to 1 }
    println(associated.size)
    println("[declared_map_flat_map]")
    caseDeclaredMapFlatMap()
}
