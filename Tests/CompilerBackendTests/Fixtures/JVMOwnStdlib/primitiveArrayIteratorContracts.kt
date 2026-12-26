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
private fun bytes(values: ByteArray) {
    val iterator: ByteIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextByte())
        if (iterator.hasNext()) {
            values[1] = 77
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun shorts(values: ShortArray) {
    val iterator: ShortIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextShort())
        if (iterator.hasNext()) {
            values[1] = -32768
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun floats(values: FloatArray) {
    val iterator: FloatIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextFloat())
        if (iterator.hasNext()) {
            values[1] = -0.0f
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun doubles(values: DoubleArray) {
    val iterator: DoubleIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextDouble())
        if (iterator.hasNext()) {
            values[1] = 0.0 / 0.0
            println(iterator.next())
        }
    }
    exhausted(iterator)
}
private fun booleans(values: BooleanArray) {
    val iterator: BooleanIterator = values.iterator()
    println(iterator.hasNext())
    if (iterator.hasNext()) {
        println(iterator.nextBoolean())
        if (iterator.hasNext()) {
            values[1] = true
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
    bytes(byteArrayOf(1, 2))
    bytes(byteArrayOf())
    shorts(shortArrayOf(1, 2))
    shorts(shortArrayOf())
    floats(floatArrayOf(1f, 2f))
    floats(floatArrayOf())
    doubles(doubleArrayOf(1.0, 2.0))
    doubles(doubleArrayOf())
    booleans(booleanArrayOf(true, false))
    booleans(booleanArrayOf())
}
