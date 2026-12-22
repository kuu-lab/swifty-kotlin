import kotlin.sequences.indexOf as findFirst
import kotlin.sequences.lastIndexOf as findLast

private fun <T> firstIndex(sequence: Sequence<T>, element: T): Int =
    sequence.findFirst(element = element)

private fun <T> lastIndex(sequence: Sequence<T>, element: T): Int =
    sequence.findLast(element = element)

private class SearchKey(val id: Int, val isNeedle: Boolean = false) {
    override fun equals(other: Any?): Boolean = isNeedle && other is SearchKey && id == other.id
    override fun hashCode(): Int = id
}

private fun sequenceElementSearch() {
    var pulls = 0
    val source = sequenceOf<Int?>(null, 2, null, 2, 3).map { pulls++; it }
    println(firstIndex(source, 2))
    println(pulls)
    println(lastIndex(source, 2))
    println(pulls)
    println(firstIndex(source, null))
    println(lastIndex(source, null))
    println(firstIndex(emptySequence<String>(), "missing"))
    println(lastIndex(source, 9))
    val throwing = sequenceOf(1, 2).map { if (it == 2) throw IllegalArgumentException("upstream") else it }
    println(firstIndex(throwing, 1))
    try {
        println(lastIndex(throwing, 1))
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    val keys = sequenceOf(SearchKey(3), SearchKey(5), SearchKey(3))
    println(firstIndex(keys, SearchKey(3, isNeedle = true)))
    println(lastIndex(keys, SearchKey(3, isNeedle = true)))
}

var hashes = 0
class Key(val n: Int) {
    override fun equals(other: Any?): Boolean = other is Key && n == other.n
    override fun hashCode(): Int { hashes++; return n }
}
fun main() {
    println(sequenceOf(Key(1), Key(1), Key(2)).distinct().count()); println(hashes)
    var reads = 0
    val dropped = sequenceOf(1, 2, 3).onEach { reads++ }.dropWhile { it < 2 }.iterator()
    println(dropped.next()); println(reads)
    println(dropped.hasNext()); println(reads); println(dropped.next()); println(reads)
    sequenceElementSearch()
}
