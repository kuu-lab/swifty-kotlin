open class Rerouted : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> = mutableListOf(30).iterator()
    override fun listIterator(): MutableListIterator<Int> = mutableListOf(40).listIterator()
}

class Grandchild : Rerouted()

class Plain : ArrayList<Int>()

class Logged : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> {
        println("iterator")
        return super.iterator()
    }

    override fun listIterator(): MutableListIterator<Int> {
        println("listIterator")
        return super.listIterator()
    }
}

class Failing : ArrayList<Int>() {
    override fun iterator(): MutableIterator<Int> = throw IllegalStateException("iterator")
    override fun listIterator(): MutableListIterator<Int> = throw IllegalStateException("listIterator")
}

class ReroutedSet : LinkedHashSet<Int>() {
    override fun iterator(): MutableIterator<Int> = mutableListOf(30).iterator()
}

fun overList(values: List<Int>) { for (x in values) println(x) }
fun overIterable(values: Iterable<Int>) { for (x in values) println(x) }
fun overSet(values: Set<Int>) { for (x in values) println(x) }

fun explicit(values: List<Int>) = println(values.iterator().next())
fun explicitList(values: List<Int>) = println(values.listIterator().next())
fun explicitIterable(values: Iterable<Int>) = println(values.iterator().next())
fun each(values: List<Int>) = values.forEach { println(it) }
fun mapped(values: List<Int>) = println(values.map { it })
fun filtered(values: Iterable<Int>) = println(values.filter { true })
fun summed(values: List<Int>) = println(values.sum())

fun main() {
    val rerouted = Rerouted()
    rerouted.add(0)
    for (x in rerouted) println(x)
    overList(rerouted)
    overIterable(rerouted)
    explicit(rerouted)
    explicitList(rerouted)
    explicitIterable(rerouted)
    each(rerouted)
    mapped(rerouted)
    filtered(rerouted)
    summed(rerouted)
    println(rerouted.hashCode())
    println(rerouted == listOf(0))
    println(rerouted == listOf(30))

    val grandchild = Grandchild()
    grandchild.add(1)
    overList(grandchild)
    explicitList(grandchild)

    val plain = Plain()
    plain.add(2)
    for (x in plain) println(x)
    overList(plain)
    explicitList(plain)

    val logged = Logged()
    logged.add(3)
    for (x in logged) println(x)
    overList(logged)
    explicitList(logged)

    try {
        overList(Failing())
    } catch (e: IllegalStateException) {
        println("caught ${e.message}")
    }

    try {
        explicitList(Failing())
    } catch (e: IllegalStateException) {
        println("caught ${e.message}")
    }

    val set = ReroutedSet()
    set.add(4)
    for (x in set) println(x)
    overSet(set)
}
