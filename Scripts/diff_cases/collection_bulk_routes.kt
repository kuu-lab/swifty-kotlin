class Bag(private val items: List<Int>) : Collection<Int> {
    override val size: Int
        get() = items.size
    override fun isEmpty(): Boolean {
        println("isEmpty")
        return items.isEmpty()
    }
    override fun contains(element: Int): Boolean {
        println("contains $element")
        return items.contains(element)
    }
    override fun containsAll(elements: Collection<Int>): Boolean = items.containsAll(elements)
    override fun iterator(): Iterator<Int> {
        println("iterator")
        return items.iterator()
    }
}

class Once(private val items: List<String>, private val fail: Boolean, private val onEach: () -> Unit) : Iterable<String> {
    override fun iterator(): Iterator<String> {
        println("keys iterator")
        var index = 0
        return object : Iterator<String> {
            override fun hasNext(): Boolean = index < items.size || fail
            override fun next(): String {
                if (index == items.size) throw IllegalStateException("keys failed")
                onEach()
                return items[index++]
            }
        }
    }
}

fun source(): MutableMap<String, Int> = mutableMapOf("a" to 1, "b" to 2, "c" to 3)

fun main() {
    println(listOf(1, 2).flatMap { Bag(listOf(it, it * 10)) })
    println(setOf(1, 2).flatMap { Bag(listOf(it, it * 10)) })
    println(mapOf("x" to 1).flatMap { Bag(listOf(it.value, 9)) })

    println(emptySet<Int>() - Bag(listOf(1)))
    println(emptySet<Int>() - Iterable { println("iterator"); listOf(1).iterator() })
    println(setOf(1, 2, 3) - Bag(listOf(2)))
    println(setOf(1, 2, 3) - Bag(emptyList()))
    println(setOf(1, 2, 3) - setOf(3))
    println(setOf(1, 2, 3) - Iterable { listOf(1).iterator() })

    val grown = source()
    println(grown - Once(listOf("a"), false) { grown["d"] = 4 })
    println(grown)

    val removed = source()
    removed -= Once(listOf("a", "c"), false) {}
    println(removed)

    val failing = source()
    try {
        failing -= Once(listOf("a"), true) {}
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(failing)

    val fromSequence = source()
    try {
        fromSequence -= sequence {
            yield("a")
            throw IllegalStateException("sequence failed")
        }
    } catch (e: IllegalStateException) {
        println(e.message)
    }
    println(fromSequence)

    val fromArray = source()
    fromArray -= arrayOf("b")
    println(fromArray)
}
