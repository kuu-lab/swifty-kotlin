package kotlinx.io

@JvmField
var lastToIndex: Long = Long.MIN_VALUE

fun Source.indexOf(value: Byte, fromIndex: Long, toIndex: Long): Long {
    lastToIndex = toIndex
    val end = minOf(toIndex, buffer.size)
    var index = fromIndex
    while (index < end) {
        if (buffer[index] == value) return index
        index++
    }
    return -1L
}
