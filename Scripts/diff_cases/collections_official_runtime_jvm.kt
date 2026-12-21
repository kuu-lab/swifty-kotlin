// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the JVM official-runtime producer contract of runM11.
// DIFF_JVM_RUNTIME_PARITY: official-class

private fun <T> observeCollectionOfficial(results: MutableList<String>, value: T) {
    val text = value.toString()
    results.add(text)
    println(text)
}

private fun caseCollectionIndexPropertiesUseKotlinGetters() {
    val results = mutableListOf<String>()
    val values = listOf("first", "second")
    val collection: Collection<String> = values
    observeCollectionOfficial(results, collection.indices)
    observeCollectionOfficial(results, values.lastIndex)
    for (i in values.indices) observeCollectionOfficial(results, values[i])
    observeCollectionOfficial(results, emptyList<String>().indices.isEmpty())
    check(results == listOf("0..1", "1", "first", "second", "true"))
}

private fun caseEmptyCollectionFactoriesUsePublicABI() {
    val results = mutableListOf<String>()
    observeCollectionOfficial(results, emptyList<Int>() === listOf<Int>())
    observeCollectionOfficial(results, emptySet<Int>() === setOf<Int>())
    observeCollectionOfficial(results, emptyMap<Int, Int>() === mapOf<Int, Int>())
    check(results == listOf("true", "true", "true"))
}

private fun caseKuu2849CollectionTakeDropVariants() {
    val results = mutableListOf<String>()
    val list = listOf(1, 2, 3)
    observeCollectionOfficial(results, list.takeLast(2))
    observeCollectionOfficial(results, list.takeWhile { it < 3 })
    observeCollectionOfficial(results, list.dropWhile { it < 2 })
    observeCollectionOfficial(results, list.dropLastWhile { it > 1 })

    val iterable: Iterable<Int> = sequenceOf(1, 2, 3).asIterable()
    observeCollectionOfficial(results, iterable.takeWhile { it < 3 })
    observeCollectionOfficial(results, iterable.dropWhile { it < 2 })
    check(results == listOf("[2, 3]", "[1, 2]", "[2, 3]", "[1]", "[1, 2]", "[2, 3]"))
}

private fun caseKuu4532ArrayWithIndex() {
    val results = mutableListOf<String>()
    for ((index, value) in intArrayOf(10, 20, 30).withIndex()) {
        observeCollectionOfficial(results, index + value)
    }
    val indexed = intArrayOf(1, 2).withIndex()
    for ((index, value) in indexed) observeCollectionOfficial(results, "$index:$value")
    val strings = arrayOf("a", "b")
    for ((index, value) in strings.withIndex()) observeCollectionOfficial(results, "$index=$value")
    check(results == listOf("10", "21", "32", "0:1", "1:2", "0=a", "1=b"))
}

fun main() {
    println("[collectionIndexPropertiesUseKotlinGetters]")
    caseCollectionIndexPropertiesUseKotlinGetters()
    println("[emptyCollectionFactoriesUsePublicABI]")
    caseEmptyCollectionFactoriesUsePublicABI()
    println("[kuu2849CollectionTakeDropVariants]")
    caseKuu2849CollectionTakeDropVariants()
    println("[kuu4532ArrayWithIndex]")
    caseKuu4532ArrayWithIndex()
}
