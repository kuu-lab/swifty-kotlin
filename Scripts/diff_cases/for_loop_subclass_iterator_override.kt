open class Rerouted : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> = mutableListOf(30).iterator()
}

class Grandchild : Rerouted()

class Plain : ArrayList<Int>()

class Logged : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> {
        println("iterator")
        return super.iterator()
    }
}

class Failing : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> = throw IllegalStateException("iterator")
}

class ReroutedSet : LinkedHashSet<Int>() {
    override fun iterator(): MutableIterator<Int> = mutableListOf(30).iterator()
}

fun overList(values: List<Int>) { for (x in values) println(x) }
fun overIterable(values: Iterable<Int>) { for (x in values) println(x) }
fun overSet(values: Set<Int>) { for (x in values) println(x) }

fun main() {
    val rerouted = Rerouted()
    rerouted.add(0)
    for (x in rerouted) println(x)
    overList(rerouted)
    overIterable(rerouted)
    println(rerouted.hashCode())
    println(rerouted == listOf(0))
    println(rerouted == listOf(30))

    val grandchild = Grandchild()
    grandchild.add(1)
    overList(grandchild)

    val plain = Plain()
    plain.add(2)
    for (x in plain) println(x)
    overList(plain)

    val logged = Logged()
    logged.add(3)
    for (x in logged) println(x)
    overList(logged)

    try {
        overList(Failing())
    } catch (e: IllegalStateException) {
        println("caught ${e.message}")
    }

    val set = ReroutedSet()
    set.add(4)
    for (x in set) println(x)
    overSet(set)
}
