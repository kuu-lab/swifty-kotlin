class Failing(private val where: String) : Iterator<Int> {
    override fun hasNext(): Boolean = if (where == "hasNext") throw IllegalStateException(where) else true
    override fun next(): Int = throw IllegalStateException(where)
}

fun make(where: String): Iterator<Int> =
    if (where == "iterator") throw IllegalStateException(where) else Failing(where)

class FailingList(private val where: String) : AbstractList<Int>() {
    override val size: Int get() = 1
    override fun get(index: Int): Int = index
    override fun iterator(): Iterator<Int> = make(where)
}

class FailingSet(private val where: String) : AbstractSet<Int>() {
    override val size: Int get() = 1
    override fun iterator(): Iterator<Int> = make(where)
}

fun overList(values: List<Int>) { for (value in values) println(value) }
fun overSet(values: Set<Int>) { for (value in values) println(value) }
fun overCollection(values: Collection<Int>) { for (value in values) println(value) }

fun attempt(action: () -> Unit) {
    try {
        action()
        println("returned")
    } catch (e: IllegalStateException) {
        println("caught ${e.message}")
    }
}

fun main() {
    for (where in listOf("iterator", "hasNext", "next")) {
        attempt { overList(FailingList(where)) }
        attempt { overSet(FailingSet(where)) }
        attempt { overCollection(FailingSet(where)) }
    }
}
