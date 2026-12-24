import kotlin.sequences.elementAtOrElse as indexed

private fun <T> lookup(sequence: Sequence<T>, index: Int, fallback: (Int) -> T): T =
    sequence.indexed(index = index, defaultValue = fallback)
private fun elementAtOrElseControls() {
    var pulls = 0
    var fallbacks = 0
    val seq = sequenceOf(10, 20, 30).map { pulls++; it }
    val fallback: (Int) -> Int = { fallbacks++; it * 100 }
    println(lookup(seq, -1, fallback))
    println("$pulls:$fallbacks")
    println(lookup(seq, 1, fallback))
    println("$pulls:$fallbacks")
    println(lookup(seq, 7, fallback))
    println("$pulls:$fallbacks")
    println(lookup(sequenceOf<String?>(null), 0) { "not null" })
    val upstream = sequenceOf(10, 20).map { if (it == 20) throw IllegalArgumentException("upstream") else it }
    println(lookup(upstream, 0, fallback))
    try {
        println(lookup(upstream, 1, fallback))
    } catch (failure: IllegalArgumentException) {
        println(failure.message)
    }
    try {
        println(lookup(seq, -1) { throw IndexOutOfBoundsException("fallback") })
    } catch (failure: IndexOutOfBoundsException) {
        println(failure.message)
    }
    println(fallbacks)
}

fun main() {
    var drops = 0
    val dropped = sequenceOf(1, 2, 3).onEach { drops++ }.drop(1).iterator()
    println(dropped.hasNext()); println(drops); println(dropped.next()); println(drops)
    var reads = 0
    val windows = sequenceOf(1, 2, 3, 4).onEach { reads++ }.windowed(1, 3)
    val iterator = windows.iterator()
    println(reads); println(iterator.next()); println(reads)
    println(iterator.next()); println(reads); println(iterator.hasNext())
    var transforms = 0
    val chunks = sequenceOf(1, 2, 3).chunked(2) { transforms++; it.size }
    val chunkIterator = chunks.iterator()
    println(transforms); println(chunkIterator.hasNext()); println(transforms); println(chunkIterator.next())
    println(sequenceOf(1, 2).windowed(1) { null as String? }.toList())
    println(sequenceOf(1, 2, 3).zipWithNext { a, b -> null as String? }.toList())
    val text = StringBuilder("a,b,c")
    val parts = Regex(",").splitToSequence(text).iterator()
    text[0] = 'z'
    println(parts.next()); println(parts.next()); println(parts.next()); println(parts.hasNext())
    println(Regex("").splitToSequence("ab").toList())
    println(Regex(",").splitToSequence("a,b,c", 2).toList())
    elementAtOrElseControls()
}
