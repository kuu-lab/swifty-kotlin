private fun exhausted(iterator: Iterator<*>) {
    println(iterator.hasNext())
    repeat(2) {
        try { println(iterator.next()) }
        catch (e: NoSuchElementException) { println(e.message) }
    }
}
private fun ints(values: IntArray) {
    val iterator: IntIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextInt())
        if (iterator.hasNext()) {
            values[1] = 77
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun longs(values: LongArray) {
    val iterator: LongIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextLong())
        if (iterator.hasNext()) {
            values[1] = -9223372036854775807L - 1L
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun chars(values: CharArray) {
    val iterator: CharIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextChar())
        if (iterator.hasNext()) {
            values[1] = 'z'
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
fun main() {
    ints(intArrayOf(1, 2))
    ints(intArrayOf())
    longs(longArrayOf(1L, 2L))
    longs(longArrayOf())
    chars(charArrayOf('a', 'b'))
    chars(charArrayOf())
}
