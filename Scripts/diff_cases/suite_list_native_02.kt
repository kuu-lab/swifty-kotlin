private fun case_list_of_not_null() {
    println(listOfNotNull(1, null, 2, null, 3))
    println(listOfNotNull<Int>(null, null))
    println(listOfNotNull("a", null, "b"))
    println(listOfNotNull<String>())
    println(listOfNotNull(9))
    println(listOfNotNull<Int>(null))
}

private fun case_list_of_not_null_spread() {
    val values: Array<Int?> = arrayOf(null, 4, 5)
    println(listOfNotNull(*values))
    println(listOfNotNull(1, *values, 8))
    println(listOfNotNull(*emptyArray<Int?>()))
    println(listOfNotNull(9))
    val nested = listOfNotNull(values)
    println(nested.size)
    println(nested[0].size)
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
}

private fun case_list_reversed_asreversed() {
    // Comprehensive tests for asReversed() vs reversed() behavior differences

    // Basic behavior comparison
    println("=== Basic Behavior Comparison ===")

    // Basic reversed() returns a new list
    val list = listOf(1, 2, 3, 4, 5)
    val rev = list.reversed()
    println("original: $list")
    println("reversed(): $rev")
    println("same reference: ${list === rev}")

    // Basic asReversed() returns a reversed view
    val asRev = list.asReversed()
    println("asReversed(): $asRev")
    println("same reference: ${list === asRev}")

    // Mutable list - independent copy vs view
    println("\n=== Mutable List - Copy vs View ===")

    // reversed() on mutable list returns independent copy
    val mutable = mutableListOf(10, 20, 30)
    val mutableRev = mutable.reversed()
    println("before change - mutable: $mutable, reversed(): $mutableRev")
    mutable[0] = 99
    println("after change - mutable: $mutable, reversed(): $mutableRev")

    // asReversed() on mutable list reflects changes
    val mutable2 = mutableListOf(10, 20, 30)
    val view = mutable2.asReversed()
    println("before change - mutable2: $mutable2, asReversed(): $view")
    mutable2[0] = 99
    println("after index change - mutable2: $mutable2, asReversed(): $view")
    mutable2.add(40)
    println("after add - mutable2: $mutable2, asReversed(): $view")
    mutable2.removeAt(1)
    println("after remove - mutable2: $mutable2, asReversed(): $view")

    // Edge cases
    println("\n=== Edge Cases ===")

    // Single element
    val single = listOf(42)
    println("single.reversed(): ${single.reversed()}")
    println("single.asReversed(): ${single.asReversed()}")

    // Empty list
    val empty = emptyList<Int>()
    println("empty.reversed(): ${empty.reversed()}")
    println("empty.asReversed(): ${empty.asReversed()}")

    // String list
    val stringList = listOf("a", "b", "c")
    println("stringList.reversed(): ${stringList.reversed()}")
    println("stringList.asReversed(): ${stringList.asReversed()}")

    // Double reversed
    val doubleRev = listOf(1, 2, 3).reversed().reversed()
    val doubleAsRev = listOf(1, 2, 3).asReversed().asReversed()
    println("double reversed(): $doubleRev")
    println("double asReversed(): $doubleAsRev")

    // Operations on reversed collections
    println("\n=== Operations on Reversed Collections ===")

    // Size and indexing on reversed view
    val view2 = listOf(5, 10, 15).asReversed()
    println("view2.size: ${view2.size}")
    println("view2[0]: ${view2[0]}")
    println("view2[2]: ${view2[2]}")

    // Map operations
    val revMap = listOf(1, 2, 3).reversed().map { it * 2 }
    val asRevMap = listOf(1, 2, 3).asReversed().map { it * 2 }
    println("reversed().map(): $revMap")
    println("asReversed().map(): $asRevMap")

    // Filter operations
    val revFilter = listOf(1, 2, 3, 4, 5).reversed().filter { it > 3 }
    val asRevFilter = listOf(1, 2, 3, 4, 5).asReversed().filter { it > 3 }
    println("reversed().filter(): $revFilter")
    println("asReversed().filter(): $asRevFilter")

    // Performance characteristics test
    println("\n=== Performance Characteristics ===")

    // Multiple calls to reversed() create new lists
    val original = listOf(1, 2, 3, 4, 5)
    val rev1 = original.reversed()
    val rev2 = original.reversed()
    println("rev1 === rev2: ${rev1 === rev2}")
    println("rev1 == rev2: ${rev1 == rev2}")

    // Multiple calls to asReversed() return same view
    val asRev1 = original.asReversed()
    val asRev2 = original.asReversed()
    println("asRev1 === asRev2: ${asRev1 === asRev2}")
    println("asRev1 == asRev2: ${asRev1 == asRev2}")

    // Type preservation
    println("\n=== Type Preservation ===")

    // String operations
    val stringRev = "hello".reversed()
    println("string.reversed(): $stringRev")

    // Mutable operations on view
    println("\n=== Mutable Operations on View ===")

    val mutable3 = mutableListOf(1, 2, 3, 4, 5)
    val view3 = mutable3.asReversed()

    println("before: mutable3=$mutable3, view=$view3")

    // Modify original
    mutable3[4] = 88
    println("after mutable3[4]=88: mutable3=$mutable3, view=$view3")

    // Complex operations
    println("\n=== Complex Operations ===")

    // Chained operations
    val chainRev = listOf(1, 2, 3, 4, 5).reversed().reversed().asReversed()
    val chainAsRev = listOf(1, 2, 3, 4, 5).asReversed().reversed().asReversed()
    println("chain reversed(): $chainRev")
    println("chain asReversed(): $chainAsRev")

    // Sorting after reversing
    val sortAfterRev = listOf(3, 1, 4, 1, 5).reversed().sorted()
    val sortAfterAsRev = listOf(3, 1, 4, 1, 5).asReversed().sorted()
    println("reversed().sorted(): $sortAfterRev")
    println("asReversed().sorted(): $sortAfterAsRev")

    // Large collection test
    println("\n=== Large Collection Test ===")

    val largeList = (1..100).toList()
    val largeRev = largeList.reversed()
    val largeAsRev = largeList.asReversed()

    println("largeList.first(): ${largeList.first()}")
    println("largeRev.first(): ${largeRev.first()}")
    println("largeAsRev.first(): ${largeAsRev.first()}")
    println("largeList.last(): ${largeList.last()}")
    println("largeRev.last(): ${largeRev.last()}")
    println("largeAsRev.last(): ${largeAsRev.last()}")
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

private fun case_list_slice() {
    val list = listOf(0, 1, 2, 3, 4, 5)
    println(list.slice(1..3))   // [1, 2, 3]
    println(list.slice(0..0))   // [0]
    println(list.slice(2..5))   // [2, 3, 4, 5]
    println(list.slice(listOf(0, 2, 4)))  // [0, 2, 4]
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

private fun case_list_sorted_variants() {
    val list = listOf(3, 1, 4, 1, 5, 9, 2, 6)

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

    // --- String?.orEmpty() ---
    val nullStr: String? = null
    println(nullStr.orEmpty())
    println(nullStr.orEmpty().length)

    val nonNullStr: String? = "hello"
    println(nonNullStr.orEmpty())
    println(nonNullStr.orEmpty().length)
}

fun main() {
    println("=== list_of_not_null ===")
    case_list_of_not_null()
    println("=== list_of_not_null_spread ===")
    case_list_of_not_null_spread()
    println("=== list_oneach ===")
    case_list_oneach()
    println("=== list_orempty ===")
    case_list_orempty()
    println("=== list_reduce_indexed ===")
    case_list_reduce_indexed()
    println("=== list_reversed_asreversed ===")
    case_list_reversed_asreversed()
    println("=== list_scan_reduce ===")
    case_list_scan_reduce()
    println("=== list_search_predicates ===")
    case_list_search_predicates()
    println("=== list_slice ===")
    case_list_slice()
    println("=== list_sort_max_min ===")
    case_list_sort_max_min()
    println("=== list_sorted_variants ===")
    case_list_sorted_variants()
    println("=== list_sumof_maxby_minby ===")
    case_list_sumof_maxby_minby()
    println("=== list_sumof_numeric ===")
    case_list_sumof_numeric()
    println("=== list_to_array ===")
    case_list_to_array()
    println("=== list_to_array_basic ===")
    case_list_to_array_basic()
    println("=== list_windowed_invalid_size ===")
    case_list_windowed_invalid_size()
    println("=== list_windowed_non_positive ===")
    case_list_windowed_non_positive()
    println("=== list_windowed_transform ===")
    case_list_windowed_transform()
    println("=== list_zip_unzip ===")
    case_list_zip_unzip()
    println("=== list_zipwithnext_orempty ===")
    case_list_zipwithnext_orempty()
}
