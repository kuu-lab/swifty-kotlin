open class Sequential : AbstractList<Int>() {
    override val size: Int get() = 4
    override fun get(index: Int): Int = index
    override fun iterator(): Iterator<Int> {
        println("iterator")
        return listOf(10, 11, 12, 13).iterator()
    }
    override fun listIterator(index: Int): ListIterator<Int> {
        println("listIterator $index")
        return listOf(20, 21, 22, 23).listIterator(index)
    }
}

class Indexed : Sequential(), RandomAccess

fun main() {
    println(Sequential().take(2))
    println(Sequential().takeLast(2))
    println(Indexed().takeLast(2))
    println(Sequential().dropLastWhile { it > 21 })
}
