// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the original explicit official stdlib-only classpath (no reflect).
// DIFF_JVM_RUNTIME_PARITY: official-class-with-stdlib

private val aggregateRows = mutableListOf<String>()

private fun <T> observeBundledAggregates(value: T) {
    val text = value.toString()
    aggregateRows.add(text)
    println(text)
}

private fun caseBundledStdlibCollectionAggregates() {
    val values: Iterable<Int> = listOf(3, 1, 2)
    observeBundledAggregates(values.maxOrNull())
    observeBundledAggregates(values.minOrNull())
    observeBundledAggregates(values.count { it > 1 })
    val collection: Collection<Int> = listOf(3, 1, 2)
    observeBundledAggregates(collection.maxOrNull())
    observeBundledAggregates(collection.minOrNull())
    observeBundledAggregates(collection.count { it > 1 })
    observeBundledAggregates(emptyList<Int>().maxOrNull())
    observeBundledAggregates(emptyList<Int>().minOrNull())
    observeBundledAggregates(listOf("pear", "apple").maxOrNull())
    observeBundledAggregates(listOf("pear", "apple").minOrNull())
    observeBundledAggregates(listOf(3.5, 1.25).maxOrNull())
    observeBundledAggregates(listOf(3.5, 1.25).minOrNull())
    observeBundledAggregates(listOf(3.5f, 1.25f).maxOrNull())
    observeBundledAggregates(listOf(3.5f, 1.25f).minOrNull())
    check(aggregateRows == listOf("3", "1", "2", "3", "1", "2", "null", "null", "pear", "apple", "3.5", "1.25", "3.5", "1.25"))
}

private fun case_associate_to_destinations() {
    val words = listOf("aa", "b", "ac")
    val destination = linkedMapOf("x" to 17)
    val transform: (String) -> Pair<Char, Int> = { it.first() to it.length }
    val actual = words.associateTo(destination = mutableMapOf<Char, Number>(), transform = transform)
    println(actual)
    println(words.associateTo(mutableMapOf()) { it to it.length })
    val fromExpectedType: MutableMap<String, Int> = words.associateTo(mutableMapOf()) { it to it.length }
    println(fromExpectedType)
    val returned = words.associateTo(destination = destination) { it.take(1) to it.length }
    println(returned === destination)
    println(returned)
    println(words.asSequence().associateTo(mutableMapOf<Char, Int>(), transform))
    println(arrayOf("z", "yy").associateTo(mutableMapOf<Char, Int>(), transform))
    println("aba".associateTo(mutableMapOf<Char, Boolean>()) { it to (it == 'b') })
    val absent: List<String>? = null
    println(absent?.associateTo(mutableMapOf<Char, Int>(), transform))
}

private class DestinationBag<T>(val item: T)

private fun <T, R, L : MutableList<in R>> DestinationBag<T>.populate(
    destination: L,
    transform: (T) -> R
): L {
    destination.add(transform(item))
    return destination
}

private fun acceptBroadResult(value: Any?) {
    println(value)
}

private fun case_nested_factory_under_broad_context() {
    val bag = DestinationBag("abc")
    val result = bag.populate(mutableListOf()) { it.length }
    result.add(25)
    println(result)
    acceptBroadResult(bag.populate(mutableListOf()) { it.length })
    println(bag.populate(mutableListOf()) { it.length })
}

private fun case_array_sequence_destinations() {
    val items: Array<out String?> = arrayOf("aa", null, "b", "ac")
    val selector: (String?) -> Int? = { it?.length }
    val transform: (String?) -> String = { it ?: "empty" }
    val destination = linkedMapOf<Int?, MutableList<String>>(2 to mutableListOf("seed"))

    val returned = items.groupByTo(destination = destination, keySelector = selector, valueTransform = transform)
    println(returned === destination)
    println(returned)
    println(items.groupByTo(mutableMapOf()) { it?.length })
    println(items.associateByTo(mutableMapOf()) { it?.length })
    println(items.associateByTo(mutableMapOf<Any?, CharSequence>(), selector, transform))

    val sequence = items.asSequence()
    println(sequence.groupByTo(mutableMapOf<Any?, MutableList<CharSequence>>(), selector, transform))
    println(sequence.groupByTo(mutableMapOf<Int?, MutableList<String?>>()) { it?.length })
    println(sequence.associateByTo(mutableMapOf<Int?, String?>(), selector))
    println(sequence.associateByTo(mutableMapOf<Int?, String>(), selector, transform))

    val missing: Sequence<String?>? = null
    println(missing?.groupByTo(mutableMapOf<Int?, MutableList<String?>>(), selector))
}

fun main() {
    println("[array_sequence_destinations]")
    case_array_sequence_destinations()
    println("[bundled_stdlib_collection_aggregates]")
    caseBundledStdlibCollectionAggregates()
    println("[associate_to_destinations]")
    case_associate_to_destinations()
    println("[nested_factory_under_broad_context]")
    case_nested_factory_under_broad_context()
}
