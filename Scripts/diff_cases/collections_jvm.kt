// DIFF_JVM
// DIFF_SKIP_NATIVE: This regression exercises JVM interface dispatch.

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

private fun case_list_average_overflow() {
    println(listOf(Int.MAX_VALUE, Int.MAX_VALUE).average())
    println(listOf(2_000_000_000, 2_000_000_000, 2_000_000_000).average())
    println(setOf(Int.MAX_VALUE, Int.MAX_VALUE - 1).average())
    println(listOf(Long.MAX_VALUE, Long.MAX_VALUE).average())
    println(listOf<Short>(Short.MAX_VALUE, Short.MAX_VALUE).average())
    println(listOf<Byte>(Byte.MAX_VALUE, Byte.MAX_VALUE).average())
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
}

private fun case_list_drop_last_while() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.dropLastWhile { it > 3 })
    println(list.dropLastWhile { it < 10 })
    println(list.dropLastWhile { it == 0 })
    println(emptyList<Int>().dropLastWhile { it > 0 })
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

// IndexOutOfBoundsException messages match the JVM ArrayList.
private fun case_list_get_add_index_messages() {
    val l = mutableListOf(1, 2, 3)
    try { l[5] } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { listOf(1, 2, 3)[5] } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l.add(10, 0) } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l[10] = 0 } catch (e: IndexOutOfBoundsException) { println(e.message) }
    try { l.removeAt(10) } catch (e: IndexOutOfBoundsException) { println(e.message) }
}

private fun case_list_index_properties() {
    val values = listOf(1, 2, 3)
    println(values.lastIndex)
    println(values.indices.toList())

    val empty = emptyList<Int>()
    println(empty.lastIndex)
    println(empty.indices.toList())

    println("abc".lastIndex)
    println("".lastIndex)
    val sequence: CharSequence = "abc"
    println(sequence.indices.toList())
    val emptySequence: CharSequence = ""
    println(emptySequence.indices.toList())
}

private fun case_iterable_list_copy_routes() {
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
private fun case_list_ksp429_safe_join_defaults() {
    val values: List<String>? = listOf("one", "two")
    println(values?.joinToString(","))
    println(values?.joinToString(prefix = "<", postfix = ">"))
    println(values?.joinToString(limit = 1))
    println(values?.joinToString(truncated = "more", limit = 1))
    val absent: List<String>? = null
    println(absent?.joinToString(limit = 1))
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

private fun case_list_plus_minus() {
    val list = listOf(1, 2, 3)
    println(list + 4)
    println(list + listOf(4, 5))
    println(list - 2)
    println(list - listOf(2, 3))
    println(list - setOf(1, 3))
    println(list)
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

private fun case_list_take_drop_last() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.takeLast(3))
    println(list.dropLast(2))
    println(list.takeLast(0))
    println(list.dropLast(0))
    println(list.takeLast(10))
    println(list.dropLast(10))
}

private fun case_list_to_map() {
    val list = listOf("a" to 1, "b" to 2, "c" to 3)
    val map = list.toMap()
    println(map)
    println(listOf("a" to 1, "b" to 2, "a" to 3).toMap())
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
}

private fun case_list_transforms() {
    val list = listOf(3, 1, 2, 1)
    println(list.take(3))
    println(list.drop(2))
    println(list.reversed())
    println(list.sorted())
    println(list.distinct())
}

private fun case_list_unbound_property_reference() {
    val size = List<Int>::size
    println(size.get(listOf(1, 2)))
    println(size.get(emptyList<Int>()))
    val mutableSize = MutableList<Int>::size
    println(mutableSize.get(mutableListOf(1, 2, 3)))
}

private fun case_list_unzip() {
    // Zip lists of different lengths (truncates to shorter)
    val long = listOf(1, 2, 3, 4, 5)
    val short = listOf("x", "y")
    println(long.zip(short))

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

private fun caseIterableSetAlgebra() {
    val source: Iterable<String?> = listOf("b", null, "a", "b", "c")
    val other: Iterable<String?> = listOf("a", null, "d", "a")
    val empty = emptyList<String?>()
    println(source.intersect(other = other))
    println(source union other)
    println(source subtract other)
    println(source union empty)
    println(empty intersect source)
    println(source subtract source)
}

private class SearchInput<T>(private val values: List<T>) : Iterable<T> {
    override fun iterator(): Iterator<T> = values.iterator()
}

private fun caseIterableSearch() {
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
}

private fun caseCollectionNullableEnds() {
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

private fun caseCollectionRequiredEnds() {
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

private fun caseIterableTraversal() {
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
}

private fun caseIterableQuantifiers() {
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
    println("[iterable_search]")
    caseIterableSearch()
    println("[collection_nullable_ends]")
    caseCollectionNullableEnds()
    println("[collection_required_ends]")
    caseCollectionRequiredEnds()
    println("[iterable_element_access]")
    caseIterableElementAccess()
    println("[collection_cardinality]")
    caseCollectionCardinality()
    println("[collection_primitive_arrays]")
    caseCollectionPrimitiveArrays()
    println("[iterable_traversal]")
    caseIterableTraversal()
    println("[mutable_collection_add_all]")
    caseMutableCollectionAddAll()
    println("[mutable_collection_bulk_filtering]")
    caseMutableCollectionBulkFiltering()
    println("[iterable_minus_overloads]")
    caseIterableMinusOverloads()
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
    println("[set_backed_interface_dispatch] ${caseSetBackedInterfaceDispatch()}")
    println("[primitive_map_boxing] ${casePrimitiveMapBoxing()}")

    println("[list_associate]")
    case_list_associate()
    println("[jvm_imported_generic_nullability]")
    caseJvmImportedGenericNullability()
    println("[list_associate_by]")
    case_list_associate_by()
    println("[list_associate_with]")
    case_list_associate_with()
    println("[list_average_overflow]")
    case_list_average_overflow()
    println("[list_chunked_invalid_size]")
    case_list_chunked_invalid_size()
    println("[list_chunked_windowed]")
    case_list_chunked_windowed()
    println("[list_destructuring]")
    case_list_destructuring()
    println("[list_drop_last_while]")
    case_list_drop_last_while()
    println("[list_element_at]")
    case_list_element_at()
    println("[list_get_add_index_messages]")
    case_list_get_add_index_messages()
    println("[list_index_properties]")
    case_list_index_properties()
    println("[iterable_list_copy_routes]")
    case_iterable_list_copy_routes()
    println("[list_iterator]")
    case_list_iterator()
    println("[list_join_to_string]")
    case_list_join_to_string()
    println("[list_ksp429_safe_join_defaults]")
    case_list_ksp429_safe_join_defaults()
    println("[list_map_not_null]")
    case_list_map_not_null()
    println("[iterable_stable_natural_sort]")
    case_iterable_stable_natural_sort()
    println("[list_of]")
    case_list_of()
    println("[list_partition]")
    case_list_partition()
    println("[list_plus_minus]")
    case_list_plus_minus()
    println("[list_sublist]")
    case_list_sublist()
    println("[list_take_drop_last]")
    case_list_take_drop_last()
    println("[list_to_map]")
    case_list_to_map()
    println("[iterable_set_conversions]")
    case_iterable_set_conversions()
    println("[list_transforms]")
    case_list_transforms()
    println("[list_unbound_property_reference]")
    case_list_unbound_property_reference()
    println("[list_unzip]")
    case_list_unzip()
    println("[list_zip]")
    case_list_zip()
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
