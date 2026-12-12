// KSP-424: List access functions are provided by bundled Kotlin source
// (ListAccessHOF.kt / ListSearchHOF.kt), not by kk_list_* runtime bridges.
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

private fun case_list_array_join_ksp620() {
    val list: List<Int?> = listOf(1, null, 3)
    val array: Array<Int?> = arrayOf(1, null, 3)

    println(list.joinToString("|", "<", ">", 2, "..."))
    println(array.joinToString("|", "<", ">", 2, "..."))
    println(list.joinToString("|", "<", ">", 2, "...") { it.toString() })
    println(array.joinToString("|", "<", ">", 2, "...") { it.toString() })

    val listBuffer = StringBuilder()
    list.joinTo(listBuffer, "|", "<", ">", 2, "...")
    println(listBuffer)

    val arrayBuffer = StringBuilder()
    array.joinTo(arrayBuffer, "|", "<", ">", 2, "...") { it.toString() }
    println(arrayBuffer)

    println(emptyList<Int>().joinToString("|", "<", ">", 2, "..."))
    println(emptyArray<Int>().joinToString("|", "<", ">", 2, "..."))
}

private fun case_list_as_reversed() {
    println(listOf(1, 2, 3).asReversed())
    println(listOf("a", "b", "c").asReversed())
    println(emptyList<Int>().asReversed())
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

    println(values.groupBy { it.length })
    println(values.groupBy({ it.length }, { it.uppercase() }))

    val groupByToDestination = mutableMapOf<Int, MutableList<String>>()
    println(values.groupByTo(groupByToDestination) { it.length })

    val groupByToTransformedDestination = mutableMapOf<Int, MutableList<Int>>()
    println(values.groupByTo(groupByToTransformedDestination, { it.length }, { it.length * 2 }))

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

private fun case_list_binary_search() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.binarySearch(3))
    println(list.binarySearch(1))
    println(list.binarySearch(5))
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

private fun case_list_comparator_consumers() {
    val values = listOf("a", "bb", "ccc", "dddd")
    val comparator: Comparator<Any> = Comparator { left, right ->
        left.toString().length - right.toString().length
    }

    println(values.maxWith(comparator))
    println(values.maxWithOrNull(comparator))
    println(values.minWith(comparator))
    println(values.minWithOrNull(comparator))
    println(values.sortedWith(comparator))
    println(values.sortedByDescending { value ->
        if (value.length % 2 == 0) null else value.length
    })

    val mutableValues = mutableListOf("a", "bb", "ccc", "dddd")
    mutableValues.sortWith(comparator)
    println(mutableValues)
}

private fun case_list_contains_all() {
    val list = listOf(1, 2, 3, 4, 5)
    println(list.containsAll(listOf(1, 3)))
    println(list.containsAll(listOf(1, 6)))
    println(list.containsAll(emptyList()))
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
}

private fun case_list_fold_right() {
    val list = listOf(1, 2, 3, 4)
    // foldRight: ((1, (2, (3, (4, ""))))) → "1234"
    val result = list.foldRight("") { item, acc -> "$item$acc" }
    println(result)  // 1234

    val sum = list.foldRight(0) { item, acc -> item + acc }
    println(sum)  // 10

    // foldRightIndexed
    val indexed = list.foldRightIndexed("") { idx, item, acc -> "[$idx:$item]$acc" }
    println(indexed)  // [0:1][1:2][2:3][3:4]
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

private fun case_list_indexed_helpers() {
    val values = listOf("a", "bb")
    values.forEachIndexed { index, value ->
        println(index)
        println(value)
    }
    println(values.mapIndexed { index, value -> index + value.length })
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
}

private fun case_list_ksp429_surface() {
    val values = listOf(1, 2, 3)
    println(listOf("a" to 1, "b" to 2, "a" to 3).toMap())
    println(values.toSet())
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

fun main() {
    println("=== list_access_basic ===")
    case_list_access_basic()
    println("=== list_array_join_ksp620 ===")
    case_list_array_join_ksp620()
    println("=== list_as_reversed ===")
    case_list_as_reversed()
    println("=== list_associate_group_hofs ===")
    case_list_associate_group_hofs()
    println("=== list_binary_search ===")
    case_list_binary_search()
    println("=== list_binary_search_comparator ===")
    case_list_binary_search_comparator()
    println("=== list_comparator_consumers ===")
    case_list_comparator_consumers()
    println("=== list_contains_all ===")
    case_list_contains_all()
    println("=== list_filter_is_instance ===")
    case_list_filter_is_instance()
    println("=== list_fold_right ===")
    case_list_fold_right()
    println("=== list_get_or_null ===")
    case_list_get_or_null()
    println("=== list_hof_transform_type_tag ===")
    case_list_hof_transform_type_tag()
    println("=== list_index_of ===")
    case_list_index_of()
    println("=== list_indexed ===")
    case_list_indexed()
    println("=== list_indexed_helpers ===")
    case_list_indexed_helpers()
    println("=== list_indexed_ops ===")
    case_list_indexed_ops()
    println("=== list_ksp429_surface ===")
    case_list_ksp429_surface()
    println("=== list_max_min_with ===")
    case_list_max_min_with()
    println("=== list_maxby_minby ===")
    case_list_maxby_minby()
    println("=== list_minof_float_double_nan ===")
    case_list_minof_float_double_nan()
}
