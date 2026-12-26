private fun probe(values: List<String?>) {
    val iterator: ListIterator<Any?> = values.listIterator(index = 1)
    println("${iterator.previousIndex()}:${iterator.nextIndex()}")
    println(iterator.previous())
    println(iterator.hasPrevious())
    println(iterator.next())
    println(iterator.next())
    val first: ListIterator<String?> = values.listIterator()
    println(first.next())
    val cursor: (Int) -> ListIterator<String?> = values::listIterator
    val end = cursor(values.size)
    println(end.hasNext())
    println(end.previous())
    try { values.listIterator(index = -1) } catch (_: IndexOutOfBoundsException) { println("bounds") }
}
fun main() {
    probe(listOf("a", null, "b"))
    val empty = emptyList<String>().listIterator()
    println("${empty.hasPrevious()}:${empty.hasNext()}:${empty.previousIndex()}:${empty.nextIndex()}")
    try { empty.previous() } catch (_: NoSuchElementException) { println("empty") }
}
