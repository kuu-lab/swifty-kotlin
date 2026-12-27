private class Cursor(source: MutableListIterator<Int?>) : MutableListIterator<Int?> by source
fun main() {
    val list: MutableList<Int?> = mutableListOf(1, null, 3)
    val cursor: MutableListIterator<Int?> = Cursor(list.listIterator(index = 1))
    println("${cursor.previousIndex()}:${cursor.nextIndex()}")
    println(cursor.next())
    cursor.set(element = 2)
    cursor.add(element = 7)
    println(list)
    println(cursor.previous())
    cursor.remove()
    println(list)
    val readOnly: ListIterator<Int?> = cursor
    println(readOnly.previous())
    val first: MutableListIterator<Int?> = list.listIterator()
    println(first.next())
    val callback: (Int) -> MutableListIterator<Int?> = list::listIterator
    val last = callback(list.size)
    println(last.previous())
    println(last.hasNext())
}
