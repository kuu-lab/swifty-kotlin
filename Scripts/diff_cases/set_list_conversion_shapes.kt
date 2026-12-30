class Sized(private val items: List<Int>) : AbstractCollection<Int>() {
    override val size: Int
        get() {
            println("size")
            return items.size
        }

    override fun iterator(): Iterator<Int> = items.iterator()
}

class Chars(private val text: String, private val reported: Int) : CharSequence {
    override val length: Int get() = reported
    override fun get(index: Int): Char = text[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence =
        text.substring(startIndex, endIndex)
}

fun rejectsAdd(set: Set<Int>): Boolean = runCatching { (set as MutableSet<Int>).add(99) }.isFailure

fun main() {
    println("[collection.toSet]")
    println(rejectsAdd(Sized(listOf()).toSet()))
    println(rejectsAdd(Sized(listOf(7)).toSet()))
    println(rejectsAdd(Sized(listOf(7, 7)).toSet()))
    println(Sized(listOf(7, 8, 7)).toSet())
    println("[iterable.toSet]")
    println(rejectsAdd(Iterable { listOf<Int>().iterator() }.toSet()))
    println(rejectsAdd(Iterable { listOf(7, 7).iterator() }.toSet()))
    println(Iterable { listOf(7, 8, 7).iterator() }.toSet())
    println("[array.toSet]")
    println(rejectsAdd(arrayOf<Int>().toSet()))
    println(rejectsAdd(arrayOf(7).toSet()))
    println(rejectsAdd(arrayOf(7, 7).toSet()))
    println(arrayOf(7, 8, 7).toSet())
    println("[sequence.toSet]")
    println(rejectsAdd(sequenceOf<Int>().toSet()))
    println(rejectsAdd(sequenceOf(7).toSet()))
    println(rejectsAdd(sequenceOf(7, 7).toSet()))
    println("[charSequence.toSet]")
    println("".toSet() === emptySet<Char>())
    println("a".toSet())
    println("abca".toSet())
    println(runCatching { Chars("ab", -1).toSet() }.isFailure)
    println("[toMutableList]")
    println(Sized(listOf(7, 8)).toMutableList())
    val asIterable: Iterable<Int> = Sized(listOf(7, 8))
    println(asIterable.toMutableList())
    println(Iterable { listOf(7, 8).iterator() }.toMutableList())
    println("[toList]")
    println(Sized(listOf(7, 8)).toList())
}
