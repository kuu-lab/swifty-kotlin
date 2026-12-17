var pulls = 0
var visits = 0

fun measured(): Sequence<Int> = sequence {
    pulls++
    yield(1)
    pulls++
    yield(2)
    pulls++
    yield(3)
}

fun report(result: Boolean) {
    println("$result:$pulls:$visits")
    pulls = 0
    visits = 0
}

private fun sequenceLazyPredicates() {
    report(measured().any())
    report(measured().none())
    report(measured().any { visits++; it == 2 })
    report(measured().all { visits++; it == 1 })
    report(measured().none { visits++; it == 2 })
    report(measured().none { visits++; it == 5 })
    report(emptySequence<Int>().any())
    report(emptySequence<Int>().none())
    report(emptySequence<Int>().all { visits++; false })
    report(emptySequence<Int>().any { visits++; true })
    report(emptySequence<Int>().none { visits++; true })
}

private fun sequenceTerminalPlanner() {
    val empty = emptySequence<Int>()
    println(empty.firstOrNull() ?: -1)
    println(empty.lastOrNull() ?: -1)
    println(empty.singleOrNull() ?: -1)
    try { empty.first() } catch (e: NoSuchElementException) { println("empty-first") }
    try { empty.last() } catch (e: NoSuchElementException) { println("empty-last") }
    try { empty.single() } catch (e: NoSuchElementException) { println("empty-single") }

    val one = sequenceOf(4)
    println(one.single())
    println(one.singleOrNull())

    val multiple = sequenceOf(1, 2, 3)
    println(multiple.first())
    println(multiple.firstOrNull())
    println(multiple.last())
    println(multiple.lastOrNull())
    println(multiple.singleOrNull() ?: -1)
    try { multiple.single() } catch (e: IllegalArgumentException) { println("multiple-single") }

    val source = Sequence { listOf(7, 8).iterator() }
    println(source.first())
    println(source.last())
    println(source.singleOrNull() ?: -1)
}

fun main() {
    println("[lazy_predicate_pull_counts]")
    sequenceLazyPredicates()
    println("[terminal_empty_and_multiple]")
    sequenceTerminalPlanner()
}
