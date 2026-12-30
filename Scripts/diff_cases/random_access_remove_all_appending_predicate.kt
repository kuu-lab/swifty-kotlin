class Backed(private val items: MutableList<Int>) : AbstractMutableList<Int>(), RandomAccess {
    override val size: Int get() = items.size
    override fun get(index: Int): Int = items[index]
    override fun set(index: Int, element: Int): Int = items.set(index, element)
    override fun removeAt(index: Int): Int = items.removeAt(index)
    override fun add(index: Int, element: Int) {
        items.add(index, element)
    }
}

fun main() {
    val removed = mutableListOf(1, 2, 3)
    println(Backed(removed).removeAll {
        if (it == 3) removed.add(9)
        it == 2
    })
    println(removed)

    val retained = mutableListOf(1, 2, 3)
    println(Backed(retained).retainAll {
        if (it == 3) retained.add(9)
        it != 2
    })
    println(retained)

    val untouched = mutableListOf(1, 2, 3)
    println(Backed(untouched).removeAll { it == 7 })
    println(untouched)
}
