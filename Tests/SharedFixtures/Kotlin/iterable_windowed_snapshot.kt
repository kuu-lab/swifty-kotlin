private class WindowInput(
    private val data: List<String?>,
    private val failAt: Int = -1
) : Iterable<String?> {
    var iteratorCount = 0
    var nextCount = 0

    override fun iterator(): Iterator<String?> {
        iteratorCount++
        check(iteratorCount == 1)
        var index = 0
        return object : Iterator<String?> {
            override fun hasNext(): Boolean = index < data.size
            override fun next(): String? {
                nextCount++
                if (index == failAt) throw IllegalStateException("reader failed")
                return data[index++]
            }
        }
    }
}

fun main() {
    val list = mutableListOf(1, 2, 3, 4, 5, 6, 7)
    val overlap = list.windowed(3)
    val partialOverlap = list.windowed(partialWindows = true, step = 2, size = 3)
    val exact = list.windowed(3, 3)
    val partialExact = list.windowed(3, 3, true)
    val gap = list.windowed(2, 3, true)
    val noPartialGap = list.windowed(2, 3)
    list[2] = 99
    println(overlap)
    println(partialOverlap)
    println(exact)
    println(partialExact)
    println(gap)
    println(noPartialGap)
    println(emptyList<Int>().windowed(Int.MAX_VALUE))
    println(listOf(1, 2, 3).windowed(size = Int.MAX_VALUE, partialWindows = true))
    println(list.windowed(2, step = Int.MAX_VALUE))

    val custom = WindowInput(listOf("a", null, "c", "skip", "end"))
    println(custom.windowed(size = 3, step = 4, partialWindows = true))
    println(custom.iteratorCount)
    println(custom.nextCount)
    val bad = WindowInput(listOf("unread"))
    for (side in listOf(0, -2)) {
        try {
            bad.windowed(side)
        } catch (failure: IllegalArgumentException) {
            println(failure.message)
        }
        try {
            bad.windowed(2, side)
        } catch (failure: IllegalArgumentException) {
            println(failure.message)
        }
    }
    println(bad.iteratorCount)

    val throwing = WindowInput(listOf("a", "b", "missed", "last"), failAt = 2)
    try {
        throwing.windowed(size = 2, step = 3).size
    } catch (failure: IllegalStateException) {
        println(failure.message)
        println(throwing.iteratorCount)
        println(throwing.nextCount)
    }
}
