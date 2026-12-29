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

class Rerouted : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> {
        println("iterator")
        return mutableListOf(30, 31, 32, 33).iterator()
    }
}

fun main() {
    val rerouted = Rerouted()
    for (value in 0 until 4) rerouted.add(value)
    println(rerouted.take(2))
    println(rerouted.takeLast(2))
    val plain = mutableListOf(1, 2, 3, 4, 5)
    val taken = plain.take(3)
    plain[0] = 9
    println(taken)
    println(plain.takeLast(2))
    println(plain.subList(1, 4).take(2))
    println(plain.asReversed().take(2))
    println(listOf("a", null, "c").take(2))
    println(Sequential().take(2))
    println(Sequential().takeLast(2))
    println(Indexed().takeLast(2))
    println(Sequential().dropLastWhile { it > 21 })
}
