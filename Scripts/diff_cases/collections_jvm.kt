// DIFF_JVM
// DIFF_SKIP_NATIVE: This regression exercises JVM interface dispatch.

import kotlin.collections.lastIndex
import kotlin.collections.lastIndex as declaredLastIndex

private fun mapFilterDestinationNonLocal(source: Map<Int, String?>, destination: MutableMap<Any?, Any?>): String {
    source.filterTo(destination) { entry ->
        if (entry.key == 2) return "stop"
        true
    }
    return "finished"
}

private fun mapFilterNotDestinationNonLocal(source: Map<Int, String?>, destination: MutableMap<Any?, Any?>): String {
    source.filterNotTo(destination) { entry ->
        if (entry.key == 2) return "stop"
        false
    }
    return "finished"
}

private fun caseMapFilterDestinations() {
    val source: Map<out Int, String?> = linkedMapOf(1 to "one", 2 to null, 3 to "three")
    val destination = linkedMapOf<Any?, Any?>("existing" to 9, 3 to "old")
    val visited = mutableListOf<Int>()
    val selected: MutableMap<Any?, Any?> = source.filterTo(destination) { entry ->
        visited.add(entry.key)
        entry.value != null
    }
    println("${selected === destination}:$destination:$visited")
    val rejected = linkedMapOf<Any?, Any?>("existing" to 9)
    println("${source.filterNotTo(rejected) { it.value != null } === rejected}:$rejected")
    val exact = linkedMapOf<Any?, Any?>()
    println("${emptyMap<Int, String>().filterTo(exact) { error("unexpected") } === exact}:$exact")
    val partial = linkedMapOf<Any?, Any?>()
    try {
        source.filterNotTo(partial) { if (it.key == 2) error("failure") else false }
    } catch (e: IllegalStateException) {
        println("${e.message}:$partial")
    }
    val nonLocal = linkedMapOf<Any?, Any?>()
    println("${mapFilterDestinationNonLocal(linkedMapOf(1 to "one", 2 to null, 3 to "three"), nonLocal)}:$nonLocal")
    nonLocal.clear()
    println("${mapFilterNotDestinationNonLocal(linkedMapOf(1 to "one", 2 to null, 3 to "three"), nonLocal)}:$nonLocal")
    for (fail in listOf(false, true)) {
        val events = mutableListOf<String>()
        val backing = linkedMapOf(1 to "one", 2 to null, 3 to "three")
        val input: Map<out Int, String?> = object : Map<Int, String?> by backing {
            override val entries: Set<Map.Entry<Int, String?>>
                get() { events.add("entries"); return backing.entries }
        }
        val stored = linkedMapOf<Any?, Any?>("seed" to 0)
        val output: MutableMap<Any?, Any?> = object : MutableMap<Any?, Any?> by stored {
            override fun put(key: Any?, value: Any?): Any? {
                events.add("put:$key:$value")
                if (fail && key == 3) error("put")
                return stored.put(key, value)
            }
        }
        try {
            val answer = input.filterNotTo<Int, String?, MutableMap<Any?, Any?>>(output) {
                events.add("predicate:${it.key}")
                it.key == 2
            }
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("$stored:$events")
    }
}

private class MapTransformCapacityObserved(
    private val backing: Map<Int, String?>,
    private val reportedSize: Int,
    private val failSize: Boolean
) : Map<Int, String?> by backing {
    val trace = mutableListOf<String>()
    override val size: Int
        get() {
            trace.add("size")
            if (failSize) error("size failed")
            return reportedSize
        }
    override val entries: Set<Map.Entry<Int, String?>>
        get() {
            trace.add("entries")
            return backing.entries
        }
}

private fun caseDeclaredMapEntryMapOnJVM() {
    val values: Map<out Int, String?> = mapOf(1 to "one", -2 to null, 11 to "eleven")
    var calls = 0
    println(values.map(transform = { (key, value) ->
        calls++
        if (key > 0) value?.length else null
    }))
    println(calls)
    for (reportedSize in listOf(0, 1, 3, -1)) {
        val observed = MapTransformCapacityObserved(linkedMapOf(1 to "one", 2 to null), reportedSize, false)
        try {
            println(observed.map { entry ->
                observed.trace.add("callback:${entry.key}")
                entry.value?.length
            })
        } catch (e: IllegalArgumentException) {
            println(e.message)
        }
        println(observed.trace)
    }
    val throwing = MapTransformCapacityObserved(emptyMap(), 0, true)
    try {
        throwing.map { error("unexpected callback") }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(throwing.trace)
}

private fun firstNegativeMapKeyFromInlineMap(): Int {
    val values = linkedMapOf(2 to "two", -3 to "minus three", 4 to "four")
    values.map(transform = { entry -> if (entry.key < 0) return entry.key else entry.value })
    return 0
}

private fun case_map_sequence_view() {
    val source = linkedMapOf<Int, String?>(7 to null)
    val view = source.asSequence()
    source[8] = "eight"
    val first = view.iterator()
    val second = view.iterator()
    println("${first.next().key}:${first.next().value}")
    println(second.next().key)
}

private fun firstPositiveArrayIndexed(values: Array<Int>): Int {
    values.forEachIndexed { index, value -> if (value > 0) return index }
    return -1
}

private fun <T> arrayEmptyQuantifiers(values: Array<out T>): String =
    "${values.any()}:${values.none()}"

private fun caseArrayEmptyQuantifiers() {
    println(arrayEmptyQuantifiers(emptyArray<String>()))
    println(arrayEmptyQuantifiers(arrayOf<String?>(null)))
    println(arrayEmptyQuantifiers(arrayOf("a", "b", "a")))
    val values = arrayOf<Any?>(null, 1)
    println(arrayEmptyQuantifiers(values))
    values[0] = "x"
    println(arrayEmptyQuantifiers(values))
}

private fun caseSequenceWithIndexLazy() {
    val trace = mutableListOf<String>()
    val values = arrayOf<String?>("a", null, "b")
    val indexed = Sequence {
        trace.add("iterator")
        object : Iterator<String?> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("has:$index")
                return index < values.size
            }
            override fun next(): String? {
                trace.add("pull:$index")
                if (index >= values.size) throw NoSuchElementException("source:end")
                return values[index++]
            }
        }
    }.withIndex()
    println("lazy:$trace")
    val iterator = indexed.iterator()
    println("${iterator.hasNext()}:${iterator.hasNext()}:${iterator.next()}:$trace")
    values[1] = "changed"
    println("${iterator.next()}:$trace")
    val independent = indexed.iterator()
    println("${independent.next()}:${iterator.next()}:$trace")
    try {
        iterator.next()
    } catch (e: NoSuchElementException) {
        println("${e.message}:$trace")
    }
}

private fun caseArrayIndexedObservation() {
    val trace = mutableListOf<String>()
    val values: Array<out String?> = arrayOf("a", null, "a")
    values.forEachIndexed(action = { index, value -> trace.add("$index:$value") })
    println(trace)
    emptyArray<String>().forEachIndexed { _, _ -> error("unexpected") }
    println("empty")
    val mutable = arrayOf(1, 2, 3)
    val seen = mutableListOf<Int>()
    mutable.forEachIndexed { index, value -> if (index == 0) mutable[1] = 9; seen.add(value) }
    println(seen)
    val indexes = mutableListOf<Int>()
    try {
        mutable.forEachIndexed { index, _ -> indexes.add(index); if (index == 1) error("stop") }
    } catch (e: IllegalStateException) { println("$indexes:${e.message}") }
    println(firstPositiveArrayIndexed(arrayOf(-1, 0, 4, 8)))
}

private class RequireNoNullsTraceIterable(private val fail: Boolean) : Iterable<String?> {
    var steps = 0
    override fun iterator(): Iterator<String?> = object : Iterator<String?> {
        private var index = 0
        override fun hasNext(): Boolean = index < 3
        override fun next(): String? {
            index++
            steps++
            return if (fail && index == 2) null else "v" + index
        }
    }
    override fun toString(): String = "trace"
}

private fun case_iterable_require_no_nulls() {
    val list = java.util.ArrayList<String?>()
    list.add("a")
    list.add("b")
    val checkedList: List<String> = list.requireNoNulls()
    val iterable: Iterable<String?> = list
    val checkedIterable: Iterable<String> = iterable.requireNoNulls()
    println("listIdentity=" + ((checkedList as Any) === list) + ":" + ((checkedIterable as Any) === list))
    println("selected=" + checkedList[0] + ":" + checkedList[1])
    list.add("c")
    println("visibleMutation=" + checkedList.size)
    val trace = RequireNoNullsTraceIterable(false)
    val checkedTrace: Iterable<String> = trace.requireNoNulls()
    println("traceIdentity=" + ((checkedTrace as Any) === trace) + ":" + trace.steps)
    val failure = RequireNoNullsTraceIterable(true)
    try {
        failure.requireNoNulls()
    } catch (e: IllegalArgumentException) {
        println("failure=" + e.message + ":" + failure.steps)
    }
    val nullList = java.util.ArrayList<String?>()
    nullList.add("a")
    nullList.add(null)
    try {
        nullList.requireNoNulls()
    } catch (e: IllegalArgumentException) {
        println("listFailure=" + e.message)
    }
    val empty = java.util.ArrayList<String?>()
    println("emptyIdentity=" + ((empty.requireNoNulls() as Any) === empty))
}

private fun caseDeclaredMapIteratorJvm() {
    val input = linkedMapOf<Int, String?>(7 to "seven", 2 to null)
    val readOnly: Map<out Number, String?> = input
    val iterator: Iterator<Map.Entry<Number, String?>> = readOnly.iterator()
    println(iterator.next().key)
    val mutable: MutableIterator<MutableMap.MutableEntry<Int, String?>> = input.iterator()
    println(mutable.next().setValue("updated"))
    println(readOnly.values.toList())
    val optional: Map<out Number, String?>? = null
    println(optional?.iterator())
}

private fun caseSetBackedInterfaceDispatch(): String {
    val collection: Collection<Int> = setOf(1, 2, 3)
    var sum = 0
    for (value in collection) sum += value

    val empty: Collection<Int> = emptySet()
    val mutable: MutableCollection<Int> = mutableSetOf(1, 2, 3)
    val add = mutable.add(4)
    val remove = mutable.remove(2)
    val retained = mutable.retainAll(listOf(1, 3, 4))
    val size = mutable.size
    mutable.clear()

    val iterable: Iterable<Int> = setOf(10, 20, 30)
    val iteratorHasNext = iterable.iterator().hasNext()
    return listOf(
        collection.isEmpty(), collection.contains(2), collection.contains(99),
        collection.containsAll(listOf(1, 3)), sum, empty.isEmpty(), add, remove,
        retained, size, mutable.isEmpty(), iterable.sum(), iteratorHasNext,
    ).joinToString("|")
}

private fun primitiveArrayFindFirstExit(values: IntArray): String {
    values.find { if (it == 2) return "first:$it"; false }
    return "no match"
}

private fun primitiveArrayFindLastExit(values: IntArray): String {
    values.findLast { if (it == 2) return "last:$it"; false }
    return "no match"
}

private fun caseObjectArrayRangeSnapshots() {
    for (range in listOf(0..2, 1..1, 2..1, -1..1, 1..4)) {
        val source = arrayOf("a", null, "b")
        try {
            val snapshot = source.slice(indices = range)
            source[0] = "changed"
            println("list=$snapshot")
        } catch (e: ArrayIndexOutOfBoundsException) {
            println("list=bad-start:${e.message}")
        } catch (e: IndexOutOfBoundsException) {
            println("list=bad-end:${e.message}")
        }
        val other = arrayOf("a", null, "b")
        try {
            val snapshot: Array<String?> = other.sliceArray(indices = range)
            other[0] = "changed"
            println("array=" + snapshot.joinToString(","))
        } catch (e: ArrayIndexOutOfBoundsException) {
            println("array=bad-start:${e.message}")
        } catch (e: IndexOutOfBoundsException) {
            println("array=bad-end:${e.message}")
        }
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayFindEnds() {
    val bytes = byteArrayOf(-128, 1, 127)
    val shorts = shortArrayOf(-32768, 1, 32767)
    val ints = intArrayOf(Int.MIN_VALUE, 2, Int.MAX_VALUE)
    val longs = longArrayOf(Long.MIN_VALUE, 2L, Long.MAX_VALUE)
    val floats = floatArrayOf(-0.0f, 2.0f, 0.0f)
    val doubles = doubleArrayOf(-0.0, 2.0, 0.0)
    val flags = booleanArrayOf(true, false, true)
    val chars = charArrayOf('a', 'm', 'z')
    println("${bytes.find { it != 1.toByte() }}:${bytes.findLast { it != 1.toByte() }}")
    println("${shorts.find { it != 1.toShort() }}:${shorts.findLast { it != 1.toShort() }}")
    println("${ints.find(predicate = { it != 2 })}:${ints.findLast { it != 2 }}")
    println("${longs.find { it != 2L }}:${longs.findLast { it != 2L }}")
    println("${floats.find { it == 0.0f }}:${floats.findLast { it == 0.0f }}")
    println("${doubles.find { it == 0.0 }}:${doubles.findLast { it == 0.0 }}")
    println("${flags.find { !it }}:${flags.findLast { !it }}")
    println("${chars.find { it != 'm' }}:${chars.findLast { it != 'm' }}")
    println(primitiveArrayFindFirstExit(ints))
    println(primitiveArrayFindLastExit(ints))
    val none: IntArray? = null
    println(none?.find { true })
    println(intArrayOf().findLast { error("unexpected callback") })
    val front = mutableListOf<Int>()
    val back = mutableListOf<Int>()
    println(intArrayOf(1, 2, 3, 4).find { front.add(it); it == 2 })
    println(intArrayOf(1, 2, 3, 4).findLast { back.add(it); it == 2 })
    println(front)
    println(back)
    val ubytes = ubyteArrayOf(0u, 1u, UByte.MAX_VALUE)
    val ushorts = ushortArrayOf(0u, 1u, UShort.MAX_VALUE)
    val uints = uintArrayOf(0u, 1u, UInt.MAX_VALUE)
    val ulongs = ulongArrayOf(0uL, 1uL, ULong.MAX_VALUE)
    println("${ubytes.find { it != 1u.toUByte() }}:${ubytes.findLast { it != 1u.toUByte() }}")
    println("${ushorts.find { it != 1u.toUShort() }}:${ushorts.findLast { it != 1u.toUShort() }}")
    println("${uints.find { it != 1u }}:${uints.findLast { it != 1u }}")
    println("${ulongs.find { it != 1uL }}:${ulongs.findLast { it != 1uL }}")

    val first: IntArray.((Int) -> Boolean) -> Int? = IntArray::find
    val last: IntArray.((Int) -> Boolean) -> Int? = IntArray::findLast
    val lastWide: ULongArray.((ULong) -> Boolean) -> ULong? = ULongArray::findLast
    println(first(intArrayOf(3, 4, 5)) { it % 2 != 0 })
    println(last(intArrayOf(3, 4, 5)) { it % 2 != 0 })
    println(lastWide(ulongArrayOf(1uL, ULong.MAX_VALUE)) { it > 0uL })
}

private fun caseDeclaredMutableMapPutAllMember(): String {
    val input = linkedMapOf<Number, Any?>(7 to "seven", 2 to null)
    val projected: MutableMap<in Int, in String?> = input
    projected.putAll(from = mapOf(2 to "updated", 9 to "nine"))
    projected.putAll(pairs = listOf(5 to "five", 7 to "changed"))
    projected.putAll(pairs = sequenceOf(8 to null))
    projected.putAll(pairs = arrayOf(3 to "three"))
    return input.entries.joinToString(",") { "${it.key}:${it.value}" }
}

private fun casePrimitiveMapBoxing(): String {
    val doubles: MutableMap<String, Double> = mutableMapOf()
    doubles["d"] = 1.5
    val chars: MutableMap<String, Char> = mutableMapOf()
    chars["c"] = 'x'
    val booleans: MutableMap<String, Boolean> = mutableMapOf()
    booleans["t"] = true
    return "${doubles["d"]}|${chars["c"]}|${booleans["t"]}"
}

private fun case_list_associate() {
    val numbers = listOf(1, 2, 3, 4)
    println(numbers.associate { (it % 2) to (it * 10) })

    val words = listOf("apple", "banana", "cherry")
    println(words.associate { it.first() to it.length })

    val single = listOf(42)
    println(single.associate { (it - 40) to (it + 1) })

    val empty = emptyList<Int>()
    println(empty.associate { it to it })

    println(numbers.filter { it > 2 }.associate { it to (it * 3) })
}

private fun case_list_associate_by() {
    val words = listOf("apple", "banana", "cherry")
    println(words.associateBy { it.length })

    val numbers = listOf(1, 2, 3, 4)
    println(numbers.associateBy { it % 2 })
    println(numbers.associateBy({ it % 2 }, { it * 10 }))

    val single = listOf("hello")
    println(single.associateBy { it.length })

    val empty = emptyList<Int>()
    println(empty.associateBy { it })

    println(numbers.filter { it > 2 }.associateBy { it % 2 })
}

private fun <T> primitiveMutableCopyMatches(xs: MutableList<T>, expected: T, appended: T): Boolean {
    val ok = xs.size == 1 && xs[0] == expected
    xs.add(appended)
    return ok && xs.size == 2 && xs[1] == appended
}
private fun <T> Array<out T>.safeElement(index: Int): T? = elementAtOrNull(index)
private class ArrayChoiceTraceRandom(private val mutate: (() -> Unit)? = null) : kotlin.random.Random() {
    val bounds = mutableListOf<Int>()
    override fun nextBits(bitCount: Int): Int = error("unexpected bits")
    override fun nextInt(until: Int): Int {
        bounds.add(until)
        mutate?.invoke()
        return until / 2
    }
}

private fun caseArrayExplicitRandom() {
    val random = ArrayChoiceTraceRandom()
    println("${arrayOf("a", null, "b", "c").random(random = random)}:${random.bounds}")
    random.bounds.clear()
    println("${arrayOf("a", null, "c").randomOrNull(random)}:${random.bounds}")
    random.bounds.clear()
    println("${arrayOf("one").random(random)}:${random.bounds}")
    random.bounds.clear()
    println("${emptyArray<String>().randomOrNull(random)}:${random.bounds}")
    try { emptyArray<String>().random(random) }
    catch (e: NoSuchElementException) { println("${e.message}:${random.bounds}") }
    val mutable = arrayOf("a", "b", "c")
    val mutation = ArrayChoiceTraceRandom { mutable[1] = "changed" }
    println("${mutable.random(mutation)}:${mutation.bounds}")
}

private fun caseArrayElementAtOrNullInline() {
    val values = arrayOf<String?>("a", null, "c")
    println(listOf(values.elementAtOrNull(index = -1), values.elementAtOrNull(index = 1), values.elementAtOrNull(index = 2), values.elementAtOrNull(index = 3)))
    println(listOf(byteArrayOf(3,4).elementAtOrNull(0), byteArrayOf(3,4).elementAtOrNull(2)))
    println(listOf(shortArrayOf(5,6).elementAtOrNull(1), shortArrayOf(5,6).elementAtOrNull(-1)))
    println(listOf(intArrayOf(7,8).elementAtOrNull(1), intArrayOf(7,8).elementAtOrNull(2)))
    println(listOf(longArrayOf(4294967296L).elementAtOrNull(0), longArrayOf(4294967296L).elementAtOrNull(-1)))
    println(listOf(floatArrayOf(1.5f).elementAtOrNull(0), floatArrayOf(1.5f).elementAtOrNull(1)))
    println(listOf(doubleArrayOf(2.25).elementAtOrNull(0), doubleArrayOf(2.25).elementAtOrNull(1)))
    println(listOf(booleanArrayOf(false,true).elementAtOrNull(1), booleanArrayOf(false,true).elementAtOrNull(2)))
    println(listOf(charArrayOf('a','b').elementAtOrNull(0), charArrayOf('a','b').elementAtOrNull(2)))
    println(emptyArray<String>().elementAtOrNull(0))
    println(listOf(values.safeElement(Int.MIN_VALUE), values.safeElement(Int.MAX_VALUE), values.safeElement(0)))
    var accesses = 0
    fun index(): Int { accesses++; return 1 }
    println(intArrayOf(10,20).elementAtOrNull(index()))
    println(accesses)
}

private fun casePrimitiveArrayToMutableList() {
    val int = intArrayOf(1)
    val result = int.toMutableList()
    int[0] = 10
    println(primitiveMutableCopyMatches(result, 1, 2))
    println(primitiveMutableCopyMatches(longArrayOf(3L).toMutableList(), 3L, 4L))
    println(primitiveMutableCopyMatches(floatArrayOf(5.25f).toMutableList(), 5.25f, 6.5f))
    println(primitiveMutableCopyMatches(doubleArrayOf(7.25).toMutableList(), 7.25, 8.5))
    println(primitiveMutableCopyMatches(booleanArrayOf(true).toMutableList(), true, false))
    println(primitiveMutableCopyMatches(charArrayOf('界').toMutableList(), '界', 'Z'))
    println(primitiveMutableCopyMatches(byteArrayOf(-9).toMutableList(), (-9).toByte(), 8.toByte()))
    println(primitiveMutableCopyMatches(shortArrayOf(1024).toMutableList(), 1024.toShort(), 2048.toShort()))
    val empty: IntArray? = IntArray(0)
    val optional = empty?.toMutableList()
    optional?.add(20)
    println(optional?.size == 1)
}

private fun escapeArrayAssociateWithDestination(values: Array<Int>, destination: MutableMap<Int, Int>): Int {
    values.associateWithTo(destination = destination) { if (it > 0) return it; it * 2 }
    return -1
}

private fun caseArrayAssociateWithDestination() {
    val values: Array<out String?> = arrayOf("a", null, "a", "long")
    val destination = linkedMapOf<Any?, Any?>("seed" to 99)
    val trace = mutableListOf<String?>()
    val result = values.associateWithTo(destination = destination, valueSelector = {
        trace.add(it)
        if (it == null) null else trace.size
    })
    println("${result === destination}:$destination:$trace")
    println(emptyArray<String>().associateWithTo(destination) { error("unexpected") } === destination)
    val mutable = arrayOf(1, 2, 3)
    val target = linkedMapOf<Int, Int>()
    println(mutable.associateWithTo(target) { if (it == 1) mutable[1] = 9; it * 2 })
    val stop = linkedMapOf<String?, Int>()
    trace.clear()
    try {
        values.associateWithTo(stop) { trace.add(it); if (it == null) error("stop"); 1 }
    } catch (e: IllegalStateException) { println("$stop:$trace:${e.message}") }
    val escaped = linkedMapOf<Int, Int>()
    println(escapeArrayAssociateWithDestination(arrayOf(-1, 4, 8), escaped))
    println(escaped)
}

private fun case_list_associate_with() {
    // Basic associateWith on list of integers
    val numbers = listOf(1, 2, 3, 4, 5)
    println(numbers.associateWith { it * it })

    // associateWith on list of strings
    val words = listOf("hello", "world", "kotlin")
    println(words.associateWith { it.length })

    // associateWith returning string values
    val nums = listOf(1, 2, 3)
    println(nums.associateWith { "val_$it" })

    // associateWith on single element list
    val single = listOf(42)
    println(single.associateWith { it + 1 })

    // Chained: filter then associateWith
    println(numbers.filter { it > 2 }.associateWith { it * 3 })

    // Chained: map then associateWith
    println(numbers.map { it.toString() }.associateWith { it.length })
}

private fun primitiveIndexedFoldSignedReturn(values: IntArray): String {
    values.foldIndexed("") { index, acc, value ->
        if (value == 4) return "$index:$acc"
        "$acc$value"
    }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun primitiveIndexedFoldUnsignedReturn(values: ULongArray): String {
    values.foldIndexed("") { index, acc, value ->
        if (value == ULong.MAX_VALUE) return "$index:$acc"
        "$acc$value"
    }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun firstPositiveArrayReduction(values: Array<Int>): Int {
    values.reduce { acc, value -> if (value > 0) return value; acc }
    return -1
}

private fun escapeNullableArrayReduction(values: Array<Int?>): Int {
    values.reduceOrNull { acc, value -> if (value == 4) return 4; acc }
    return -1
}

private fun caseArrayForwardReductions() {
    val values: Array<out String?> = arrayOf("a", null, "c")
    val trace = mutableListOf<String?>()
    println(values.reduce(operation = { acc, value -> trace.add(value); "($acc:$value)" }))
    println(trace)
    val indexedTrace = mutableListOf<String>()
    println(values.reduceIndexed { index, acc, value -> indexedTrace.add("$index:$value"); "$acc:$index:$value" })
    println(indexedTrace)
    println(emptyArray<String>().reduceOrNull { _, _ -> error("unexpected") })
    println(emptyArray<String>().reduceIndexedOrNull { _, _, _ -> error("unexpected") })
    println(arrayOf<String?>(null).reduceOrNull { _, _ -> error("unexpected") })
    println(arrayOf("one").reduceIndexedOrNull { _, _, _ -> error("unexpected") })
    println(arrayOf("one").reduce { _, _ -> error("unexpected") })
    println(arrayOf("one").reduceIndexed { _, _, _ -> error("unexpected") })
    try { emptyArray<String>().reduce { acc, _ -> acc } }
    catch (e: UnsupportedOperationException) { println(e.message) }
    try { emptyArray<String>().reduceIndexed { _, acc, _ -> acc } }
    catch (e: UnsupportedOperationException) { println(e.message) }
    val mutable = arrayOf(1, 2, 3)
    println(mutable.reduceIndexedOrNull { index, acc, value -> if (index == 1) mutable[2] = 9; acc + value })
    println(mutable.toList())
    val broad: Any? = arrayOf(1, 2).reduceOrNull<Any, Int> { acc, value -> "$acc:$value" }
    println(broad)
    println(values.reduceIndexedOrNull { index, acc, _ -> if (index == 2) null else acc })
    println(firstPositiveArrayReduction(arrayOf(-1, 4, 8)))
    println(escapeNullableArrayReduction(arrayOf<Int?>(null, 4, 8)))
    for (nullable in listOf(false, true)) {
        val input = arrayOf<Long?>(Long.MIN_VALUE, null, 2L, 3L)
        val events = mutableListOf<String>()
        val operation: (Long?, Long?) -> Long? = { acc, item ->
            events.add("$acc:$item")
            if (item == null) input[2] = 9L
            if (item == 3L) error("stop")
            if (item == null) null else item
        }
        try {
            if (nullable) println(input.reduceOrNull(operation))
            else println(input.reduce(operation))
        } catch (e: IllegalStateException) { println(e.message) }
        println(events)
    }
    println(arrayOf<Long?>(1L, 2L).reduce { _, _ -> null })
    println(arrayOf<Long?>(1L, 2L).reduceOrNull { _, _ -> null })
}

private fun casePrimitiveArrayIndexedFold() {
    println(byteArrayOf(-128, 127).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(shortArrayOf(-32768, 32767).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(intArrayOf(-3, 4).foldIndexed(initial = "", operation = { i, acc, it -> "$acc/$i:$it" }))
    println(longArrayOf(1L, Long.MAX_VALUE).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(floatArrayOf(-0.0f, 0.0f).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(doubleArrayOf(-0.0, 0.0).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(booleanArrayOf(true, false).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(charArrayOf('a', 'z').foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(ubyteArrayOf(0u, 255u).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(ushortArrayOf(0u, 65535u).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(uintArrayOf(0u, UInt.MAX_VALUE).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(ulongArrayOf(0uL, ULong.MAX_VALUE).foldIndexed("") { i, acc, it -> "$acc/$i:$it" })
    println(primitiveIndexedFoldSignedReturn(intArrayOf(-3, 4, 5)))
    println(primitiveIndexedFoldUnsignedReturn(ulongArrayOf(1uL, ULong.MAX_VALUE)))
    println(byteArrayOf().foldIndexed("seed") { _, _, _ -> error("unexpected callback") })
    println(ulongArrayOf().foldIndexed<String?>(null) { _, _, _ -> error("unexpected callback") })
    println(intArrayOf(2, 3).foldIndexed<String?>(null) { index, acc, value -> if (index == 0) "$value" else "$acc:$value" })
    val receiver: ShortArray? = null
    println(receiver?.foldIndexed("") { _, _, _ -> error("unexpected callback") })
}

private fun case_list_average_overflow() {
    println(listOf(Int.MAX_VALUE, Int.MAX_VALUE).average())
    println(listOf(2_000_000_000, 2_000_000_000, 2_000_000_000).average())
    println(setOf(Int.MAX_VALUE, Int.MAX_VALUE - 1).average())
    println(listOf(Long.MAX_VALUE, Long.MAX_VALUE).average())
    println(listOf<Short>(Short.MAX_VALUE, Short.MAX_VALUE).average())
    println(listOf<Byte>(Byte.MAX_VALUE, Byte.MAX_VALUE).average())
}

private fun primitiveIndexedFilterSignedReturn(values: IntArray): String {
    values.filterIndexed { i, value -> if (value == 2) return "$i:$value"; false }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun primitiveIndexedFilterUnsignedReturn(values: ULongArray): String {
    values.filterNot { value -> if (value == ULong.MAX_VALUE) return "last:$value"; false }
    return "miss"
}

private fun firstPositiveArrayMappedIndex(values: Array<Int>): Int {
    values.mapIndexedNotNull<Int, Int> { index, value -> if (value > 0) return index; null }
    return -1
}

private fun caseArrayMapIndexedNotNull() {
    val values: Array<out String?> = arrayOf("ab", null, "c", "d")
    val trace = mutableListOf<String>()
    println(values.mapIndexedNotNull(transform = { index, value -> trace.add("$index:$value"); value?.length?.plus(index) }))
    println(trace)
    println(emptyArray<String>().mapIndexedNotNull<String, Int> { _, _ -> error("unexpected") })
    println(values.mapIndexedNotNull<String?, Int> { _, _ -> null })
    val mutable = arrayOf(1, 2, 3)
    println(mutable.mapIndexedNotNull { index, value -> if (index == 0) mutable[1] = 9; value })
    trace.clear()
    try {
        values.mapIndexedNotNull { index, value -> trace.add("$index:$value"); if (index == 1) error("stop"); value }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(firstPositiveArrayMappedIndex(arrayOf(-1, 4, 8)))
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayIndexedFilters() {
    val bytes = byteArrayOf(-128, 1, 127)
    val shorts = shortArrayOf(-32768, 1, 32767)
    val ints = intArrayOf(Int.MIN_VALUE, 2, Int.MAX_VALUE)
    val longs = longArrayOf(Long.MIN_VALUE, 2L, Long.MAX_VALUE)
    val floats = floatArrayOf(-0.0f, 2.0f, 0.0f)
    val doubles = doubleArrayOf(-0.0, 2.0, 0.0)
    val flags = booleanArrayOf(true, false, true)
    val chars = charArrayOf('a', 'm', 'z')
    val ubytes = ubyteArrayOf(0u, 1u, UByte.MAX_VALUE)
    val ushorts = ushortArrayOf(0u, 1u, UShort.MAX_VALUE)
    val uints = uintArrayOf(0u, 1u, UInt.MAX_VALUE)
    val ulongs = ulongArrayOf(0uL, 1uL, ULong.MAX_VALUE)
    println("${bytes.filterIndexed { i, _ -> i != 1 }}:${bytes.filterNot { it == 1.toByte() }}")
    println("${shorts.filterIndexed { i, _ -> i != 1 }}:${shorts.filterNot { it == 1.toShort() }}")
    println("${ints.filterIndexed(predicate = { i, _ -> i != 1 })}:${ints.filterNot(predicate = { it == 2 })}")
    println("${longs.filterIndexed { i, _ -> i != 1 }}:${longs.filterNot { it == 2L }}")
    println("${floats.filterIndexed { i, _ -> i != 1 }}:${floats.filterNot { it == 2.0f }}")
    println("${doubles.filterIndexed { i, _ -> i != 1 }}:${doubles.filterNot { it == 2.0 }}")
    println("${flags.filterIndexed { i, _ -> i != 1 }}:${flags.filterNot { !it }}")
    println("${chars.filterIndexed { i, _ -> i != 1 }}:${chars.filterNot { it == 'm' }}")
    println("${ubytes.filterIndexed { i, _ -> i != 1 }}:${ubytes.filterNot { it == 1u.toUByte() }}")
    println("${ushorts.filterIndexed { i, _ -> i != 1 }}:${ushorts.filterNot { it == 1u.toUShort() }}")
    println("${uints.filterIndexed { i, _ -> i != 1 }}:${uints.filterNot { it == 1u }}")
    println("${ulongs.filterIndexed { i, _ -> i != 1 }}:${ulongs.filterNot { it == 1uL }}")
    var order = ""
    println(ints.filterIndexed { index, value -> order += "$index=$value;"; index > 0 })
    println(order)
    println(primitiveIndexedFilterSignedReturn(ints))
    println(primitiveIndexedFilterUnsignedReturn(ulongs))
    println(byteArrayOf().filterNot { error("unexpected callback") })
    println(uintArrayOf().filterIndexed { _, _ -> error("unexpected callback") })
    val absent: ShortArray? = null
    println(absent?.filterIndexed { _, _ -> error("unexpected callback") })
}

private class SearchRank(val value: Int) : Comparable<SearchRank> {
    override fun compareTo(other: SearchRank): Int = value.compareTo(other.value)
}

private class SearchRow(val rank: SearchRank?)

private class BinarySearchSizeObserved(private val baseSize: Int, private val mode: Int): AbstractList<Int>() {
    var trace = ""
    private var reads = 0
    override val size: Int get() {
        trace += "size;"
        if (mode == 1) error("size")
        if (reads++ > 0 && mode == 2) return baseSize + 1
        return baseSize
    }
    override fun get(index: Int): Int {
        trace += "get$index;"
        return index
    }
}

private fun caseDeclaredListBinarySearchByJvm() {
    for (mode in 0..2) {
        val p: List<Int> = BinarySearchSizeObserved(3, mode)
        val observed = p as BinarySearchSizeObserved
        try { println(p.binarySearch(fromIndex = 4, toIndex = 2) { it.compareTo(1) }) }
        catch (e: Exception) { println(e.message) }
        println(observed.trace)
        val q: List<Int> = BinarySearchSizeObserved(3, mode)
        val observedBy = q as BinarySearchSizeObserved
        try { println(q.binarySearchBy(1, fromIndex = 0, toIndex = 7) { it }) }
        catch (e: Exception) { println(e.message) }
        println(observedBy.trace)
    }
    val virtual: List<Int> = BinarySearchSizeObserved(Int.MAX_VALUE, 0)
    println(virtual.binarySearch(fromIndex = Int.MAX_VALUE - 2, toIndex = Int.MAX_VALUE) { it.compareTo(Int.MAX_VALUE - 1) })
    println((virtual as BinarySearchSizeObserved).trace)
    val values = listOf(SearchRow(null), SearchRow(SearchRank(3)), SearchRow(SearchRank(7)))
    val select: (SearchRow) -> SearchRank? = { it.rank }
    println(values.binarySearchBy(selector = select, toIndex = 3, key = SearchRank(7), fromIndex = 1))
    println(values.binarySearchBy(key = null, selector = select))
    println(values.binarySearchBy(SearchRank(5)) { row -> return@binarySearchBy row.rank })
    val absent: List<SearchRow>? = null
    println(absent?.binarySearchBy(SearchRank(3), selector = select))
    try {
        values.binarySearchBy(SearchRank(3), fromIndex = 2, toIndex = 1, selector = select)
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun case_list_chunked_invalid_size() {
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

private fun case_list_chunked_windowed() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.chunked(2))
    println(list.chunked(3))
    println(list.chunked(1))
    println(list.chunked(6))

    println(list.windowed(3, 1))
    println(list.windowed(2, 2))
    println(list.windowed(3, 2))
}

private fun case_list_destructuring() {
    val (a, b, c) = listOf(1, 2, 3)
    println(a)
    println(b)
    println(c)

    val nullable = listOf("one", "two", "three", null, "five")
    val (_, _, _, fourth, fifth) = nullable
    println(fourth)
    println(fifth)
    println(nullable.component2())

    class Local {
        operator fun component1(): String = "custom"
    }
    val (custom) = Local()
    println(custom)

    try {
        val (_, missing) = listOf(1)
        println(missing)
    } catch (_: IndexOutOfBoundsException) {
        println("missing component")
    }
}

private fun case_list_drop_last_while() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.dropLastWhile { it > 3 })
    println(list.dropLastWhile { it < 10 })
    println(list.dropLastWhile { it == 0 })
    println(emptyList<Int>().dropLastWhile { it > 0 })
}

private fun predicateNonlocal(values: IntArray): String {
    values.first(predicate = { if (it == 1) return "nonlocal:$it"; false })
    return "miss"
}

private fun caseSignedArrayPredicateEndpoints() {
    val bytes = byteArrayOf(-128, 1, 127)
    println("${bytes.first { it > 0 }}:${bytes.last { it > 0 }}:${bytes.firstOrNull { false }}:${bytes.lastOrNull { false }}")
    val shorts = shortArrayOf(-32768, 1, 32767)
    println("${shorts.first { it > 0 }}:${shorts.last { it > 0 }}:${shorts.firstOrNull { false }}:${shorts.lastOrNull { false }}")
    val ints = intArrayOf(-2147483648, 1, 2147483647)
    println("${ints.first { it > 0 }}:${ints.last { it > 0 }}:${ints.firstOrNull { false }}:${ints.lastOrNull { false }}")
    val longs = longArrayOf(Long.MIN_VALUE, 1L, Long.MAX_VALUE)
    println("${longs.first { it > 0L }}:${longs.last { it > 0L }}:${longs.firstOrNull { false }}:${longs.lastOrNull { false }}")
    val floats = floatArrayOf(-0.0f, 1f, 2f)
    println("${floats.first { it >= 0f }}:${floats.last { it >= 0f }}:${floats.firstOrNull { false }}:${floats.lastOrNull { false }}")
    val doubles = doubleArrayOf(-0.0, 1.0, 2.0)
    println("${doubles.first { it >= 0.0 }}:${doubles.last { it >= 0.0 }}:${doubles.firstOrNull { false }}:${doubles.lastOrNull { false }}")
    val booleans = booleanArrayOf(true, false, true)
    println("${booleans.first { !it }}:${booleans.last { !it }}:${booleans.firstOrNull { false }}:${booleans.lastOrNull { false }}")
    val chars = charArrayOf('a', 'm', 'z')
    println("${chars.first { it > 'a' }}:${chars.last { it > 'a' }}:${chars.firstOrNull { false }}:${chars.lastOrNull { false }}")
    val front = mutableListOf<Int>()
    val back = mutableListOf<Int>()
    println(ints.firstOrNull(predicate = { front.add(it); it == 1 }))
    println(ints.lastOrNull { back.add(it); it == 1 })
    println(front)
    println(back)
    println(predicateNonlocal(ints))
    try { println(byteArrayOf().first { true }) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(longArrayOf(4L).last { false }) } catch (e: NoSuchElementException) { println(e.message) }
    val n: ShortArray? = null
    println(n?.lastOrNull { true })
}

private fun <T> List<T>.readFromReceiver(index: Int, fallback: T): T = getOrElse(index) { fallback }
private fun exitGet(values: List<Int>): Int {
    values.getOrElse(-1) { return 42 }
    return -1
}
private fun exitElement(values: List<Int>): Int {
    values.elementAtOrElse(99) { return 43 }
    return -1
}
private fun escapeObjectArrayFold(values: Array<Int>): Int {
    values.fold(0) { acc, x -> if (x > 0) return x; acc + x }
    return -1
}
private fun caseObjectArrayFold() {
    val trace = mutableListOf<String>()
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", null, "b", "a"))) {
        val projected: Array<out String?> = values
        trace.clear()
        println("${projected.fold(initial = "seed", operation = { acc, x -> trace.add("$acc:$x"); "$acc|$x" })}:$trace")
    }
    val a = arrayOf("a", "b", "c")
    trace.clear()
    println("${a.fold("") { acc, x -> trace.add(x); if (x == "a") a[1] = "changed"; acc + x }}:$trace:${a.toList()}")
    trace.clear()
    try { arrayOf("a", "b", "c").fold("") { acc, x -> trace.add(x); if (x == "b") throw IllegalStateException("stop"); acc + x } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(arrayOf(1, 2).fold<Int, String?>(null) { acc, x -> if (acc == null) "$x" else null })
    println(escapeObjectArrayFold(arrayOf(-1, 4, 8)))
}

private fun caseListInlineDefaultIndex() {
    val values = listOf<String?>("a", null, "c")
    var calls = 0
    println(values.getOrElse(index = 1, defaultValue = { calls++; "bad" }))
    println(values.elementAtOrElse(index = 0, defaultValue = { calls++; "bad" }))
    println(calls)
    println(values.getOrElse(-1) { calls++; "default $it" })
    println(values.elementAtOrElse(Int.MAX_VALUE) { calls++; "default $it" })
    println(calls)
    println(values.readFromReceiver(8, "fallback"))
    println(exitGet(listOf(1)))
    println(exitElement(listOf(1)))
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

private fun case_list_element_at() {
    val list = listOf(10, 20, 30, 40, 50)

    // elementAt — valid index
    println(list.elementAt(0))  // 10
    println(list.elementAt(2))  // 30
    println(list.elementAt(4))  // 50

    // elementAtOrNull — valid and out-of-bounds
    println(list.elementAtOrNull(1))   // 20
    println(list.elementAtOrNull(99))  // null

    // elementAtOrElse — valid and out-of-bounds
    println(list.elementAtOrElse(1) { it * 100 })   // 20
    println(list.elementAtOrElse(99) { it * 100 })  // 9900
}

private fun <T> genericArrayLastIndex(values: Array<out T>): Int = values.declaredLastIndex

private fun caseOrdinaryNestedArrayFlatten() {
    val first = arrayOf(1, 2)
    val second = arrayOf(3, 4)
    val values = arrayOf(first, emptyArray<Int>(), second)
    val flattened = values.flatten()
    println(flattened)
    first[0] = 9
    println(flattened)
    println(values.flatten())
    val strings: Array<out Array<out String?>> = arrayOf(arrayOf("a", null), emptyArray<String?>(), arrayOf("b"))
    println(strings.flatten())
    val missing: Array<Array<Int>>? = null
    val present: Array<Array<Int>>? = arrayOf(arrayOf(5))
    println(missing?.flatten())
    println(present?.flatten())
    println(ordinaryNestedArrayFlatten(values))
}
private fun <T> ordinaryNestedArrayFlatten(values: Array<out Array<out T>>): List<T> = values.flatten()

private fun case_primitive_array_last_index() {
    println(byteArrayOf(4).lastIndex)
    println(shortArrayOf(1, 2).lastIndex)
    println(longArrayOf(1, 2, 3).lastIndex)
    println(floatArrayOf(1f, 2f, 3f, 4f).lastIndex)
    println(doubleArrayOf(1.0, 2.0, 3.0, 4.0, 5.0).lastIndex)
    println(charArrayOf('a', 'b', 'c', 'd', 'e', 'f').lastIndex)
    println(booleanArrayOf().lastIndex)
    println(arrayOf("x").lastIndex)
    println(intArrayOf(1, 2).lastIndex)
    var reads = 0
    fun read(value: ByteArray?): ByteArray? {
        reads++
        return value
    }
    println(read(byteArrayOf(1, 2))?.lastIndex)
    println(read(null)?.lastIndex)
    println(reads)
    val projected: Array<out CharSequence> = arrayOf("a", "b")
    println(genericArrayLastIndex(projected))
    println(arrayOf(arrayOf("a"), arrayOf("b"), arrayOf("c")).declaredLastIndex)
    println(with(projected) { declaredLastIndex })
    println(intArrayOf().declaredLastIndex)
    println(with(intArrayOf(2, 3, 4, 5)) { declaredLastIndex })
}

private fun case_primitive_array_index_properties() {
    println(byteArrayOf(3, 2).indices.toList())
    println(shortArrayOf(3).indices.toList())
    println(longArrayOf(3L, 2L, 1L).indices.toList())
    println(floatArrayOf(3f).indices.toList())
    println(doubleArrayOf(3.0, 2.0).indices.toList())
    println(charArrayOf('a', 'b').indices.toList())
    println(booleanArrayOf(true, false).indices.toList())
    println(byteArrayOf().indices.toList())
    println(booleanArrayOf().indices.toList())
}

// IndexOutOfBoundsException messages match the JVM ArrayList.
private fun case_list_get_add_index_messages() {
    val l = mutableListOf(1, 2, 3)
    try { l[5] } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { listOf(1, 2, 3)[5] } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l.add(10, 0) } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l[10] = 0 } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l.removeAt(10) } catch (e: IndexOutOfBoundsException) { println(e.message) }
}

private fun <T> Iterable<T>.identityThroughReceiver(): Iterable<T> = asIterable()

private class RunningFoldInput(private val values: List<Int>) : Iterable<Int> {
    var pulls = 0
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private val base = values.iterator()
        override fun hasNext(): Boolean = base.hasNext()
        override fun next(): Int { pulls++; return base.next() }
    }
}

private fun escapeRunningScan(values: Iterable<Int>): Int {
    values.scan(0) { acc, x -> if (x > 0) return x; acc + x }
    return -1
}
private fun escapeRunningFold(values: Iterable<Int>): Int {
    values.runningFold(0) { acc, x -> if (x > 0) return x; acc + x }
    return -1
}
private fun escapeRunningReduce(values: Iterable<Int>): Int {
    values.runningReduce { acc, x -> if (x > 0) return x; acc + x }
    return -1
}

private fun caseIterableRunningFolds() {
    for (values in listOf(emptyList<Int>(), listOf(4), listOf(1, 2, 3))) {
        val trace = mutableListOf<String>()
        val a = RunningFoldInput(values)
        println("${a.scan(initial = 10, operation = { acc, x -> trace.add("$acc:$x"); acc + x })}:$trace:${a.pulls}")
        trace.clear()
        val b = RunningFoldInput(values)
        println("${b.runningFold(initial = 10, operation = { acc, x -> trace.add("$acc:$x"); acc + x })}:$trace:${b.pulls}")
        trace.clear()
        val c = RunningFoldInput(values)
        println("${c.runningReduce { acc, x -> trace.add("$acc:$x"); acc + x }}:$trace:${c.pulls}")
    }
    val a = RunningFoldInput(listOf(1, 2, 3))
    try { a.scan(0) { acc, x -> if (x == 2) throw IllegalStateException("stop"); acc + x } }
    catch (e: IllegalStateException) { println("${e.message}:${a.pulls}") }
    val b = RunningFoldInput(listOf(1, 2, 3))
    try { b.runningReduce { acc, x -> if (x == 2) throw IllegalStateException("stop"); acc + x } }
    catch (e: IllegalStateException) { println("${e.message}:${b.pulls}") }
    val c = RunningFoldInput(listOf(1, 2))
    println("${c.scan<Int, String?>(null) { acc, x -> if (acc == null) "$x" else null }}:${c.pulls}")
    val values = listOf(-1, 4, 8)
    println(escapeRunningScan(RunningFoldInput(values)))
    println(escapeRunningFold(RunningFoldInput(values)))
    println(escapeRunningReduce(RunningFoldInput(values)))
    for (mode in 0..2) for (items in listOf(emptyList<String?>(), listOf(null), listOf("a", null, "b"), listOf("a", "stop", "never"))) {
        val events = mutableListOf<String>()
        val source: Iterable<String?> = IndexedRunningFoldTrace(events, items.size, items)
        val operation: (CharSequence?, String?) -> CharSequence? = { acc, value ->
            events.add("callback:$acc:$value")
            if (value == "stop") error("running stop")
            if (acc == null) value else null
        }
        try {
            val history = when (mode) {
                0 -> source.scan<String?, CharSequence?>(null, operation)
                1 -> source.runningFold<String?, CharSequence?>(null, operation)
                else -> source.runningReduce<CharSequence?, String?>(operation)
            }
            println("$mode:$history:$events")
        } catch (e: IllegalStateException) { println("$mode:${e.message}:$events") }
    }
}

private fun caseIterableIdentityView() {
    val input: Iterable<Int?> = mutableListOf(1, null, 3)
    val view = input.asIterable()
    println(input === view)
    println(input === input.identityThroughReceiver())
    println(view.toList())
    val mut = mutableListOf(4,5)
    val live = mut.asIterable()
    println(mut === live)
    mut.add(6)
    println(live.toList())
    val arr = arrayOf(7,8)
    println(arr.asIterable().toList())
}

private fun caseBoxedFloatingRequiredExtrema() {
    val doubles = listOf(
        arrayOf(3.0, -2.0, 7.0), arrayOf(-0.0, +0.0), arrayOf(+0.0, -0.0),
        arrayOf(1.0, Double.NaN, 2.0),
        arrayOf(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY), arrayOf(4.0)
    )
    for (row in doubles) {
        val projected: Array<out Double> = row
        println("${projected.min()}:${projected.max()}")
    }
    val floats = listOf(
        arrayOf(3f, -2f, 7f), arrayOf(-0.0f, +0.0f), arrayOf(+0.0f, -0.0f),
        arrayOf(1f, Float.NaN, 2f),
        arrayOf(Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY), arrayOf(4f)
    )
    for (row in floats) {
        val projected: Array<out Float> = row
        println("${projected.min()}:${projected.max()}")
    }
    try { emptyArray<Double>().min() } catch (e: NoSuchElementException) { println("empty-min-double:${e.message}") }
    try { emptyArray<Double>().max() } catch (e: NoSuchElementException) { println("empty-max-double:${e.message}") }
    try { emptyArray<Float>().min() } catch (e: NoSuchElementException) { println("empty-min-float:${e.message}") }
    try { emptyArray<Float>().max() } catch (e: NoSuchElementException) { println("empty-max-float:${e.message}") }
}

private fun caseIterableComparatorExtremaJvm() {
    val values = java.util.ArrayList<String>()
    values.add("first")
    values.add("no")
    values.add("other")
    val source: Iterable<String> = values
    val byLength: Comparator<CharSequence> = Comparator { a, b -> a.length.compareTo(b.length) }
    println(source.maxWith(comparator = byLength))
    println(source.minWith(comparator = byLength))
    println(source.maxWithOrNull(comparator = byLength))
    println(source.minWithOrNull(comparator = byLength))

    val empty: Iterable<String> = java.util.ArrayList<String>()
    println(empty.maxWithOrNull(byLength))
    println(empty.minWithOrNull(byLength))
    try {
        empty.maxWith(byLength)
    } catch (_: NoSuchElementException) {
        println("max-empty")
    }
    try {
        empty.minWith(byLength)
    } catch (_: NoSuchElementException) {
        println("min-empty")
    }

    val keyed = java.util.LinkedHashMap<Int, String>()
    keyed.put(7, "seven")
    keyed.put(2, "two")
    val map: Map<Int, String> = keyed
    val byKey: Comparator<Map.Entry<Int, String>> = Comparator { a, b -> a.key.compareTo(b.key) }
    println(map.maxWithOrNull(byKey)?.key)
    println(map.minWithOrNull(byKey)?.key)
    println(map.maxWith(byKey).key)
    println(map.minWith(byKey).key)
}

private fun <T> Array<out T>.findFromReceiver(predicate: (T) -> Boolean): T? = findLast(predicate)
private fun escapeFindLast(source: Array<Int>): String {
    source.findLast { if (it == 2) return "escaped"; false }
    return "unexpected"
}
private fun firstPositiveArrayDistinct(values: Array<Int>): Int {
    values.distinctBy { if (it > 0) return it; it }
    return -1
}

private fun caseArrayDistinctBy() {
    val values: Array<out String?> = arrayOf("ab", null, "c", "zz", null, "d")
    val trace = mutableListOf<String?>()
    println(values.distinctBy(selector = { trace.add(it); it?.length }))
    println(trace)
    println(emptyArray<String>().distinctBy { error("unexpected") })
    val mutable = arrayOf("a", "b", "cc")
    println(mutable.distinctBy { if (it == "a") mutable[1] = "long"; it.length })
    println(mutable.toList())
    trace.clear()
    try {
        values.distinctBy { trace.add(it); if (it == null) error("stop"); it.length }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(firstPositiveArrayDistinct(arrayOf(-1, 4, 8)))
}

private fun caseGenericArrayFindLastInline() {
    val visits = mutableListOf<String?>()
    val values = arrayOf<String?>("a", null, "b", "a", "c")
    println(values.findLast(predicate = { visits.add(it); it == "a" }))
    println(visits)
    visits.clear()
    println(values.findLast { visits.add(it); it == null })
    println(visits)
    println(values.findFromReceiver { it == "b" })
    println(values.findLast { it == "missing" })
    println(emptyArray<Int>().findLast { true })
    println(escapeFindLast(arrayOf(1,2,3)))
}

private fun case_list_index_properties() {
    val values = listOf(1, 2, 3)
    println(values.lastIndex)
    println(values.indices.toList())

    val empty = emptyList<Int>()
    println(empty.lastIndex)
    println(empty.indices.toList())

    val set: Collection<String> = linkedSetOf("a", "b", "c")
    println(with(set) { this.indices.toList() })
    println(with(values) { this.lastIndex })

    println("abc".lastIndex)
    println("".lastIndex)
    val sequence: CharSequence = "abc"
    println(sequence.indices.toList())
    val emptySequence: CharSequence = ""
    println(emptySequence.indices.toList())
    val builder: CharSequence = StringBuilder("live").append('!')
    println(builder.indices.toList())
    println("😀".indices.toList())
}

private class ListCopySizeObserved(private val values: List<String?>, private val mode: Int): Collection<String?> {
    var trace = ""
    private var sizeReads = 0
    override val size: Int get() {
        trace += "size;"
        if (sizeReads++ == 0) return values.size
        if (mode == 1) error("second size")
        return values.size + 1
    }
    override fun isEmpty(): Boolean = values.isEmpty()
    override fun contains(element: String?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<String?>): Boolean = values.containsAll(elements)
    override fun iterator(): Iterator<String?> {
        trace += "iterator;"
        val delegate = values.iterator()
        return object: Iterator<String?> {
            override fun hasNext(): Boolean {
                trace += "has;"
                return delegate.hasNext()
            }
            override fun next(): String? {
                trace += "next;"
                return delegate.next()
            }
        }
    }
}

private fun case_iterable_list_copy_routes() {
    for (mode in 0..1) {
        val observed = ListCopySizeObserved(listOf(null), mode)
        val source: Iterable<String?> = observed
        try { println(source.toList()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
        val empty = ListCopySizeObserved(emptyList(), mode)
        val emptySource: Iterable<String?> = empty
        println(emptySource.toList())
        println(empty.trace)
    }
    for (mode in 0..1) {
        val observed = ListCopySizeObserved(listOf(null), mode)
        val source: Iterable<String?> = observed
        try { println(source.take(1)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    for (count in listOf(0, 1, 2, 4)) {
        val trace = mutableListOf<String>()
        val backing = listOf<String?>(null, "second", "third")
        val observed: Iterable<String?> = object : AbstractList<String?>() {
            override val size: Int get() { trace.add("size"); return backing.size }
            override fun isEmpty(): Boolean { trace.add("empty"); return false }
            override fun get(index: Int): String? { trace.add("get:$index"); return backing[index] }
            override fun iterator(): Iterator<String?> {
                trace.add("iterator")
                return backing.iterator()
            }
        }
        println("${observed.take(count)}:$trace")
    }
    val values = mutableListOf("first", null, "last")
    val iterable: Iterable<String?> = values
    val collection: Collection<String?> = values
    val iterableCopy = iterable.toMutableList()
    val collectionCopy = collection.toMutableList()
    val snapshot = iterable.toList()
    iterableCopy.add("one")
    collectionCopy.add("two")
    values.add("later")
    println(iterableCopy.joinToString(","))
    println(collectionCopy.joinToString(","))
    println(snapshot.joinToString(","))
    println(values.joinToString(","))
    for (randomAccess in listOf(false, true)) {
        for (count in listOf(0, 1, 2, 3, 4)) {
            val trace = mutableListOf<String>()
            val backing = listOf<String?>(null, "second", "third")
            open class ObservedDropList : AbstractList<String?>() {
                override val size: Int get() { trace.add("size"); return backing.size }
                override fun isEmpty(): Boolean { trace.add("empty"); return false }
                override fun get(index: Int): String? { trace.add("get:$index"); return backing[index] }
                override fun iterator(): Iterator<String?> {
                    trace.add("iterator")
                    return backing.iterator()
                }
                override fun listIterator(index: Int): ListIterator<String?> {
                    trace.add("cursor:$index")
                    return backing.listIterator(index)
                }
            }
            val observed: Iterable<String?> = if (randomAccess)
                object : ObservedDropList(), java.util.RandomAccess {}
            else ObservedDropList()
            println("${observed.drop(count)}:$trace")
        }
    }
}

private fun case_list_iterator() {
    val list = listOf(10, 20, 30)
    val iter = list.listIterator()

    // Forward traversal
    while (iter.hasNext()) {
        print("${iter.next()} ")
    }
    println()

    // Backward traversal
    while (iter.hasPrevious()) {
        print("${iter.previous()} ")
    }
    println()

    // listIterator(index) starts the cursor at the given position.
    val fromMiddle: ListIterator<Int> = list.listIterator(1)
    print("${fromMiddle.next()} ")
    print("${fromMiddle.next()} ")
    println()

    // MutableList.iterator() must be assignable to MutableIterator (covariant
    // override), and remove() through it must mutate the backing list.
    val mutable = mutableListOf(1, 2, 3, 4)
    val mutIter: MutableIterator<Int> = mutable.iterator()
    while (mutIter.hasNext()) {
        if (mutIter.next() % 2 == 0) {
            mutIter.remove()
        }
    }
    println(mutable)

    // MutableList.listIterator(index) must be assignable to MutableListIterator.
    val mutableFromMiddle: MutableListIterator<Int> = mutable.listIterator(1)
    print("${mutableFromMiddle.next()} ")
    println()
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun case_unsigned_array_index_properties() {
    println(ubyteArrayOf(7u, 8u).indices.toList())
    println(ushortArrayOf(9u).indices.toList())
    println(uintArrayOf(10u, 11u, 12u).indices.toList())
    println(ulongArrayOf(13u, 14u).indices.toList())
    println(ulongArrayOf().indices.toList())
    println(with(ubyteArrayOf(15u, 16u)) { indices.toList() })
}

fun nonLocalReturnFromLastPredicate(): Int {
    listOf(0, 2).last { value ->
        if (value == 2) return 42
        false
    }
    return -1
}

fun expectNoMatch(values: List<Int>) {
    try {
        values.last { it > 10 }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

private fun caseIterableLastPredicate() {
    println(listOf(1, 2, 2, 3, 1).last { it > 1 })
    println(listOf(0, 2).last { 10 / it > 1 })
    val iterable: Iterable<Int> = listOf(0, 2)
    try {
        iterable.last { 10 / it > 1 }
        println("unexpected")
    } catch (e: ArithmeticException) {
        println("Iterable forward")
    }
    println(nonLocalReturnFromLastPredicate())
    try {
        println(listOf(1, 2, 2, 3, 1).last { it > 10 })
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    expectNoMatch(emptyList())
    expectNoMatch(listOf(1))
}

fun source(): Iterable<Int> { print("R"); return listOf(1, 2, 3) }
fun predicate(): (Int) -> Boolean { print("P"); return { print(it); it == 2 } }
fun leaveInline(): Int {
    listOf(1, 2).first { if (it == 2) return 9; false }
    return -1
}
fun positive(value: Int): Boolean = value > 0
private fun caseIterableFirstPredicate() {
    println(source().first(predicate()))
    println(listOf<String?>("a", null, "c").first { it == null })
    println(listOf(-1, 2, 3).first(::positive))
    println(leaveInline())
    var calls = 0
    try { listOf(1, 2).first { calls++; false } }
    catch (failure: NoSuchElementException) { println(failure.message) }
    println(calls)
    try { emptyList<Int>().first { calls++; true } }
    catch (failure: NoSuchElementException) { println(failure.message) }
    println(calls)
    try { listOf(1, 2, 3).first { print(it); throw IllegalStateException("predicate") } }
    catch (failure: IllegalStateException) { println(failure.message) }
}

private fun escapeObjectArrayMapIndexed(values: Array<Int>): Int {
    values.mapIndexed { index, x -> if (x > 0) return index * 10 + x; x }
    return -1
}

private fun escapeObjectArrayMapNotNull(values: Array<Int>): Int {
    values.mapNotNull { x -> if (x > 0) return x; null }
    return -1
}

private fun caseObjectArrayMapIndexedAndNotNull() {
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb"))) {
        val projected: Array<out String?> = values
        val trace = mutableListOf<String?>()
        println("${projected.mapIndexed(transform = { i, x -> trace.add("$i:$x"); if (x == null) null else "$i:$x" })}:$trace")
        trace.clear()
        println("${projected.mapNotNull(transform = { x -> trace.add(x); x?.length })}:$trace")
    }
    val values = arrayOf("a", "b", "c")
    val trace = mutableListOf<String>()
    println("${values.mapIndexed { i, x -> trace.add("$i:$x"); if (i == 0) values[1] = "changed"; x }}:$trace:${values.toList()}")
    trace.clear()
    try { values.mapIndexed { i, x -> trace.add("$i:$x"); if (i == 1) throw IllegalStateException("stop"); x } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    values[1] = "b"
    trace.clear()
    println("${values.mapNotNull { x -> trace.add(x); if (x == "a") values[1] = "changed"; x.length }}:$trace:${values.toList()}")
    trace.clear()
    try { values.mapNotNull { x -> trace.add(x); if (x == "changed") throw IllegalStateException("stop"); x } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println("${escapeObjectArrayMapIndexed(arrayOf(-1, 4, 8))}:${escapeObjectArrayMapNotNull(arrayOf(-1, 4, 8))}")
}

private fun case_list_join_to_string() {
    val list = listOf(1, 2, 3)
    println(list.joinToString())
    println(list.joinToString(" | "))
    println(list.joinToString(prefix = "<", postfix = ">"))
    println(list.joinToString(separator = ":", prefix = "[", postfix = "]"))
    println(list.joinToString { (it * 10).toString() })
    println(list.joinToString(",") { (it * 10).toString() })
    println(list.joinToString(",", "[", "]") { (it * 10).toString() })

    val strings = "a\r\nbb\r\nccc".split("\r\n")
    println(strings.joinToString(",") { it.length.toString() })

    val iter: Iterable<Int> = list
    println(iter.joinToString("-") { (it * 2).toString() })

    val buffer = StringBuilder("before:")
    val same = iter.joinTo(buffer, limit = 2, separator = "|", truncated = "..", postfix = "!")
    println(same === buffer)
    println(buffer.toString())
}

// Minimal regression for source-backed joinToString defaults through a safe call.
private fun <T> iterableDistinctTrace(values: Array<T>, trace: MutableList<String>): Iterable<T> =
    object : Iterable<T> {
        override fun iterator(): Iterator<T> {
            trace.add("iterator")
            return object : Iterator<T> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): T { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

@OptIn(ExperimentalStdlibApi::class)
private fun escapeIterableDistinctBy(values: Iterable<Int>): Int {
    values.allDistinctBy { x -> if (x > 0) return x; x }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseIterableDistinctQuantifiers() {
    for (values in listOf(
        emptyArray<Any?>(), arrayOf<Any?>(null), arrayOf<Any?>(null, null),
        arrayOf<Any?>("a", null, "b"), arrayOf<Any?>("a", "b", "a", "c"),
        arrayOf<Any?>(Double.NaN, Double.NaN), arrayOf<Any?>(-0.0, 0.0)
    )) {
        val trace = mutableListOf<String>()
        println("${iterableDistinctTrace(values, trace).allDistinct()}:$trace")
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb"), arrayOf<String?>("a", "b", "cc"))) {
        val trace = mutableListOf<String>()
        println("${iterableDistinctTrace(values, trace).allDistinctBy(selector = { x -> trace.add("select:$x"); x?.length })}:$trace")
    }
    val values = arrayOf("a", "bb", "ccc")
    val trace = mutableListOf<String>()
    println("${iterableDistinctTrace(values, trace).allDistinctBy { x -> trace.add("select:$x"); if (x == "a") values[1] = "changed"; x.length }}:$trace:${values.toList()}")
    trace.clear()
    try { iterableDistinctTrace(values, trace).allDistinctBy { x -> trace.add("select:$x"); if (x == "changed") throw IllegalStateException("stop"); x.length } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeIterableDistinctBy(listOf(-1, 4, 8)))
}

private fun case_list_ksp429_safe_join_defaults() {
    val values: List<String>? = listOf("one", "two")
    println(values?.joinToString(","))
    println(values?.joinToString(prefix = "<", postfix = ">"))
    println(values?.joinToString(limit = 1))
    println(values?.joinToString(truncated = "more", limit = 1))
    val absent: List<String>? = null
    println(absent?.joinToString(limit = 1))
}

private fun escapeArrayFilterIndexed(values: Array<Int>): Int {
    values.filterIndexed { i, x -> if (x > 0) return i; true }
    return -1
}
private fun escapeArrayFilterNot(values: Array<Int>): Int {
    values.filterNot { x -> if (x > 0) return x; false }
    return -1
}

private fun caseObjectArrayFilterPredicates() {
    val trace = mutableListOf<String>()
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", null, "b", "a"))) {
        val projected: Array<out String?> = values
        trace.clear()
        println("${projected.filterIndexed(predicate = { i, x -> trace.add("$i:$x"); i % 2 == 0 })}:$trace")
        trace.clear()
        println("${projected.filterNot(predicate = { x -> trace.add("$x"); x == null || x == "b" })}:$trace")
    }
    val a = arrayOf("a", "b", "c")
    trace.clear()
    println("${a.filterIndexed { i, x -> trace.add("$i:$x"); if (i == 0) a[1] = "changed"; true }}:$trace:${a.toList()}")
    val b = arrayOf("a", "b", "c")
    trace.clear()
    println("${b.filterNot { x -> trace.add(x); if (x == "a") b[1] = "changed"; false }}:$trace:${b.toList()}")
    trace.clear()
    try { arrayOf("a", "b", "c").filterIndexed { i, x -> trace.add(x); if (i == 1) throw IllegalStateException("stop"); true } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    trace.clear()
    try { arrayOf("a", "b", "c").filterNot { x -> trace.add(x); if (x == "b") throw IllegalStateException("stop"); false } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeArrayFilterIndexed(arrayOf(-1, 4, 8)))
    println(escapeArrayFilterNot(arrayOf(-1, 4, 8)))
}

private fun case_list_map_not_null() {
    // Basic mapNotNull: identity on non-null list
    val values = listOf(1, 0, 2)
    val numbers = values.mapNotNull { it }
    println(numbers)

    // filterNotNull on list with nulls
    val nullable = listOf("a", null, "b", null)
    println(nullable.filterNotNull())

    // mapNotNull with transformation returning null for some elements
    val mixed = listOf(1, 2, 3, 4, 5)
    val evens = mixed.mapNotNull { if (it % 2 == 0) it * 10 else null }
    println(evens)

    // mapNotNull on empty list
    val empty = emptyList<Int>()
    println(empty.mapNotNull { it })

    // mapNotNull with all nulls returned
    val allNull = listOf(1, 2, 3).mapNotNull<Int, String> { null }
    println(allNull)

    // mapNotNull with string transformation
    val strings = listOf("hello", "", "world", "")
    val nonEmpty = strings.mapNotNull { if (it.isEmpty()) null else it.uppercase() }
    println(nonEmpty)

    // mapNotNull with nullable input list
    val withNulls = listOf<Int?>(1, null, 2, null, 3)
    val doubled = withNulls.mapNotNull { if (it != null) it * 2 else null }
    println(doubled)

    // mapNotNull result type and size
    val result = listOf(10, 20, 30).mapNotNull { if (it > 15) it else null }
    println(result.size)
    println(result)
}

private class JvmNaturalSortKey(val rank: Int, val label: String) : Comparable<JvmNaturalSortKey> {
    override fun compareTo(other: JvmNaturalSortKey): Int = rank.compareTo(other.rank)
}

private fun case_iterable_stable_natural_sort() {
    val input = mutableListOf(
        JvmNaturalSortKey(2, "b0"), JvmNaturalSortKey(1, "a"),
        JvmNaturalSortKey(2, "b1"), JvmNaturalSortKey(3, "c")
    )
    val values: Iterable<JvmNaturalSortKey> = input
    println(values.sorted().joinToString(",") { it.label })
    println(values.sortedDescending().joinToString(",") { it.label })
    println(input.joinToString(",") { it.label })
    println(emptyList<Int>().sorted().size)
    println(listOf(4).sortedDescending().joinToString(","))
}

private fun case_list_of() {
    val list = listOf(1, 2, 3)
    println(list)
    println(list.size)
    println(list[0])
    println(list.get(0))
    println(list.get(1))
    println(list.get(2))
    println(list.contains(2))
    println(list.contains(5))
    println(list.isEmpty())
    println(listOf<Int>())
    println(listOf("a", "b", "c").joinToString())
    for (x in listOf(10, 20, 30)) {
        println(x)
    }
}

private fun mapFirstNotNullNonLocal(values: Map<Int, String?>): String {
    values.firstNotNullOf { entry ->
        if (entry.value != null) return "exit:${entry.key}"
        null as String?
    }
    return "unreachable"
}

private fun caseDeclaredMapFirstNotNullJvm() {
    val values: Map<out Number, String?> = linkedMapOf(1 to null, 2 to "two", 3 to "three")
    var calls = 0
    println(values.firstNotNullOf(transform = { entry -> calls++; entry.value }))
    println(calls)
    val selector: (Map.Entry<Number, String?>) -> String? = {
        if (it.key.toInt() == 3) it.value else null
    }
    println(values.firstNotNullOfOrNull(transform = selector))
    println(values.firstNotNullOfOrNull { null as String? })
    println(emptyMap<Int, String>().firstNotNullOfOrNull { it.value })
    try {
        emptyMap<Int, String>().firstNotNullOf { it.value }
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    val missing: Map<Int, String?>? = null
    println(missing?.firstNotNullOf { it.value })
    println(mapFirstNotNullNonLocal(linkedMapOf(1 to null, 2 to "two")))
}

private fun mapFilterNotExit(values: Map<Int, String?>): Int {
    values.filterNot { if (it.key > 1) return it.key; false }
    return -1
}

private fun caseDeclaredMapFilterNotJvm() {
    val values = linkedMapOf(3 to "three", 1 to null, 2 to "two", 4 to null)
    val source: Map<out Number, String?> = values
    val trace = mutableListOf<Number>()
    val predicate: (Map.Entry<Number, String?>) -> Boolean = {
        trace.add(it.key)
        it.value != null
    }
    val selected: Map<Number, String?> = source.filterNot(predicate = predicate)
    println("$selected:$trace")
    println(selected.javaClass.name)
    values[1] = "updated"
    println("$selected:$source")
    val empty = emptyMap<Int, String>().filterNot { error("unexpected") }
    println("${empty.isEmpty()}:${empty.javaClass.name}")
    val none = source.filterNot { true }
    println("${none.isEmpty()}:${none.javaClass.name}")
    val all = source.filterNot { false }
    println("$all:${all !== source}")
    trace.clear()
    try {
        source.filterNot { trace.add(it.key); if (it.key == 2) error("stop") else false }
    } catch (failure: IllegalStateException) {
        println("${failure.message}:$trace")
    }
    println(mapFilterNotExit(linkedMapOf(1 to null, 2 to "two", 3 to "three")))
}

private fun caseDeclaredMapCountJvm() {
    caseDeclaredMapFilterNotJvm()
    val input: Map<out Number, String?> = linkedMapOf(7 to "seven", 2 to null, 9 to "nine")
    val filter: (Map.Entry<Number, String?>) -> Boolean = { it.value == null }
    println(input.count())
    println(input.count(predicate = filter))
    println(input.count(predicate = { it.key.toInt() > 2 }))
    val missing: Map<out Number, String?>? = null
    println(missing?.count())
    println(emptyMap<Int, String>().count())
    println(listOf(1, 2, 3).count { it > 1 })
    println(sequenceOf(1, 2, 3).count())
}

private fun firstPositiveArrayScan(values: Array<Int>): Int {
    values.scan(0) { acc, value -> if (value > 0) return value; acc }
    return -1
}

private fun caseArrayRunningFolds() {
    val values: Array<out String?> = arrayOf("a", null, "b")
    val trace = mutableListOf<String?>()
    println(values.runningFold(initial = "seed", operation = { acc, value -> trace.add(value); "$acc:$value" }))
    println(trace)
    println(values.scan("seed") { acc, value -> "$acc:$value" })
    val indexes = mutableListOf<String>()
    println(values.runningFoldIndexed("seed") { index, acc, value -> indexes.add("$index:$value"); "$acc:$index:$value" })
    println(indexes)
    println(values.scanIndexed("seed") { index, acc, value -> "$acc:$index:$value" })
    val empty = emptyArray<String>()
    println(empty.runningFold("seed") { _, _ -> error("unexpected") })
    println(empty.runningFoldIndexed("seed") { _, _, _ -> error("unexpected") })
    println(empty.scan("seed") { _, _ -> error("unexpected") })
    println(empty.scanIndexed("seed") { _, _, _ -> error("unexpected") })
    val mutable = arrayOf(1, 2, 3)
    println(mutable.runningFoldIndexed(0) { index, acc, value -> if (index == 0) mutable[1] = 9; acc + value })
    println(mutable.toList())
    trace.clear()
    try {
        values.scan("seed") { acc, value -> trace.add(value); if (value == null) error("stop"); acc }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(firstPositiveArrayScan(arrayOf(-1, 4, 8)))
}

private fun casePrimitiveArrayScalarEndpoints() {
    val bytes = byteArrayOf(-128, 127)
    val emptyBytes = byteArrayOf()
    println("${bytes.first()}:${bytes.last()}:${bytes.firstOrNull()}:${bytes.lastOrNull()}:${emptyBytes.firstOrNull()}:${emptyBytes.lastOrNull()}")
    val shorts = shortArrayOf(-32768, 32767)
    val emptyShorts = shortArrayOf()
    println("${shorts.first()}:${shorts.last()}:${shorts.firstOrNull()}:${shorts.lastOrNull()}:${emptyShorts.firstOrNull()}:${emptyShorts.lastOrNull()}")
    val ints = intArrayOf(-2147483648, 2147483647)
    val emptyInts = intArrayOf()
    println("${ints.first()}:${ints.last()}:${ints.firstOrNull()}:${ints.lastOrNull()}:${emptyInts.firstOrNull()}:${emptyInts.lastOrNull()}")
    val longs = longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE)
    val emptyLongs = longArrayOf()
    println("${longs.first()}:${longs.last()}:${longs.firstOrNull()}:${longs.lastOrNull()}:${emptyLongs.firstOrNull()}:${emptyLongs.lastOrNull()}")
    val floats = floatArrayOf(-0.0f, 0.0f)
    val emptyFloats = floatArrayOf()
    println("${floats.first()}:${floats.last()}:${floats.firstOrNull()}:${floats.lastOrNull()}:${emptyFloats.firstOrNull()}:${emptyFloats.lastOrNull()}")
    val doubles = doubleArrayOf(-0.0, 0.0)
    val emptyDoubles = doubleArrayOf()
    println("${doubles.first()}:${doubles.last()}:${doubles.firstOrNull()}:${doubles.lastOrNull()}:${emptyDoubles.firstOrNull()}:${emptyDoubles.lastOrNull()}")
    val booleans = booleanArrayOf(false, true)
    val emptyBooleans = booleanArrayOf()
    println("${booleans.first()}:${booleans.last()}:${booleans.firstOrNull()}:${booleans.lastOrNull()}:${emptyBooleans.firstOrNull()}:${emptyBooleans.lastOrNull()}")
    val chars = charArrayOf('a', 'z')
    val emptyChars = charArrayOf()
    println("${chars.first()}:${chars.last()}:${chars.firstOrNull()}:${chars.lastOrNull()}:${emptyChars.firstOrNull()}:${emptyChars.lastOrNull()}")
    try { println(byteArrayOf().first()) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(longArrayOf().last()) } catch (e: NoSuchElementException) { println(e.message) }
    val nullable: ShortArray? = null
    println(nullable?.lastOrNull())
}

private fun case_map_collection_destinations() {
    val source: Map<out Number, String?> = linkedMapOf(2 to null, 7 to "seven", 8 to "e")
    val list = mutableListOf<Any?>("start")
    val set = linkedSetOf<Any>("start")
    val mapped = source.mapTo(transform = { it.value?.length }, destination = list)
    val nonNull = source.mapNotNullTo(destination = set) { it.value?.length }
    println(mapped === list)
    println(nonNull === set)
    println(list)
    println(set)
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

private fun case_shared_map_or_empty() {
    sharedCollectionOrEmptyProbe()
    val missing: Map<Int, String?>? = null
    val present: Map<Int, String?>? = linkedMapOf(7 to null)
    println(missing.orEmpty() === emptyMap<Int, String?>())
    println(present.orEmpty() === present)
    println(present.orEmpty())
}

private open class ArraySortedSelectorBase(val score: Int) : Comparable<ArraySortedSelectorBase> {
    override fun compareTo(other: ArraySortedSelectorBase): Int = score.compareTo(other.score)
}
private class ArraySortedSelectorKey(score: Int) : ArraySortedSelectorBase(score)

private inline fun chooseArraySortedSelector(descending: Boolean, values: Array<out String?>, selector: (String?) -> ArraySortedSelectorKey?): Boolean =
    if (descending) values.isSortedByDescending<String?, ArraySortedSelectorKey>(selector = selector)
    else values.isSortedBy<String?, ArraySortedSelectorKey>(selector = selector)

private fun escapeArraySortedBy(values: Array<Int>): Int {
    values.isSortedBy { x -> if (x > 0) return x; x }
    return -1
}
private fun escapeArraySortedByDescending(values: Array<Int>): Int {
    values.isSortedByDescending { x -> if (x > 0) return x; x }
    return -1
}

private fun caseArraySortedSelectors() {
    for (descending in listOf(false, true)) {
        for (values in listOf(
            emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>(null, "a", "bb", "cc"),
            arrayOf<String?>("bb", "a", null), arrayOf<String?>("a", "bbb", "bb", "cccc")
        )) {
            val trace = mutableListOf<String?>()
            val result = chooseArraySortedSelector(descending, values) { x -> trace.add(x); x?.let { ArraySortedSelectorKey(it.length) } }
            println("$result:$trace")
        }
        val values = arrayOf<String?>(if (descending) "aaaa" else "a", "bb", "ccc")
        val trace = mutableListOf<String?>()
        val result = chooseArraySortedSelector(descending, values) { x ->
            trace.add(x)
            values[1] = "changed"
            x?.let { ArraySortedSelectorKey(it.length) }
        }
        println("$result:$trace:${values.toList()}")
        trace.clear()
        val failing = arrayOf<String?>("a", "stop", "c")
        try {
            chooseArraySortedSelector(descending, failing) { x ->
                trace.add(x)
                if (x == "stop") throw IllegalStateException("stop")
                x?.let { ArraySortedSelectorKey(it.length) }
            }
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    val values = arrayOf(-1, 4, 8)
    println("${escapeArraySortedBy(values)}:${escapeArraySortedByDescending(values)}")
}

private fun case_list_partition() {
    // Basic partition: even/odd
    val list = listOf(1, 2, 3, 4, 5, 6)
    val (evens, odds) = list.partition { it % 2 == 0 }
    println(evens)
    println(odds)

    // Empty list
    val empty = listOf<Int>()
    val (a, b) = empty.partition { it > 0 }
    println(a)
    println(b)

    // All match predicate
    val allPos = listOf(1, 2, 3)
    val (matched, unmatched) = allPos.partition { it > 0 }
    println(matched)
    println(unmatched)

    // None match predicate
    val (none, all) = allPos.partition { it < 0 }
    println(none)
    println(all)

    // String partition
    val words = listOf("apple", "banana", "cherry", "date")
    val (long, short) = words.partition { it.length > 5 }
    println(long)
    println(short)

    // Single element list
    val single = listOf(42)
    val (s1, s2) = single.partition { it > 0 }
    println(s1)
    println(s2)

    // Partition preserves order
    val nums = listOf(5, 3, 8, 1, 9, 2, 7)
    val (big, small) = nums.partition { it >= 5 }
    println(big)
    println(small)
}

private open class ArrayGenericExtremaBase(val score: Int, val label: String?, private val trace: MutableList<String>) : Comparable<ArrayGenericExtremaBase> {
    var update: (() -> Unit)? = null
    override fun compareTo(other: ArrayGenericExtremaBase): Int {
        trace.add("$label:${other.label}")
        val action = update
        if (action != null) { update = null; action() }
        if (other.label == "stop") throw IllegalStateException("stop")
        return score.compareTo(other.score)
    }
    override fun toString(): String = label ?: "null"
}
private class ArrayGenericExtremaKey(score: Int, label: String?, trace: MutableList<String>) : ArrayGenericExtremaBase(score, label, trace)

private fun chooseGenericExtrema(maximum: Boolean, values: Array<out ArrayGenericExtremaKey>): ArrayGenericExtremaKey =
    if (maximum) values.max<ArrayGenericExtremaKey>() else values.min<ArrayGenericExtremaKey>()

private fun escapeGenericArrayMaxBy(values: Array<Int>): Int {
    values.maxBy { x -> if (x > 0) return x; x }
    return -1
}

private fun caseArrayGenericExtrema() {
    for (maximum in listOf(false, true)) {
        val trace = mutableListOf<String>()
        for (values in listOf(
            emptyArray<ArrayGenericExtremaKey>(), arrayOf(ArrayGenericExtremaKey(1, "one", trace)),
            arrayOf(ArrayGenericExtremaKey(2, "a", trace), ArrayGenericExtremaKey(1, "b", trace), ArrayGenericExtremaKey(1, "c", trace), ArrayGenericExtremaKey(2, "d", trace))
        )) {
            trace.clear()
            try { println("${chooseGenericExtrema(maximum, values)}:$trace") }
            catch (e: NoSuchElementException) { println("empty:${e.message}:$trace") }
        }
        trace.clear()
        val values = arrayOf(ArrayGenericExtremaKey(2, "a", trace), ArrayGenericExtremaKey(if (maximum) 1 else 3, "b", trace), ArrayGenericExtremaKey(2, "c", trace))
        values[0].update = { values[2] = ArrayGenericExtremaKey(if (maximum) 7 else -7, "changed", trace) }
        println("${chooseGenericExtrema(maximum, values)}:$trace:${values.toList()}")
        trace.clear()
        try {
            chooseGenericExtrema(maximum, arrayOf(ArrayGenericExtremaKey(2, "a", trace), ArrayGenericExtremaKey(1, "stop", trace), ArrayGenericExtremaKey(4, "b", trace)))
        } catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", "bb", "cc", "d"))) {
        val trace = mutableListOf<String>()
        try {
            println("${values.maxBy<String?, ArrayGenericExtremaKey>(selector = { x -> trace.add("select:$x"); ArrayGenericExtremaKey(x?.length ?: 0, x, trace) })}:$trace")
        } catch (e: NoSuchElementException) { println("empty:${e.message}:$trace") }
    }
    println(escapeGenericArrayMaxBy(arrayOf(-1, 4, 8)))
}

private fun case_list_plus_minus() {
    val list = listOf(1, 2, 3)
    println(list + 4)
    println(list + listOf(4, 5))
    println(list - 2)
    println(list - listOf(2, 3))
    println(list - setOf(1, 3))
    println(list)
}

private fun caseObjectArrayReversedSnapshot() {
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb"), arrayOf<String?>("a", "b", "c", "d"))) {
        val projected: Array<out String?> = values
        val snapshot = projected.reversed()
        println("$snapshot:${values.toList()}")
        if (values.isNotEmpty()) values[0] = "changed"
        println("$snapshot:${values.toList()}")
    }
}

private fun case_list_sublist() {
    val list = listOf(1, 2, 3, 4, 5)

    // Basic subList
    println(list.subList(1, 3))
    println(list.subList(0, 5))
    println(list.subList(2, 2))
    println(list.subList(0, 0))
    println(list.subList(0, 1))
    println(list.subList(4, 5))

    // subList with strings
    val strings = listOf("a", "b", "c", "d")
    println(strings.subList(1, 3))
    println(strings.subList(0, 4))

    // subList size and element access
    val sub = list.subList(1, 4)
    println(sub.size)
    println(sub[0])
    println(sub[1])
    println(sub[2])

    // subList contains
    println(sub.contains(2))
    println(sub.contains(5))

    // subList indexOf
    println(sub.indexOf(3))
    println(sub.indexOf(5))

    // subList isEmpty
    println(list.subList(2, 2).isEmpty())
    println(list.subList(1, 3).isEmpty())

    // MutableList.subList(...) is a live view backed by the parent list.
    val mutable = mutableListOf(10, 20, 30, 40, 50)
    val mutableSub: MutableList<Int> = mutable.subList(1, 4)
    println(mutableSub)
    mutableSub[0] = 99
    println(mutable)
    mutableSub.clear()
    println(mutable)

    // KUU-633: fromIndex > toIndex must throw IllegalArgumentException
    // (checkRangeIndexes contract), not IndexOutOfBoundsException.
    try {
        list.subList(3, 2)
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(6, 4)
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(-1, 2)
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
    try {
        list.subList(0, 6)
        println("unexpected")
    } catch (e: IllegalArgumentException) {
        println("IAE")
    } catch (e: IndexOutOfBoundsException) {
        println("IOOBE")
    }
}

private fun takeLastWhileNonLocal(values: List<Int>): Int {
    values.takeLastWhile(predicate = { if (it == 2) return 42; it < 4 })
    return -1
}
private fun safeTakeLastWhile(values: List<Int>?): List<Int>? = values?.takeLastWhile(predicate = { it <= 2 })
private open class ObjectArrayExtremaBase(val score: Int) : Comparable<ObjectArrayExtremaBase> {
    override fun compareTo(other: ObjectArrayExtremaBase): Int = score.compareTo(other.score)
}
private class ObjectArrayExtremaKey(score: Int) : ObjectArrayExtremaBase(score)

private inline fun chooseObjectArrayExtrema(maximum: Boolean, values: Array<out String?>, selector: (String?) -> ObjectArrayExtremaKey): String? =
    if (maximum) values.maxByOrNull<String?, ObjectArrayExtremaKey>(selector = selector)
    else values.minByOrNull<String?, ObjectArrayExtremaKey>(selector = selector)

private fun escapeObjectArrayMinBy(values: Array<Int>): Int {
    values.minByOrNull { x -> if (x > 0) return x; x }
    return -1
}
private fun escapeObjectArrayMaxBy(values: Array<Int>): Int {
    values.maxByOrNull { x -> if (x > 0) return x; x }
    return -1
}

private fun caseObjectArraySelectorExtrema() {
    for (maximum in listOf(false, true)) {
        for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", "bb", "cc", "d"), arrayOf<String?>(null, "bb", "a"))) {
            val trace = mutableListOf<String?>()
            val result = chooseObjectArrayExtrema(maximum, values) { x -> trace.add(x); ObjectArrayExtremaKey(x?.length ?: 0) }
            println("$result:$trace")
        }
        val values = arrayOf<String?>("a", "bb", "c")
        val trace = mutableListOf<String?>()
        val result = chooseObjectArrayExtrema(maximum, values) { x ->
            trace.add(x)
            if (x == "a") values[1] = "changed"
            ObjectArrayExtremaKey(x?.length ?: 0)
        }
        println("$result:$trace:${values.toList()}")
        trace.clear()
        try {
            chooseObjectArrayExtrema(maximum, values) { x ->
                trace.add(x)
                if (x == "changed") throw IllegalStateException("stop")
                ObjectArrayExtremaKey(x?.length ?: 0)
            }
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    val values = arrayOf(-1, 4, 8)
    println("${escapeObjectArrayMinBy(values)}:${escapeObjectArrayMaxBy(values)}")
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

private fun case_list_take_last_while() {
    sharedTakeLastTraceProbe()
    println(sharedTakeLastExit(listOf(7, 3, 2, 1)))
    val src = mutableListOf(7, 3, 2, 1)
    val seen = mutableListOf<Int>()
    val upper = 3
    val selected = src.takeLastWhile(predicate = {
        seen.add(it)
        if (it == 1) return@takeLastWhile true
        it < upper
    })
    src[3] = 99
    println(selected)
    println(seen)
    println(src)
    println(listOf(2, 1).takeLastWhile { it <= 2 })
    println(listOf(2, 1).takeLastWhile { false })
    println(emptyList<Int>().takeLastWhile { true })
    println(safeTakeLastWhile(listOf(7, 2, 1)))
    println(safeTakeLastWhile(null))
    println(takeLastWhileNonLocal(listOf(7, 3, 2, 1)))
    println(takeLastWhileNonLocal(listOf(7, 3, 1)))
}

private fun case_iterable_named_scalar_slices() {
    val values: Iterable<String?> = listOf("first", null, "middle", "last")
    println(values.take(n = 0).size)
    println(values.take(n = 2).joinToString(","))
    println(values.drop(n = 2).joinToString(","))
    println(values.drop(n = 8).size)
}

private fun firstPositiveArrayTakeEscape(values: Array<Int>): Int {
    values.takeWhile { if (it > 0) return it; true }
    return -1
}

private fun caseArrayPredicateSlices() {
    val values: Array<out String?> = arrayOf("a", null, "bb", "c")
    val trace = mutableListOf<String?>()
    println(values.takeWhile(predicate = { trace.add(it); it == null || it.length == 1 }))
    println(trace)
    trace.clear()
    println(values.dropWhile(predicate = { trace.add(it); it == null || it.length == 1 }))
    println(trace)
    println(emptyArray<String>().takeWhile { error("unexpected") })
    println(emptyArray<String>().dropWhile { error("unexpected") })
    println(values.takeWhile { true })
    println(values.dropWhile { true })
    println(values.takeWhile { false })
    println(values.dropWhile { false })
    val mutable = arrayOf(1, 2, 3)
    println(mutable.dropWhile { if (it == 1) mutable[1] = 9; it < 3 })
    println(mutable.toList())
    trace.clear()
    try {
        values.takeWhile { trace.add(it); if (it == null) error("stop"); true }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(firstPositiveArrayTakeEscape(arrayOf(-1, 4, 8)))
}

private fun case_list_take_drop_last() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.takeLast(3))
    println(list.dropLast(2))
    println(list.takeLast(0))
    println(list.dropLast(0))
    println(list.takeLast(10))
    println(list.dropLast(10))
}

// The entrySet loop must not replace a user-declared iterator() operator
// that Sema selected for the concrete map type.
private class LocalMapMembership(private val backing: Map<Int, String?>) : Map<Int, String?> by backing {
    override fun containsKey(key: Int): Boolean = key == 42
}

private fun caseSequenceIndexedReductions() {
    for (nullable in listOf(false, true)) {
        for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", "bb", null, "c"), arrayOf("a", "stop", "never"))) {
            val trace = mutableListOf<String>()
            val values = Sequence {
                trace.add("iterator")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < source.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return source[index++]
                    }
                }
            }
            val operation: (Int, CharSequence?, String?) -> CharSequence? = { index, accumulator, value ->
                trace.add("callback:$index:$accumulator:$value")
                if (value == "stop") throw IllegalStateException("stop")
                "$accumulator|$value"
            }
            try {
                val result = if (nullable) values.reduceIndexedOrNull<CharSequence?, String?>(operation)
                    else values.reduceIndexed<CharSequence?, String?>(operation)
                println("$nullable:$result:$trace")
            } catch (e: UnsupportedOperationException) {
                println("$nullable:UnsupportedOperationException:${e.message}:$trace")
            } catch (e: IllegalStateException) {
                println("$nullable:IllegalStateException:${e.message}:$trace")
            }
        }
    }
    println(escapeSequenceIndexedReduction(false))
    println(escapeSequenceIndexedReduction(true))
}

private fun escapeSequenceIndexedReduction(nullable: Boolean): Int {
    val input: Sequence<String> = sequenceOf("a", "stop", "never")
    if (nullable) input.reduceIndexedOrNull { index, accumulator, value ->
        if (value == "stop") return index
        accumulator + value
    } else input.reduceIndexed { index, accumulator, value ->
        if (value == "stop") return index
        accumulator + value
    }
    return -1
}

private fun caseMapMembership() {
    val map: Map<out Number, String?> = linkedMapOf(2 to null, 7 to "seven")
    println(2 in map)
    println(7 !in map)
    println(map.contains(key = 9))

    val nullableKey: Map<Number?, String?> = mapOf(null to null, 3 to "three")
    println(null in nullableKey)
    val optional: Map<Int, String?>? = null
    println(optional?.contains(key = 2))

    val overridden: Map<Int, String?> = LocalMapMembership(mapOf(2 to "backing"))
    println(42 in overridden)
    println(2 !in overridden)
    val membershipTrace = mutableListOf<Int?>()
    val observed: Map<Int?, String?> = object : Map<Int?, String?> by emptyMap() {
        override fun containsKey(key: Int?): Boolean {
            membershipTrace.add(key)
            return key == null || key == 2
        }
    }
    println(observed.contains(key = null))
    println(observed.contains(key = 2))
    println(observed.contains(key = 7))
    println(membershipTrace)
    val sorted = java.util.TreeMap<String, String>()
    sorted["key"] = "value"
    @Suppress("UNCHECKED_CAST")
    val broad: Map<Any?, String> = sorted as Map<Any?, String>
    try {
        broad.contains(key = 9)
        println("unexpected")
    } catch (_: ClassCastException) {
        println("class-cast")
    }
    try {
        broad.contains(key = null)
        println("unexpected")
    } catch (_: NullPointerException) {
        println("null-key")
    }
}

operator fun java.util.LinkedHashMap<String, Int>.iterator(): Iterator<String> =
    listOf("x", "y", "z").iterator()

operator fun java.util.HashMap<String, Int>.iterator(): Iterator<Int> =
    listOf(10, 20).iterator()

private fun case_map_entry_traversal() {
    val empty: Map<Int, String?> = emptyMap()
    empty.forEach { _ -> error("unexpected callback") }

    val projected: Map<out Number, String?> = linkedMapOf(7 to null, 8 to "eight")
    projected.forEach(action = { entry -> println("${entry.key}:${entry.value}") })
    println(firstMissingMapValue(projected))
}

private fun firstMissingMapValue(map: Map<out Number, String?>): Number? {
    map.forEach { (key, value) -> if (value == null) return key }
    return null
}

private fun case_map_scalar_quantifiers() {
    val empty: Map<Int, String?> = emptyMap()
    val populated: Map<out Number, String?> = linkedMapOf(7 to null, 8 to "eight")
    println("${empty.any()}:${empty.none()}")
    println("${populated.any()}:${populated.none()}")

    val visited = mutableListOf<Number>()
    println(populated.any { visited.add(it.key); it.value == null })
    println(visited)
    visited.clear()
    println(populated.all { visited.add(it.key); it.value != null })
    println(visited)
    visited.clear()
    println(populated.none { visited.add(it.key); it.key == 8 })
    println(visited)

    println(empty.any { error("unexpected callback") })
    println(empty.all { error("unexpected callback") })
    println(empty.none { error("unexpected callback") })
    println(mapPredicateQuantifierNonlocalReturn(populated))
}

private fun mapPredicateQuantifierNonlocalReturn(map: Map<out Number, String?>): String {
    map.any { if (it.value == null) return "nonlocal:${it.key}"; false }
    return "unreached"
}

private fun tracedSequenceIfEmpty(values: Array<String?>, role: String, trace: MutableList<String>): Sequence<String?> =
    Sequence {
        trace.add("$role:iterator")
        object : Iterator<String?> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("$role:has:$index")
                return index < values.size
            }
            override fun next(): String? {
                trace.add("$role:pull:$index")
                return values[index++]
            }
        }
    }

private fun caseSequenceIfEmpty() {
    for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", "b"))) {
        val trace = mutableListOf<String>()
        val result = tracedSequenceIfEmpty(source, "source", trace).ifEmpty {
            trace.add("default")
            tracedSequenceIfEmpty(arrayOf("fallback1", "fallback2"), "fallback", trace)
        }
        println("construction:$trace")
        val iterator = result.iterator()
        println("iterator:$trace")
        println("${iterator.hasNext()}:${iterator.hasNext()}:$trace")
        while (iterator.hasNext()) println("${iterator.next()}:$trace")
        println("end:${iterator.hasNext()}:$trace")
        val other = result.iterator()
        println("repeat:${other.next()}:$trace")
    }
    val trace = mutableListOf<String>()
    val result = tracedSequenceIfEmpty(emptyArray(), "source", trace).ifEmpty {
        trace.add("default")
        throw IllegalStateException("fallback:stop")
    }
    try {
        result.iterator().hasNext()
    } catch (e: IllegalStateException) {
        println("${e.message}:$trace")
    }
}

private open class ArrayNaturalSortedBase(val score: Int, val label: String, private val trace: MutableList<String>) : Comparable<ArrayNaturalSortedBase> {
    var update: (() -> Unit)? = null
    override fun compareTo(other: ArrayNaturalSortedBase): Int {
        trace.add("compare:$label:${other.label}")
        val action = update
        if (action != null) { update = null; action() }
        if (label == "stop" || other.label == "stop") throw IllegalStateException("stop")
        return score.compareTo(other.score)
    }
    override fun toString(): String = label
}
private class ArrayNaturalSortedKey(score: Int, label: String, trace: MutableList<String>) : ArrayNaturalSortedBase(score, label, trace)

private fun chooseArrayNaturalSorted(descending: Boolean, values: Array<out ArrayNaturalSortedKey>): Boolean =
    if (descending) values.isSortedDescending<ArrayNaturalSortedKey>() else values.isSorted<ArrayNaturalSortedKey>()

private fun caseArrayNaturalSorted() {
    for (descending in listOf(false, true)) {
        val trace = mutableListOf<String>()
        for (values in listOf(
            emptyArray<ArrayNaturalSortedKey>(), arrayOf(ArrayNaturalSortedKey(1, "a", trace)),
            arrayOf(ArrayNaturalSortedKey(1, "a", trace), ArrayNaturalSortedKey(2, "b", trace), ArrayNaturalSortedKey(2, "c", trace)),
            arrayOf(ArrayNaturalSortedKey(3, "a", trace), ArrayNaturalSortedKey(2, "b", trace), ArrayNaturalSortedKey(1, "c", trace))
        )) {
            trace.clear()
            println("${chooseArrayNaturalSorted(descending, values)}:$trace")
        }
        trace.clear()
        try {
            chooseArrayNaturalSorted(descending, arrayOf(ArrayNaturalSortedKey(1, "a", trace), ArrayNaturalSortedKey(2, "stop", trace), ArrayNaturalSortedKey(3, "c", trace)))
        } catch (e: IllegalStateException) { println("${e.message}:$trace") }
        trace.clear()
        val values = arrayOf(ArrayNaturalSortedKey(if (descending) 3 else 1, "a", trace), ArrayNaturalSortedKey(2, "b", trace), ArrayNaturalSortedKey(if (descending) 1 else 3, "c", trace))
        values[if (descending) 1 else 0].update = { values[2] = ArrayNaturalSortedKey(if (descending) 7 else -7, "changed", trace) }
        println("${chooseArrayNaturalSorted(descending, values)}:$trace:${values.toList()}")
    }
}

private fun caseMapOperatorShadowing() {
    val empty = linkedMapOf<String, Int>()
    for (item in empty) println(item)
    for (item in linkedMapOf("a" to 1)) println(item)
    var total = 0
    for (number in hashMapOf("k" to 1)) total += number
    println(total)
}

private class MapCopyObserved(private val mode: Int): Map<String, Int?> {
    private val source = mapOf("a" to null)
    var trace = ""
    private var reads = 0
    override val size: Int get() {
        trace += "size;"
        if (reads++ > 0 && mode == 1) error("second size")
        return source.size
    }
    override val keys: Set<String> get() {
        trace += "keys;"
        if (mode == 2) error("keys")
        return source.keys
    }
    override val entries: Set<Map.Entry<String, Int?>> get() {
        trace += "entries;"
        if (mode == 3) error("entries")
        return source.entries
    }
    override val values: Collection<Int?> get() = source.values
    override fun get(key: String): Int? {
        trace += "get$key;"
        if (mode == 2) error("get")
        return source[key]
    }
    override fun isEmpty(): Boolean = source.isEmpty()
    override fun containsKey(key: String): Boolean = source.containsKey(key)
    override fun containsValue(value: Int?): Boolean = source.containsValue(value)
}

private fun case_list_to_map() {
    for (mode in 0..3) {
        val observed = MapCopyObserved(mode)
        val source: Map<String, Int?> = observed
        try { println(source.toMap()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    val list = listOf("a" to 1, "b" to 2, "c" to 3)
    val map = list.toMap()
    println(map)
    println(listOf("a" to 1, "b" to 2, "a" to 3).toMap())
}

private fun case_iterable_reversed_snapshot() {
    val original = mutableListOf("first", null, "middle", "last")
    val values: Iterable<String?> = original
    println(values.reversed().joinToString(","))
    println(original.joinToString(","))
    println(emptyList<Int>().reversed().size)
    println(listOf("only").reversed().joinToString(","))
    val iteratorOnly: Iterable<String?> = SearchInput(listOf("a", null, "b", "a"))
    println(iteratorOnly.reversed())
    println(iteratorOnly.toList())
    println(SearchInput(listOf("a", "b", "c")).reversed())
}

private fun <T> reverseArrayTwice(values: Array<T>) {
    values.reverse()
    println(values.joinToString(","))
    values.reverse()
    println(values.joinToString(","))
}

private fun caseArrayReverseInPlace() {
    reverseArrayTwice(emptyArray<String>())
    reverseArrayTwice(arrayOf<String?>(null))
    reverseArrayTwice(arrayOf("a", null, "b"))
    reverseArrayTwice(arrayOf("a", "b", "c", null))
}

private fun caseArrayToHashSet() {
    val values = arrayOf("b", null, "a", "b")
    val set: java.util.HashSet<String?> = values.toHashSet()
    println("${set.size}:${set.contains("a")}:${set.contains("b")}:${set.contains(null)}")
    values[0] = "changed"
    set.add("extra")
    println("${set.size}:${set.contains("changed")}:${values.contains("extra")}")
    val empty: HashSet<String?> = emptyArray<String?>().toHashSet()
    empty.add(null)
    println("${empty.size}:${empty.contains(null)}")
    val singleton = arrayOf("x").toHashSet()
    println("${singleton.remove("x")}:${singleton.isEmpty()}")
}

private class SetMaterializationKey(val key: Int, val label: String) {
    override fun hashCode(): Int = key
    override fun equals(other: Any?): Boolean = other is SetMaterializationKey && other.key == key
    override fun toString(): String = label
}

private class SetMaterializationObserved(
    private val values: List<SetMaterializationKey?>,
    private val firstSize: Int,
    private val secondSize: Int,
    private val failSecond: Boolean = false
) : Collection<SetMaterializationKey?> {
    var trace = ""
    private var reads = 0
    override val size: Int get() {
        reads++
        trace += "size$reads;"
        if (reads == 2 && failSecond) error("second size")
        return if (reads == 1) firstSize else secondSize
    }
    override fun isEmpty(): Boolean = values.isEmpty()
    override fun contains(element: SetMaterializationKey?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<SetMaterializationKey?>): Boolean = values.containsAll(elements)
    override fun iterator(): Iterator<SetMaterializationKey?> {
        trace += "iterator;"
        val delegate = values.iterator()
        return object : Iterator<SetMaterializationKey?> {
            override fun hasNext(): Boolean {
                trace += "has;"
                return delegate.hasNext()
            }
            override fun next(): SetMaterializationKey? {
                trace += "next;"
                return delegate.next()
            }
        }
    }
}

private class SetMaterializationObservedList(private val value: SetMaterializationKey) : AbstractList<SetMaterializationKey>() {
    var trace = ""
    private var reads = 0
    override val size: Int get() {
        reads++
        trace += "size$reads;"
        if (reads > 1) error("second size")
        return 1
    }
    override fun get(index: Int): SetMaterializationKey {
        trace += "get$index;"
        return value
    }
}

private fun case_iterable_set_conversions() {
    val values: Iterable<String?> = listOf("b", null, "a", "b", null, "c")
    println(values.toSet().joinToString(","))
    println(values.distinct().joinToString(","))
    val mutable = values.toMutableSet()
    mutable.remove("b")
    mutable.add("last")
    println(mutable.joinToString(","))
    println(values.toHashSet().contains(null))
    println(values.toHashSet().size)
    println(values.toSet().joinToString(","))
    println(emptyList<Int>().toSet().size)
    println(listOf("one").toSet().joinToString(","))
    val first = SetMaterializationKey(1, "first")
    val same = SetMaterializationKey(1, "same")
    val distinct = SetMaterializationKey(2, "distinct")
    for (observed in listOf(
        SetMaterializationObserved(listOf(first), 1, 2, true),
        SetMaterializationObserved(listOf(first, same, null, distinct), 4, 4),
        SetMaterializationObserved(listOf(first, same), 2, -1),
        SetMaterializationObserved(listOf(first, same), 2, 2, true)
    )) {
        val input: Iterable<SetMaterializationKey?> = observed
        try {
            val result = input.toSet()
            println("$result:${result.firstOrNull() === first}")
        } catch (e: IllegalArgumentException) {
            println("capacity:${e.message}")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(observed.trace)
    }
    val single = SetMaterializationObservedList(first)
    val listInput: Iterable<SetMaterializationKey> = single
    try { println(listInput.toSet().first() === first) }
    catch (e: IllegalStateException) { println(e.message) }
    println(single.trace)
}

private fun flatMapNestedTrace(value: String?, trace: MutableList<String>, fail: Boolean): Iterable<String?> =
    object : Iterable<String?> {
        override fun iterator(): Iterator<String?> = object : Iterator<String?> {
            private var index = 0
            override fun hasNext(): Boolean = index < 2
            override fun next(): String? {
                trace.add("inner:$value:$index")
                if (fail && index == 1) throw IllegalStateException("inner-stop")
                return if (index++ == 0) value else null
            }
        }
    }

private fun escapeObjectArrayFlatMap(values: Array<Int>): Int {
    values.flatMap { x -> if (x > 0) return x; listOf(x) }
    return -1
}

private fun caseObjectArrayFlatMap() {
    val trace = mutableListOf<String>()
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", null, "b"))) {
        val projected: Array<out String?> = values
        trace.clear()
        println("${projected.flatMap(transform = { x -> trace.add("outer:$x"); if (x == null) emptyList() else flatMapNestedTrace(x, trace, false) })}:$trace")
    }
    val values = arrayOf("a", "b", "c")
    trace.clear()
    println("${values.flatMap { x -> trace.add("outer:$x"); if (x == "a") values[1] = "changed"; flatMapNestedTrace(x, trace, false) }}:$trace:${values.toList()}")
    trace.clear()
    try { arrayOf("a", "b", "c").flatMap { x -> trace.add("outer:$x"); if (x == "b") throw IllegalStateException("outer-stop"); flatMapNestedTrace(x, trace, false) } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    trace.clear()
    try { arrayOf("a", "b", "c").flatMap { x -> trace.add("outer:$x"); flatMapNestedTrace(x, trace, x == "b") } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeObjectArrayFlatMap(arrayOf(-1, 4, 8)))
}

private fun case_list_transforms() {
    val list = listOf(3, 1, 2, 1)
    println(list.take(3))
    println(list.drop(2))
    println(list.reversed())
    println(list.sorted())
    println(list.distinct())
}

private fun copyStringArrayForJvmParity(a: Array<String>): Array<String> = a.copyOf()

private fun caseReceiverOnlyArrayCopies() {
    val a = arrayOf("x", "y")
    val b = copyStringArrayForJvmParity(a)
    b[0] = "q"
    println(a[0])
    println(b[0])
    println(b.size)
    println(b.javaClass.name)
    println(intArrayOf().copyOf().size)
    val bytes = byteArrayOf(1, 2)
    val bc = bytes.copyOf()
    bc[0] = 9
    println(bytes[0])
    println(bc[0])
    val shorts = shortArrayOf(3, 4)
    val sc = shorts.copyOf()
    sc[0] = 9
    println(shorts[0])
    println(sc[0])
    val ints = intArrayOf(5, 6)
    val ic = ints.copyOf()
    ic[0] = 9
    println(ints[0])
    println(ic[0])
    val longs = longArrayOf(7L, 8L)
    val lc = longs.copyOf()
    lc[0] = 9L
    println(longs[0])
    println(lc[0])
    val floats = floatArrayOf(1.5f, 2.5f)
    val fc = floats.copyOf()
    fc[0] = 9.5f
    println(floats[0])
    println(fc[0])
    val doubles = doubleArrayOf(3.5, 4.5)
    val dc = doubles.copyOf()
    dc[0] = 9.5
    println(doubles[0])
    println(dc[0])
    val chars = charArrayOf('x', 'y')
    val cc = chars.copyOf()
    cc[0] = 'q'
    println(chars[0])
    println(cc[0])
    val bools = booleanArrayOf(false, true)
    val boc = bools.copyOf()
    boc[0] = true
    println(bools[0])
    println(boc[0])
}

@OptIn(ExperimentalUnsignedTypes::class)
private class ObjectArrayFlatMapDestination : ArrayList<Any?>() {
    val trace = mutableListOf<String>()
    override fun add(element: Any?): Boolean {
        trace.add("add:$element")
        return super.add(element)
    }
    override fun addAll(elements: Collection<Any?>): Boolean {
        trace.add("bulk:$elements")
        return super.addAll(elements)
    }
}

private fun objectArrayFlatMapToIterator(value: String, trace: MutableList<String>, fail: Boolean): Iterable<String?> =
    object : Iterable<String?> {
        override fun iterator(): Iterator<String?> = object : Iterator<String?> {
            private var i = 0
            override fun hasNext() = i < 2
            override fun next(): String? {
                trace.add("pull:$value:$i")
                if (fail && i == 1) throw IllegalStateException("stop")
                return if (i++ == 0) value else null
            }
        }
    }

private fun escapeObjectArrayFlatMapTo(values: Array<Int>, destination: MutableList<Any?>): Int {
    values.flatMapTo(destination) { x -> if (x > 0) return x; listOf(x) }
    return -1
}

private fun caseObjectArrayFlatMapTo() {
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null, "a", "b"))) {
        val destination = ObjectArrayFlatMapDestination()
        destination.add("seed")
        destination.trace.clear()
        val result = values.flatMapTo(destination = destination, transform = { x ->
            destination.trace.add("outer:$x")
            if (x == null) emptyList() else listOf(x, null)
        })
        println("${result === destination}:$destination:${destination.trace}")
    }
    val values = arrayOf("a", "b", "c")
    val destination = ObjectArrayFlatMapDestination()
    val result = values.flatMapTo(destination) { x ->
        destination.trace.add("outer:$x")
        if (x == "a") values[1] = "changed"
        objectArrayFlatMapToIterator(x, destination.trace, false)
    }
    println("${result === destination}:$destination:${destination.trace}:${values.toList()}")
    destination.clear()
    destination.trace.clear()
    try {
        values.flatMapTo(destination) { x ->
            destination.trace.add("outer:$x")
            objectArrayFlatMapToIterator(x, destination.trace, x == "changed")
        }
    } catch (e: IllegalStateException) {
        println("${e.message}:$destination:${destination.trace}")
    }
    val captured = mutableListOf<Any?>()
    println("${escapeObjectArrayFlatMapTo(arrayOf(-1, 4, 8), captured)}:$captured")
}

private fun case_array_getter_references() {
    val bytes = ByteArray::indices
    val uints = UIntArray::indices
    println(bytes.name)
    println(bytes.get(byteArrayOf(3)).toList())
    println(bytes(byteArrayOf()).toList())
    println(uints.name)
    println(uints.get(uintArrayOf(8u, 9u)).toList())
    println(uints.invoke(uintArrayOf(7u)).toList())

    var reads = 0
    fun source(): UIntArray {
        reads += 1
        return uintArrayOf(2u, 4u)
    }
    val bound = source()::indices
    println(bound.get().toList())
    println(bound().toList())
    println(reads)
}

private fun escapeObjectArrayPredicateCount(values: Array<Int>): Int {
    values.count { x -> if (x > 0) return x; false }
    return -1
}

private fun caseObjectArrayPredicateCount() {
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", null, "bb", "c"))) {
        val trace = mutableListOf<String?>()
        val projected: Array<out String?> = values
        println("${projected.count(predicate = { x -> trace.add(x); x != null && x.length == 1 })}:$trace")
    }
    val values = arrayOf("a", "b", "c")
    val trace = mutableListOf<String>()
    println("${values.count { x -> trace.add(x); if (x == "a") values[1] = "changed"; x.length == 1 }}:$trace:${values.toList()}")
    trace.clear()
    try { values.count { x -> trace.add(x); if (x == "changed") throw IllegalStateException("stop"); false } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeObjectArrayPredicateCount(arrayOf(-1, 4, 8)))
}

private fun case_list_unbound_property_reference() {
    val size = List<Int>::size
    println(size.get(listOf(1, 2)))
    println(size.get(emptyList<Int>()))
    val mutableSize = MutableList<Int>::size
    println(mutableSize.get(mutableListOf(1, 2, 3)))
}

private fun primitiveQuantifierSignedEscape(values: IntArray): String {
    values.all { if (it == 2) return "signed:$it"; true }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun primitiveQuantifierUnsignedEscape(values: ULongArray): String {
    values.none { if (it == ULong.MAX_VALUE) return "unsigned:$it"; false }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayPredicateQuantifiers() {
    val bytes = byteArrayOf(-128, 127)
    println("${bytes.any(predicate = { it > 0 })}:${bytes.all { it > 0 }}:${bytes.none { it > 0 }}")
    val shorts = shortArrayOf(-32768, 32767)
    println("${shorts.any(predicate = { it > 0 })}:${shorts.all { it > 0 }}:${shorts.none { it > 0 }}")
    val ints = intArrayOf(Int.MIN_VALUE, 2, Int.MAX_VALUE)
    println("${ints.any(predicate = { it > 0 })}:${ints.all { it > 0 }}:${ints.none { it > 0 }}")
    val longs = longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE)
    println("${longs.any(predicate = { it > 0L })}:${longs.all { it > 0L }}:${longs.none { it > 0L }}")
    val floats = floatArrayOf(-0.0f, 0.0f, 2.0f)
    println("${floats.any(predicate = { it > 0f })}:${floats.all { it > 0f }}:${floats.none { it > 0f }}")
    val doubles = doubleArrayOf(-0.0, 0.0, 2.0)
    println("${doubles.any(predicate = { it > 0.0 })}:${doubles.all { it > 0.0 }}:${doubles.none { it > 0.0 }}")
    val booleans = booleanArrayOf(true, false)
    println("${booleans.any(predicate = { it })}:${booleans.all { it }}:${booleans.none { it }}")
    val chars = charArrayOf('a', 'z')
    println("${chars.any(predicate = { it == 'z' })}:${chars.all { it == 'z' }}:${chars.none { it == 'z' }}")
    val ubytes = ubyteArrayOf(0u, UByte.MAX_VALUE)
    println("${ubytes.any(predicate = { it > 0u })}:${ubytes.all { it > 0u }}:${ubytes.none { it > 0u }}")
    val ushorts = ushortArrayOf(0u, UShort.MAX_VALUE)
    println("${ushorts.any(predicate = { it > 0u })}:${ushorts.all { it > 0u }}:${ushorts.none { it > 0u }}")
    val uints = uintArrayOf(0u, UInt.MAX_VALUE)
    println("${uints.any(predicate = { it > 0u })}:${uints.all { it > 0u }}:${uints.none { it > 0u }}")
    val ulongs = ulongArrayOf(0uL, ULong.MAX_VALUE)
    println("${ulongs.any(predicate = { it > 0uL })}:${ulongs.all { it > 0uL }}:${ulongs.none { it > 0uL }}")
    var order = ""
    println(ints.any { order += "$it;"; it == 2 })
    println(order)
    order = ""
    println(ints.all { order += "$it;"; it < 0 })
    println(order)
    order = ""
    println(ints.none { order += "$it;"; it == 2 })
    println(order)
    println(primitiveQuantifierSignedEscape(ints))
    println(primitiveQuantifierUnsignedEscape(ulongs))
    println(byteArrayOf().any { error("unexpected callback") })
    println(ubyteArrayOf().all { error("unexpected callback") })
    println(longArrayOf().none { error("unexpected callback") })
    val absent: IntArray? = null
    println(absent?.all { error("unexpected callback") })
}

private open class IterableNaturalSortedBase(val score: Int, val label: String, private val trace: MutableList<String>) : Comparable<IterableNaturalSortedBase> {
    override fun compareTo(other: IterableNaturalSortedBase): Int {
        trace.add("compare:$label:${other.label}")
        if (label == "stop" || other.label == "stop") throw IllegalStateException("stop")
        return score.compareTo(other.score)
    }
}
private class IterableNaturalSortedKey(score: Int, label: String, trace: MutableList<String>) : IterableNaturalSortedBase(score, label, trace)

private fun <T> iterableNaturalSortedTrace(values: Array<T>, trace: MutableList<String>): Iterable<T> =
    object : Iterable<T> {
        override fun iterator(): Iterator<T> {
            trace.add("iterator")
            return object : Iterator<T> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): T { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

private fun chooseIterableNaturalSorted(descending: Boolean, values: Iterable<IterableNaturalSortedKey>): Boolean =
    if (descending) values.isSortedDescending<IterableNaturalSortedKey>() else values.isSorted<IterableNaturalSortedKey>()

private fun caseIterableNaturalSorted() {
    for (descending in listOf(false, true)) {
        val trace = mutableListOf<String>()
        for (values in listOf(
            emptyArray<IterableNaturalSortedKey>(), arrayOf(IterableNaturalSortedKey(1, "a", trace)),
            arrayOf(IterableNaturalSortedKey(1, "a", trace), IterableNaturalSortedKey(2, "b", trace), IterableNaturalSortedKey(2, "c", trace)),
            arrayOf(IterableNaturalSortedKey(3, "a", trace), IterableNaturalSortedKey(2, "b", trace), IterableNaturalSortedKey(1, "c", trace))
        )) {
            trace.clear()
            println("${chooseIterableNaturalSorted(descending, iterableNaturalSortedTrace(values, trace))}:$trace")
        }
        trace.clear()
        try {
            chooseIterableNaturalSorted(descending, iterableNaturalSortedTrace(arrayOf(IterableNaturalSortedKey(1, "a", trace), IterableNaturalSortedKey(2, "stop", trace), IterableNaturalSortedKey(3, "c", trace)), trace))
        } catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>(null, "a", "bb"), arrayOf<String?>("bb", "a", "ccc"))) {
        val trace = mutableListOf<String>()
        val comparator: Comparator<String?> = Comparator { x, y ->
            trace.add("compare:$x:$y")
            (x?.length ?: 0).compareTo(y?.length ?: 0)
        }
        println("${iterableNaturalSortedTrace(values, trace).isSortedWith(comparator = comparator)}:$trace")
    }
    for (fail in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val source = iterableNaturalSortedTrace(arrayOf<String?>(null, "a", "b", "", "unused"), trace)
        val comparator: Comparator<String?> = Comparator { left, right ->
            trace.add("compare:$left:$right")
            if (fail && left == "a" && right == "b") error("compare")
            val order = (left?.length ?: -1).compareTo(right?.length ?: -1)
            if (order < 0) Int.MIN_VALUE else if (order > 0) Int.MAX_VALUE else 0
        }
        try { println(source.isSortedWith(comparator)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(trace)
    }
}

private fun case_list_unzip() {
    // Zip lists of different lengths (truncates to shorter)
    val long = listOf(1, 2, 3, 4, 5)
    val short = listOf("x", "y")
    println(long.zip(short))

}

private fun case_unzip_array_iterable_sequence() {
    val array = arrayOf<Pair<Int, String?>>(Pair(3, "a"), Pair(1, null), Pair(3, "b"))
    val projected: Array<out Pair<Int, String?>> = array
    val split: Pair<List<Int>, List<String?>> = projected.unzip()
    array[0] = Pair(9, "replacement")
    println(split)
    println(emptyArray<Pair<Int, String?>>().unzip())

    val list = listOf<Pair<Int, String?>>(Pair(2, null), Pair(2, "x"))
    val iterable: Iterable<Pair<Int, String?>> = list
    println(iterable.unzip())
    println(list.unzip())

    var visits = 0
    val sequence = sequenceOf(Pair(7, "s"), Pair(8, "t")).map { element ->
        visits += 1
        element
    }.constrainOnce()
    val separated = sequence.unzip()
    println(visits)
    println(separated)
}

private fun caseObjectArrayIterableSlice() {
    for (indices in listOf(emptyArray<Int>(), arrayOf(0, 0, 2), arrayOf(1, 2, 1), arrayOf(-1, 0), arrayOf(3, 0))) {
        val source = arrayOf<String?>("a", null, "c")
        val trace = mutableListOf<String>()
        val positions = Iterable {
            trace.add("iterator")
            object : Iterator<Int> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < indices.size
                }
                override fun next(): Int {
                    trace.add("pull:$index")
                    if (index == 1) source[0] = "changed"
                    return indices[index++]
                }
            }
        }
        try {
            val result = source.slice(positions)
            source[0] = "after"
            println("$result:$trace")
        } catch (e: IndexOutOfBoundsException) {
            println("${e.message}:$trace")
        }
    }
    val source = arrayOf("a", "b")
    println(source.slice(emptyList<Int>()))
}

private fun caseSizedArrayCopies() {
    val words = arrayOf("alpha", "beta")
    val grown: Array<String?> = words.copyOf(newSize = 3)
    grown[0] = "changed"
    println(words[0])
    println(grown[0])
    println(grown[1])
    println(grown[2])
    println(grown.javaClass.name)
    println(words.copyOf(1)[0])
    println(words.copyOf(0).size)
    val bytes = byteArrayOf(127, 3)
    val bc = bytes.copyOf(3)
    bc[0] = -1
    println(bytes[0])
    println(bc[0])
    println(bc[2])
    val shorts = shortArrayOf(-32768, 4)
    println(shorts.copyOf(1)[0])
    println(shorts.copyOf(3)[2])
    val ints = intArrayOf(Int.MIN_VALUE, 5)
    println(ints.copyOf(1)[0])
    println(ints.copyOf(3)[2])
    val longs = longArrayOf(Long.MAX_VALUE, 6L)
    println(longs.copyOf(1)[0])
    println(longs.copyOf(3)[2])
    val floats = floatArrayOf(1.5f, 7.5f)
    println(floats.copyOf(1)[0])
    println(floats.copyOf(3)[2])
    val doubles = doubleArrayOf(2.5, 8.5)
    println(doubles.copyOf(1)[0])
    println(doubles.copyOf(3)[2])
    val chars = charArrayOf('z', 'q')
    println(chars.copyOf(1)[0])
    println(chars.copyOf(3)[2].code)
    val bools = booleanArrayOf(true, true)
    println(bools.copyOf(1)[0])
    println(bools.copyOf(3)[2])
    try {
        words.copyOf(-1)
    } catch (e: NegativeArraySizeException) {
        println("generic-negative")
    }
    try {
        ints.copyOf(-1)
    } catch (e: NegativeArraySizeException) {
        println("primitive-negative")
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayScalarQuantifiers() {
    val bytes = byteArrayOf(-128)
    val emptyByte = byteArrayOf()
    println("${bytes.any()}:${bytes.none()}:${emptyByte.any()}:${emptyByte.none()}")
    val shorts = shortArrayOf(32767)
    val emptyShort = shortArrayOf()
    println("${shorts.any()}:${shorts.none()}:${emptyShort.any()}:${emptyShort.none()}")
    val ints = intArrayOf(0)
    val emptyInt = intArrayOf()
    println("${ints.any()}:${ints.none()}:${emptyInt.any()}:${emptyInt.none()}")
    val longs = longArrayOf(9L)
    val emptyLong = longArrayOf()
    println("${longs.any()}:${longs.none()}:${emptyLong.any()}:${emptyLong.none()}")
    val floats = floatArrayOf(-0.0f)
    val emptyFloat = floatArrayOf()
    println("${floats.any()}:${floats.none()}:${emptyFloat.any()}:${emptyFloat.none()}")
    val doubles = doubleArrayOf(-0.0)
    val emptyDouble = doubleArrayOf()
    println("${doubles.any()}:${doubles.none()}:${emptyDouble.any()}:${emptyDouble.none()}")
    val booleans = booleanArrayOf(false)
    val emptyBoolean = booleanArrayOf()
    println("${booleans.any()}:${booleans.none()}:${emptyBoolean.any()}:${emptyBoolean.none()}")
    val chars = charArrayOf('z')
    val emptyChar = charArrayOf()
    println("${chars.any()}:${chars.none()}:${emptyChar.any()}:${emptyChar.none()}")
    val ubytes = ubyteArrayOf(255u)
    val emptyUbyte = ubyteArrayOf()
    println("${ubytes.any()}:${ubytes.none()}:${emptyUbyte.any()}:${emptyUbyte.none()}")
    val ushorts = ushortArrayOf(65535u)
    val emptyUshort = ushortArrayOf()
    println("${ushorts.any()}:${ushorts.none()}:${emptyUshort.any()}:${emptyUshort.none()}")
    val uints = uintArrayOf(4294967295u)
    val emptyUint = uintArrayOf()
    println("${uints.any()}:${uints.none()}:${emptyUint.any()}:${emptyUint.none()}")
    val ulongs = ulongArrayOf(18446744073709551615uL)
    val emptyUlong = ulongArrayOf()
    println("${ulongs.any()}:${ulongs.none()}:${emptyUlong.any()}:${emptyUlong.none()}")
    val nullable: UIntArray? = null
    println(nullable?.any())
    println(nullable?.none())
    println(charArrayOf('x', 'y').any(predicate = { it == 'y' }))
}

private fun firstPositiveArrayRunningReduce(values: Array<Int>): Int {
    values.runningReduce { acc, value -> if (value > 0) return value; acc }
    return -1
}

private fun caseArrayRunningReductions() {
    val values: Array<out String?> = arrayOf("a", null, "b")
    val trace = mutableListOf<String?>()
    println(values.runningReduce(operation = { acc, value -> trace.add(value); "$acc:$value" }))
    println(trace)
    val indexes = mutableListOf<String>()
    println(values.runningReduceIndexed { index, acc, value -> indexes.add("$index:$value"); "$acc:$index:$value" })
    println(indexes)
    val empty = emptyArray<String>()
    println(empty.runningReduce { _, _ -> error("unexpected") })
    println(empty.runningReduceIndexed { _, _, _ -> error("unexpected") })
    println(arrayOf("one").runningReduce { _, _ -> error("unexpected") })
    println(arrayOf<String?>(null).runningReduceIndexed { _, _, _ -> error("unexpected") })
    val mutable = arrayOf(1, 2, 3)
    println(mutable.runningReduceIndexed { index, acc, value -> if (index == 1) mutable[2] = 9; acc + value })
    println(mutable.toList())
    val broad: List<Any> = arrayOf(1, 2).runningReduce<Any, Int> { acc, value -> "$acc:$value" }
    println(broad)
    trace.clear()
    try {
        values.runningReduce { acc, value -> trace.add(value); if (value == null) error("stop"); acc }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(firstPositiveArrayRunningReduce(arrayOf(-1, 4, 8)))
    val historyInput = arrayOf<Long?>(Long.MIN_VALUE, null, 2L, 3L)
    val historyEvents = mutableListOf<String>()
    val history: List<Long?> = historyInput.runningReduce { acc, item ->
        historyEvents.add("$acc:$item")
        if (item == null) historyInput[2] = 9L
        if (item == null) null else item
    }
    historyInput[0] = 7L
    historyInput[2] = 8L
    println(history)
    println(historyEvents)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayCount() {
    val bytes = byteArrayOf(-128, 0, 127)
    val shorts = shortArrayOf(-32768, 0, 32767)
    val ints = intArrayOf(Int.MIN_VALUE, 0, Int.MAX_VALUE)
    val longs = longArrayOf(-1L, 0L, 7L)
    val floats = floatArrayOf(-0.0f, 1.5f, Float.NaN)
    val doubles = doubleArrayOf(-0.0, 1.5, Double.NaN)
    val booleans = booleanArrayOf(false, true, true)
    val chars = charArrayOf('a', 'x', 'a')
    println("${bytes.count()}:${bytes.count(predicate = { it.toInt() > 0 })}:${byteArrayOf().count()}")
    println("${shorts.count()}:${shorts.count { it.toInt() > 0 }}:${shortArrayOf().count { true }}")
    println("${ints.count()}:${ints.count { it >= 0 }}:${intArrayOf().count { true }}")
    println("${longs.count()}:${longs.count { it > 0L }}:${longArrayOf().count()}")
    println("${floats.count()}:${floats.count { it == 0.0f }}:${floatArrayOf().count()}")
    println("${doubles.count()}:${doubles.count { it == 0.0 }}:${doubleArrayOf().count()}")
    println("${booleans.count()}:${booleans.count { it }}:${booleanArrayOf().count { true }}")
    println("${chars.count()}:${chars.count { it == 'a' }}:${charArrayOf().count { true }}")
    println(ubyteArrayOf(0u, 255u, 255u).count { it == 255.toUByte() })
    println(ushortArrayOf(0u, 65535u).count { it != 0.toUShort() })
    println(uintArrayOf(0u, 4294967295u).count { it > 0u })
    println(ulongArrayOf(0uL, 18446744073709551615uL).count { it > 0uL })
    var trace = ""
    val result = intArrayOf(3, 1, 2).count { trace += it.toString(); it > 1 }
    println("$result:$trace")
    val missing: IntArray? = null
    println(missing?.count())
    println(missing?.count { true })
    println(primitiveArrayCountNonLocal())
}

private fun primitiveArrayCountNonLocal(): String {
    intArrayOf(1, 2, 3).count { if (it == 2) return "short"; it > 0 }
    return "wrong"
}

private fun <T> primitiveCollectionCount(values: Collection<T>): Int = values.count()
private fun firstPositiveArraySingleEscape(values: Array<Int>): Int {
    values.single { if (it > 0) return it; false }
    return -1
}

private fun caseArraySingle() {
    println(arrayOf("x").single())
    println(arrayOf<String?>(null).single())
    println(emptyArray<String>().singleOrNull())
    println(arrayOf("a", "b").singleOrNull())
    println(arrayOf("x").singleOrNull())
    try { emptyArray<String>().single() }
    catch (e: NoSuchElementException) { println(e.message) }
    try { arrayOf("a", "b").single() }
    catch (e: IllegalArgumentException) { println(e.message) }
    val values: Array<out String?> = arrayOf("a", null, "b", null, "c")
    println(values.single(predicate = { it == "b" }))
    println(arrayOf<String?>(null, "a").single { it == null })
    try { values.single { false } }
    catch (e: NoSuchElementException) { println(e.message) }
    val trace = mutableListOf<String?>()
    try { values.single { trace.add(it); it == null } }
    catch (e: IllegalArgumentException) { println(e.message) }
    println(trace)
    trace.clear()
    println(values.singleOrNull { trace.add(it); it == null })
    println(trace)
    println(values.singleOrNull { false })
    println(emptyArray<String>().singleOrNull { error("unexpected") })
    val mutable = arrayOf(1, 2)
    println(mutable.singleOrNull { if (it == 1) mutable[1] = 9; it == 9 })
    println(mutable.toList())
    println(firstPositiveArraySingleEscape(arrayOf(-1, 4, 8)))
}

private class FilterNotNullTrace : Iterable<Int?> {
    var steps = 0
    override fun iterator(): Iterator<Int?> = object : Iterator<Int?> {
        private var index = 0
        override fun hasNext(): Boolean = index < 4
        override fun next(): Int? {
            index++
            steps++
            return if (index == 2) null else if (index == 4) 1 else index
        }
    }
}

private fun caseIterableFilterNotNullDestination() {
    val dest = arrayListOf<Number>(-1)
    val trace2 = FilterNotNullTrace()
    val appended: java.util.ArrayList<Number> = trace2.filterNotNullTo(destination = dest)
    println("append=$appended:${appended === dest}:${trace2.steps}")

    val set = linkedSetOf<Number>(-1)
    val trace3 = FilterNotNullTrace()
    val gathered: java.util.LinkedHashSet<Number> = trace3.filterNotNullTo(set)
    println("set=$gathered:${gathered === set}:${trace3.steps}")

    val nulls = listOf<Int?>(null, null)
    val untouched = nulls.filterNotNullTo(dest)
    println("untouched=$untouched:${untouched === dest}")
    val marker = Any()
    for (fail in listOf(false, true)) {
        val events = mutableListOf<String>()
        val values = arrayOf<Any?>(marker, null, Long.MIN_VALUE, "stop", "tail")
        val input: Iterable<Any?> = iterableNaturalSortedTrace(values, events)
        val stored = mutableListOf<Any>()
        val output: MutableList<Any> = object : MutableList<Any> by stored {
            override fun add(element: Any): Boolean {
                events.add(if (element === marker) "add:marker" else "add:$element")
                if (fail && element == "stop") error("add")
                return stored.add(element)
            }
        }
        try {
            val answer = input.filterNotNullTo<MutableList<Any>, Any>(output)
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("${stored[0] === marker}:${stored.size}:${stored[1]}:$events")
    }
}

private fun caseCollectionScalarCount() {
    println(listOf(1, 2, 3).count())
    println(emptyList<Int>().count())
    println(setOf("one", "two", "two").count())
    println(primitiveCollectionCount(listOf(1, 2, 3, 4)))
    println(primitiveCollectionCount(setOf("x", "x")))
    val missing: Collection<Int>? = null
    println(missing?.count())
    val present: Collection<Int>? = listOf(3, 1)
    println(present?.count())
    var visits = 0
    println(listOf(1, 2, 3).count { visits++; it > 1 })
    println(visits)
    for (mode in 0..2) {
        val observed = QuantifierObserved(listOf(1, null, 3), mode)
        val input: Iterable<Int?> = observed
        try { println(input.count { observed.predicate(it) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
        val escapeObserved = QuantifierObserved(listOf(1, null, 3), mode)
        try { println(caseIterableCountNonlocal(escapeObserved)) }
        catch (e: IllegalStateException) { println(e.message) }
        println(escapeObserved.trace)
    }
    val emptyObserved = QuantifierObserved(emptyList(), 0)
    val countEmpty: Iterable<Int?> = emptyObserved
    println(countEmpty.count { emptyObserved.predicate(it) })
    println(emptyObserved.trace)
    val countValues: Iterable<Int?> = SearchInput(listOf(1, null, 3))
    println(countValues.count { it == null })
    println(caseIterableCountNonlocal(countValues))
}

private fun caseIterableCountNonlocal(values: Iterable<Int?>): String {
    values.count { if (it == null) return "nonlocal"; false }
    return "not returned"
}

private open class NaturalSortBase(val key: Int, val label: String) : Comparable<NaturalSortBase> {
    var action: (() -> Unit)? = null
    override fun compareTo(other: NaturalSortBase): Int {
        action?.invoke()
        return key.compareTo(other.key)
    }
    override fun toString(): String = label
}

private class NaturalSortKey(key: Int, label: String) : NaturalSortBase(key, label)

private fun caseObjectArrayNaturalSortResults() {
    for (descending in listOf(false, true)) {
        for (source in listOf(emptyArray<NaturalSortKey>(), arrayOf(NaturalSortKey(1, "single")), arrayOf(NaturalSortKey(2, "b1"), NaturalSortKey(1, "a1"), NaturalSortKey(2, "b2"), NaturalSortKey(1, "a2")))) {
            val result = if (descending) source.sortedDescending() else source.sorted()
            if (source.isNotEmpty()) source[0] = NaturalSortKey(9, "changed")
            println("$descending:$result:${source.contentToString()}")
            val writable = result as MutableList<NaturalSortKey>
            if (writable.isNotEmpty()) {
                writable[0] = NaturalSortKey(0, "set")
                println("set:$writable")
            }
            try {
                writable.add(NaturalSortKey(0, "extra"))
                println("add:$writable")
            } catch (_: UnsupportedOperationException) {
                println("fixed:add")
            }
        }
        val source = arrayOf(NaturalSortKey(3, "c"), NaturalSortKey(1, "a"), NaturalSortKey(2, "b"))
        source.forEach { it.action = { source[2] = NaturalSortKey(9, "changed") } }
        val result = if (descending) source.sortedDescending() else source.sorted()
        println("$result:${source.contentToString()}")
        val failure = arrayOf(NaturalSortKey(3, "c"), NaturalSortKey(1, "a"))
        failure.forEach { it.action = { throw IllegalStateException("compare:stop") } }
        try {
            if (descending) failure.sortedDescending() else failure.sorted()
        } catch (e: IllegalStateException) {
            println("${e.message}:${failure.contentToString()}")
        }
    }
}

private fun caseDeclaredMapEntryExtremaJvm() {
    val values: Map<out Number, String?> = linkedMapOf(8 to "aaa", 6 to "bbb", 4 to null, 2 to null)
    println(values.maxByOrNull(selector = { it.value?.length ?: 0 })?.key)
    println(values.minByOrNull(selector = { it.value?.length ?: 0 })?.key)
}

private fun caseDeclaredMapComparatorExtremaJvm() {
    val values: Map<out Number, String?> = linkedMapOf(8 to "aaa", 6 to "bbb", 4 to null, 2 to null)
    val comparator = Comparator<Map.Entry<Number, String?>> { a, b ->
        (a.value?.length ?: 0).compareTo(b.value?.length ?: 0)
    }
    println(values.maxWithOrNull(comparator = comparator)?.key)
    println(values.minWithOrNull(comparator = comparator)?.key)
}

private fun caseDeclaredMapComparatorRequiringEntryJvm() {
    val values: Map<out Number, String?> = linkedMapOf(8 to "aaa", 6 to "bbb", 4 to null, 2 to null)
    val comparator = Comparator<Map.Entry<Number, String?>> { a, b ->
        (a.value?.length ?: 0).compareTo(b.value?.length ?: 0)
    }
    println(values.maxWith(comparator = comparator).key)
    println(values.minWith(comparator = comparator).key)
}

private fun caseDeclaredMapSelectorComparatorJvm() {
    val input: Map<out Number, String?> = linkedMapOf(7 to "first", 2 to "equal", 9 to null)
    val byLength = Comparator<String> { a, b -> a.length.compareTo(b.length) }
    println(input.maxOfWith(comparator = byLength) { it.value ?: "?" })
    println(input.minOfWithOrNull(comparator = byLength) { it.value ?: "?" })
}

private class ObjectArrayDistinctKey(private val value: String, private val trace: MutableList<String>) {
    override fun hashCode(): Int { trace.add("hash:$value"); return 1 }
    override fun equals(other: Any?): Boolean {
        val key = other as ObjectArrayDistinctKey
        trace.add("eq:$value:${key.value}")
        return value == key.value
    }
}

@OptIn(ExperimentalStdlibApi::class)
private fun escapeObjectArrayDistinctBy(values: Array<Int>): Int {
    values.allDistinctBy { x -> if (x > 0) return x; x }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseObjectArrayDistinctQuantifiers() {
    for (values in listOf(
        emptyArray<Any?>(), arrayOf<Any?>(null), arrayOf<Any?>(null, null),
        arrayOf<Any?>("a", null, "b"), arrayOf<Any?>("a", "b", "a", "c"),
        arrayOf<Any?>(Double.NaN, Double.NaN), arrayOf<Any?>(-0.0, 0.0),
        arrayOf<Any?>(Float.NaN, Float.NaN), arrayOf<Any?>(-0.0f, 0.0f)
    )) {
        val projected: Array<out Any?> = values
        println(projected.allDistinct())
    }
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb"), arrayOf<String?>("a", "b", "cc"))) {
        val trace = mutableListOf<String?>()
        println("${values.allDistinctBy(selector = { x -> trace.add(x); x?.length })}:$trace")
    }
    val trace = mutableListOf<String>()
    val keys = arrayOf(ObjectArrayDistinctKey("a", trace), ObjectArrayDistinctKey("b", trace), ObjectArrayDistinctKey("a", trace), ObjectArrayDistinctKey("c", trace))
    println("${keys.allDistinct()}:$trace")
    val values = arrayOf("a", "bb", "ccc")
    trace.clear()
    println("${values.allDistinctBy { x -> trace.add(x); if (x == "a") values[1] = "changed"; x.length }}:$trace:${values.toList()}")
    trace.clear()
    try { values.allDistinctBy { x -> trace.add(x); if (x == "changed") throw IllegalStateException("stop"); x.length } }
    catch (e: IllegalStateException) { println("${e.message}:$trace") }
    println(escapeObjectArrayDistinctBy(arrayOf(-1, 4, 8)))
}

private fun case_list_zip() {
    // Basic zip
    val a = listOf(1, 2, 3)
    val b = listOf("a", "b", "c")
    println(a.zip(b))

    // Different lengths (shorter truncates)
    val short = listOf(1, 2)
    val long = listOf("x", "y", "z", "w")
    println(short.zip(long))
    println(long.zip(short))

    // Single element zip
    println(listOf(42).zip(listOf("hello")))

    // Pair access
    val pairs = listOf(1, 2, 3).zip(listOf("a", "b", "c"))
    for (p in pairs) {
        println("${p.first} -> ${p.second}")
    }
}

private open class IterableSortedSelectorBase(val score: Int) : Comparable<IterableSortedSelectorBase> {
    override fun compareTo(other: IterableSortedSelectorBase): Int = score.compareTo(other.score)
}
private class IterableSortedSelectorKey(score: Int) : IterableSortedSelectorBase(score)

private fun sortedSelectorTrace(values: Array<String?>, trace: MutableList<String>): Iterable<String?> =
    object : Iterable<String?> {
        override fun iterator(): Iterator<String?> {
            trace.add("iterator")
            return object : Iterator<String?> {
                private var index = 0
                override fun hasNext(): Boolean { trace.add("has:$index"); return index < values.size }
                override fun next(): String? { trace.add("pull:$index"); return values[index++] }
            }
        }
    }

private inline fun chooseIterableSortedSelector(descending: Boolean, values: Iterable<String?>, selector: (String?) -> IterableSortedSelectorKey?): Boolean =
    if (descending) values.isSortedByDescending<String?, IterableSortedSelectorKey>(selector = selector)
    else values.isSortedBy<String?, IterableSortedSelectorKey>(selector = selector)

private fun escapeIterableSortedBy(values: Iterable<Int>): Int {
    values.isSortedBy { x -> if (x > 0) return x; x }
    return -1
}
private fun escapeIterableSortedByDescending(values: Iterable<Int>): Int {
    values.isSortedByDescending { x -> if (x > 0) return x; x }
    return -1
}

private fun caseIterableSortedSelectors() {
    for (descending in listOf(false, true)) {
        for (values in listOf(
            emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>(null, "a", "bb", "cc"),
            arrayOf<String?>("bb", "a", null), arrayOf<String?>("a", "bbb", "bb", "cccc")
        )) {
            val trace = mutableListOf<String>()
            val result = chooseIterableSortedSelector(descending, sortedSelectorTrace(values, trace)) { x -> trace.add("select:$x"); x?.let { IterableSortedSelectorKey(it.length) } }
            println("$result:$trace")
        }
        val values = arrayOf<String?>(if (descending) "aaaa" else "a", "bb", "ccc")
        val trace = mutableListOf<String>()
        val result = chooseIterableSortedSelector(descending, sortedSelectorTrace(values, trace)) { x ->
            trace.add("select:$x")
            values[1] = "changed"
            x?.let { IterableSortedSelectorKey(it.length) }
        }
        println("$result:$trace:${values.toList()}")
        trace.clear()
        val failing = arrayOf<String?>("a", "stop", "c")
        try {
            chooseIterableSortedSelector(descending, sortedSelectorTrace(failing, trace)) { x ->
                trace.add("select:$x")
                if (x == "stop") throw IllegalStateException("stop")
                x?.let { IterableSortedSelectorKey(it.length) }
            }
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    val values = listOf(-1, 4, 8)
    println("${escapeIterableSortedBy(values)}:${escapeIterableSortedByDescending(values)}")
    for (descending in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val source = sortedSelectorTrace(arrayOf<String?>("aa", "b", "ccc"), trace)
        val selector: (String?) -> IterableSortedSelectorBase? = { x ->
            trace.add("select:$x")
            object : IterableSortedSelectorBase(x?.length ?: 0) {
                override fun compareTo(other: IterableSortedSelectorBase): Int {
                    trace.add("compare:$score:${other.score}")
                    error("compare")
                }
            }
        }
        try {
            if (descending) source.isSortedByDescending(selector) else source.isSortedBy(selector)
        } catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
}

private fun case_iterable_sorted_with_comparator() {
    val values = mutableListOf("bb0", "a0", "bb1", "c0")
    val input: Iterable<String> = values
    val order: Comparator<Any> = Comparator { left, right ->
        left.toString()[0].compareTo(right.toString()[0])
    }
    println(input.sortedWith(comparator = order).joinToString(","))
    println(values.joinToString(","))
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
    val inferredKeys: MutableMap<String, String?> =
        nullable.mapKeysTo(transform = { "key:${it.key}" }, destination = mutableMapOf())
    val inferredValues: MutableMap<Int, Int?> = nullable.mapValuesTo(mutableMapOf()) { it.value?.length }
    println(inferredKeys)
    println(inferredValues)
}

private fun escapeObjectArrayFoldIndexed(values: Array<Int>): Int {
    values.foldIndexed(0) { index, acc, x -> if (x > 0) return index * 10 + x; acc + x }
    return -1
}

private fun caseObjectArrayFoldIndexed() {
    for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "b"))) {
        val trace = mutableListOf<String>()
        val projected: Array<out String?> = values
        val result = projected.foldIndexed(null as String?, operation = { i, acc, x ->
            trace.add("$i:$acc:$x")
            "[$acc:$x]"
        })
        println("$result:$trace")
    }
    val values = arrayOf("a", "b", "c")
    val trace = mutableListOf<String>()
    val result = values.foldIndexed("seed") { i, acc, x ->
        trace.add("$i:$x")
        if (i == 0) values[1] = "changed"
        acc + x
    }
    println("$result:$trace:${values.toList()}")
    trace.clear()
    try {
        values.foldIndexed("seed") { i, acc, x ->
            trace.add("$i:$x")
            if (i == 1) throw IllegalStateException("stop")
            acc + x
        }
    } catch (e: IllegalStateException) {
        println("${e.message}:$trace")
    }
    println(escapeObjectArrayFoldIndexed(arrayOf(-1, 4, 8)))
}

private class ArraySortSharedKey(private val trace: MutableList<String>, private val fail: Boolean) : Comparable<ArraySortSharedKey> {
    override fun compareTo(other: ArraySortSharedKey): Int {
        trace.add("compare")
        if (fail) error("compare:shared")
        return 0
    }
}

private fun caseObjectArrayComparatorSort() {
    val comparator = Comparator<CharSequence?> { left, right ->
        (left?.length ?: -1).compareTo(right?.length ?: -1)
    }
    for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("bbbb", "a", "cc", "b", null, "aa"), arrayOf<String?>("b", "a"), arrayOf<String?>("a", "b"))) {
        val result = source.sortedWith(comparator)
        if (source.isNotEmpty()) source[0] = "changed"
        println("$result:${source.contentToString()}")
        val writable = result as MutableList<String?>
        if (writable.isNotEmpty()) {
            writable[0] = "set"
            println("set:$writable")
        }
        try {
            writable.add("extra")
            println("add:$writable")
        } catch (_: UnsupportedOperationException) {
            println("fixed:add")
        }
    }
    val source = arrayOf("bbb", "a", "cc", "d")
    val ordered = source.sortedWith(Comparator<CharSequence> { left, right ->
        source[3] = "changed"
        left.length.compareTo(right.length)
    })
    println("$ordered:${source.contentToString()}")
    val failure = arrayOf("a", "bb", "c")
    try {
        failure.sortedWith(Comparator<CharSequence> { _, _ -> throw IllegalStateException("compare:stop") })
    } catch (e: IllegalStateException) {
        println("${e.message}:${failure.contentToString()}")
    }
    for (fail in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val key = ArraySortSharedKey(trace, fail)
        val values = arrayOf("b", "a")
        try {
            values.sortBy { value ->
                trace.add("select:$value")
                key
            }
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println("${values.contentToString()}:$trace")
    }
    for (input in listOf(emptyArray<String?>(), arrayOf<String?>("b", null, "aa", "cc"))) {
        val trace = mutableListOf<String>()
        val sorted = input.sortedByDescending { value ->
            trace.add("select:$value")
            value?.length
        }
        if (input.isNotEmpty()) input[0] = "changed"
        println("$sorted:$trace:${input.contentToString()}")
        val writable = sorted as MutableList<String?>
        if (writable.isNotEmpty()) {
            writable[0] = "set"
            println("set:$writable:${input.contentToString()}")
            try {
                writable.removeAt(0)
                println("remove:$writable")
            } catch (_: UnsupportedOperationException) {
                println("fixed:remove")
            }
        }
        try {
            writable.add("extra")
            println("add:$writable")
        } catch (_: UnsupportedOperationException) {
            println("fixed:add")
        }
    }
    val descendingTrace = mutableListOf<String>()
    val descendingKey = ArraySortSharedKey(descendingTrace, true)
    try {
        arrayOf("b", "a").sortedByDescending { value ->
            descendingTrace.add("select:$value")
            descendingKey
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(descendingTrace)
}

private fun case_list_sort_by_nullable_stable_keys() {
    val keys = mutableListOf("bad", "22", "2", "1", "xx", "02")
    val selector: (String) -> Int? = { it.toIntOrNull() }
    keys.sortBy(selector = selector)
    println(keys.joinToString(","))
    keys.sortByDescending(selector = selector)
    println(keys.joinToString(","))
    val one = mutableListOf("one")
    var calls = 0
    one.sortBy { _: String -> calls += 1; 42 }
    one.sortByDescending { _: String -> calls += 1; 42 }
    println(calls)
    for (sizes in listOf(listOf(2, 1), listOf(2, 2), listOf(2, -1))) {
        val trace = mutableListOf<String>()
        val backing = mutableListOf("b", "a")
        var reads = 0
        val observed: MutableList<String> = object : MutableList<String> by backing {
            override val size: Int
                get() {
                    val read = reads++
                    trace.add("size")
                    val reported = if (read < sizes.size) sizes[read] else backing.size
                    if (reported < 0) error("size failed")
                    return reported
                }
        }
        val shared = ArraySortSharedKey(trace, false)
        try {
            observed.sortByDescending { value ->
                trace.add("select:$value")
                shared
            }
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println("$backing:$trace")
    }

    val unsorted = mutableListOf("bad", "22", "2", "1", "xx", "02")
    val iterable: Iterable<String> = unsorted
    println(iterable.sortedBy(selector = selector).joinToString(","))
    println(iterable.sortedByDescending(selector = selector).joinToString(","))
    println(unsorted.joinToString(","))
    for (sizes in listOf(listOf(1, 2), listOf(2, 1), listOf(2, 2), listOf(2, -1))) {
        val trace = mutableListOf<String>()
        val backing = mutableListOf("b", "a")
        var reads = 0
        val observed: MutableList<String> = object : MutableList<String> by backing {
            override val size: Int
                get() {
                    val read = reads++
                    trace.add("size")
                    val reported = if (read < sizes.size) sizes[read] else backing.size
                    if (reported < 0) error("size failed")
                    return reported
                }
        }
        val shared = ArraySortSharedKey(trace, false)
        try {
            observed.sortBy { value ->
                trace.add("select:$value")
                shared
            }
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println("$backing:$trace")
    }
}

private fun caseBoxedArrayNumericAggregates() {
    val bytes: Array<out Byte> = arrayOf<Byte>(-128, 1, 127)
    val shorts: Array<out Short> = arrayOf<Short>(-32768, 1, 32767)
    val ints: Array<out Int> = arrayOf(Int.MAX_VALUE, 1, -1)
    val longs: Array<out Long> = arrayOf(Long.MAX_VALUE, 1L, 1L)
    val floats: Array<out Float> = arrayOf(Float.MAX_VALUE, Float.MAX_VALUE, -1f)
    val doubles: Array<out Double> = arrayOf(-0.0, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY)
    println("${bytes.sum()}:${bytes.average()}")
    println("${shorts.sum()}:${shorts.average()}")
    println("${ints.sum()}:${ints.average()}")
    println("${longs.sum()}:${longs.average()}")
    println("${floats.sum()}:${floats.average()}")
    println("${doubles.sum()}:${doubles.average()}")
    val emptyBytes = emptyArray<Byte>()
    val emptyShorts = emptyArray<Short>()
    val emptyInts = emptyArray<Int>()
    val emptyLongs = emptyArray<Long>()
    val emptyFloats = emptyArray<Float>()
    val emptyDoubles = emptyArray<Double>()
    println("${emptyBytes.sum()}:${emptyBytes.average()}")
    println("${emptyShorts.sum()}:${emptyShorts.average()}")
    println("${emptyInts.sum()}:${emptyInts.average()}")
    println("${emptyLongs.sum()}:${emptyLongs.average()}")
    println("${emptyFloats.sum()}:${emptyFloats.average()}")
    println("${emptyDoubles.sum()}:${emptyDoubles.average()}")
    val negativeZero = arrayOf(-0.0)
    println("${negativeZero.sum().toBits()}:${negativeZero.average().toBits()}")
}

private fun caseGroupingAggregate() {
    val grouping = listOf("apple", "banana", "avocado", "blueberry", "cherry")
        .groupingBy { it.substring(0, 1) }

    val totals = grouping.aggregate { _, accumulator: Int?, element, first ->
        if (first) element.length else accumulator!! + element.length
    }
    println(totals)

    val destination = mutableMapOf("z" to 1, "a" to 100)
    val returned = grouping.aggregateTo(destination) { _, accumulator: Int?, element, _ ->
        if (accumulator == null) element.length else accumulator + element.length
    }
    println(returned)
    println(returned === destination)

    val firsts = mutableListOf<String>()
    val joined = grouping.aggregate { key, accumulator: String?, element, first ->
        if (first) firsts.add(key)
        if (accumulator == null) element else "$accumulator+$element"
    }
    println(joined)
    println(firsts)

    val empty = emptyList<String>().groupingBy { it }
        .aggregate { _, acc: Int?, e, _ -> (acc ?: 0) + e.length }
    println(empty)
}

private fun reduceUntilStop(values: List<String>): String {
    values.groupingBy { it.length }.reduceTo(mutableMapOf<Int, String>()) { _, accumulator, element ->
        if (element == "no") return "stopped"
        "$accumulator/$element"
    }
    return "completed"
}

private fun escapeIterableReduce(values: Iterable<Int>): Int {
    values.reduce { acc, value -> if (value > 0) return value; acc + value }
    return -1
}

private fun caseIterableReductions() {
    val values: Iterable<Int> = listOf(2, 3, 4)
    var trace = ""
    val actual: Number = values.reduce<Number, Int> { acc, v -> trace += "$acc:$v;"; acc.toInt() * 10 + v }
    println("reduce=$actual:$trace")
    val nullable: Iterable<Int?> = listOf(null, 2, 3)
    trace = ""
    val reduced = nullable.reduceOrNull { acc, v -> trace += "$acc:$v;"; (acc ?: 0) + (v ?: 0) }
    println("nullable=$reduced:$trace")
    val single: Iterable<Int> = listOf(7)
    val empty: Iterable<Int> = emptyList()
    println("single=${single.reduce { _, _ -> error("unexpected") }}:empty=${empty.reduceOrNull { _, _ -> error("unexpected") }}")
    try { empty.reduce { _, _ -> error("unexpected") } } catch (e: UnsupportedOperationException) { println("error=${e.message}") }
    println("escape=${escapeIterableReduce(listOf(-1, -2, 3, 4))}")
}

private fun caseGroupingReduceTo() {
    val grouping = listOf("apple", "apricot", "banana").groupingBy { it.substring(0, 1) }
    val destination = mutableMapOf("a" to "seed", "z" to "stay")
    val result = grouping.reduceTo(destination) { _, accumulator, element -> "$accumulator/$element" }
    println(result)
    println(result === destination)

    val untouched = emptyList<String>().groupingBy { it }.reduceTo(destination) { _, accumulator, element ->
        "$accumulator/$element"
    }
    println(untouched)

    val nullableDestination: MutableMap<String, String?> = mutableMapOf("a" to null)
    var sawRegisteredNull = false
    val nullableResult = grouping.reduceTo(nullableDestination) { _, accumulator, element ->
        if (accumulator == null) sawRegisteredNull = true
        "${accumulator ?: "null"}/$element"
    }
    println(sawRegisteredNull)
    println(nullableResult)

    val stopped = reduceUntilStop(listOf("go", "no"))
    val completed = reduceUntilStop(listOf("go", "yo"))
    println(stopped)
    println(completed)
}

private class TraceShuffleRandom : kotlin.random.Random() {
    var trace = ""
    override fun nextBits(bitCount: Int): Int = error("unexpected bits")
    override fun nextInt(until: Int): Int {
        trace += "$until;"
        return until / 2
    }
}

private class MutableShuffleObserved(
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

private class MutableShuffleObservedRandom(
    private val traceList: MutableShuffleObserved,
    private val self: Boolean
) : kotlin.random.Random() {
    override fun nextBits(bitCount: Int): Int = error("unexpected bits")
    override fun nextInt(until: Int): Int {
        traceList.trace += "draw$until;"
        return if (self) until - 1 else 0
    }
}

private fun caseIterableShuffledRandom() {
    val source: Iterable<String?> = mutableListOf("a", null, "b", "a", "c")
    val random = TraceShuffleRandom()
    val shuffled = source.shuffled(random = random)
    println("shuffled=$shuffled")
    println("source=$source:${(shuffled as Any) === source}:bounds=${random.trace}")
    val emptyRandom = TraceShuffleRandom()
    val empty: Iterable<String?> = emptyList()
    val single: Iterable<String?> = listOf(null)
    println("empty=${empty.shuffled(emptyRandom)}:single=${single.shuffled(emptyRandom)}:bounds=${emptyRandom.trace}")
    for (mode in 0..2) {
        for (self in listOf(false, true)) {
            val observed = MutableShuffleObserved(listOf(1, null, 3), mode)
            val list: MutableList<Int?> = observed
            try { list.shuffle(MutableShuffleObservedRandom(observed, self)) }
            catch (e: IllegalStateException) { println(e.message) }
            println("${observed.values}:${observed.trace}")
        }
    }
    val seeded = mutableListOf(1, 2, 3, 4, 5)
    seeded.shuffle(kotlin.random.Random(42))
    println(seeded)
}

private fun caseIterableFilterIndexed() {
    for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "b", "c"), arrayOf<String?>("a", "stop", "never"), arrayOf<String?>("a", "b", "c"))) {
        val trace = mutableListOf<String>()
        val mutate = source.size == 3 && source[1] == "b"
        val values = Iterable {
            trace.add("iterator")
            object : Iterator<String?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < source.size
                }
                override fun next(): String? {
                    trace.add("pull:$index")
                    return source[index++]
                }
            }
        }
        try {
            val result = values.filterIndexed { index, value ->
                trace.add("callback:$index:$value")
                if (value == "stop") throw IllegalStateException("stop")
                if (mutate) source[2] = "changed"
                mutate || index % 2 == 0
            }
            if (mutate) source[0] = "after"
            println("$result:$trace")
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    println(escapeIterableFilterIndexed())
}

private fun escapeIterableFilterIndexed(): Int {
    val values: Iterable<String> = listOf("a", "stop", "never")
    values.filterIndexed { index, value ->
        if (value == "stop") return index
        true
    }
    return -1
}

private fun caseMutableCollectionRetainPredicates() {
    val list = mutableListOf<Int?>(1, null, 2, 2, 3)
    val visited = mutableListOf<Int?>()
    println(list.retainAll(predicate = { visited.add(it); it != null && it % 2 == 0 }))
    println(list)
    println(visited)
    println(list.retainAll { true })

    val set: MutableSet<Int> = linkedSetOf(1, 3, 2)
    val keep: (Int) -> Boolean = { it != 3 }
    println(set.retainAll(keep))
    println(set)
    val optional: MutableSet<Int>? = null
    println(optional?.retainAll(predicate = { it > 0 }))
}

private fun caseSequenceRunningReductions() {
    for (indexed in listOf(false, true)) {
        for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", "bb", null), arrayOf("a", "stop", "never"))) {
            val trace = mutableListOf<String>()
            val sequence = Sequence {
                trace.add("iterator")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < source.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return source[index++]
                    }
                }
            }
            val operation: (Int, CharSequence?, String?) -> CharSequence? = { index, accumulator, value ->
                trace.add("callback:${if (indexed) index else 0}:$accumulator:$value")
                if (value == "stop") throw IllegalStateException("stop")
                "$accumulator|$value"
            }
            val result = if (indexed) sequence.runningReduceIndexed<CharSequence?, String?>(operation)
                else sequence.runningReduce<CharSequence?, String?> { accumulator, value -> operation(0, accumulator, value) }
            val iterator = result.iterator()
            println("$indexed:created:$trace")
            try {
                while (iterator.hasNext()) println("${iterator.hasNext()}:${iterator.next()}:$trace")
                println("end:${iterator.hasNext()}:$trace")
            } catch (e: IllegalStateException) {
                println("${e.message}:$trace")
                try {
                    iterator.hasNext()
                } catch (failed: IllegalStateException) {
                    println("${failed.message}:$trace")
                }
            }
            val again = result.iterator()
            try {
                println("again:${again.next()}:$trace")
            } catch (_: NoSuchElementException) {
                println("again:end:$trace")
            }
        }
    }
}

private class MapListObserved(private val source: Map<String, Int?>, private val mode: Int): Map<String, Int?> {
    var trace = ""
    private var sizeReads = 0
    override val size: Int get() {
        trace += "size;"
        if (sizeReads++ > 0 && mode == 4) error("second size")
        if (mode == 1) return 1
        if (mode == 2) return 2
        return source.size
    }
    override val entries: Set<Map.Entry<String, Int?>> get() {
        trace += "entries;"
        return object: AbstractSet<Map.Entry<String, Int?>>() {
            override val size: Int get() = source.entries.size
            override fun iterator(): Iterator<Map.Entry<String, Int?>> {
                trace += "iterator;"
                val delegate = source.entries.iterator()
                var hasReads = 0
                return object: Iterator<Map.Entry<String, Int?>> {
                    override fun hasNext(): Boolean {
                        trace += "has;"
                        if (hasReads++ > 0 && mode == 3) error("second has")
                        return delegate.hasNext()
                    }
                    override fun next(): Map.Entry<String, Int?> {
                        trace += "next;"
                        return delegate.next()
                    }
                }
            }
        }
    }
    override val keys: Set<String> get() = source.keys
    override val values: Collection<Int?> get() = source.values
    override fun get(key: String): Int? = source[key]
    override fun isEmpty(): Boolean = source.isEmpty()
    override fun containsKey(key: String): Boolean = source.containsKey(key)
    override fun containsValue(value: Int?): Boolean = source.containsValue(value)
}

private fun caseMapEntryToPair() {
    for (mode in 0..4) {
        val data: Map<String, Int?> = when (mode) {
            1, 4 -> linkedMapOf("a" to null, "b" to 2)
            2 -> emptyMap()
            else -> mapOf("a" to null)
        }
        val observed = MapListObserved(data, mode)
        val source: Map<String, Int?> = observed
        try { println(source.toList()) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
    }
    val values = linkedMapOf("a" to 1, "b" to 2)
    for (entry in values.entries) {
        val item = entry.toPair()
        println(item)
    }
    val pair: Pair<String, Int> = values.entries.first().toPair()
    val rendered = pair.first + pair.second
    println(rendered)
    val nullable = mapOf<String?, Int?>(Pair(null, null))
    val nullablePair = nullable.entries.first().toPair()
    println(nullablePair)
    val mutable = mutableMapOf("x" to 10)
    val entry = mutable.entries.first()
    entry.setValue(11)
    val modified = entry.toPair()
    println(modified)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedEndpointNonLocal(values: UIntArray): String {
    values.first(predicate = { if (it == UInt.MAX_VALUE) return "first"; false })
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun unsignedEndpointCases() {
    val bytes = ubyteArrayOf(0u, 1u, UByte.MAX_VALUE)
    val shorts = ushortArrayOf(0u, 1u, UShort.MAX_VALUE)
    val ints = uintArrayOf(0u, 1u, UInt.MAX_VALUE)
    val longs = ulongArrayOf(0uL, 1uL, ULong.MAX_VALUE)
    println("${bytes.first { it > 0u }}:${bytes.last { it < 2u }}:${bytes.firstOrNull { false }}:${bytes.lastOrNull { false }}")
    println("${shorts.first { it > 0u }}:${shorts.last { it < 2u }}:${shorts.firstOrNull { false }}:${shorts.lastOrNull { false }}")
    println("${ints.first { it > 0u }}:${ints.last { it < 2u }}:${ints.firstOrNull { false }}:${ints.lastOrNull { false }}")
    println("${longs.first { it > 0uL }}:${longs.last { it < 2uL }}:${longs.firstOrNull { false }}:${longs.lastOrNull { false }}")
    println("${bytes.first()}:${bytes.last()}")
    println("${shorts.first()}:${shorts.last()}")
    println("${ints.first()}:${ints.last()}")
    println("${longs.first()}:${longs.last()}")
    try {
        println(ubyteArrayOf().first())
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        println(ulongArrayOf().last())
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    val nullable: UShortArray? = null
    println(nullable?.first())
    println("${bytes.firstOrNull()}:${bytes.lastOrNull()}:${ubyteArrayOf().firstOrNull()}")
    println("${shorts.firstOrNull()}:${shorts.lastOrNull()}:${ushortArrayOf().lastOrNull()}")
    println("${ints.firstOrNull()}:${ints.lastOrNull()}:${uintArrayOf().firstOrNull()}")
    println("${longs.firstOrNull()}:${longs.lastOrNull()}:${ulongArrayOf().lastOrNull()}")
    val front = mutableListOf<UInt>()
    val back = mutableListOf<UInt>()
    println(ints.firstOrNull { front.add(it); it == 1u })
    println(ints.lastOrNull(predicate = { back.add(it); it == 1u }))
    println(front)
    println(back)
    println(unsignedEndpointNonLocal(ints))
    try {
        println(uintArrayOf().first { true })
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        println(longs.last { false })
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

private fun caseOrdinaryArrayGetOrNull() {
    val ref: Array<out String?> = arrayOf("a", null, "c")
    println(ref.getOrNull(0))
    println(ref.getOrNull(1))
    println(ref.getOrNull(-1))
    println(ref.getOrNull(Int.MAX_VALUE))
    println(genericArrayGetOrNull(ref, 2))
    println(emptyArray<Int>().getOrNull(0))
    val bytes = byteArrayOf(-128, 127)
    println(bytes.getOrNull(0))
    println(bytes.getOrNull(1))
    println(bytes.getOrNull(2))
    val shorts = shortArrayOf(-32768, 32767)
    println(shorts.getOrNull(0))
    println(shorts.getOrNull(-1))
    val ints = intArrayOf(Int.MIN_VALUE, Int.MAX_VALUE)
    println(ints.getOrNull(0))
    println(ints.getOrNull(1))
    println(ints.getOrNull(Int.MIN_VALUE))
    val longs = longArrayOf(Long.MIN_VALUE, Long.MAX_VALUE)
    println(longs.getOrNull(0))
    println(longs.getOrNull(1))
    println(longs.getOrNull(Int.MAX_VALUE))
    val floats = floatArrayOf(-0.0f, 1.5f)
    println(floats.getOrNull(0)?.toBits())
    println(floats.getOrNull(1))
    println(floats.getOrNull(-1))
    val doubles = doubleArrayOf(-0.0, 2.5)
    println(doubles.getOrNull(0)?.toBits())
    println(doubles.getOrNull(1))
    println(doubles.getOrNull(2))
    val booleans = booleanArrayOf(false, true)
    println(booleans.getOrNull(0))
    println(booleans.getOrNull(1))
    println(booleans.getOrNull(2))
    val chars = charArrayOf('A', 'あ')
    println(chars.getOrNull(0))
    println(chars.getOrNull(1))
    println(chars.getOrNull(2))
    val missing: IntArray? = null
    val present: IntArray? = intArrayOf(9)
    println(missing?.getOrNull(0))
    println(present?.getOrNull(0))
    println(present?.getOrNull(1))
    println(intArrayOf().getOrNull(0))
}
private fun <T> genericArrayGetOrNull(values: Array<out T>, index: Int): T? = values.getOrNull(index)

private fun lastPositiveArrayIndexEscape(values: Array<Int>): Int {
    values.indexOfLast { if (it > 0) return it; false }
    return -1
}

private fun caseArrayIndexOfLast() {
    val values: Array<out String?> = arrayOf("a", null, "b", null, "c")
    val trace = mutableListOf<String?>()
    println(values.indexOfLast(predicate = { trace.add(it); it == null }))
    println(trace)
    trace.clear()
    println(values.indexOfLast { trace.add(it); false })
    println(trace)
    println(emptyArray<String>().indexOfLast { error("unexpected") })
    val mutable = arrayOf(1, 2, 3)
    println(mutable.indexOfLast { if (it == 3) mutable[1] = 9; it == 9 })
    println(mutable.toList())
    trace.clear()
    try {
        values.indexOfLast { trace.add(it); if (it == null) error("stop"); false }
    } catch (e: IllegalStateException) { println("$trace:${e.message}") }
    println(lastPositiveArrayIndexEscape(arrayOf(4, 8, -1)))
}

private fun caseOrdinaryArrayGetOrElse() {
    var calls = 0
    val refs: Array<out String?> = arrayOf("ok", null)
    println(refs.getOrElse(0) { calls++; "bad" })
    println(refs.getOrElse(1) { calls++; "bad" })
    println(refs.getOrElse(-1) { calls++; "fallback $it" })
    println(refs.elementAtOrElse(Int.MAX_VALUE) { calls++; "index $it" })
    println(calls)
    val bytes = byteArrayOf(-128)
    println(bytes.getOrElse(0) { 1 })
    println(bytes.elementAtOrElse(-1) { 127 })
    val shorts = shortArrayOf(-32768)
    println(shorts.getOrElse(0) { 1 })
    println(shorts.elementAtOrElse(2) { 32767 })
    val ints = intArrayOf(Int.MIN_VALUE)
    println(ints.getOrElse(0) { 0 })
    println(ints.elementAtOrElse(1) { Int.MAX_VALUE })
    val longs = longArrayOf(Long.MIN_VALUE)
    println(longs.getOrElse(0) { 0L })
    println(longs.elementAtOrElse(-1) { Long.MAX_VALUE })
    val floats = floatArrayOf(-0.0f)
    println(floats.getOrElse(0) { 2.0f }.toBits())
    println(floats.elementAtOrElse(4) { 1.5f })
    val doubles = doubleArrayOf(-0.0)
    println(doubles.getOrElse(0) { 2.0 }.toBits())
    println(doubles.elementAtOrElse(4) { 2.5 })
    val bools = booleanArrayOf(false)
    println(bools.getOrElse(0) { true })
    println(bools.elementAtOrElse(4) { true })
    val chars = charArrayOf('あ')
    println(chars.getOrElse(0) { 'x' })
    println(chars.elementAtOrElse(4) { 'x' })
    println(genericArrayElse(arrayOf("x"), 0) { "bad" })
    println(genericArrayElse(emptyArray<String>(), 5) { "empty $it" })
    println(nonLocalArrayElse())
    println(nonLocalArrayElementElse())
    println(makeArrayElseReceiver().getOrElse(makeArrayElseIndex()) { println("default $it"); 8 })
    val missing: IntArray? = null
    val present: IntArray? = intArrayOf(4)
    println(missing?.getOrElse(1) { 7 })
    println(present?.getOrElse(1) { 7 })
}
private fun <T> genericArrayElse(values: Array<out T>, index: Int, defaultValue: (Int) -> T): T = values.getOrElse(index, defaultValue)
private fun nonLocalArrayElse(): String {
    arrayOf("x").getOrElse(3) { return "nonlocal generic $it" }
    return "wrong"
}
private fun nonLocalArrayElementElse(): Int {
    intArrayOf(1).elementAtOrElse(3) { return it * 10 }
    return -1
}
private fun makeArrayElseReceiver(): IntArray { println("receiver"); return intArrayOf(1) }
private fun makeArrayElseIndex(): Int { println("index"); return 3 }

private fun caseMapPlusPairCollections() {
    val original = linkedMapOf<Int, String?>(2 to null, 7 to "old")
    val projected: Map<out Number, String?> = original
    val iterable: Map<Number, String?> =
        projected.plus(pairs = listOf(7 to "new", 11 to "early", 11 to "late"))
    val array = projected.plus(pairs = arrayOf<Pair<Number, String?>>(7 to null, 11 to "array"))
    val sequence = projected.plus(pairs = sequenceOf<Pair<Number, String?>>(7 to "sequence", 11 to null))
    original.put(2, "changed")
    println(iterable.entries.map { "${it.key}:${it.value}" })
    println(array.entries.map { "${it.key}:${it.value}" })
    println(sequence.entries.map { "${it.key}:${it.value}" })
    println(original.entries.map { "${it.key}:${it.value}" })

    val empty = emptyMap<Int, String?>()
    println(empty.plus(pairs = emptyList<Pair<Int, String?>>()))
    println(empty.plus(pairs = arrayOf(7 to "only")))
    println(empty.plus(pairs = sequenceOf(7 to "only")))
    println(empty.plus(pairs = emptySequence<Pair<Int, String?>>()))
}

private class ArraySortedKey(val label: String, val rank: Int) {
    override fun toString(): String = label
}

private fun caseArraySortedSets() {
    val source: Array<out Int> = arrayOf(3, 1, 3, 2)
    val natural = source.toSortedSet()
    println("natural=$natural:${natural.first()}:${natural.last()}:${source.toList()}")
    val first = ArraySortedKey("first", 2)
    val second = ArraySortedKey("second", 2)
    val low = ArraySortedKey("low", 1)
    val order: Comparator<Any> = Comparator { a, b -> (b as ArraySortedKey).rank.compareTo((a as ArraySortedKey).rank) }
    val values: Array<out ArraySortedKey> = arrayOf(first, second, low)
    val sorted = values.toSortedSet(comparator = order)
    println("comparator=$sorted:${sorted.first() === first}:${sorted.comparator() === order}")
    println("empty=${emptyArray<Int>().toSortedSet()}")
}

private class SliceArrayTraceIndices(
    private val reportedSize: Int,
    private val trace: MutableList<String>,
    private val source: Array<String?>,
    private val indices: List<Int>
) : Collection<Int> {
    override val size: Int get() {
        trace.add("size")
        return reportedSize
    }
    override fun isEmpty(): Boolean = reportedSize == 0
    override fun contains(element: Int): Boolean = indices.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = indices.containsAll(elements)
    override fun iterator(): Iterator<Int> {
        trace.add("iterator")
        return object : Iterator<Int> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("has:$index")
                return index < indices.size
            }
            override fun next(): Int {
                trace.add("pull:$index")
                if (index == 1) source[0] = "changed"
                return indices[index++]
            }
        }
    }
}

private fun caseArraySliceArrayCollection() {
    for (mode in 0..6) {
        val source: Array<String?> = arrayOf("a", null, "c")
        val trace = mutableListOf<String>()
        val indices = when (mode) {
            0 -> SliceArrayTraceIndices(0, trace, source, emptyList())
            1 -> SliceArrayTraceIndices(3, trace, source, listOf(2, 0, 1))
            2 -> SliceArrayTraceIndices(5, trace, source, listOf(1))
            3 -> SliceArrayTraceIndices(1, trace, source, listOf(1, 0))
            4 -> SliceArrayTraceIndices(1, trace, source, listOf(4))
            5 -> SliceArrayTraceIndices(-1, trace, source, emptyList())
            else -> SliceArrayTraceIndices(2, trace, source, listOf(0, 0))
        }
        try {
            val result = source.sliceArray(indices)
            println("$mode:${result.toList()}:${result.javaClass.name}:$trace:${source.toList()}")
        } catch (_: IndexOutOfBoundsException) {
            println("$mode:ArrayIndexOutOfBoundsException:$trace:${source.toList()}")
        } catch (_: NegativeArraySizeException) {
            println("$mode:NegativeArraySizeException:$trace:${source.toList()}")
        }
    }
    val numbers: Array<Number> = arrayOf(1, 2L)
    val selected = numbers.sliceArray(listOf(1, 0))
    println("${selected.toList()}:${selected.javaClass.name}")
}

private fun caseJvmArrayComponents() {
    val refs = arrayOf<String?>("a", null, "c", "d", "e")
    println(listOf(refs.component1(), refs.component2(), refs.component3(), refs.component4(), refs.component5()))
    val (refs1, refs2, refs3, refs4, refs5) = refs
    println(listOf(refs1, refs2, refs3, refs4, refs5))
    val bytes = byteArrayOf(1,2,3,4,5)
    println(listOf(bytes.component1(), bytes.component2(), bytes.component3(), bytes.component4(), bytes.component5()))
    val (bytes1, bytes2, bytes3, bytes4, bytes5) = bytes
    println(listOf(bytes1, bytes2, bytes3, bytes4, bytes5))
    val shorts = shortArrayOf(6,7,8,9,10)
    println(listOf(shorts.component1(), shorts.component2(), shorts.component3(), shorts.component4(), shorts.component5()))
    val (shorts1, shorts2, shorts3, shorts4, shorts5) = shorts
    println(listOf(shorts1, shorts2, shorts3, shorts4, shorts5))
    val ints = intArrayOf(11,12,13,14,15)
    println(listOf(ints.component1(), ints.component2(), ints.component3(), ints.component4(), ints.component5()))
    val (ints1, ints2, ints3, ints4, ints5) = ints
    println(listOf(ints1, ints2, ints3, ints4, ints5))
    val longs = longArrayOf(4294967296L, 2L,3L,4L,5L)
    println(listOf(longs.component1(), longs.component2(), longs.component3(), longs.component4(), longs.component5()))
    val (longs1, longs2, longs3, longs4, longs5) = longs
    println(listOf(longs1, longs2, longs3, longs4, longs5))
    val floats = floatArrayOf(1f,2.5f,3f,4f,5f)
    println(listOf(floats.component1(), floats.component2(), floats.component3(), floats.component4(), floats.component5()))
    val (floats1, floats2, floats3, floats4, floats5) = floats
    println(listOf(floats1, floats2, floats3, floats4, floats5))
    val doubles = doubleArrayOf(1.0,2.25,3.0,4.0,5.0)
    println(listOf(doubles.component1(), doubles.component2(), doubles.component3(), doubles.component4(), doubles.component5()))
    val (doubles1, doubles2, doubles3, doubles4, doubles5) = doubles
    println(listOf(doubles1, doubles2, doubles3, doubles4, doubles5))
    val bools = booleanArrayOf(true,false,true,false,true)
    println(listOf(bools.component1(), bools.component2(), bools.component3(), bools.component4(), bools.component5()))
    val (bools1, bools2, bools3, bools4, bools5) = bools
    println(listOf(bools1, bools2, bools3, bools4, bools5))
    val chars = charArrayOf('a','b','c','d','e')
    println(listOf(chars.component1(), chars.component2(), chars.component3(), chars.component4(), chars.component5()))
    val (chars1, chars2, chars3, chars4, chars5) = chars
    println(listOf(chars1, chars2, chars3, chars4, chars5))
}

// JVM's shared operator facade is tested here without changing the existing
// Native lane's coverage. Native live Array/Iterable subtraction is separate.
private fun <T> tracedSequenceFlatDestination(values: Array<T>, label: String, trace: MutableList<String>): Sequence<T> =
    Sequence {
        trace.add("$label:iterator")
        object : Iterator<T> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("$label:has:$index")
                return index < values.size
            }
            override fun next(): T {
                trace.add("$label:pull:$index")
                return values[index++]
            }
        }
    }

private fun caseSequenceFlatMapSequenceDestination() {
    for (source in listOf(emptyArray<String?>(), arrayOf("a", "empty", "b"), arrayOf("a", "stop", "never"), arrayOf(null, "a"))) {
        val trace = mutableListOf<String>()
        val destination = mutableListOf<Any?>("prefix")
        try {
            val transform: (String?) -> Sequence<String?> = {
                trace.add("transform:$it")
                if (it == "stop") throw IllegalStateException("transform:stop")
                tracedSequenceFlatDestination(if (it == "empty") emptyArray() else arrayOf(it, it), "$it", trace)
            }
            val result = tracedSequenceFlatDestination(source, "outer", trace).flatMapTo(destination, transform)
            println("${result === destination}:$result:$trace")
        } catch (e: IllegalStateException) {
            println("${e.message}:$destination:$trace")
        }
    }
    val trace = mutableListOf<String>()
    val set = linkedSetOf<Any>()
    val transform: (String) -> Sequence<String> = { tracedSequenceFlatDestination(arrayOf(it, it), "inner", trace) }
    val result = tracedSequenceFlatDestination(arrayOf("a", "b", "a"), "outer", trace).flatMapTo(set, transform)
    println("${result === set}:$result:$trace")
    val escape = mutableListOf<Any>()
    println("${escapeSequenceFlatDestination(escape)}:$escape")
}

private fun escapeSequenceFlatDestination(destination: MutableList<Any>): String {
    sequenceOf("a", "stop", "never").flatMapTo(destination) {
        if (it == "stop") return it
        sequenceOf(it, it)
    }
    return "miss"
}

private class SequenceJoinTraceBuffer(private val trace: MutableList<String>) : Appendable {
    override fun append(value: CharSequence?): Appendable {
        val text = if (value == null) "<null>" else if (value is StringBuilder) "StringBuilder:$value" else "String:$value"
        trace.add("text:$text")
        return this
    }
    override fun append(value: Char): Appendable {
        trace.add("char:$value")
        return this
    }
    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        trace.add("slice:$value:$startIndex:$endIndex")
        return this
    }
}

private fun sequenceJoinTraced(trace: MutableList<String>, values: Array<Any?>): Sequence<Any?> =
    object : Sequence<Any?> {
        override fun iterator(): Iterator<Any?> {
            trace.add("iterator")
            return object : Iterator<Any?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < values.size
                }
                override fun next(): Any? {
                    trace.add("pull:$index")
                    return values[index++]
                }
            }
        }
    }

private fun caseSequenceSharedJoinTo() {
    for (limit in listOf(-1, 0, 1, 3, 4)) for (transformed in listOf(false, true)) {
        val trace = mutableListOf<String>()
        val buffer = SequenceJoinTraceBuffer(trace)
        val transform: ((Any?) -> CharSequence)? = if (transformed) { value ->
            trace.add("transform:$value")
            StringBuilder("($value)")
        } else null
        val result = sequenceJoinTraced(trace, arrayOf<Any?>(StringBuilder("a"), 'b', null, 4))
            .joinTo(buffer, StringBuilder("|"), StringBuilder("["), StringBuilder("]"), limit, StringBuilder("..."), transform)
        println("$limit:$transformed:${result === buffer}:$trace")
    }
    val trace = mutableListOf<String>()
    val buffer = SequenceJoinTraceBuffer(trace)
    try {
        sequenceJoinTraced(trace, arrayOf<Any?>("a", "stop", "never")).joinTo(buffer, ",", "[", "]", -1, "...") { value ->
            trace.add("callback:$value")
            if (value == "stop") throw IllegalStateException("stop")
            value.toString()
        }
    } catch (e: IllegalStateException) {
        println("${e.message}:$trace")
    }
    val text = StringBuilder()
    println(sequenceOf(1, 2, 3).joinTo(buffer = text, limit = 1) === text)
    println(text)
}

private fun caseJvmSequenceMinusOperators() {
    val source = sequenceOf<String?>("b", "a", null, "b", "c", null)
    val nullable: String? = null
    println((source - "b").toList())
    println(source.minusElement("b").toList())
    println(source.minus(element = nullable).toList())
    println(source.minusElement(nullable).toList())
    println(source.minus(elements = arrayOf<String?>("b", null)).toList())
    println((source - listOf<String?>("b", null)).toList())
    println((source - sequenceOf<String?>("b", null)).toList())
    println((source - emptyArray<String?>()).toList())
    println((source - emptyList<String?>()).toList())
    println((source - emptySequence<String?>()).toList())
    println(source.toList())
    val replay = sequenceOf(1, 2, 1, 3).minusElement(1)
    println(replay.toList())
    println(replay.toList())
}

private class SequenceMinusRemovalIterable(private val values: MutableList<Int>) : Iterable<Int> {
    var iteratorCalls = 0
    override fun iterator(): Iterator<Int> {
        iteratorCalls++
        return values.iterator()
    }
}
private fun caseSequenceAssociateWithDestination() {
    for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", "bb", "a", null), arrayOf("a", "bb", "stop", "d"))) {
        val trace = mutableListOf<String>()
        val sequence = Sequence {
            trace.add("iterator")
            object : Iterator<String?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < source.size
                }
                override fun next(): String? {
                    trace.add("pull:$index")
                    return source[index++]
                }
            }
        }
        val destination = linkedMapOf<Any?, Any?>()
        destination["existing"] = 17
        trace.clear()
        try {
            val result = sequence.associateWithTo(destination) {
                trace.add("select:$it")
                if (it == "stop") throw IllegalStateException("stop")
                it?.length
            }
            println("${result === destination}:$result:$trace")
        } catch (e: IllegalStateException) {
            println("${e.message}:$destination:$trace")
        }
    }
    val source = arrayOf("a", "bb", "c")
    val trace = mutableListOf<String>()
    val sequence = Sequence {
        trace.add("iterator")
        object : Iterator<String> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("has:$index")
                return index < source.size
            }
            override fun next(): String {
                trace.add("pull:$index")
                return source[index++]
            }
        }
    }
    val destination = linkedMapOf<Any, Any>()
    val result = sequence.associateWithTo(destination) {
        trace.add("select:$it")
        source[2] = "changed"
        it.length
    }
    println("$result:$trace")
    val escape = linkedMapOf<Any, Any>()
    println("${escapeSequenceAssociateWith(escape)}:$escape")
}

private fun escapeSequenceAssociateWith(destination: MutableMap<Any, Any>): String {
    sequenceOf("a", "stop", "c").associateWithTo(destination) {
        if (it == "stop") return it
        it.length
    }
    return "miss"
}

private fun caseJvmSequenceMinusLaziness() {
    var reads = 0
    val source = sequenceOf(1, 2, 3, 1).map { reads++; it }
    val once = source.minusElement(1)
    println("scalar:$reads")
    println("scalar-first:${once.toList()}:$reads")
    println("scalar-replay:${once.toList()}:$reads")
    val array = arrayOf(1)
    val minusArray = source - array
    println("array-create:$reads")
    println(minusArray.toList())
    array[0] = 2
    println(minusArray.toList())
    val list = mutableListOf(1)
    val minusList = source - list
    println(minusList.toList())
    list[0] = 2
    println(minusList.toList())
    val raw = mutableListOf(1)
    val iterable = SequenceMinusRemovalIterable(raw)
    val minusIterable = source - iterable
    println("iterable-create:${iterable.iteratorCalls}")
    println("iterable-first:${minusIterable.toList()}:${iterable.iteratorCalls}")
    raw[0] = 3
    println("iterable-replay:${minusIterable.toList()}:${iterable.iteratorCalls}")
    var removedReads = 0
    val removedValues = mutableListOf(1)
    val removals = removedValues.asSequence().map { removedReads++; it }
    val minusSequence = source - removals
    println("sequence-create:$removedReads")
    println("sequence-first:${minusSequence.toList()}:$removedReads")
    removedValues[0] = 2
    println("sequence-replay:${minusSequence.toList()}:$removedReads")
    val constrained = sequenceOf(1, 2).constrainOnce() - sequenceOf(1)
    println(constrained.toList())
    try { constrained.toList(); println("unexpected") } catch (e: IllegalStateException) { println("once-rejected") }
}

private class SortedSetTrace : Iterable<Int> {
    var steps = 0
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private var index = 0
        override fun hasNext(): Boolean = index < 4
        override fun next(): Int {
            index++
            steps++
            return when (index) {
                1 -> 3
                2 -> 1
                3 -> 3
                else -> 2
            }
        }
    }
}

private class SortedSetKey(val label: String, val rank: Int) {
    override fun toString(): String = label
}

private fun caseIterableSortedSetOverloads() {
    val source = SortedSetTrace()
    val natural: java.util.SortedSet<Int> = source.toSortedSet()
    println("natural=$natural:${source.steps}:${natural.comparator() == null}")
    println("endpoints=${natural.first()}:${natural.last()}")
    val values = listOf(SortedSetKey("first", 2), SortedSetKey("one", 1), SortedSetKey("second", 2))
    val order: Comparator<SortedSetKey> = Comparator { a, b -> b.rank.compareTo(a.rank) }
    val sorted: java.util.SortedSet<SortedSetKey> = values.toSortedSet(comparator = order)
    println("comparator=$sorted:${sorted.comparator() === order}:$values")
    val empty = emptyList<Int>().toSortedSet()
    println("empty=$empty:${empty.isEmpty()}")
    val failing: Comparator<SortedSetKey> = Comparator { a, b ->
        if (a.label == "bad" || b.label == "bad") throw IllegalStateException("compare")
        a.rank.compareTo(b.rank)
    }
    try {
        listOf(SortedSetKey("first", 1), SortedSetKey("bad", 2), SortedSetKey("later", 3)).toSortedSet(failing)
    } catch (e: IllegalStateException) {
        println("throw=${e.message}")
    }
}

private class MutableSetCopyKey(val key: Int, val label: String) {
    override fun hashCode(): Int = key
    override fun equals(other: Any?): Boolean = other is MutableSetCopyKey && other.key == key
    override fun toString(): String = label
}

private class MutableSetCopyObserved(
    private val values: List<MutableSetCopyKey?>,
    private val declaredSize: Int,
    private val failSize: Boolean
) : Collection<MutableSetCopyKey?> {
    var trace = ""
    override val size: Int get() {
        trace += "size;"
        if (failSize) error("size-stop")
        return declaredSize
    }
    override fun isEmpty(): Boolean = values.isEmpty()
    override fun contains(element: MutableSetCopyKey?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<MutableSetCopyKey?>): Boolean = values.containsAll(elements)
    override fun iterator(): Iterator<MutableSetCopyKey?> {
        trace += "iterator;"
        val delegate = values.iterator()
        return object : Iterator<MutableSetCopyKey?> {
            override fun hasNext(): Boolean {
                trace += "has;"
                return delegate.hasNext()
            }
            override fun next(): MutableSetCopyKey? {
                trace += "next;"
                return delegate.next()
            }
        }
    }
}

private fun caseIterableSetAlgebra() {
    val source: Iterable<String?> = listOf("b", null, "a", "b", "c")
    val other: Iterable<String?> = listOf("a", null, "d", "a")
    val empty = emptyList<String?>()
    println(source.intersect(other = other))
    for (mode in 0..3) {
        val rhsCollection = mode % 2 == 0
        val trace = mutableListOf<String>()
        val leftValues = listOf<String?>("x", null, "x", "z")
        val rightValues = listOf<String?>(null, "x")
        val left: Iterable<String?> = object : Iterable<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("left iterator")
                return leftValues.iterator()
            }
        }
        val right: Iterable<String?> = if (rhsCollection) object : Collection<String?> {
            override val size: Int get() { trace.add("right size"); return rightValues.size }
            override fun isEmpty(): Boolean = rightValues.isEmpty()
            override fun contains(element: String?): Boolean {
                trace.add("contains:$element")
                if (mode == 2 && element == null) error("membership")
                return rightValues.contains(element)
            }
            override fun containsAll(elements: Collection<String?>): Boolean = rightValues.containsAll(elements)
            override fun iterator(): Iterator<String?> {
                trace.add("right iterator")
                return rightValues.iterator()
            }
        } else object : Iterable<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("right iterator")
                if (mode == 3) error("right acquisition")
                return rightValues.iterator()
            }
        }
        try { println("${left intersect right}:$trace") }
        catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
    println(source union other)
    println(source subtract other)
    println(source union empty)
    println(empty intersect source)
    println(source subtract source)
    val first = MutableSetCopyKey(1, "first")
    val same = MutableSetCopyKey(1, "same")
    val distinct = MutableSetCopyKey(2, "distinct")
    val rows = listOf(first, same, null, distinct)
    for (observed in listOf(
        MutableSetCopyObserved(rows, rows.size, false),
        MutableSetCopyObserved(rows, -1, false),
        MutableSetCopyObserved(rows, rows.size, true)
    )) {
        val input: Iterable<MutableSetCopyKey?> = observed
        try {
            val result = input.toMutableSet()
            println("$result:${result.first() === first}")
            result.clear()
            println("$rows:${result.isEmpty()}")
        } catch (e: IllegalArgumentException) {
            println("capacity:${e.message}")
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(observed.trace)
    }
    val plain: Iterable<MutableSetCopyKey?> = SearchInput(rows)
    val plainResult = plain.toMutableSet()
    println("$plainResult:${plainResult.first() === first}")
    plainResult.clear()
    println("$rows:${plainResult.isEmpty()}")
}

private fun caseArraySortedWith() {
    val trace = mutableListOf<String>()
    val order = Comparator<String?> { a, b ->
        trace.add("$a:$b")
        when {
            a == b -> 0
            a == null -> -1
            b == null -> 1
            else -> a.compareTo(b)
        }
    }
    val rows = listOf(emptyArray<String?>(), arrayOf<String?>(null),
        arrayOf(null, "a", "a", "b"), arrayOf("b", "a", "c"), arrayOf("a", null, "b"))
    for (row in rows) {
        trace.clear()
        println("${row.isSortedWith(comparator = order)}:$trace")
    }
    trace.clear()
    try {
        arrayOf("a", "x", "b").isSortedWith(Comparator { a, b ->
            trace.add("$a:$b"); throw IllegalStateException("stop")
        })
    } catch (e: IllegalStateException) { println("${e.message}:$trace") }
    val descending = Comparator<Int> { a, b -> b.compareTo(a) }
    val values: Array<out Int> = arrayOf(3, 2, 1)
    println(values.isSortedWith(descending))
}

private fun caseIterableSubtractMembership() {
    for (mode in 0..4) {
        val rhsCollection = mode % 2 == 0
        val trace = mutableListOf<String>()
        val leftValues = listOf<String?>("x", null, "x", "z")
        val rightValues = listOf<String?>(null, "x")
        val left: Iterable<String?> = object : Iterable<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("left iterator")
                return leftValues.iterator()
            }
        }
        val right: Iterable<String?> = if (rhsCollection) object : Collection<String?> {
            override val size: Int get() { trace.add("right size"); return rightValues.size }
            override fun isEmpty(): Boolean = rightValues.isEmpty()
            override fun contains(element: String?): Boolean {
                trace.add("contains:$element")
                if (mode == 2 && element == null) error("membership")
                return if (mode == 4) false else rightValues.contains(element)
            }
            override fun containsAll(elements: Collection<String?>): Boolean = rightValues.containsAll(elements)
            override fun iterator(): Iterator<String?> {
                trace.add("right iterator")
                return rightValues.iterator()
            }
        } else object : Iterable<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("right iterator")
                if (mode == 3) error("right acquisition")
                return rightValues.iterator()
            }
        }
        try { println("${left subtract right}:$trace") }
        catch (e: IllegalStateException) { println("${e.message}:$trace") }
    }
}

private fun caseArraySetAlgebra() {
    val values: Array<out String?> = arrayOf("b", null, "a", "b", "c")
    val other: Iterable<String?> = listOf("c", "d", null, "b", "d")
    println(values.intersect(other = other))
    println(values union other)
    println(values subtract other)
    val empty = emptyArray<String?>()
    println(empty intersect other)
    println(empty union other)
    println(values subtract emptyList<String?>())
    println(values.toList())
}

private class SearchInput<T>(private val values: List<T>) : Iterable<T> {
    override fun iterator(): Iterator<T> = values.iterator()
}

private fun caseIterableIndexedReductions() {
    for (nullable in listOf(false, true)) {
        for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", "bb", null, "c"), arrayOf("a", "stop", "never"))) {
            val trace = mutableListOf<String>()
            val values = Iterable {
                trace.add("iterator")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < source.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return source[index++]
                    }
                }
            }
            val operation: (Int, CharSequence?, String?) -> CharSequence? = { index, accumulator, value ->
                trace.add("callback:$index:$accumulator:$value")
                if (value == "stop") throw IllegalStateException("stop")
                "$accumulator|$value"
            }
            try {
                val result = if (nullable) values.reduceIndexedOrNull<CharSequence?, String?>(operation)
                    else values.reduceIndexed<CharSequence?, String?>(operation)
                println("$nullable:$result:$trace")
            } catch (e: UnsupportedOperationException) {
                println("$nullable:UnsupportedOperationException:${e.message}:$trace")
            } catch (e: IllegalStateException) {
                println("$nullable:IllegalStateException:${e.message}:$trace")
            }
        }
    }
    println(escapeIterableIndexedReduction(false))
    println(escapeIterableIndexedReduction(true))
}

private fun escapeIterableIndexedReduction(nullable: Boolean): Int {
    val input: Iterable<String> = listOf("a", "stop", "never")
    if (nullable) input.reduceIndexedOrNull { index, accumulator, value ->
        if (value == "stop") return index
        accumulator + value
    } else input.reduceIndexed { index, accumulator, value ->
        if (value == "stop") return index
        accumulator + value
    }
    return -1
}

private fun caseSequenceComparatorSortedSet() {
    for (data in listOf(emptyArray<String?>(), arrayOf<String?>("b"), arrayOf("bb", "a", "aa", "c", null), arrayOf("x", "stop", "never"))) {
        val trace = mutableListOf<String>()
        val source = object : Sequence<String?> {
            override fun iterator(): Iterator<String?> {
                trace.add("iterator")
                return object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < data.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return data[index++]
                    }
                }
            }
        }
        val comparator = object : Comparator<CharSequence?> {
            override fun compare(left: CharSequence?, right: CharSequence?): Int {
                trace.add("compare:$left:$right")
                if (left == "stop") throw IllegalStateException("stop")
                return (left?.length ?: -1).compareTo(right?.length ?: -1)
            }
        }
        try {
            val result = source.toSortedSet(comparator = comparator)
            println("$result:$trace:${result.comparator() === comparator}")
            val destination: MutableCollection<String?> = result
            destination.add("long")
            println("$result:$trace")
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
}

private class LastIndexElement(val label: String, private val trace: MutableList<String>) {
    override fun equals(other: Any?): Boolean {
        trace.add("element:$label")
        return false
    }
    override fun hashCode(): Int = label.hashCode()
}
private class LastIndexNeedle(private val trace: MutableList<String>) {
    override fun equals(other: Any?): Boolean {
        val label = if (other is LastIndexElement) other.label else "other"
        trace.add("needle:$label")
        return label == "a"
    }
    override fun hashCode(): Int = 0
}

private fun caseIterableLastIndex() {
    val list: Iterable<String?> = listOf("a", null, "a", "b")
    val onlyIterator: Iterable<String?> = object: Iterable<String?> {
        override fun iterator(): Iterator<String?> = list.iterator()
    }
    for (input in listOf(list, onlyIterator)) {
        println(input.lastIndexOf(element = "a"))
        println(input.lastIndexOf(null))
        println(input.lastIndexOf("missing"))
    }
    val empty: Iterable<Int> = object: Iterable<Int> {
        override fun iterator(): Iterator<Int> = emptyList<Int>().iterator()
    }
    println(empty.lastIndexOf(1))
    val trace = mutableListOf<String>()
    val customList: Iterable<Int> = object: AbstractList<Int>() {
        override val size: Int get() = error("size")
        override fun get(index: Int): Int = error("get")
        override fun iterator(): Iterator<Int> = error("iterator")
        override fun lastIndexOf(element: Int): Int {
            trace.add("list:$element")
            return 17
        }
    }
    println("${customList.lastIndexOf(2)}:$trace")
    trace.clear()
    val values: Iterable<Any?> = object: Iterable<Any?> {
        override fun iterator(): Iterator<Any?> {
            trace.add("iterator")
            return listOf(LastIndexElement("a", trace), LastIndexElement("b", trace), null, LastIndexElement("a", trace)).iterator()
        }
    }
    println("${values.lastIndexOf(LastIndexNeedle(trace))}:$trace")
    trace.clear()
    println("${values.lastIndexOf(null)}:$trace")
}

private fun caseIterableSearch() {
    caseIterableLastIndex()
    val list: List<String?> = listOf("b", null, "a", "b")
    val fromList: Iterable<String?> = list
    val fromIterator: Iterable<String?> = SearchInput(list)
    for (source in listOf(fromList, fromIterator)) {
        println(null in source)
        println(source.contains(element = "missing"))
        println(source.indexOf(element = "b"))
        println(source.indexOf(null))
        println(source.indexOf("missing"))
    }
    println(list.indexOf("b"))
    val directionTrace = mutableListOf<String>()
    val directionalValues: Iterable<Any?> = object : Iterable<Any?> {
        override fun iterator(): Iterator<Any?> {
            directionTrace.add("iterator")
            return listOf(LastIndexElement("b", directionTrace), LastIndexElement("a", directionTrace), null, LastIndexElement("a", directionTrace)).iterator()
        }
    }
    println("${directionalValues.indexOf(LastIndexNeedle(directionTrace))}:$directionTrace")
    directionTrace.clear()
    println("${directionalValues.indexOf(null)}:$directionTrace")
    directionTrace.clear()
    val throwingNeedle = object {
        override fun equals(other: Any?): Boolean {
            directionTrace.add("needle:throw")
            throw IllegalStateException("needle failed")
        }
        override fun hashCode(): Int = 0
    }
    try { println(directionalValues.indexOf(throwingNeedle)) } catch (e: IllegalStateException) { println("${e.message}:$directionTrace") }
    directionTrace.clear()
    val indexedList: Iterable<Any?> = object : AbstractList<Any?>() {
        override val size: Int get() = error("size")
        override fun get(index: Int): Any? = error("get")
        override fun iterator(): Iterator<Any?> = error("iterator")
        override fun indexOf(element: Any?): Int {
            directionTrace.add("member")
            return 23
        }
    }
    println("${indexedList.indexOf(throwingNeedle as Any?)}:$directionTrace")
    directionTrace.clear()
    println("${directionalValues.contains(LastIndexNeedle(directionTrace))}:$directionTrace")
    directionTrace.clear()
    println("${directionalValues.contains(null)}:$directionTrace")
    directionTrace.clear()
    try { println(directionalValues.contains(throwingNeedle)) }
    catch (e: IllegalStateException) { println("${e.message}:$directionTrace") }
    directionTrace.clear()
    val customCollection: Iterable<Any?> = object : AbstractCollection<Any?>() {
        override val size: Int get() = error("size")
        override fun iterator(): Iterator<Any?> = error("iterator")
        override fun contains(element: Any?): Boolean {
            directionTrace.add("collection")
            if (element == null) throw IllegalStateException("collection failed")
            return true
        }
    }
    println("${customCollection.contains(throwingNeedle as Any?)}:$directionTrace")
    directionTrace.clear()
    try { println(customCollection.contains(null)) }
    catch (e: IllegalStateException) { println("${e.message}:$directionTrace") }
}

private fun escapeIterableFlatDestination(values: Iterable<Int>, destination: MutableList<Int>): Int {
    val elements: Iterable<Int> = listOf(-1)
    values.flatMapTo(destination) { if (it > 0) return it; elements }
    return -1
}

private fun caseIterableFlatDestinations() {
    val values: Iterable<Int> = listOf(2, 0, 3)
    val destination = mutableListOf<Any>("seed")
    var trace = ""
    val flatten: (Int) -> Iterable<Int> = { x -> trace += "$x;"; if (x == 0) emptyList() else listOf(x, -x) }
    val flattened = values.flatMapTo(destination, flatten)
    println("iterable=$destination:${flattened === destination}:$trace")
    val unique = linkedSetOf<Any>("seed")
    trace = ""
    val sequenceTransform: (Int) -> Sequence<Int> = { x ->
        trace += "start:$x;"
        Sequence { trace += "iterator:$x;"; if (x == 0) emptyList<Int>().iterator() else listOf(x, x).iterator() }
    }
    val sequence = values.flatMapTo(unique, sequenceTransform)
    println("sequence=$unique:${sequence === unique}:$trace")
    val empty: Iterable<Int> = emptyList()
    println("empty=${empty.flatMapTo(destination, flatten) === destination}:$destination")
    println("inferredIterable=${values.flatMapTo(mutableListOf<Int>()) { listOf(it) }}")
    println("inferredSequence=${values.flatMapTo(mutableListOf<Int>()) { sequenceOf(it) }}")
    val escape = mutableListOf<Int>()
    val escaped = escapeIterableFlatDestination(listOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
    for (fail in listOf(false, true)) {
        val bulk = ObjectArrayFlatMapDestination()
        val items: Iterable<String> = listOf("empty", "bulk", "iter")
        val traced: (String) -> Iterable<Any?> = { name ->
            bulk.trace.add("outer:$name")
            when (name) {
                "empty" -> emptyList()
                "bulk" -> listOf("x", null)
                else -> objectArrayFlatMapToIterator(name, bulk.trace, fail)
            }
        }
        try {
            println("iterable-bulk:${items.flatMapTo(bulk, traced) === bulk}")
        } catch (e: IllegalStateException) {
            println("iterable-bulk:${e.message}")
        }
        println("$bulk:${bulk.trace}")
    }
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

private fun caseCollectionNullableEnds() {
    sharedNullableEndsProbe()
    val list: List<String?> = listOf(null, "middle", "last")
    val asIterable: Iterable<String?> = list
    val onlyIterator: Iterable<String?> = SearchInput(list)
    val noValues: List<String?> = emptyList()
    val single: Iterable<String?> = SearchInput(listOf("single"))
    println(list.firstOrNull())
    println(list.lastOrNull())
    println(asIterable.firstOrNull())
    println(asIterable.lastOrNull())
    println(onlyIterator.firstOrNull())
    println(onlyIterator.lastOrNull())
    println(noValues.firstOrNull())
    println(noValues.lastOrNull())
    println(SearchInput(noValues).firstOrNull())
    println(SearchInput(noValues).lastOrNull())
    println(single.firstOrNull())
    println(single.lastOrNull())
}

private class SequenceKeyGroupByToPutProbe(
    private val fail: Boolean,
    private val backing: MutableMap<Int, MutableList<Int>> = mutableMapOf()
) : MutableMap<Int, MutableList<Int>> by backing {
    val snapshots = mutableListOf<List<Int>>()
    var captured: MutableList<Int>? = null

    override fun put(key: Int, value: MutableList<Int>): MutableList<Int>? {
        snapshots.add(value.toList())
        captured = value
        if (fail) throw IllegalStateException("put-stop")
        value.add(99)
        return backing.put(key, value)
    }
}

private fun escapeIterableGroupDestination(values: Iterable<Int>, destination: MutableMap<Int, MutableList<Int>>): Int {
    values.groupByTo(destination) { if (it > 0) return it; it }
    return -1
}

private fun escapeSequenceValueGroupDestination(destination: MutableMap<Int, MutableList<String>>): Int {
    sequenceOf(1, 2).groupByTo(destination, { it }, { return it })
    return -1
}

private fun caseIterableGroupDestinations() {
    val putProbe = SequenceKeyGroupByToPutProbe(false)
    val putResult = sequenceOf(1, 3).groupByTo(putProbe) { it % 2 }
    println("sequence key put=${putProbe.snapshots}:${putProbe[1]}:${putResult === putProbe}")
    val failingPutProbe = SequenceKeyGroupByToPutProbe(true)
    try {
        sequenceOf(1, 3).groupByTo(failingPutProbe) { it % 2 }
    } catch (error: IllegalStateException) {
        println("${error.message}:${failingPutProbe.snapshots}:${failingPutProbe.captured}")
    }
    val values: Iterable<String?> = listOf("ab", null, "c", "de")
    val bucket = mutableListOf<String?>("seed")
    val destination = linkedMapOf<Any?, MutableList<String?>>(2 to bucket)
    var trace = ""
    val grouped = values.groupByTo(destination) { trace += "$it;"; it?.length }
    println("grouped=$destination:${grouped === destination}:${destination[2] === bucket}:$trace")
    val mapped = linkedMapOf<Any?, MutableList<Any?>>()
    trace = ""
    val transformed = values.groupByTo(mapped, { trace += "k:$it;"; it?.length }, { trace += "v:$it;"; it ?: "empty" })
    println("transformed=$mapped:${transformed === mapped}:$trace")
    val empty = emptyList<String?>()
    println("empty=${empty.groupByTo(destination) { error("unexpected") } === destination}:$destination")
    val escape = linkedMapOf<Int, MutableList<Int>>()
    val escaped = escapeIterableGroupDestination(listOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
    val transformedDestination = mutableMapOf<Int, MutableList<String>>(0 to mutableListOf("seed"))
    val transformTrace = mutableListOf<String>()
    val transformedResult = sequenceOf(1, 2, 3).groupByTo(transformedDestination, { it % 2 }, { value ->
        transformTrace.add("$value:${transformedDestination[value % 2]}")
        "v$value"
    })
    println("sequence groupByTo=$transformedDestination:${transformedResult === transformedDestination}:$transformTrace")
    val failedDestination = mutableMapOf<Int, MutableList<String>>()
    try {
        sequenceOf(1, 2).groupByTo(failedDestination, { it }, { throw IllegalStateException("value-stop") })
    } catch (error: IllegalStateException) {
        println("${error.message}:$failedDestination")
    }
    val escapedDestination = mutableMapOf<Int, MutableList<String>>()
    val escapedValue = escapeSequenceValueGroupDestination(escapedDestination)
    println("sequence escape=$escapedValue:$escapedDestination")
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

private fun caseCollectionRequiredEnds() {
    sharedRequiredEndsProbe()
    val list: List<String?> = listOf(null, "middle", "last")
    val asIterable: Iterable<String?> = list
    val onlyIterator: Iterable<String?> = SearchInput(list)
    val empty: List<String?> = emptyList()
    val emptyIterable: Iterable<String?> = SearchInput(empty)
    println(list.first())
    println(list.last())
    println(asIterable.first())
    println(asIterable.last())
    println(onlyIterator.first())
    println(onlyIterator.last())
    try { println(empty.first()) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(empty.last()) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptyIterable.first()) } catch (e: NoSuchElementException) { println(e.message) }
    try { println(emptyIterable.last()) } catch (e: NoSuchElementException) { println(e.message) }
}

@OptIn(ExperimentalStdlibApi::class)
private fun firstPositiveArrayEquality(values: Array<Int>): Int {
    values.allEqualBy { if (it > 0) return it; it }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private class WithIndexLiveIterable(private val values: MutableList<String?>): Iterable<String?> {
    var iterators = 0
    var hasNexts = 0
    var nexts = 0
    override fun iterator(): Iterator<String?> {
        iterators++
        return object: Iterator<String?> {
            var index = 0
            override fun hasNext(): Boolean { hasNexts++; return index < values.size }
            override fun next(): String? { nexts++; if (index >= values.size) throw NoSuchElementException(); return values[index++] }
        }
    }
}
private fun caseOrdinaryIterableWithIndex() {
    val empty: Iterable<String> = emptyList(); println(empty.withIndex().toList())
    val xs: Iterable<Int> = listOf(4, 7, 4); println(xs.withIndex().toList())
    val mutable = mutableListOf<String?>("x", null)
    val src = WithIndexLiveIterable(mutable); val indexed: Iterable<IndexedValue<String?>> = src.withIndex()
    println("${src.iterators}:${src.hasNexts}:${src.nexts}")
    mutable.add("z")
    val a = indexed.iterator(); val b = indexed.iterator()
    println(a.next()); println(a.hasNext()); println(a.next()); println(b.next()); println(a.next()); println(a.hasNext())
    println("${src.iterators}:${src.hasNexts}:${src.nexts}")
    println(indexed.toList())
    val ys: Iterable<String?> = listOf("a", null); for ((index, value) in ys.withIndex()) println("$index:$value")
}

@OptIn(ExperimentalStdlibApi::class, ExperimentalUnsignedTypes::class)
private fun caseArrayAllEqual() {
    println(emptyArray<String>().allEqual())
    println(arrayOf<String?>(null).allEqual())
    println(arrayOf<String?>(null, null).allEqual())
    println(arrayOf<String?>(null, "x").allEqual())
    println(arrayOf("a", "a").allEqual())
    println(arrayOf(Double.NaN, Double.NaN).allEqual())
    println(arrayOf(0.0, -0.0).allEqual())
    println(emptyArray<String>().allEqualBy { error("unexpected") })
    println(arrayOf<String?>(null).allEqualBy { error("unexpected") })
    val trace = mutableListOf<String>()
    println(arrayOf("a", "b", "cc", "d").allEqualBy(selector = { trace.add(it); it.length }))
    println(trace)
    println(arrayOf("a", "b").allEqualBy { null })
    val mutable = arrayOf(1, 2)
    println(mutable.allEqualBy { if (it == 1) mutable[1] = 1; it })
    println(mutable.toList())
    println(firstPositiveArrayEquality(arrayOf(-1, 4, 8)))
    println(byteArrayOf(1, 3).allEqualBy { it.toInt() % 2 })
    println(shortArrayOf(1, 3).allEqualBy { it.toInt() % 2 })
    println(intArrayOf(1, 3, 2).allEqualBy { it % 2 })
    println(longArrayOf(Long.MIN_VALUE, 0L).allEqualBy { it % 2L })
    println(floatArrayOf(1f, 3f).allEqualBy { it.toInt() % 2 })
    println(doubleArrayOf(1.0, 3.0).allEqualBy { it.toInt() % 2 })
    println(booleanArrayOf(true, false).allEqualBy { null })
    println(charArrayOf('a', 'c').allEqualBy { it.code % 2 })
    println(ubyteArrayOf(1u, 3u).allEqualBy { it.toInt() % 2 })
    println(ushortArrayOf(1u, 3u).allEqualBy { it.toInt() % 2 })
    println(uintArrayOf(1u, 3u).allEqualBy { it % 2u })
    println(ulongArrayOf(1uL, 3uL).allEqualBy { it % 2uL })
    val primitiveTrace = mutableListOf<Int>()
    val primitive = intArrayOf(1, 2, 3)
    println(primitive.allEqualBy { primitiveTrace.add(it); primitive[1] = 1; it % 2 })
    println(primitiveTrace)
    println(intArrayOf().allEqualBy { error("unexpected") })
    println(intArrayOf(1).allEqualBy { error("unexpected") })
}

private class ElementAccessObservedList : AbstractList<String?>() {
    val events = mutableListOf<String>()
    override val size: Int
        get() {
            events.add("size")
            return 2
        }
    override fun get(index: Int): String? {
        events.add("get:$index")
        return when (index) {
            0 -> "first"
            1 -> null
            else -> throw IndexOutOfBoundsException("observed:$index")
        }
    }
}

private fun caseIterableElementAccess() {
    val list: Iterable<String?> = listOf("first", null, "last")
    val iteratorOnly: Iterable<String?> = SearchInput(listOf("first", null, "last"))
    for (source in listOf(list, iteratorOnly)) {
        println(source.elementAt(index = 0))
        println(source.elementAt(index = 1))
        println(source.elementAtOrNull(index = -1))
        println(source.elementAtOrNull(index = 2))
        println(source.elementAtOrNull(index = 8))
        var defaults = 0
        val defaultValue: (Int) -> String? = { defaults += 1; "default:$it" }
        println(source.elementAtOrElse(defaultValue = defaultValue, index = 1))
        println(source.elementAtOrElse(defaultValue = defaultValue, index = -2))
        println(source.elementAtOrElse(8, defaultValue))
        println(defaults)
        try { println(source.elementAt(8)) } catch (_: IndexOutOfBoundsException) { println("out of bounds") }
    }
    val observed = ElementAccessObservedList()
    val asIterable: Iterable<String?> = observed
    for (index in listOf(0, 1, -1, 2)) {
        observed.events.clear()
        try {
            println("value:${asIterable.elementAt(index)}:${observed.events}")
        } catch (e: IndexOutOfBoundsException) {
            println("failure:${e.message}:${observed.events}")
        }
    }
    observed.events.clear()
    println("safe:${asIterable.elementAtOrNull(1)}:${observed.events}")
    observed.events.clear()
    println("default:${asIterable.elementAtOrElse(2) { "default:$it" }}:${observed.events}")
}

private fun escapeIterableFilterDestination(values: Iterable<Int>, destination: MutableList<Int>): Int {
    values.filterTo(destination) { if (it > 0) return it; true }
    return -1
}

private fun caseSequenceIndexedDestinations() {
    for (kind in 0..2) {
        for (source in listOf(emptyArray<String?>(), arrayOf("a", null, "b"), arrayOf("a", "stop", "never"))) {
            val trace = mutableListOf<String>()
            val sequence = Sequence {
                trace.add("iterator")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < source.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return source[index++]
                    }
                }
            }
            val destination = mutableListOf<Any?>("prefix")
            try {
                val transform: (Int, String?) -> String? = { index, value ->
                    trace.add("callback:$index:$value")
                    if (value == "stop") throw IllegalStateException("callback:stop")
                    value
                }
                val result = when (kind) {
                    0 -> sequence.mapIndexedTo(destination, transform)
                    1 -> sequence.filterIndexedTo(destination) { index, value ->
                        transform(index, value)
                        index % 2 == 0
                    }
                    else -> sequence.mapIndexedNotNullTo(destination, transform)
                }
                println("$kind:${result === destination}:$result:$trace")
            } catch (e: IllegalStateException) {
                println("$kind:${e.message}:$destination:$trace")
            }
        }
    }
    for (kind in 0..2) {
        val destination = mutableListOf<Any?>()
        println("${escapeSequenceIndexedDestination(kind, destination)}:$destination")
    }
}

private fun escapeSequenceIndexedDestination(kind: Int, destination: MutableList<Any?>): Int {
    val sequence = sequenceOf("a", "stop", "never")
    when (kind) {
        0 -> sequence.mapIndexedTo(destination) { index, value -> if (value == "stop") return index; value }
        1 -> sequence.filterIndexedTo(destination) { index, value -> if (value == "stop") return index; true }
        else -> sequence.mapIndexedNotNullTo(destination) { index, value -> if (value == "stop") return index; value }
    }
    return -1
}

private fun escapeIterableFilterNotDestination(values: Iterable<Int>, destination: MutableList<Int>): Int {
    values.filterNotTo(destination) { if (it > 0) return it; false }
    return -1
}

private fun caseIterableFilterDestinations() {
    val values: Iterable<Int?> = listOf(3, null, 2, 3)
    val destination = mutableListOf<Any?>(0)
    var trace = ""
    val filtered = values.filterTo(destination) { trace += "$it;"; it != null }
    println("filter=$destination:${filtered === destination}:$trace")
    val unique = linkedSetOf<Any?>(0)
    trace = ""
    val inverse = values.filterNotTo(unique) { trace += "$it;"; it == null }
    println("inverse=$unique:${inverse === unique}:$trace")
    val inverseEscape = mutableListOf<Int>()
    val inverseResult = escapeIterableFilterNotDestination(listOf(-1, 2, 4), inverseEscape)
    println("inverseEscape=$inverseResult:$inverseEscape")
    for (fail in listOf("", "predicate", "add")) {
        val events = mutableListOf<String>()
        val backing = arrayOf<String?>(null, "skip", "old", "tail")
        val input = iterableNaturalSortedTrace(backing, events)
        val stored = mutableListOf<Any?>("seed")
        val output: MutableList<Any?> = object : MutableList<Any?> by stored {
            override fun add(element: Any?): Boolean {
                events.add("add:$element")
                if (fail == "add" && element == "changed") error(fail)
                return stored.add(element)
            }
        }
        try {
            val answer = input.filterNotTo(output) { item ->
                events.add("predicate:$item")
                if (item == null) backing[2] = "changed"
                if (fail == "predicate" && item == "changed") error(fail)
                item == "skip"
            }
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("$stored:$events")
    }
    val indexed = mutableListOf<Any?>()
    trace = ""
    val result = values.filterIndexedTo(indexed) { i, value -> trace += "$i:$value;"; i % 2 == 0 }
    println("indexed=$indexed:${result === indexed}:$trace")
    val empty = emptyList<Int>()
    println("empty=${empty.filterIndexedTo(indexed) { _, _ -> error("unexpected") } === indexed}:$indexed")
    val escape = mutableListOf<Int>()
    val escaped = escapeIterableFilterDestination(listOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
    for (fail in listOf("", "predicate", "add")) {
        val events = mutableListOf<String>()
        val input = iterableNaturalSortedTrace(arrayOf<String?>(null, "skip", "stop", "tail"), events)
        val backing = mutableListOf<Any?>("seed")
        val output: MutableList<Any?> = object : MutableList<Any?> by backing {
            override fun add(element: Any?): Boolean {
                events.add("add:$element")
                if (fail == "add" && element == "stop") error(fail)
                return backing.add(element)
            }
        }
        try {
            val answer = input.filterIndexedTo(output) { index, item ->
                events.add("predicate:$index:$item")
                if (fail == "predicate" && item == "stop") error(fail)
                item != "skip"
            }
            println(answer === output)
        } catch (e: IllegalStateException) { println(e.message) }
        println("$backing:$events")
    }
}

private fun escapeIterableObservation(values: Iterable<Int>): Int {
    values.onEach { if (it > 0) return it }
    return -1
}

private fun escapeMapObservation(values: Map<String, Int>): Int {
    values.onEachIndexed { index, entry -> if (entry.value > 0) return index }
    return -1
}

private fun caseCollectionMapObservation() {
    val values = arrayListOf(-1, 2, 4)
    var trace = ""
    val observed: java.util.ArrayList<Int> = values.onEach { value -> trace += "$value;" }
    println("iterable=$trace:${observed === values}")
    trace = ""
    val indexed: java.util.ArrayList<Int> = values.onEachIndexed { index, value -> trace += "$index:$value;" }
    println("indexed=$trace:${indexed === values}")

    val map = linkedMapOf("n" to -1, "p" to 2, "q" to 4)
    trace = ""
    val seen = map.onEach { entry -> trace += "${entry.key}:${entry.value};" }
    println("map=$trace:${seen === map}")
    trace = ""
    val seenIndexed = map.onEachIndexed { index, entry -> trace += "$index:${entry.key}:${entry.value};" }
    println("mapIndexed=$trace:${seenIndexed === map}")

    trace = ""
    try {
        values.onEach { value ->
            trace += "$value;"
            if (value > 0) throw IllegalStateException("stop")
        }
    } catch (e: IllegalStateException) {
        println("stop=$trace:${e.message}")
    }
    trace = ""
    val empty = arrayListOf<Int>()
    println("empty=${empty.onEachIndexed { _, _ -> trace += "unexpected" } === empty}:${trace.length}")
    println("escape=${escapeIterableObservation(values)}:${escapeMapObservation(map)}")
}

@OptIn(ExperimentalStdlibApi::class)
private fun firstPositiveIterableEquality(values: Iterable<Int>): Int {
    values.allEqualBy { if (it > 0) return it; it }
    return -1
}

@OptIn(ExperimentalStdlibApi::class)
private fun caseIterableAllEqual() {
    println(SearchInput(emptyList<String>()).allEqual())
    println(SearchInput(listOf<String?>(null)).allEqual())
    println(SearchInput(listOf<String?>(null, null)).allEqual())
    println(SearchInput(listOf<String?>(null, "x")).allEqual())
    println(SearchInput(listOf(Double.NaN, Double.NaN)).allEqual())
    println(SearchInput(listOf(0.0, -0.0)).allEqual())
    println(SearchInput(emptyList<String>()).allEqualBy { error("unexpected") })
    println(SearchInput(listOf<String?>(null)).allEqualBy { error("unexpected") })
    val trace = mutableListOf<String>()
    println(SearchInput(listOf("a", "b", "cc", "d")).allEqualBy { trace.add(it); it.length })
    println(trace)
    println(SearchInput(listOf("a", "b")).allEqualBy { null })
    val mutable = mutableListOf(1, 2)
    println(SearchInput(mutable).allEqualBy { if (it == 1) mutable[1] = 1; it })
    println(mutable)
    println(firstPositiveIterableEquality(SearchInput(listOf(-1, 4, 8))))
    val probeTrace = mutableListOf<String>()
    val probeSource = Iterable {
        probeTrace.add("I")
        val values = listOf(1, 3, 2, 4)
        var index = 0
        object : Iterator<Int> {
            override fun hasNext(): Boolean { probeTrace.add("H"); return index < values.size }
            override fun next(): Int { val value = values[index++]; probeTrace.add("N$value"); return value }
        }
    }
    println(probeSource.allEqualBy { probeTrace.add("K$it"); it % 2 })
    println(probeTrace)
}

private class SingleObservedList(private val values: List<String?>) : AbstractList<String?>() {
    val events = mutableListOf<String>()
    override val size: Int
        get() { events.add("size"); return values.size }
    override fun get(index: Int): String? {
        events.add("get:$index")
        return values[index]
    }
}

private fun escapeIterableMapDestination(values: Iterable<Int>, destination: MutableList<Int>): Int {
    values.mapIndexedTo(destination) { index, value -> if (value > 0) return index; value }
    return -1
}

private fun caseIterableMapDestinations() {
    val values: Iterable<String?> = listOf("ab", null, "c")
    val mapped = mutableListOf<Any?>("seed")
    var trace = ""
    val indexed = values.mapIndexedTo(mapped) { i, value -> trace += "$i:$value;"; value?.length }
    println("indexed=$mapped:${indexed === mapped}:$trace")
    val nonnull = linkedSetOf<Any>("seed")
    trace = ""
    val mappedNonNull = values.mapIndexedNotNullTo(nonnull) { i, value -> trace += "$i:$value;"; value?.let { "$i:$it" } }
    println("indexedNotNull=$nonnull:${mappedNonNull === nonnull}:$trace")
    val lengths = mutableListOf<Any>(0)
    val ordinary = values.mapNotNullTo(lengths) { it?.length }
    println("notNull=$lengths:${ordinary === lengths}")
    val empty = emptyList<String?>()
    println("empty=${empty.mapNotNullTo(lengths) { error("unexpected") } === lengths}:$lengths")
    val escape = mutableListOf<Int>()
    val escaped = escapeIterableMapDestination(listOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
}

private fun caseCollectionCardinality() {
    val single: List<String?> = listOf("one")
    val singleNull: List<String?> = listOf(null)
    val empty: List<String?> = emptyList()
    val multiple: List<String?> = listOf("one", "two")
    println(single.single())
    println(single.singleOrNull())
    println(singleNull.single())
    println(multiple.singleOrNull())
    println(empty.singleOrNull())
    val candidates: List<Iterable<String?>> = listOf(single, singleNull, SearchInput(single), SearchInput(singleNull))
    for (source in candidates) {
        println(source.single())
        println(source.singleOrNull())
    }
    val emptyValues: List<Iterable<String?>> = listOf(empty, SearchInput(empty))
    val manyValues: List<Iterable<String?>> = listOf(multiple, SearchInput(multiple))
    for (source in emptyValues) {
        println(source.singleOrNull())
        try { println(source.single()) } catch (_: NoSuchElementException) { println("empty") }
    }
    for (source in manyValues) {
        println(source.singleOrNull())
        try { println(source.single()) } catch (_: IllegalArgumentException) { println("multiple") }
    }
    for (values in listOf(emptyList<String?>(), listOf(null), listOf("a", "b"))) {
        val observed = SingleObservedList(values)
        try { println("list:${observed.single()}:${observed.events}") }
        catch (e: NoSuchElementException) { println("${e.message}:${observed.events}") }
        catch (e: IllegalArgumentException) { println("${e.message}:${observed.events}") }
        observed.events.clear()
        val source: Iterable<String?> = observed
        try { println("iterable:${source.single()}:${observed.events}") }
        catch (e: NoSuchElementException) { println("${e.message}:${observed.events}") }
        catch (e: IllegalArgumentException) { println("${e.message}:${observed.events}") }
        observed.events.clear()
        println("nullable:${source.singleOrNull()}:${observed.events}")
        val different: Iterable<String?> = Iterable { values.iterator() }
        try { println("iterator:${different.single()}") }
        catch (e: NoSuchElementException) { println(e.message) }
        catch (e: IllegalArgumentException) { println(e.message) }
    }
}

private fun escapeArrayMapDestination(values: Array<Int>, destination: MutableList<Int>): Int {
    values.mapTo(destination) { if (it > 0) return it; it }
    return -1
}

private fun caseArrayMapFilterDestinations() {
    val values: Array<out String?> = arrayOf("ab", null, "c")
    val dest = mutableListOf<Any?>("seed")
    var trace = ""
    val mapped = values.mapTo(dest) { trace += "$it;"; it?.length }
    println("mapped=$dest:${mapped === dest}:$trace")
    val filtered = linkedSetOf<Any?>("seed")
    trace = ""
    val kept = values.filterTo(filtered) { trace += "$it;"; it != null }
    println("filter=$filtered:${kept === filtered}:$trace")
    val empty = emptyArray<String?>()
    println("empty=${empty.mapTo(dest) { error("unexpected") } === dest}:$dest")
    val mutable = arrayOf(1, 2, 3)
    val seen = mutable.mapTo(mutableListOf<Int>()) { value -> if (value == 1) mutable[1] = 9; value }
    println("mutation=$seen:${mutable.toList()}")
    val escape = mutableListOf<Int>()
    val escaped = escapeArrayMapDestination(arrayOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
}

private fun escapeIterableAssociateDestination(values: Iterable<Int>, destination: MutableMap<Int, Int>): Int {
    values.associateByTo(destination) { if (it > 0) return it; it }
    return -1
}

private fun caseIterableAssociateDestinations() {
    val values: Iterable<String?> = listOf("ab", null, "c", "de")
    val dest = linkedMapOf<Any?, Any?>(9 to "seed")
    var trace = ""
    val keyed = values.associateByTo(dest) { trace += "$it;"; it?.length }
    println("keyed=$dest:${keyed === dest}:$trace")
    val mapped = linkedMapOf<Any?, Any?>()
    trace = ""
    val transformed = values.associateByTo(mapped, { trace += "k:$it;"; it?.length }, { trace += "v:$it;"; it ?: "empty" })
    println("transformed=$mapped:${transformed === mapped}:$trace")
    val with = linkedMapOf<Any?, Any?>("seed" to 0)
    val associated = values.associateWithTo(with) { it?.length }
    println("with=$with:${associated === with}")
    val empty = emptyList<String?>()
    println("empty=${empty.associateWithTo(with) { error("unexpected") } === with}:$with")
    val escape = linkedMapOf<Int, Int>()
    val escaped = escapeIterableAssociateDestination(listOf(-1, 2, 4), escape)
    println("escape=$escaped:$escape")
}

private fun caseObjectToPrimitiveArrays() {
    println(arrayOf(true, false, true).toBooleanArray().joinToString(","))
    println(arrayOf<Byte>(-128, 0, 127).toByteArray().joinToString(","))
    val chars = arrayOf('a', '\u0000', '\uffff').toCharArray()
    println("${chars[0].code},${chars[1].code},${chars[2].code}")
    println(arrayOf(-0.0, Double.NaN, Double.POSITIVE_INFINITY).toDoubleArray().joinToString(","))
    println(arrayOf(-0.0f, Float.NaN, Float.NEGATIVE_INFINITY).toFloatArray().joinToString(","))
    println(arrayOf(Int.MIN_VALUE, 0, Int.MAX_VALUE).toIntArray().joinToString(","))
    println(arrayOf(Long.MIN_VALUE, 0L, Long.MAX_VALUE).toLongArray().joinToString(","))
    println(arrayOf<Short>(Short.MIN_VALUE, 0, Short.MAX_VALUE).toShortArray().joinToString(","))
    val source = arrayOf(1, 2)
    val projected: Array<out Int> = source
    val target = projected.toIntArray()
    source[0] = 3
    target[1] = 4
    println("${source.joinToString(",")}:${target.joinToString(",")}")
    println(emptyArray<Int>().toIntArray().size)
}

private fun caseCollectionPrimitiveArrays() {
    val bools: Collection<Boolean> = listOf(true, false, true)
    val ints: Collection<Int> = linkedSetOf(Int.MIN_VALUE, 4, Int.MAX_VALUE)
    val bytes: Collection<Byte> = listOf(Byte.MIN_VALUE, -1, Byte.MAX_VALUE)
    val floats: Collection<Float> = listOf(-0.0f, 0.25f, Float.POSITIVE_INFINITY)
    val longs: Collection<Long> = listOf(Long.MAX_VALUE, -1L, Long.MIN_VALUE)
    for (value in bools.toBooleanArray()) println(value)
    for (value in ints.toIntArray()) println(value)
    for (value in bytes.toByteArray()) println(value)
    for (value in floats.toFloatArray()) println(value)
    for (value in longs.toLongArray()) println(value)
    println(emptyList<Boolean>().toBooleanArray().size)
    println(emptyList<Int>().toIntArray().size)
    println(emptyList<Byte>().toByteArray().size)
    println(emptyList<Float>().toFloatArray().size)
    println(emptyList<Long>().toLongArray().size)
}

private class ToCollectionTrace : Iterable<Int?> {
    var steps = 0
    override fun iterator(): Iterator<Int?> = object : Iterator<Int?> {
        private var index = 0
        override fun hasNext(): Boolean = index < 4
        override fun next(): Int? {
            index++
            steps++
            return if (index == 2) null else if (index == 3) 1 else index
        }
    }
}

private fun caseIterableToCollectionDestination() {
    val trace = ToCollectionTrace()
    val dest = arrayListOf<Number?>(-1)
    val appended: java.util.ArrayList<Number?> = trace.toCollection(destination = dest)
    println("append=$appended:${appended === dest}:${trace.steps}")

    val set = linkedSetOf<Number?>(-1)
    val trace2 = ToCollectionTrace()
    val gathered: java.util.LinkedHashSet<Number?> = trace2.toCollection(set)
    println("set=$gathered:${gathered === set}:${trace2.steps}")

    val untouched = emptyList<Int?>().toCollection(dest)
    println("empty=$untouched:${untouched === dest}")
    val singleton = listOf("x").toCollection(arrayListOf<Any>())
    println("singleton=$singleton")
}

private fun caseArrayToCollectionDestination() {
    val values: Array<out String?> = arrayOf("a", null, "a", "b")
    val list = arrayListOf<Any?>("seed")
    val appended: java.util.ArrayList<Any?> = values.toCollection(destination = list)
    println("list=$list:${appended === list}")
    val set = linkedSetOf<Any?>("seed")
    val gathered: java.util.LinkedHashSet<Any?> = values.toCollection(set)
    println("set=$set:${gathered === set}")
    val untouched = emptyArray<String?>().toCollection(list)
    println("empty=$untouched:${untouched === list}")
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

private fun caseIterableTraversal() {
    sharedFlattenProbe()
    val nested: Iterable<Iterable<String?>> = listOf(
        emptyList(), SearchInput(listOf("first", null)), listOf("last"), emptyList()
    )
    println(nested.flatten())
    println(emptyList<Iterable<String?>>().flatten())

    val values = mutableListOf(1, 2)
    val source: Iterable<Int> = SearchInput(values)
    val sequence = source.asSequence()
    values.add(3)
    for (value in sequence) println(value)
    values.add(4)
    for (value in sequence) println(value)
    println(emptyList<Int>().asSequence().iterator().hasNext())
}

private fun escapeIterableIndexedFold(values: Iterable<Int>): Int {
    values.foldIndexed(10) { i, acc, value -> if (value > 0) return i; acc + value }
    return -1
}

private fun caseIterableIndexedTransforms() {
    val values: Iterable<String?> = listOf("ab", null, "c")
    var trace = ""
    val mapped = values.mapIndexedNotNull { i, v -> trace += "$i:$v;"; if (v == null) null else "$i:$v" }
    println("mapped=$mapped:$trace")
    trace = ""
    val folded = values.foldIndexed("seed") { i, acc, v -> trace += "$i:$acc:$v;"; "$acc|$i:$v" }
    println("folded=$folded:$trace")
    val empty: Iterable<String?> = emptyList()
    println("empty=${empty.mapIndexedNotNull { _, _ -> error("unexpected") }}:${empty.foldIndexed("init") { _, _, _ -> error("unexpected") }}")
    println("escape=${escapeIterableIndexedFold(listOf(-1, 2, 4))}")
    val events = mutableListOf<String>()
    val input = arrayOf<Long?>(Long.MIN_VALUE, null, 7L)
    val first = Any()
    val last = Any()
    val markers = iterableNaturalSortedTrace(input, events).mapIndexedNotNull { i, value ->
        events.add("transform:$i")
        when (value) { Long.MIN_VALUE -> first; 7L -> last; else -> null }
    }
    println("${markers.size}:${markers[0] === first}:${markers[1] === last}:$events")
    events.clear()
    try {
        iterableNaturalSortedTrace(input, events).mapIndexedNotNull { i, value ->
            events.add("transform:$i")
            if (i == 1) error("indexed nullable stop")
            value
        }
    } catch (e: IllegalStateException) { println("${e.message}:$events") }
    events.clear()
    fun escape(): Int {
        iterableNaturalSortedTrace(input, events).mapIndexedNotNull { i, value ->
            events.add("transform:$i")
            if (value == null) return i
            value
        }
        return -1
    }
    println("${escape()}:$events")
}

private fun caseMutableCollectionAddAll() {
    val values: MutableCollection<Int?> = linkedSetOf(1, null)
    val fastPath: Iterable<Int?> = listOf(null, 2)
    val iteratorOnly: Iterable<Int?> = SearchInput(listOf(2, 3))
    println(values.addAll(elements = fastPath))
    println(values.addAll(elements = iteratorOnly))
    println(values.addAll(elements = arrayOf(3, 4)))
    println(values.addAll(elements = sequenceOf(4, 5)))
    println(values.addAll(elements = arrayOf(null, 5)))
    println(values.addAll(elements = sequenceOf(5)))
    println(values.addAll(elements = SearchInput(emptyList<Int?>())))
    println(values)
}

private fun mutableReversedView(values: MutableList<Int>): MutableList<Int> = values.asReversed()
private fun readOnlyReversedView(values: List<Int>): List<Int> = values.asReversed()
private fun nullableReversedView(values: MutableList<Int>?): MutableList<Int>? = values?.asReversed()

private inline fun objectArrayQuantifier(which: Int, values: Array<out String?>, predicate: (String?) -> Boolean): Boolean =
    when (which) {
        0 -> values.any(predicate = predicate)
        1 -> values.all(predicate = predicate)
        else -> values.none(predicate = predicate)
    }

private fun escapeObjectArrayAny(values: Array<Int>): Int {
    values.any { x -> if (x > 0) return x; false }
    return -1
}
private fun escapeObjectArrayAll(values: Array<Int>): Int {
    values.all { x -> if (x > 0) return x; true }
    return -1
}
private fun escapeObjectArrayNone(values: Array<Int>): Int {
    values.none { x -> if (x > 0) return x; false }
    return -1
}

private fun caseObjectArrayPredicateQuantifiers() {
    for (which in 0..2) {
        for (values in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "bb", "c"), arrayOf<String?>("bb", "cc"))) {
            val trace = mutableListOf<String?>()
            val result = objectArrayQuantifier(which, values) { x -> trace.add(x); x != null && x.length == 1 }
            println("$result:$trace")
        }
        val values = arrayOf<String?>(if (which == 1) "a" else "aa", "bb", "c")
        val trace = mutableListOf<String?>()
        val result = objectArrayQuantifier(which, values) { x -> trace.add(x); values[1] = "d"; x?.length == 1 }
        println("$result:$trace:${values.toList()}")
        trace.clear()
        val failing = arrayOf<String?>(if (which == 1) "a" else "aa", "stop", "c")
        try {
            objectArrayQuantifier(which, failing) { x -> trace.add(x); if (x == "stop") throw IllegalStateException("stop"); x?.length == 1 }
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    val values = arrayOf(-1, 4, 8)
    println("${escapeObjectArrayAny(values)}:${escapeObjectArrayAll(values)}:${escapeObjectArrayNone(values)}")
    val nullable: Array<Long?> = arrayOf(null, Long.MIN_VALUE, 0L)
    for (positive in listOf(false, true)) {
        val seen = mutableListOf<Long?>()
        val predicate: (Long?) -> Boolean = { seen.add(it); (it == Long.MIN_VALUE) == positive }
        println("${nullable.all(predicate)}:$seen")
        seen.clear()
        println("${nullable.none(predicate)}:$seen")
    }
}

private fun caseSequenceForEachIndexed() {
    for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf<String?>("a", null, "b"), arrayOf<String?>("a", "stop", "never"), arrayOf<String?>("a", "b", "c"))) {
        val trace = mutableListOf<String>()
        val mutate = source.size == 3 && source[1] == "b"
        val sequence = Sequence {
            trace.add("iterator")
            object : Iterator<String?> {
                var index = 0
                override fun hasNext(): Boolean {
                    trace.add("has:$index")
                    return index < source.size
                }
                override fun next(): String? {
                    trace.add("pull:$index")
                    return source[index++]
                }
            }
        }
        try {
            sequence.forEachIndexed { index, value ->
                trace.add("callback:$index:$value")
                if (value == "stop") throw IllegalStateException("stop")
                if (mutate) source[2] = "changed"
            }
            println(trace)
        } catch (e: IllegalStateException) {
            println("${e.message}:$trace")
        }
    }
    println(escapeSequenceForEachIndexed())
}

private fun escapeSequenceForEachIndexed(): Int {
    sequenceOf("a", "stop", "never").forEachIndexed { index, value ->
        if (value == "stop") return index
    }
    return -1
}

private fun case_list_reversed_view() {
    val base = mutableListOf(1, 2, 3)
    val readOnly = readOnlyReversedView(base)
    val reversed = mutableReversedView(base)
    println(readOnly)
    println(reversed.set(0, 8))
    println(base)
    reversed.add(1, 6)
    println(base)
    base.add(4)
    println(reversed)
    println(reversed.removeAt(3))
    println(base)
    println(nullableReversedView(base))
    println(nullableReversedView(null))
    val cursor = reversed.listIterator(1)
    println("${cursor.previousIndex()}:${cursor.nextIndex()}:${cursor.next()}")
    cursor.set(7)
    cursor.add(9)
    println("${cursor.previousIndex()}:${cursor.nextIndex()}:${cursor.next()}")
    cursor.remove()
    println(base)
    println(reversed)
    reversed.clear()
    println(base)
}

private fun caseObjectArrayCountSnapshots() {
    for (kind in 0..3) {
        for (n in listOf(Int.MIN_VALUE, -1, 0, 1, 2, 4, 5, Int.MAX_VALUE)) {
            val source: Array<String?> = arrayOf("a", null, "b", "c")
            try {
                val result = when (kind) {
                    0 -> source.take(n)
                    1 -> source.takeLast(n)
                    2 -> source.drop(n)
                    else -> source.dropLast(n)
                }
                source[0] = "mutated"
                source[3] = "mutated"
                println("$kind:$n:$result")
                if (result.size > 1) {
                    val writable = result as MutableList<String?>
                    writable[0] = "set"
                    println("set:$writable")
                    try {
                        writable.add("extra")
                        println("add:$writable")
                    } catch (_: UnsupportedOperationException) {
                        println("fixed:add")
                    }
                }
            } catch (e: IllegalArgumentException) {
                println("$kind:$n:${e.message}")
            }
        }
        val empty = emptyArray<String>()
        println(when (kind) {
            0 -> empty.take(3)
            1 -> empty.takeLast(3)
            2 -> empty.drop(3)
            else -> empty.dropLast(3)
        })
    }
}

private class RetainEmptyObserved(
    initial: List<Int?>,
    private val mode: Int
) : MutableCollection<Int?> {
    val values = initial.toMutableList()
    var trace = ""
    override val size: Int get() = values.size
    override fun isEmpty(): Boolean {
        trace += "empty;"
        if (mode == 1) return true
        if (mode == 2) return false
        return values.isEmpty()
    }
    override fun clear() {
        trace += "clear;"
        if (mode == 3) {
            if (!values.isEmpty()) values.removeAt(0)
            error("clear-stop")
        }
        values.clear()
    }
    override fun retainAll(elements: Collection<Int?>): Boolean {
        trace += "retain;"
        return values.retainAll(elements)
    }
    override fun contains(element: Int?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Int?>): Boolean = values.containsAll(elements)
    override fun iterator(): MutableIterator<Int?> = values.iterator()
    override fun add(element: Int?): Boolean = values.add(element)
    override fun addAll(elements: Collection<Int?>): Boolean = values.addAll(elements)
    override fun remove(element: Int?): Boolean = values.remove(element)
    override fun removeAll(elements: Collection<Int?>): Boolean = values.removeAll(elements)
}

private fun observedRetainSequence(trace: StringBuilder, fail: Boolean): Sequence<Int?> =
    object : Sequence<Int?> {
        override fun iterator(): Iterator<Int?> {
            trace.append("iterator;")
            return object : Iterator<Int?> {
                override fun hasNext(): Boolean {
                    trace.append("has;")
                    if (fail) error("source-stop")
                    return false
                }
                override fun next(): Int? = error("unexpected next")
            }
        }
    }

private fun caseMutableCollectionBulkFiltering() {
    val removed: MutableCollection<Int?> = arrayListOf(1, null, 2, 3, 2, 4, 5, 6)
    val iterable: Iterable<Int?> = SearchInput(listOf(null, 2))
    println(removed.removeAll(elements = iterable))
    println(removed.removeAll(elements = arrayOf(3, 4)))
    println(removed.removeAll(elements = sequenceOf(5)))
    println(removed.removeAll(elements = emptyArray<Int?>()))
    println(removed.removeAll(elements = emptySequence<Int?>()))
    println(removed)

    val retained: MutableCollection<Int?> = linkedSetOf(1, null, 2, 3, 4)
    val keep: Iterable<Int?> = SearchInput(listOf(null, 2, 3))
    println(retained.retainAll(elements = keep))
    println(retained.retainAll(elements = arrayOf(null, 3)))
    println(retained.retainAll(elements = sequenceOf(3)))
    println(retained.retainAll(elements = sequenceOf(3)))
    println(retained)
    println(retained.retainAll(elements = emptyArray<Int?>()))
    println(retained)
    for (mode in 0..3) {
        val observed = RetainEmptyObserved(if (mode == 2) emptyList<Int?>() else listOf(1, null), mode)
        val destination: MutableCollection<Int?> = observed
        try { println(destination.retainAll(elements = emptyArray<Int?>())) }
        catch (e: IllegalStateException) { println(e.message) }
        println("${observed.trace}:${observed.values}")
    }
    for (fail in listOf(false, true)) {
        val trace = StringBuilder()
        val observed = RetainEmptyObserved(listOf(1, null), 0)
        val destination: MutableCollection<Int?> = observed
        try { println(destination.retainAll(elements = observedRetainSequence(trace, fail))) }
        catch (e: IllegalStateException) { println(e.message) }
        println("$trace:${observed.trace}:${observed.values}")
    }
    val iterableControl = RetainEmptyObserved(listOf(1, null), 0)
    val iterableDestination: MutableCollection<Int?> = iterableControl
    val iterableEmpty: Iterable<Int?> = emptyList()
    println(iterableDestination.retainAll(elements = iterableEmpty))
    println("${iterableControl.trace}:${iterableControl.values}")
    val nonemptyControl = RetainEmptyObserved(listOf(1, null), 0)
    val nonemptyDestination: MutableCollection<Int?> = nonemptyControl
    println(nonemptyDestination.retainAll(elements = arrayOf<Int?>(null)))
    println("${nonemptyControl.trace}:${nonemptyControl.values}")
}

private fun caseIterableMinusOverloads() {
    val source: Iterable<String?> = SearchInput(listOf("b", "a", null, "b", "c", null))
    val removed: Iterable<String?> = SearchInput(listOf("b", null, "x"))
    val nullable: String? = null
    println(source - "b")
    println(source.minus(element = nullable))
    println(source.minus(elements = removed))
    println(source - arrayOf("b", null, "x"))
    println(source - sequenceOf("b", null, "x"))
    println(source - emptyArray<String?>())
    println(source - emptySequence<String?>())
    println(source.toList())

    val original: Set<String?> = linkedSetOf("b", null, "a", "c")
    val removedSet: Iterable<String?> = linkedSetOf(null, "b")
    val removedList: Iterable<String?> = listOf(null, "b", null)
    val removedIterable: Iterable<String?> = SearchInput(listOf(null, "b"))
    println(original - removedSet)
    println(original - removedList)
    println(original - removedIterable)
    println(original - emptySet<String?>())
    println(original)

    val trace = mutableListOf<String>()
    val removals = sequenceOf("b", null, "b").map { trace.add("removal:$it"); it }
    val observed: Iterable<String?> = Iterable {
        trace.add("source")
        listOf("b", null, "a", "b").iterator()
    }
    println(observed - removals)
    println(trace)
}

private fun caseIterableMinusElementCapacity() {
    val backing = listOf("b", null, "b", "a")
    for (reportedSize in listOf(0, 4, -2, -3)) {
        val trace = mutableListOf<String>()
        val observed: Iterable<String?> = object : Collection<String?> by backing {
            override val size: Int
                get() {
                    trace.add("size")
                    if (reportedSize == -3) error("size failed")
                    return reportedSize
                }
            override fun iterator(): Iterator<String?> {
                trace.add("iterator")
                return backing.iterator()
            }
        }
        try {
            println(observed.minus(element = "b"))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(trace)
    }
    val trace = mutableListOf<String>()
    val iteratorOnly: Iterable<String?> = Iterable {
        trace.add("iterator")
        backing.iterator()
    }
    println(iteratorOnly.minus(element = "b"))
    println(trace)
}

private fun caseIterablePlusOverloads() {
    val source: Collection<String?> = linkedSetOf("b", null, "a")
    val iteratorOnly: Iterable<String?> = SearchInput(source.toList())
    val elements: Iterable<String?> = SearchInput(listOf("b", null))
    val nullable: String? = null
    println(source + "b")
    println(source.plus(elements = elements))
    println(source + arrayOf("b", null))
    println(source + sequenceOf("b", null))
    println(iteratorOnly.plus(element = nullable))
    println(iteratorOnly + elements)
    println(iteratorOnly + arrayOf("b", null))
    println(iteratorOnly + sequenceOf("b", null))
    println(iteratorOnly + emptyArray<String?>())
    println(source)
    for (reportedSize in listOf(0, 3, -2, -3)) {
        val access = mutableListOf<String>()
        val backing = listOf("b", null, "a")
        val observed: Collection<String?> = object : Collection<String?> by backing {
            override val size: Int
                get() {
                    access.add("size")
                    if (reportedSize == -3) error("size failed")
                    return reportedSize
                }
            override fun iterator(): Iterator<String?> {
                access.add("iterator")
                return backing.iterator()
            }
        }
        try {
            println(observed.plus(element = "x"))
        } catch (e: IllegalArgumentException) {
            println(e.message)
        } catch (e: IllegalStateException) {
            println(e.message)
        }
        println(access)
    }
}

@OptIn(ExperimentalUnsignedTypes::class)
fun caseUnsignedArrayCollectionMembers() {
    val a=ubyteArrayOf(0u,255u)
    val b=ushortArrayOf(2u,65535u)
    val c=uintArrayOf(0u,4294967295u)
    val d=ulongArrayOf(1uL,18446744073709551615uL)
    println(a.size); println(a.isEmpty()); println(a.contains(255u)); println(a.containsAll(listOf(0u.toUByte(),255u.toUByte()))); println(a.iterator().next())
    println(b.size); println(b.isEmpty()); println(b.contains(65535u)); println(b.containsAll(listOf(2u.toUShort(),65535u.toUShort()))); println(b.iterator().next())
    println(c.size); println(c.isEmpty()); println(c.contains(4294967295u)); println(c.containsAll(listOf(0u,4294967295u))); println(c.iterator().next())
    println(d.size); println(d.isEmpty()); println(d.contains(18446744073709551615uL)); println(d.containsAll(listOf(1uL,18446744073709551615uL))); println(d.iterator().next())
    println(unsignedArrayCollectionCount(a)); println(unsignedArrayCollectionCount(b)); println(unsignedArrayCollectionCount(c)); println(unsignedArrayCollectionCount(d))
}
fun <T> unsignedArrayCollectionCount(values: Collection<T>): Int = values.count()

@OptIn(ExperimentalUnsignedTypes::class)
fun caseUnsignedArrayCollectionEdges() {
    val a: UByteArray? = ubyteArrayOf(255u)
    val b: UShortArray? = null
    val c: UIntArray? = uintArrayOf(4294967295u)
    val d: ULongArray? = ulongArrayOf(18446744073709551615uL)
    println(a?.contains(255u)); println(a?.contains(0u)); println(b?.contains(3u))
    println(c?.iterator()?.next()); println(d?.count()); println(b?.count())
    println(255u.toUByte() in a!!); println(0u.toUByte() !in a)
    println(uintArrayOf().isEmpty()); println(ulongArrayOf().containsAll(emptyList()))
    val collection: Collection<UInt> = c!!
    println(collection.contains(4294967295u))
    println(collection.count())
    println(collection.isEmpty())
    val emptyCollection: Collection<UInt> = uintArrayOf()
    println(emptyCollection.isEmpty())
    println(unsignedArrayCollectionReceiver().contains(unsignedArrayCollectionElement()))
    println(unsignedArrayCollectionReceiver().iterator().next())
    val it = uintArrayOf().iterator()
    println(it.hasNext())
    try { it.next(); println("wrong") } catch (e: NoSuchElementException) { println("exhausted") }
}
@OptIn(ExperimentalUnsignedTypes::class)
fun unsignedArrayCollectionReceiver(): UIntArray { println("receiver"); return uintArrayOf(3u) }
fun unsignedArrayCollectionElement(): UInt { println("argument"); return 3u }

@OptIn(ExperimentalUnsignedTypes::class)
fun caseUnsignedArrayScalarCount() {
    println(ubyteArrayOf(0u,255u).count())
    println(ushortArrayOf(65535u).count())
    println(uintArrayOf(0u,4294967295u,2u).count())
    println(ulongArrayOf(18446744073709551615uL).count())
    println(uintArrayOf().count())
    val missing: UByteArray? = null
    println(missing?.count())
    println(unsignedArrayScalarCount(uintArrayOf(1u,2u)))
    println(listOf(1,2,3,4).count())
}
fun <T> unsignedArrayScalarCount(values: Collection<T>): Int = values.count()

private class QuantifierObserved(private val values: List<Int?>, private val mode: Int): Collection<Int?> {
    var trace = ""
    override val size: Int get() = values.size
    override fun isEmpty(): Boolean {
        trace += "empty;"
        if (mode == 1) return true
        if (mode == 2) error("emptiness")
        return values.isEmpty()
    }
    override fun contains(element: Int?): Boolean = values.contains(element)
    override fun containsAll(elements: Collection<Int?>): Boolean = values.containsAll(elements)
    override fun iterator(): Iterator<Int?> {
        trace += "iterator;"
        val delegate = values.iterator()
        return object: Iterator<Int?> {
            override fun hasNext(): Boolean {
                trace += "has;"
                return delegate.hasNext()
            }
            override fun next(): Int? {
                trace += "next;"
                return delegate.next()
            }
        }
    }
    fun predicate(value: Int?): Boolean {
        trace += "p$value;"
        return value == null
    }
}

private fun caseIterableQuantifiers() {
    for (mode in 0..2) {
        val a: Iterable<Int?> = QuantifierObserved(listOf(1, null, 3), mode)
        val observed = a as QuantifierObserved
        try { println(a.any { observed.predicate(it) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observed.trace)
        val b: Iterable<Int?> = QuantifierObserved(listOf(1, null, 3), mode)
        val observedAll = b as QuantifierObserved
        try { println(b.all { observedAll.predicate(it) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observedAll.trace)
        val c: Iterable<Int?> = QuantifierObserved(emptyList(), mode)
        val observedNone = c as QuantifierObserved
        try { println(c.none { observedNone.predicate(it) }) }
        catch (e: IllegalStateException) { println(e.message) }
        println(observedNone.trace)
    }
    val empty: Iterable<Int> = emptyList()
    val values: Iterable<Int?> = SearchInput(listOf(1, null, 3))
    println(empty.any())
    println(empty.none())
    println(values.any())
    println(values.none())
    var count = 0
    println(values.any { count++; it == null })
    println(count)
    count = 0
    println(values.all { count++; it != null })
    println(count)
    count = 0
    println(values.none { count++; it == null })
    println(count)
    println(empty.all { false })
    println(empty.none { true })
    println(caseIterableQuantifierNonlocal(values))
}

private fun caseIterableQuantifierNonlocal(values: Iterable<Int?>): String {
    values.any { if (it == null) return "nonlocal"; false }
    return "not returned"
}

private fun caseIterableZipOverloads() {
    val left: Iterable<String?> = SearchInput(listOf("left", null, "right"))
    val other: Iterable<Int> = SearchInput(listOf(1, 2))
    println(left zip other)
    println(left zip arrayOf(1, 2))
    println(left.zip(other = other) { text, number -> "${text}:$number" })
    println(left.zip(arrayOf(1, 2)) { text, number -> "${text}:$number" })
    println(left.zipWithNext())
    println(left.zipWithNext { a, b -> "${a}:$b" })
    println(emptyList<String?>().zip(other))
    println(emptyList<String?>().zipWithNext())
    println(caseIterableZipNonlocal(left, other))
}

private fun caseIterableZipNonlocal(left: Iterable<String?>, right: Iterable<Int>): String {
    left.zip(right) { text, _ ->
        if (text == null) return "nonlocal"
        text
    }
    return "not returned"
}

private fun caseIterableMappingOverloads() {
    val source: Iterable<String?> = SearchInput(listOf("a", null, "long"))
    println(source.map { it?.length })
    println(source.mapIndexed { index, value -> "$index:$value" })
    println(source.mapNotNull { it })
    val destination = mutableListOf<Any?>("existing")
    val returned = source.mapTo(destination) { it?.length }
    println(returned === destination)
    println(destination)
    println(emptyList<String?>().map { it?.length })
    println(caseIterableMapNonlocal(source))
}

private fun caseIterableMapNonlocal(source: Iterable<String?>): String {
    source.map { if (it == null) return "nonlocal"; it.length }
    return "not returned"
}

private fun caseIterableFilteringOverloads() {
    val source: Iterable<String?> = SearchInput(listOf("start", null, "stop", "start"))
    var calls = 0
    println(source.filter { calls++; it == "start" || it == null })
    println(calls)
    calls = 0
    println(source.filterNot { calls++; it == "start" })
    println(calls)
    val nonnull: List<String> = source.filterNotNull()
    println(nonnull)
    println(emptyList<String?>().filterNotNull())
    println(caseIterableFilterNonlocal(source))
}

private fun caseIterableFilterNonlocal(source: Iterable<String?>): String {
    source.filterNot { if (it == null) return "nonlocal"; it == "start" }
    return "not returned"
}

private fun caseIterableMapBuilding() {
    val source: Iterable<String?> = SearchInput(listOf("aa", null, "ab", "b", "aa"))
    println(source.groupBy { caseIterableMapKey(it) })
    println(source.groupBy({ caseIterableMapKey(it) }, { it ?: "missing" }))
    println(source.associate { Pair(caseIterableMapKey(it) ?: "absent", it ?: "missing") })
    println(source.associateBy { caseIterableMapKey(it) })
    println(source.associateBy({ caseIterableMapKey(it) }, { it ?: "missing" }))
    println(source.associateWith { caseIterableMapKey(it) })
    println(emptyList<String?>().groupBy { caseIterableMapKey(it) })
    println(caseIterableAssociateNonlocal(source))
}

private fun caseIterableMapKey(text: String?): String? =
    if (text == null) null else if (text.length == 2) "two" else "one"

private fun caseIterableAssociateNonlocal(source: Iterable<String?>): String {
    source.associate { if (it == null) return "nonlocal"; Pair(it, it.length) }
    return "not returned"
}

private fun caseJvmImportedGenericNullability() {
    val missing: String? = null
    val pair = Pair(missing, missing)
    println("${pair.first}/${pair.second}")

    val values: Iterable<String?> = listOf("a", null)
    val nullableReferences = values.associate { Pair(it, it) }
    val nullablePrimitives = values.associate { Pair(it?.length, it) }
    val contextual: Map<String?, String?> = values.associate { Pair(it, it) }
    println(nullableReferences)
    println(nullablePrimitives)
    println(contextual)

    println(requireNotNull("non-null"))
}

fun visitingNonlocal(source: Iterable<String>): String {
    source.forEach(action = { if (it == "stop") return "visited" })
    return "missing"
}

fun case_iterable_visiting() {
    val source: Iterable<String> = listOf("a", "stop", "bbb")
    source.forEachIndexed(action = { index, item -> println("$index:$item") })
    println(source.fold(initial = "") { acc, item -> acc + item })
    println(visitingNonlocal(source))
    val empty: Iterable<String> = listOf()
    empty.forEach { println("unexpected:$it") }
    empty.forEachIndexed { index, item -> println("unexpected:$index:$item") }
    println(empty.fold(initial = "seed") { acc, item -> acc + item })
}

fun case_nullable_predicate_endpoints() {
    val values: List<String> = listOf("one", "two", "three")
    val source: Iterable<String> = values
    println(source.firstOrNull(predicate = { it.length == 3 }))
    println(source.firstOrNull { it.length == 8 })
    println(source.lastOrNull { print(it + ","); it.length == 3 })
    println(values.lastOrNull { print(it + ","); it.length == 3 })
    println(source.findLast { print(it + ","); it.length == 3 })
    println(values.findLast { print(it + ","); it.length == 3 })
    val empty: List<String> = listOf()
    println(empty.findLast { println("unexpected"); true })
}

fun case_iterable_numeric_aggregates() {
    val bytes: Iterable<Byte> = listOf<Byte>(1, -2, 4)
    val shorts: Iterable<Short> = listOf<Short>(100, -30, 40)
    val ints: Iterable<Int> = listOf(2, 5, -4)
    val longs: Iterable<Long> = listOf(5000000000L, -2L)
    val floats: Iterable<Float> = listOf(1.5f, -2.5f, 4.0f)
    val doubles: Iterable<Double> = listOf(1.5, -2.5, 5.5)
    println(bytes.sum()); println(bytes.average())
    println(shorts.sum()); println(shorts.average())
    println(ints.sum()); println(ints.average())
    println(longs.sum()); println(longs.average())
    println(floats.sum()); println(floats.average())
    println(doubles.sum()); println(doubles.average())
    val empty: Iterable<Int> = listOf()
    println(empty.sum())
    println(empty.average())
}

fun case_unsigned_iterable_sums() {
    val bytes: Iterable<UByte> = listOf<UByte>(255u, 2u)
    val shorts: Iterable<UShort> = listOf<UShort>(65535u, 2u)
    val ints: Iterable<UInt> = listOf(4294967295u, 3u)
    val longs: Iterable<ULong> = listOf(18446744073709551615uL, 5uL)
    val empty: Iterable<ULong> = listOf()
    println(bytes.sum().toInt())
    println(shorts.sum().toInt())
    println(ints.sum().toInt())
    println(longs.sum().toLong())
    println(empty.sum().toLong())
}

fun case_iterable_scalar_extrema() {
    val words: Iterable<String> = listOf("x", "abc", "z")
    val floats: Iterable<Float> = listOf(-0.0f, 0.0f)
    val doubles: Iterable<Double> = listOf(-3.5, 1.0, 4.5)
    println(words.maxOrNull())
    println(words.minOrNull())
    println(floats.maxOrNull())
    println(floats.minOrNull())
    println(doubles.maxOrNull())
    println(doubles.minOrNull())
    val empty: Iterable<Double> = listOf()
    println(empty.minOrNull()); println(empty.maxOrNull())
}

fun case_iterable_throwing_extrema() {
    val words: Iterable<String> = listOf("x", "abc", "z")
    val floats: Iterable<Float> = listOf(-0.0f, 0.0f)
    val doubles: Iterable<Double> = listOf(-3.5, 1.0, 4.5)
    println(words.max())
    println(words.min())
    println(floats.max())
    println(floats.min())
    println(doubles.max())
    println(doubles.min())
    val empty: Iterable<Double> = listOf()
    try { empty.min(); println("unexpected") } catch (_: NoSuchElementException) { println("empty-min") }
    try { empty.max(); println("unexpected") } catch (_: NoSuchElementException) { println("empty-max") }
}

fun case_iterable_selector_extrema() {
    val source: Iterable<String> = listOf("one", "by", "red", "a")
    println(source.maxBy(selector = { it.length }))
    println(source.minBy { it.length })
    println(source.maxByOrNull { item -> print(item + " "); item.length })
    println(source.minByOrNull { item -> print(item + " "); item.length })
    val one: Iterable<String> = listOf("only")
    println(one.maxBy { println("unexpected"); it.length })
    println(one.minByOrNull { println("unexpected"); it.length })
    val empty: Iterable<String> = listOf()
    println(empty.maxByOrNull { it.length })
    println(empty.minByOrNull { it.length })
    try { empty.maxBy { it.length }; println("unexpected") } catch (_: NoSuchElementException) { println("empty-max") }
    try { empty.minBy { it.length }; println("unexpected") } catch (_: NoSuchElementException) { println("empty-min") }
}

private class SelectorOneShotIterable(private val values: List<String>) : Iterable<String> {
    var opens = 0
    override fun iterator(): Iterator<String> {
        opens++
        val available: List<String> = if (opens == 1) values else listOf()
        return available.iterator()
    }
}

private fun escapeSelectorExtrema(values: Iterable<String>, which: Int): String {
    when (which) {
        0 -> values.maxBy { if (it == "a") return "max"; it.length }
        1 -> values.minBy { if (it == "a") return "min"; it.length }
        2 -> values.maxByOrNull { if (it == "a") return "maxOrNull"; it.length }
        else -> values.minByOrNull { if (it == "a") return "minOrNull"; it.length }
    }
    return "unexpected"
}

fun case_iterable_selector_contract() {
    val values = listOf("more", "a", "end")
    val maximum = SelectorOneShotIterable(values)
    val minimum = SelectorOneShotIterable(values)
    println(maximum.maxBy { it.length }); println(maximum.opens)
    println(minimum.minBy { it.length }); println(minimum.opens)

    val nullableMaximum = SelectorOneShotIterable(values)
    val nullableMinimum = SelectorOneShotIterable(values)
    println(nullableMaximum.maxByOrNull { it.length }); println(nullableMaximum.opens)
    println(nullableMinimum.minByOrNull { it.length }); println(nullableMinimum.opens)

    for (which in 0..3) println(escapeSelectorExtrema(values, which))
    val withNull: Iterable<String?> = listOf("long", null)
    println(withNull.maxBy { if (it == null) 10 else it.length })
    println(withNull.minBy { if (it == null) -1 else it.length })
}

private fun escapePredicateCardinality(values: Iterable<String>, nullable: Boolean): String {
    if (nullable) values.singleOrNull { if (it == "go") return "escaped nullable"; false }
    else values.single { if (it == "go") return "escaped required"; false }
    return "unexpected"
}

fun case_predicate_cardinality() {
    val values = listOf("yes", "no", "go", "stop")
    val iterable: Iterable<String> = values
    println(iterable.single(predicate = { it == "yes" }))
    println(values.singleOrNull { it == "no" })
    println(iterable.singleOrNull { print(it + " "); it.length == 2 })
    try { values.single { it.length == 2 }; println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    try { iterable.single { false }; println("unexpected") } catch (e: NoSuchElementException) { println(e.message) }
    val withNull: Iterable<String?> = listOf(null, "present")
    println(withNull.single { it == null })
    println(withNull.singleOrNull { it == null })
    println(escapePredicateCardinality(values, false))
    println(escapePredicateCardinality(values, true))
}

private fun escapePredicateSlice(values: List<Int>, which: Int): String {
    when (which) {
        0 -> values.takeWhile { if (it == 1) return "take"; true }
        1 -> values.dropWhile { if (it == 1) return "drop"; true }
        else -> values.dropLastWhile { if (it == 1) return "dropLast"; true }
    }
    return "unexpected"
}

fun case_predicate_slices() {
    val values = listOf(2, 1, 2, 4)
    val source: Iterable<Int> = values
    println(source.takeWhile(predicate = { print("$it "); it % 2 == 0 }))
    println(source.dropWhile { print("$it "); it % 2 == 0 })
    println(values.dropLastWhile { print("$it "); it % 2 == 0 })
    println(values.dropLastWhile { true })
    println(values.dropLastWhile { false })
    val empty: List<Int> = listOf()
    println(empty.dropLastWhile { println("unexpected"); false })
    for (which in 0..2) println(escapePredicateSlice(values, which))
}

@OptIn(ExperimentalUnsignedTypes::class)
fun caseUnsignedArrayCollectionEmptiness() {
    println(ubyteArrayOf(0u).isNotEmpty())
    println(ushortArrayOf().isNotEmpty())
    println(uintArrayOf(4294967295u).isNotEmpty())
    println(ulongArrayOf().isNotEmpty())
    println(ubyteArrayOf().isEmpty())
    println(ushortArrayOf(65535u).isEmpty())
    println(uintArrayOf().isEmpty())
    println(ulongArrayOf(18446744073709551615uL).isEmpty())
    val missing: UIntArray? = null
    val present: UIntArray? = uintArrayOf(1u)
    println(missing?.isNotEmpty())
    println(present?.isNotEmpty())
    println(listOf(1,2).isNotEmpty())
    println(emptySet<Int>().isNotEmpty())
    val coll: Collection<Int> = listOf(7)
    println(coll.isNotEmpty())
    println(genericCollectionNonEmpty(setOf(1,2)))
    println(genericCollectionNonEmpty(emptyList<Int>()))
    println(genericCollectionNonEmpty(uintArrayOf(0u)))
    println(ObservedEmptinessCollection(false).isNotEmpty())
    println(ObservedEmptinessCollection(true).isNotEmpty())
}
fun <T> genericCollectionNonEmpty(values: Collection<T>): Boolean = values.isNotEmpty()
class ObservedEmptinessCollection(private val empty: Boolean) : Collection<Int> {
    override val size: Int get() = if (empty) 0 else 1
    override fun isEmpty(): Boolean { println("isEmpty"); return empty }
    override fun contains(element: Int): Boolean = !empty && element == 1
    override fun containsAll(elements: Collection<Int>): Boolean = false
    override fun iterator(): Iterator<Int> = throw IllegalStateException("iterator must not run")
}

private fun caseDeclaredMapFlatMapJvm() {
    val input: Map<out Number, String?> = linkedMapOf(7 to "seven", 2 to null)
    println(input.flatMap(transform = { listOf(it.value) }))
    println(input.flatMap(transform = { sequenceOf(it.value, "tail") }))
}

@OptIn(ExperimentalUnsignedTypes::class)
fun caseUnsignedArrayOrdinaryIterable() {
    val a = ubyteArrayOf(0u, 255u)
    val b = ushortArrayOf(0u, 65535u)
    val c = uintArrayOf(0u, 4294967295u)
    val d = ulongArrayOf(0uL, 18446744073709551615uL)
    println(a.toList())
    println(b.toList())
    println(c.toList())
    println(d.toList())
    println(a.asSequence().toList())
    println(b.asSequence().toList())
    println(c.asSequence().toList())
    println(d.asSequence().toList())
    println(a.joinToString())
    println(b.joinToString())
    println(c.joinToString())
    println(d.joinToString())
    val snapshot = c.toList()
    val sequence = c.asSequence()
    c[0] = 3u
    println(snapshot)
    println(sequence.toList())
    c[0] = 4u
    println(sequence.toList())
    val missing: UIntArray? = null
    val present: UIntArray? = uintArrayOf(7u, 8u)
    println(missing?.toList())
    println(present?.toList())
    println(missing?.asSequence()?.toList())
    println(present?.asSequence()?.toList())
    println(missing?.joinToString())
    println(present?.joinToString(separator = "|", prefix = "[", postfix = "]") { "u$it" })
    println(ulongArrayOf().toList())
    println(ubyteArrayOf(255u).asSequence().toList())
    println(ushortArrayOf().joinToString(prefix = "<", postfix = ">"))
    println(c.joinToString(separator = ",", limit = 1, truncated = "..."))
    println(genericUnsignedIterableList(a))
    println(genericUnsignedIterableList(d))
}
fun <T> genericUnsignedIterableList(values: Iterable<T>): List<T> = values.toList()

private inline fun <reified R> sharedArrayFilterTypes(values: Array<*>): List<R> = values.filterIsInstance<R>()

private fun caseSharedArrayReifiedFilterJvm() {
    val values: Array<Any?> = arrayOf("a", 1, null, "b", 2L, true)
    println(sharedArrayFilterTypes<String?>(values))
    println(sharedArrayFilterTypes<Number>(values))
    println(sharedArrayFilterTypes<Boolean>(values))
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

private fun caseSharedArraySortedByJvm() {
    val original = arrayOf("aa", null, "b", "cc", "d")
    val visits = mutableListOf<String?>()
    val sorted = original.sortedBy { value ->
        visits.add(value)
        value?.length
    }
    println(sorted)
    println(visits)
    println(original.toList())
    val mutable = sorted as MutableList<String?>
    mutable[0] = "changed"
    println(sorted)
    try {
        mutable.add("extra")
        println("unexpected")
    } catch (e: UnsupportedOperationException) {
        println("fixed")
    }
}

fun case_iterable_windows() {
    val values: Iterable<Int> = listOf(1, 2, 3, 4, 5)
    println(values.chunked(size = 2))
    println(values.chunked(2, transform = { part -> print("$part "); part.size }))
    println(values.windowed(3))
    println(values.windowed(3, step = 2, partialWindows = true))
    println(values.windowed(2, step = 3, partialWindows = true))
    val empty: Iterable<Int> = listOf()
    println(empty.chunked(2))
    println(empty.windowed(2))
    try { empty.chunked(0); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    try { empty.windowed(2, step = 0); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
}

@kotlin.Suppress("DEPRECATION")
private fun escapeIterableReduction(values: Iterable<Int>, which: Int): String {
    when (which) {
        0 -> values.count { if (it == 2) return "count"; true }
        1 -> values.sumBy { if (it == 2) return "sumBy"; it }
        else -> values.sumByDouble { if (it == 2) return "sumByDouble"; it.toDouble() }
    }
    return "unexpected"
}

@kotlin.Suppress("DEPRECATION")
fun case_iterable_selector_reductions() {
    val values: Iterable<Int> = listOf(1, 2, 4)
    println(values.count(predicate = { print("$it "); it % 2 == 0 }))
    println(values.sumBy(selector = { print("$it "); it * 2 }))
    println(values.sumByDouble { print("$it "); it.toDouble() / 2.0 })
    val empty: Iterable<Int> = listOf()
    println(empty.count { println("unexpected"); true })
    println(empty.sumBy { println("unexpected"); it })
    println(empty.sumByDouble { println("unexpected"); it.toDouble() })
    for (which in 0..2) println(escapeIterableReduction(values, which))
}

private fun escapeIterableMaterialization(values: Iterable<Int>, which: Int): String {
    when (which) {
        0 -> values.partition { if (it == 2) return "partition"; true }
        1 -> values.flatMap { if (it == 2) return "flatMap"; listOf(it) }
        else -> values.distinctBy { if (it == 2) return "distinctBy"; it }
    }
    return "unexpected"
}
fun case_iterable_materializing_transforms() {
    val values: Iterable<Int> = listOf(1, 2, 3, 4)
    val partition = values.partition(predicate = { print("$it "); it % 2 == 0 })
    println(partition.first)
    println(partition.second)
    println(values.flatMap(transform = { print("$it "); if (it % 2 == 0) listOf(it, -it) else listOf() }))
    println(values.distinctBy(selector = { print("$it "); it % 2 }))
    val nullable: Iterable<String?> = listOf(null, "a", null, "b")
    println(nullable.distinctBy { it })
    val empty: Iterable<Int> = listOf()
    println(empty.flatMap { println("unexpected"); listOf(it) })
    for (which in 0..2) println(escapeIterableMaterialization(values, which))
}

fun case_list_indexed_slices() {
    val source = mutableListOf("a", "b", "c", "d")
    val values: List<String> = source
    println(values.getOrNull(index = -1)); println(values.getOrNull(2)); println(values.getOrNull(4))
    val middle = values.slice(indices = 1..2)
    println(middle); println(values.slice(20..10))
    println(values.takeLast(n = 0)); println(values.takeLast(2)); println(values.takeLast(10))
    println(values.dropLast(n = 0)); println(values.dropLast(2)); println(values.dropLast(10))
    try { values.slice(1..4); println("unexpected") } catch (_: IndexOutOfBoundsException) { println("invalid slice") }
    try { values.takeLast(-1); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    try { values.dropLast(-1); println("unexpected") } catch (e: IllegalArgumentException) { println(e.message) }
    source[1] = "changed"
    println(middle)
    val empty: List<String> = listOf()
    println(empty.getOrNull(0)); println(empty.takeLast(2)); println(empty.dropLast(2))
}

fun case_mutable_list_mutations() {
    val values: MutableList<Int> = mutableListOf(3, 1, 2, 4, 2)
    values.sort(); println(values)
    values.sortDescending(); println(values)
    println(values.removeAll(predicate = { print("$it "); it % 2 == 0 }))
    println(values)
    println(values.removeAll { false })
    val others: MutableIterable<String> = mutableListOf("a", "drop", "b")
    println(others.removeAll(predicate = { it == "drop" })); println(others)
    val empty = mutableListOf<Int>()
    empty.sort(); empty.sortDescending(); println(empty.removeAll { true })
    val single = mutableListOf(1)
    single.sort(); single.sortDescending(); println(single)
}

private class MapTestIterable<T>(private val values: List<T>) : Iterable<T> {
    var opens = 0
    override fun iterator(): Iterator<T> { opens++; return values.iterator() }
}
fun case_iterable_map_materialization() {
    val input: Iterable<Pair<String?, Int?>> = listOf(Pair("a", 1), Pair(null, 2), Pair("a", null))
    println(input.toMap())
    val same = MapTestIterable(listOf(Pair("a", 1), Pair("a", 2)))
    println(same.toMap()); println(same.opens)
    val empty: Iterable<Pair<String, Int>> = listOf()
    println(empty.toMap())
    val source = MapTestIterable(listOf("one", "two", "three"))
    var selectorCalls = 0
    val grouped = source.groupingBy(keySelector = { selectorCalls++; it.length })
    println(source.opens); println(selectorCalls)
    println(grouped.eachCount()); println(source.opens); println(selectorCalls)
    println(grouped.eachCount()); println(source.opens); println(selectorCalls)
}

private fun escapeFirstPredicate(items: Iterable<Int>): String {
    items.first { if (it == 2) return "escaped"; false }
    return "unexpected"
}
fun case_first_predicate_shared() {
    val values: Iterable<Int> = listOf(1, 2, 3, 4)
    println(values.first(predicate = { print("$it "); it % 2 == 0 }))
    try { values.first { false }; println("unexpected") }
    catch (e: NoSuchElementException) { println(e.message) }
    val nullable: Iterable<String?> = listOf("a", null, "b")
    println(nullable.first { it == null })
    println(escapeFirstPredicate(values))
    println(values.find { it > 2 })
    println(values.find { it > 4 })
}

private class LastChoiceRandom : kotlin.random.Random() {
    var calls = 0
    override fun nextBits(bitCount: Int): Int = 0
    override fun nextInt(until: Int): Int { calls++; return until - 1 }
}
fun case_collection_random() {
    val singleton: Collection<String> = listOf("only")
    println(singleton.random())
    val selection = LastChoiceRandom()
    val values: Collection<String> = listOf("a", "b", "c")
    println(values.random(random = selection)); println(selection.calls)
    val set: Collection<String> = linkedSetOf("a", "b", "c")
    println(set.random(selection)); println(selection.calls)
    val empty: Collection<String> = listOf()
    try { empty.random(selection); println("unexpected") }
    catch (e: NoSuchElementException) { println(e.message) }
    println(selection.calls)
    try { empty.random(); println("unexpected") }
    catch (e: NoSuchElementException) { println(e.message) }
    println(singleton.randomOrNull())
    println(values.randomOrNull(random = selection)); println(selection.calls)
    println(set.randomOrNull(selection)); println(selection.calls)
    val nullable: Collection<String?> = listOf("a", null)
    println(nullable.randomOrNull(selection)); println(selection.calls)
    println(empty.randomOrNull(selection)); println(selection.calls)
    println(empty.randomOrNull())
}

private fun escapeComparatorSelector(values: Iterable<String>, cmp: Comparator<Int>, which: Int): String {
    when (which) {
        0 -> values.maxOfWith(cmp) { if (it == "escape") return "max"; it.length }
        1 -> values.minOfWith(cmp) { if (it == "escape") return "min"; it.length }
        2 -> values.maxOfWithOrNull(cmp) { if (it == "escape") return "maxOrNull"; it.length }
        else -> values.minOfWithOrNull(cmp) { if (it == "escape") return "minOrNull"; it.length }
    }
    return "unexpected"
}
fun case_comparator_selector_extrema() {
    val values: Iterable<String> = listOf("aa", "b", "ccc", "ddd")
    val ranked: Comparator<String> = Comparator { left, right ->
        print("$left:$right "); left.length.compareTo(right.length)
    }
    println(values.maxOfWith(comparator = ranked, selector = { it }))
    println(values.minOfWith(ranked) { it })
    println(values.maxOfWithOrNull(ranked) { it })
    println(values.minOfWithOrNull(ranked) { it })
    val empty: Iterable<String> = listOf()
    println(empty.maxOfWithOrNull(ranked) { it })
    println(empty.minOfWithOrNull(ranked) { it })
    try { empty.maxOfWith(ranked) { it }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-max") }
    try { empty.minOfWith(ranked) { it }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-min") }
    val intCmp: Comparator<Int> = Comparator { a, b -> a.compareTo(b) }
    for (which in 0..3) println(escapeComparatorSelector(listOf("escape", "a"), intCmp, which))
    val nullable: Comparator<String?> = Comparator { a, b -> (a?.length ?: -1).compareTo(b?.length ?: -1) }
    println(values.minOfWith(nullable) { if (it == "b") null else it })
    val floats: Iterable<Double> = listOf(0.0, -0.0, Double.NaN)
    val doubleCmp: Comparator<Double> = Comparator { a, b -> a.compareTo(b) }
    println(floats.maxOfWith(doubleCmp) { it })
    println(floats.minOfWith(doubleCmp) { it })
    println(floats.maxOfWithOrNull(doubleCmp) { it })
    println(floats.minOfWithOrNull(doubleCmp) { it })
}

fun case_natural_selector_extrema() {
    val values: Iterable<String> = listOf("b", "a", "c")
    println(values.maxOf { print("$it "); it })
    println(values.minOf { it })
    println(values.maxOfOrNull { it })
    println(values.minOfOrNull { it })

    val doubles: Iterable<Double> = listOf(0.0, -0.0, Double.NaN)
    val doubleZeros: Iterable<Double> = listOf(0.0, -0.0)
    println(doubles.maxOf { it })
    println(doubles.minOf { it })
    println(doubleZeros.maxOfOrNull { it })
    println(doubleZeros.minOfOrNull { it })

    val floats: Iterable<Float> = listOf(0.0f, -0.0f, Float.NaN)
    val floatZeros: Iterable<Float> = listOf(0.0f, -0.0f)
    println(floats.maxOf { it })
    println(floats.minOf { it })
    println(floatZeros.maxOfOrNull { it })
    println(floatZeros.minOfOrNull { it })

    val empty: Iterable<String> = listOf()
    println(empty.maxOfOrNull { it })
    println(empty.minOfOrNull { it })
    println(empty.maxOfOrNull { it.length.toDouble() })
    println(empty.minOfOrNull { it.length.toFloat() })
    try { empty.maxOf { it }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-max") }
    try { empty.minOf { it }; println("unexpected") }
    catch (_: NoSuchElementException) { println("empty-min") }
    println(escapeNaturalSelector(values))
}
private fun escapeNaturalSelector(values: Iterable<String>): String {
    values.maxOf { if (it == "a") return "escaped"; it }
    return "unexpected"
}

fun main() {
    println("[shared_reified_filter_destinations]")
    caseSharedReifiedFilterDestinations()
    println("[iterable_indexed_reductions]")
    caseIterableIndexedReductions()
    println("[shared_array_sorted_by_jvm]")
    caseSharedArraySortedByJvm()
    caseMapFilterDestinations()
    println("[shared_array_reified_filter_jvm]")
    caseSharedArrayReifiedFilterJvm()
    println("[iterable_search]")
    caseIterableSearch()
    println("[iterable_flat_destinations]")
    caseIterableFlatDestinations()
    println("[collection_nullable_ends]")
    caseCollectionNullableEnds()
    println("[iterable_group_destinations]")
    caseIterableGroupDestinations()
    println("[collection_required_ends]")
    caseCollectionRequiredEnds()
    println("[array_all_equal]")
    caseArrayAllEqual()
    println("[ordinary_iterable_with_index]")
    caseOrdinaryIterableWithIndex()
    println("[iterable_element_access]")
    caseIterableElementAccess()
    println("[sequence_indexed_destinations]")
    caseSequenceIndexedDestinations()
    println("[iterable_filter_destinations]")
    caseIterableFilterDestinations()
    println("[iterable_map_destinations]")
    caseIterableMapDestinations()
    println("[collection_map_observation]")
    caseCollectionMapObservation()
    println("[iterable_all_equal]")
    caseIterableAllEqual()
    println("[collection_cardinality]")
    caseCollectionCardinality()
    println("[array_map_filter_destinations]")
    caseArrayMapFilterDestinations()
    println("[object_to_primitive_arrays]")
    caseObjectToPrimitiveArrays()
    println("[iterable_associate_destinations]")
    caseIterableAssociateDestinations()
    println("[collection_primitive_arrays]")
    caseCollectionPrimitiveArrays()
    println("[iterable_to_collection_destination]")
    caseIterableToCollectionDestination()
    println("[iterable_traversal]")
    caseIterableTraversal()
    println("[iterable_indexed_running_folds]")
    caseIterableIndexedRunningFolds()
    println(indexedFoldNonLocal(listOf(1, 2, 3)))
    println("[iterable_indexed_transforms]")
    caseIterableIndexedTransforms()
    println("[mutable_collection_add_all]")
    caseMutableCollectionAddAll()
    println("[object_array_count_snapshots]")
    caseObjectArrayCountSnapshots()
    println("[mutable_collection_bulk_filtering]")
    caseMutableCollectionBulkFiltering()
    println("[iterable_minus_overloads]")
    caseIterableMinusOverloads()
    println("[iterable_minus_element_capacity]")
    caseIterableMinusElementCapacity()
    println("[iterable_sorted_set_overloads]")
    caseIterableSortedSetOverloads()
    println("[sequence_comparator_sorted_set]")
    caseSequenceComparatorSortedSet()
    println("[iterable_plus_overloads]")
    caseIterablePlusOverloads()
    println("[iterable_quantifiers]")
    caseIterableQuantifiers()
    println("[iterable_zip_overloads]")
    caseIterableZipOverloads()
    println("[iterable_mapping_overloads]")
    caseIterableMappingOverloads()
    println("[iterable_filtering_overloads]")
    caseIterableFilteringOverloads()
    println("[iterable_map_building]")
    caseIterableMapBuilding()
    println("[iterable_set_algebra]")
    caseIterableSetAlgebra()
    println("[array_sorted_with]")
    caseArraySortedWith()
    println("[array_set_algebra]")
    caseArraySetAlgebra()
    println("[iterable_subtract_membership]")
    caseIterableSubtractMembership()
    println("[sequence_flat_map_sequence_destination]")
    caseSequenceFlatMapSequenceDestination()
    println("[sequence_minus_operators]")
    caseJvmSequenceMinusOperators()
    println("[sequence_associate_with_destination]")
    caseSequenceAssociateWithDestination()
    println("[sequence_shared_join_to]")
    caseSequenceSharedJoinTo()
    println("[sequence_minus_laziness]")
    caseJvmSequenceMinusLaziness()
    println("[shared_sequence_running_folds]")
    caseSharedSequenceRunningFolds()
    println("[array_sorted_sets]")
    caseArraySortedSets()
    println("[array_components]")
    caseJvmArrayComponents()
    println("[array_to_collection_destination]")
    caseArrayToCollectionDestination()
    println("[array_slice_array_collection]")
    caseArraySliceArrayCollection()
    println("[ordinary_nested_array_flatten]")
    caseOrdinaryNestedArrayFlatten()
    println("[sequence_with_index_lazy]")
    caseSequenceWithIndexLazy()
    println("[array_indexed_observation]")
    caseArrayIndexedObservation()
    println("[array_empty_quantifiers]")
    caseArrayEmptyQuantifiers()
    println("[primitive_array_index_properties]")
    case_primitive_array_index_properties()
    println("[array_index_of_last]")
    caseArrayIndexOfLast()
    println("[ordinary_array_get_or_else]")
    caseOrdinaryArrayGetOrElse()
    println("[ordinary_array_get_or_null]")
    caseOrdinaryArrayGetOrNull()
    println("[map_plus_pair_collections]")
    caseMapPlusPairCollections()
    println("[boxed_array_numeric_aggregates]")
    caseBoxedArrayNumericAggregates()
    println("[grouping_aggregate]")
    caseGroupingAggregate()
    println("[iterable_reductions]")
    caseIterableReductions()
    println("[grouping_reduce_to]")
    caseGroupingReduceTo()
    println("[sequence_running_reductions]")
    caseSequenceRunningReductions()
    println("[map_entry_to_pair]")
    caseMapEntryToPair()
    println("[iterable_require_no_nulls]")
    case_iterable_require_no_nulls()
    println("[set_backed_interface_dispatch] ${caseSetBackedInterfaceDispatch()}")
    println("[jvm_declared_map_iterator]")
    caseDeclaredMapIteratorJvm()
    println("[primitive_map_boxing] ${casePrimitiveMapBoxing()}")
    println("[jvm_declared_mutable_map_put_all_member] ${caseDeclaredMutableMapPutAllMember()}")
    println("[declared_map_entry_map]")
    caseDeclaredMapEntryMapOnJVM()
    println(firstNegativeMapKeyFromInlineMap())

    println("[iterable_running_folds]")
    caseIterableRunningFolds()
    println("[iterable_identity_view]")
    caseIterableIdentityView()
    println("[list_associate]")
    case_list_associate()
    println("[jvm_imported_generic_nullability]")
    caseJvmImportedGenericNullability()
    println("[list_associate_by]")
    case_list_associate_by()
    println("[array_associate_with_destination]")
    caseArrayAssociateWithDestination()
    println("[list_associate_with]")
    case_list_associate_with()
    println("[array_forward_reductions]")
    caseArrayForwardReductions()
    println("[primitive_array_indexed_fold]")
    casePrimitiveArrayIndexedFold()
    println("[primitive_array_last_index]")
    case_primitive_array_last_index()
    println("[list_average_overflow]")
    case_list_average_overflow()
    println("[array_map_indexed_not_null]")
    caseArrayMapIndexedNotNull()
    println("[primitive_array_indexed_filters]")
    casePrimitiveArrayIndexedFilters()
    println("[list_chunked_invalid_size]")
    case_list_chunked_invalid_size()
    println("[jvm_declared_list_binary_search_by]")
    caseDeclaredListBinarySearchByJvm()
    println("[list_chunked_windowed]")
    case_list_chunked_windowed()
    println("[unsigned_array_endpoints]")
    unsignedEndpointCases()
    println("[object_array_range_snapshots]")
    caseObjectArrayRangeSnapshots()
    println("[primitive_array_find_ends]")
    casePrimitiveArrayFindEnds()
    println("[list_destructuring]")
    case_list_destructuring()
    println("[array_right_reductions]")
    caseArrayRightReductions()
    println("[primitive_array_reductions]")
    casePrimitiveArrayReductions()
    println("[unsigned_receiver_only_array_copies]")
    caseUnsignedReceiverOnlyArrayCopies()
    println("[unsigned_sized_array_copies]")
    caseUnsignedSizedArrayCopies()
    println("[list_drop_last_while]")
    case_list_drop_last_while()
    println("[signed_array_predicate_endpoints]")
    caseSignedArrayPredicateEndpoints()
    println("[object_array_fold]")
    caseObjectArrayFold()
    println("[list_inline_default_index]")
    caseListInlineDefaultIndex()
    println("[list_element_at]")
    case_list_element_at()
    println("[map_entry_traversal]")
    case_map_entry_traversal()
    println("[map_scalar_quantifiers]")
    case_map_scalar_quantifiers()
    println("[iterable_shuffled_random]")
    caseIterableShuffledRandom()
    println("[iterable_filter_indexed]")
    caseIterableFilterIndexed()
    println("[mutable_collection_retain_predicates]")
    caseMutableCollectionRetainPredicates()
    println("[list_get_add_index_messages]")
    case_list_get_add_index_messages()
    println("[list_index_properties]")
    case_list_index_properties()
    println("[boxed_floating_required_extrema]")
    caseBoxedFloatingRequiredExtrema()
    println("[jvm_iterable_comparator_extrema]")
    caseIterableComparatorExtremaJvm()
    println("[iterable_list_copy_routes]")
    case_iterable_list_copy_routes()
    println("[list_iterator]")
    case_list_iterator()
    println("[iterable_last_predicate]")
    caseIterableLastPredicate()
    println("[iterable_first_predicate]")
    caseIterableFirstPredicate()
    println("[array_distinct_by]")
    caseArrayDistinctBy()
    println("[generic_array_find_last_inline]")
    caseGenericArrayFindLastInline()
    println("[unsigned_array_index_properties]")
    case_unsigned_array_index_properties()
    println("[list_join_to_string]")
    case_list_join_to_string()
    println("[object_array_map_indexed_and_not_null]")
    caseObjectArrayMapIndexedAndNotNull()
    println("[list_ksp429_safe_join_defaults]")
    case_list_ksp429_safe_join_defaults()
    println("[iterable_distinct_quantifiers]")
    caseIterableDistinctQuantifiers()
    println("[projected_map_nullable_mapping]")
    case_projected_map_nullable_mapping()
    println("[object_array_filter_predicates]")
    caseObjectArrayFilterPredicates()
    println("[list_map_not_null]")
    case_list_map_not_null()
    println("[iterable_stable_natural_sort]")
    case_iterable_stable_natural_sort()
    println("[list_of]")
    case_list_of()
    println("[array_running_folds]")
    caseArrayRunningFolds()
    println("[primitive_array_scalar_endpoints]")
    casePrimitiveArrayScalarEndpoints()
    println("[primitive_array_to_mutable_list]")
    casePrimitiveArrayToMutableList()
    println("[array_explicit_random]")
    caseArrayExplicitRandom()
    println("[array_element_at_or_null_inline]")
    caseArrayElementAtOrNullInline()
    println("[map_collection_destinations]")
    case_map_collection_destinations()
    println("[list_partition]")
    case_list_partition()
    println("[array_sorted_selectors]")
    caseArraySortedSelectors()
    println("[jvm_declared_map_count]")
    caseDeclaredMapCountJvm()
    println("[jvm_declared_map_first_not_null]")
    caseDeclaredMapFirstNotNullJvm()
    println("[list_plus_minus]")
    case_list_plus_minus()
    println("[array_generic_extrema]")
    caseArrayGenericExtrema()
    println("[iterable_sorted_with_comparator]")
    case_iterable_sorted_with_comparator()
    println("[iterable_sorted_selectors]")
    caseIterableSortedSelectors()
    println("[object_array_comparator_sort]")
    caseObjectArrayComparatorSort()
    println("[list_sort_by_nullable_stable_keys]")
    case_list_sort_by_nullable_stable_keys()
    println("[sequence_for_each_indexed]")
    caseSequenceForEachIndexed()
    println("[object_array_fold_indexed]")
    caseObjectArrayFoldIndexed()
    println("[list_reversed_view]")
    case_list_reversed_view()
    println("[object_array_predicate_quantifiers]")
    caseObjectArrayPredicateQuantifiers()
    println("[list_sublist]")
    case_list_sublist()
    println("[object_array_reversed_snapshot]")
    caseObjectArrayReversedSnapshot()
    println("[iterable_named_scalar_slices]")
    case_iterable_named_scalar_slices()
    println("[array_predicate_slices]")
    caseArrayPredicateSlices()
    println("[list_take_drop_last]")
    case_list_take_drop_last()
    println("[list_take_last_while]")
    case_list_take_last_while()
    println("[object_array_selector_extrema]")
    caseObjectArraySelectorExtrema()
    println("[sequence_indexed_reductions]")
    caseSequenceIndexedReductions()
    println("[map_membership]")
    caseMapMembership()
    println("[sequence_if_empty]")
    caseSequenceIfEmpty()
    println("[map_operator_shadowing]")
    caseMapOperatorShadowing()
    println("[array_natural_sorted]")
    caseArrayNaturalSorted()
    println("[list_to_map]")
    case_list_to_map()
    println("[iterable_reversed_snapshot]")
    case_iterable_reversed_snapshot()
    println("[array_reverse_in_place]")
    caseArrayReverseInPlace()
    println("[array_to_hash_set]")
    caseArrayToHashSet()
    println("[iterable_set_conversions]")
    case_iterable_set_conversions()
    println("[declared_map_transform_destinations]")
    caseDeclaredMapTransformDestinations()
    println("[object_array_flat_map]")
    caseObjectArrayFlatMap()
    println("[list_transforms]")
    case_list_transforms()
    println("[array_getter_references]")
    case_array_getter_references()
    println("[object_array_flat_map_to]")
    caseObjectArrayFlatMapTo()
    println("[receiver_only_array_copies]")
    caseReceiverOnlyArrayCopies()
    println("[list_unbound_property_reference]")
    case_list_unbound_property_reference()
    println("[object_array_predicate_count]")
    caseObjectArrayPredicateCount()
    println("[map_sequence_view]")
    case_map_sequence_view()
    println("[primitive_array_predicate_quantifiers]")
    casePrimitiveArrayPredicateQuantifiers()
    println("[list_unzip]")
    case_list_unzip()
    println("[iterable_natural_sorted]")
    caseIterableNaturalSorted()
    println("[unzip_array_iterable_sequence]")
    case_unzip_array_iterable_sequence()
    println("[shared_map_or_empty]")
    case_shared_map_or_empty()
    println("[primitive_array_scalar_quantifiers]")
    casePrimitiveArrayScalarQuantifiers()
    println("[object_array_iterable_slice]")
    caseObjectArrayIterableSlice()
    println("[sized_array_copies]")
    caseSizedArrayCopies()
    println("[array_running_reductions]")
    caseArrayRunningReductions()
    println("[primitive_array_count]")
    casePrimitiveArrayCount()
    println("[array_single]")
    caseArraySingle()
    println("[iterable_filter_not_null_destination]")
    caseIterableFilterNotNullDestination()
    println("[collection_scalar_count]")
    caseCollectionScalarCount()
    println("[unsigned_array_collection_members]")
    caseUnsignedArrayCollectionMembers()
    println("[unsigned_array_collection_edges]")
    caseUnsignedArrayCollectionEdges()
    println("[unsigned_array_scalar_count]")
    caseUnsignedArrayScalarCount()
    println("[unsigned_array_collection_emptiness]")
    caseUnsignedArrayCollectionEmptiness()
    println("[unsigned_array_ordinary_iterable]")
    caseUnsignedArrayOrdinaryIterable()
    println("[object_array_natural_sort_results]")
    caseObjectArrayNaturalSortResults()
    println("[list_zip]")
    case_list_zip()
    println("[jvm_declared_map_entry_extrema]")
    caseDeclaredMapEntryExtremaJvm()
    println("[jvm_declared_map_comparator_extrema]")
    caseDeclaredMapComparatorExtremaJvm()
    println("[jvm_declared_map_comparator_requiring_entry]")
    caseDeclaredMapComparatorRequiringEntryJvm()
    println("[jvm_declared_map_selector_comparator]")
    caseDeclaredMapSelectorComparatorJvm()
    println("[object_array_distinct_quantifiers]")
    caseObjectArrayDistinctQuantifiers()
    println("[iterable_visiting]")
    case_iterable_visiting()
    println("[nullable_predicate_endpoints]")
    case_nullable_predicate_endpoints()
    println("[iterable_numeric_aggregates]")
    case_iterable_numeric_aggregates()
    println("[unsigned_iterable_sums]")
    case_unsigned_iterable_sums()
    println("[iterable_scalar_extrema]")
    case_iterable_scalar_extrema()
    println("[iterable_throwing_extrema]")
    case_iterable_throwing_extrema()
    println("[iterable_selector_extrema]")
    case_iterable_selector_extrema()
    println("[iterable_selector_contract]")
    case_iterable_selector_contract()
    println("[predicate_cardinality]")
    case_predicate_cardinality()
    println("[predicate_slices]")
    case_predicate_slices()
    println("[iterable_windows]")
    case_iterable_windows()
    println("[iterable_selector_reductions]")
    case_iterable_selector_reductions()
    println("[iterable_materializing_transforms]")
    case_iterable_materializing_transforms()
    println("[list_indexed_slices]")
    case_list_indexed_slices()
    println("[mutable_list_mutations]")
    case_mutable_list_mutations()
    println("[iterable_map_materialization]")
    case_iterable_map_materialization()
    println("[first_predicate_shared]")
    case_first_predicate_shared()
    println("[collection_random]")
    case_collection_random()
    println("[comparator_selector_extrema]")
    case_comparator_selector_extrema()
    println("[natural_selector_extrema]")
    case_natural_selector_extrema()
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedReceiverOnlyArrayCopies() {
    val bytes = ubyteArrayOf(UByte.MAX_VALUE, 1u)
    val bc = bytes.copyOf()
    bc[0] = 2u
    println(bytes[0])
    println(bc[0])
    println(bc[1])
    val shorts = ushortArrayOf(UShort.MAX_VALUE, 3u)
    val sc = shorts.copyOf()
    sc[0] = 4u
    println(shorts[0])
    println(sc[0])
    println(sc[1])
    val ints = uintArrayOf(UInt.MAX_VALUE, 5u)
    val ic = ints.copyOf()
    ic[0] = 6u
    println(ints[0])
    println(ic[0])
    println(ic[1])
    val longs = ulongArrayOf(ULong.MAX_VALUE, 7uL)
    val lc = longs.copyOf()
    lc[0] = 8uL
    println(longs[0])
    println(lc[0])
    println(lc[1])
    println(uintArrayOf().copyOf().size)
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedSizedArrayCopies() {
    val bytes = ubyteArrayOf(UByte.MAX_VALUE, 1u)
    val bc = bytes.copyOf(newSize = 3)
    println(bc[0])
    println(bc[1])
    println(bc[2])
    bc[0] = 2u
    println(bytes[0])
    println(bytes.copyOf(1)[0])
    val shorts = ushortArrayOf(UShort.MAX_VALUE, 3u)
    val sc = shorts.copyOf(3)
    println(sc[0])
    println(sc[1])
    println(sc[2])
    println(shorts.copyOf(1)[0])
    val ints = uintArrayOf(UInt.MAX_VALUE, 5u)
    val ic = ints.copyOf(3)
    println(ic[0])
    println(ic[1])
    println(ic[2])
    println(ints.copyOf(1)[0])
    val longs = ulongArrayOf(ULong.MAX_VALUE, 7uL)
    val lc = longs.copyOf(3)
    println(lc[0])
    println(lc[1])
    println(lc[2])
    println(longs.copyOf(1)[0])
    println(uintArrayOf().copyOf(0).size)
    try {
        longs.copyOf(-1)
    } catch (e: NegativeArraySizeException) {
        println("negative")
    }
}

private fun primitiveReduceNonLocal(values: IntArray): String {
    values.reduceIndexed { index, acc, value -> if (value == 2) return "$index:$acc"; value }
    return "miss"
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun primitiveUnsignedReduceNonLocal(values: ULongArray): String {
    values.reduceOrNull { acc, value -> if (value == ULong.MAX_VALUE) return "$acc:$value"; value }
    return "miss"
}

private fun lastPositiveArrayRight(values: Array<Int>): Int {
    values.foldRight(0) { value, acc -> if (value > 0) return value; acc }
    return -1
}

private fun caseSharedSequenceRunningFolds() {
    for (scan in listOf(false, true)) for (indexed in listOf(false, true)) {
        for (source in listOf(emptyArray<String?>(), arrayOf<String?>(null), arrayOf("a", "bb", null), arrayOf("a", "stop", "never"))) {
            val trace = mutableListOf<String>()
            val sequence = Sequence {
                trace.add("iterator")
                object : Iterator<String?> {
                    var index = 0
                    override fun hasNext(): Boolean {
                        trace.add("has:$index")
                        return index < source.size
                    }
                    override fun next(): String? {
                        trace.add("pull:$index")
                        return source[index++]
                    }
                }
            }
            val operation: (Int, CharSequence?, String?) -> CharSequence? = { index, accumulator, value ->
                trace.add("callback:${if (indexed) index else 0}:$accumulator:$value")
                if (value == "stop") throw IllegalStateException("stop")
                "$accumulator|$value"
            }
            val result = if (indexed) {
                if (scan) sequence.scanIndexed<String?, CharSequence?>(null, operation)
                else sequence.runningFoldIndexed<String?, CharSequence?>(null, operation)
            } else {
                if (scan) sequence.scan<String?, CharSequence?>(null) { accumulator, value -> operation(0, accumulator, value) }
                else sequence.runningFold<String?, CharSequence?>(null) { accumulator, value -> operation(0, accumulator, value) }
            }
            val iterator = result.iterator()
            println("$scan:$indexed:created:$trace")
            try {
                while (iterator.hasNext()) println("${iterator.hasNext()}:${iterator.next()}:$trace")
                println("end:${iterator.hasNext()}:$trace")
            } catch (e: IllegalStateException) {
                println("${e.message}:$trace")
                try {
                    iterator.hasNext()
                } catch (failed: IllegalStateException) {
                    println("${failed.message}:$trace")
                }
            }
            val again = result.iterator()
            try {
                println("again:${again.next()}:$trace")
            } catch (_: NoSuchElementException) {
                println("again:end:$trace")
            }
        }
    }
}

private fun caseArrayRightReductions() {
    val values: Array<out String?> = arrayOf("a", null, "c")
    val trace = mutableListOf<String?>()
    println(values.foldRight(initial = "seed", operation = { value, acc -> trace.add(value); "($value:$acc)" }))
    println(trace)
    println(arrayOf("a", "b", "c").reduceRight { value, acc -> "($value:$acc)" })
    val indexedTrace = mutableListOf<String>()
    println(values.reduceRightIndexed { index, value, acc -> indexedTrace.add("$index:$value"); "$index:$value:$acc" })
    println(indexedTrace)
    println(emptyArray<String>().foldRight("seed") { _, _ -> error("unexpected") })
    println(arrayOf("one").reduceRight { _, _ -> error("unexpected") })
    println(arrayOf("one").reduceRightIndexed { _, _, _ -> error("unexpected") })
    try { emptyArray<String>().reduceRight { _, acc -> acc } }
    catch (e: UnsupportedOperationException) { println(e.message) }
    try { emptyArray<String>().reduceRightIndexed { _, _, acc -> acc } }
    catch (e: UnsupportedOperationException) { println(e.message) }
    val mutable = arrayOf(1, 2, 3)
    println(mutable.reduceRightIndexed { index, value, acc -> if (index == 1) mutable[0] = 9; value + acc })
    println(mutable.toList())
    println(lastPositiveArrayRight(arrayOf(4, 8, -1)))
    val rightInput = arrayOf<Long?>(3L, 2L, null, Long.MIN_VALUE)
    val rightEvents = mutableListOf<String>()
    try {
        rightInput.reduceRight { item, acc ->
            rightEvents.add("$item:$acc")
            if (item == null) rightInput[1] = 9L
            if (item == 3L) error("stop")
            if (item == null) null else item
        }
    } catch (e: IllegalStateException) { println(e.message) }
    println(rightEvents)
    println(arrayOf<Long?>(1L, 2L).reduceRight { _, _ -> null })
    val broadRight: Any? = arrayOf(1, 2).reduceRight<Any, Int> { item, acc -> "$item:$acc" }
    println(broadRight)
}

private class IndexedRunningFoldTrace(
    private val trace: MutableList<String>,
    private val reportedSize: Int,
    private val elements: List<String?>
) : Collection<String?> {
    override fun isEmpty(): Boolean = reportedSize == 0
    override fun contains(element: String?): Boolean = elements.contains(element)
    override fun containsAll(elements: Collection<String?>): Boolean = this.elements.containsAll(elements)
    override val size: Int get() {
        trace.add("size")
        return reportedSize
    }
    override fun iterator(): Iterator<String?> {
        trace.add("iterator")
        return object : Iterator<String?> {
            var index = 0
            override fun hasNext(): Boolean {
                trace.add("has:$index")
                return index < elements.size
            }
            override fun next(): String? {
                trace.add("pull:$index")
                return elements[index++]
            }
        }
    }
}

private fun caseIterableIndexedRunningFolds() {
    for (mode in 0..2) for (pattern in 0..4) {
        val trace = mutableListOf<String>()
        val data = when (pattern) {
            0 -> IndexedRunningFoldTrace(trace, 0, emptyList())
            1 -> IndexedRunningFoldTrace(trace, 0, listOf("ghost"))
            2 -> IndexedRunningFoldTrace(trace, 1, listOf(null))
            3 -> IndexedRunningFoldTrace(trace, 3, listOf("a", "stop", "never"))
            else -> IndexedRunningFoldTrace(trace, 3, listOf("a", "b", null))
        }
        val source: Iterable<String?> = if (pattern == 4) object : Iterable<String?> { override fun iterator(): Iterator<String?> = data.iterator() } else data
        val operation: (Int, CharSequence?, String?) -> CharSequence? = { index, acc, item ->
            trace.add("cb:$index:$acc:$item")
            if (item == "stop") throw IllegalStateException("stop")
            "$acc|$item"
        }
        try {
            val result: List<CharSequence?> =
                if (mode == 0) source.runningFoldIndexed(initial = null as CharSequence?, operation = operation)
                else if (mode == 1) source.scanIndexed(initial = null as CharSequence?, operation = operation)
                else source.runningReduceIndexed<CharSequence?, String?>(operation)
            println("$mode:$pattern:$result:$trace")
            try {
                (result as MutableList<CharSequence?>).add("extra")
                println("add:$result")
            } catch (_: UnsupportedOperationException) {
                println("immutable")
            } catch (_: ClassCastException) {
                println("immutable")
            }
        } catch (exception: IllegalStateException) {
            println("$mode:$pattern:IllegalStateException:${exception.message}:$trace")
        }
    }
}

private fun indexedFoldNonLocal(values: Iterable<Int>): Int {
    values.scanIndexed(0) { index, acc, value ->
        if (value == 2) return index + acc
        acc + value
    }
    return -1
}

@OptIn(ExperimentalUnsignedTypes::class)
private fun casePrimitiveArrayReductions() {
    val bytes = byteArrayOf(-128, 1, 127)
    println("${bytes.reduce { _, value -> value }}:${bytes.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${bytes.reduceOrNull(operation = { acc, _ -> acc })}:${bytes.reduceIndexedOrNull { _, _, value -> value }}")
    val shorts = shortArrayOf(-32768, 1, 32767)
    println("${shorts.reduce { _, value -> value }}:${shorts.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${shorts.reduceOrNull(operation = { acc, _ -> acc })}:${shorts.reduceIndexedOrNull { _, _, value -> value }}")
    val ints = intArrayOf(Int.MIN_VALUE, 2, Int.MAX_VALUE)
    println("${ints.reduce { _, value -> value }}:${ints.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${ints.reduceOrNull(operation = { acc, _ -> acc })}:${ints.reduceIndexedOrNull { _, _, value -> value }}")
    val longs = longArrayOf(Long.MIN_VALUE, 2L, Long.MAX_VALUE)
    println("${longs.reduce { _, value -> value }}:${longs.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${longs.reduceOrNull(operation = { acc, _ -> acc })}:${longs.reduceIndexedOrNull { _, _, value -> value }}")
    val floats = floatArrayOf(-0.0f, 2.0f, 0.0f)
    println("${floats.reduce { _, value -> value }}:${floats.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${floats.reduceOrNull(operation = { acc, _ -> acc })}:${floats.reduceIndexedOrNull { _, _, value -> value }}")
    val doubles = doubleArrayOf(-0.0, 2.0, 0.0)
    println("${doubles.reduce { _, value -> value }}:${doubles.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${doubles.reduceOrNull(operation = { acc, _ -> acc })}:${doubles.reduceIndexedOrNull { _, _, value -> value }}")
    val booleans = booleanArrayOf(true, false, true)
    println("${booleans.reduce { _, value -> value }}:${booleans.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${booleans.reduceOrNull(operation = { acc, _ -> acc })}:${booleans.reduceIndexedOrNull { _, _, value -> value }}")
    val chars = charArrayOf('a', 'm', 'z')
    println("${chars.reduce { _, value -> value }}:${chars.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${chars.reduceOrNull(operation = { acc, _ -> acc })}:${chars.reduceIndexedOrNull { _, _, value -> value }}")
    val ubytes = ubyteArrayOf(0u, 1u, UByte.MAX_VALUE)
    println("${ubytes.reduce { _, value -> value }}:${ubytes.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${ubytes.reduceOrNull(operation = { acc, _ -> acc })}:${ubytes.reduceIndexedOrNull { _, _, value -> value }}")
    val ushorts = ushortArrayOf(0u, 1u, UShort.MAX_VALUE)
    println("${ushorts.reduce { _, value -> value }}:${ushorts.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${ushorts.reduceOrNull(operation = { acc, _ -> acc })}:${ushorts.reduceIndexedOrNull { _, _, value -> value }}")
    val uints = uintArrayOf(0u, 1u, UInt.MAX_VALUE)
    println("${uints.reduce { _, value -> value }}:${uints.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${uints.reduceOrNull(operation = { acc, _ -> acc })}:${uints.reduceIndexedOrNull { _, _, value -> value }}")
    val ulongs = ulongArrayOf(0uL, 1uL, ULong.MAX_VALUE)
    println("${ulongs.reduce { _, value -> value }}:${ulongs.reduceIndexed { i, acc, value -> if (i == 1) value else acc }}:${ulongs.reduceOrNull(operation = { acc, _ -> acc })}:${ulongs.reduceIndexedOrNull { _, _, value -> value }}")
    var calls = ""
    println(ints.reduceIndexed { index, acc, value -> calls += "$index:$acc:$value;"; value })
    println(calls)
    val live = longArrayOf(Long.MIN_VALUE, 2L, 3L)
    val observed = mutableListOf<Long>()
    println(live.reduce { _, value -> observed.add(value); if (value == 2L) live[2] = Long.MAX_VALUE; value })
    println(observed)
    observed.clear()
    try { live.reduceOrNull { _, value -> observed.add(value); if (value == 2L) error("reduce stop"); value } }
    catch (e: IllegalStateException) { println("${e.message}:$observed") }
    println(floatArrayOf(-0.0f, Float.NaN).reduce { acc, _ -> acc }.toBits())
    println(doubleArrayOf(-0.0, Double.NaN).reduceOrNull { acc, _ -> acc }?.toBits())
    println(floatArrayOf(-0.0f, Float.NaN).reduceOrNull { _, value -> value }?.isNaN())
    println(doubleArrayOf(-0.0, Double.NaN).reduce { _, value -> value }.isNaN())
    fun escapeSignedReduce(nullable: Boolean): String {
        if (nullable) ints.reduceOrNull { acc, value -> if (value == 2) return "nullable:$acc:$value"; value }
        else ints.reduce { acc, value -> if (value == 2) return "required:$acc:$value"; value }
        return "miss"
    }
    println(escapeSignedReduce(false))
    println(escapeSignedReduce(true))
    println(primitiveReduceNonLocal(ints))
    println(primitiveUnsignedReduceNonLocal(ulongs))
    println(intArrayOf(4).reduceOrNull { _, _ -> error("unexpected callback") })
    println(byteArrayOf().reduceOrNull { _, _ -> error("unexpected callback") })
    println(ulongArrayOf().reduceIndexedOrNull { _, _, _ -> error("unexpected callback") })
    try { println(byteArrayOf().reduce { _, v -> v }) } catch (e: UnsupportedOperationException) { println(e.message) }
    try { println(uintArrayOf().reduceIndexed { _, _, v -> v }) } catch (e: UnsupportedOperationException) { println(e.message) }
    val absent: IntArray? = null
    println(absent?.reduceIndexedOrNull { _, _, v -> v })
    println("[jvm_declared_map_flat_map]")
    caseDeclaredMapFlatMapJvm()
}
