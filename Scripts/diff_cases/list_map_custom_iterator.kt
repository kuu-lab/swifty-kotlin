class Numbers : AbstractList<Int>() {
    override val size: Int
        get() {
            println("size")
            return 2
        }
    override fun get(index: Int): Int = index
    override fun iterator(): Iterator<Int> {
        println("iterator")
        return listOf(7, 8).iterator()
    }
}

fun modifiedDuringMap() {
    for (indexed in listOf(false, true)) {
        val list = mutableListOf(1, 2, 3)
        var added = 0
        val transform = { value: Int ->
            if (added < 10) {
                added++
                list.add(value)
            }
            value
        }
        try {
            if (indexed) list.mapIndexed { _, value -> transform(value) } else list.map(transform)
            println("completed ${list.size} $added")
        } catch (e: ConcurrentModificationException) {
            println("ConcurrentModificationException ${list.size} $added")
        }
    }
}

fun main() {
    println(Numbers().map { it })
    println(Numbers().mapIndexed { index, value -> "$index:$value" })
    modifiedDuringMap()
}
