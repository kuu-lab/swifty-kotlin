fun main() {
    val trace = mutableListOf<String>()
    val seq: Sequence<Int?> = Sequence(iterator = { trace.add("seq"); listOf(1,null,2).iterator() })
    val iter: Iterable<Int?> = Iterable(iterator = { trace.add("iter"); listOf(null,3).iterator() })
    println(trace)
    println(seq.toList())
    println(iter.toList())
    println(seq.toList())
    println(iter.toList())
    println(trace)
    val a = Sequence { trace.add("newSeq"); emptyList<Int>().iterator() }
    val b = Iterable { trace.add("newIter"); emptyList<Int>().iterator() }
    println("${a.toList()}:${b.toList()}:$trace")
    val failure = Sequence<Int> { throw IllegalStateException("supplier") }
    try { failure.iterator() } catch (e: IllegalStateException) { println(e.message) }
    val sequenceFactory: (() -> Iterator<Int>) -> Sequence<Int> = ::Sequence
    val iterableFactory: (() -> Iterator<Int>) -> Iterable<Int> = ::Iterable
    println(sequenceFactory { listOf(1).iterator() }.toList())
    println(iterableFactory { listOf(2).iterator() }.toList())
}
