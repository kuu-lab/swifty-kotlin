package java.io

public class StringReader(private val source: String) : Reader {
    private var nextIndex: Int = 0
    private var markIndex: Int = 0
    private var closed: Boolean = false

    public fun read(): Int {
        checkOpen()
        if (nextIndex >= source.length) return -1
        return source[nextIndex++].code
    }

    public override fun read(buffer: CharArray, offset: Int, length: Int): Int {
        checkOpen()
        checkReaderWriterRange(offset, length, buffer)
        if (length == 0) return 0
        if (nextIndex >= source.length) return -1

        var copied = 0
        while (copied < length && nextIndex < source.length) {
            buffer[offset + copied] = source[nextIndex]
            copied += 1
            nextIndex += 1
        }
        return copied
    }

    public fun ready(): Boolean {
        checkOpen()
        return nextIndex < source.length
    }

    public fun mark(readAheadLimit: Int): Unit {
        if (readAheadLimit < 0) throw IllegalArgumentException("Read-ahead limit < 0")
        checkOpen()
        markIndex = nextIndex
    }

    public fun reset(): Unit {
        checkOpen()
        nextIndex = markIndex
    }

    public fun skip(count: Long): Long {
        checkOpen()
        val remaining = source.length - nextIndex
        if (remaining == 0) return 0L
        val lower = -nextIndex.toLong()
        val upper = remaining.toLong()
        val skipped = if (count < lower) lower else if (count > upper) upper else count
        nextIndex += skipped.toInt()
        return skipped
    }

    public override fun close(): Unit {
        closed = true
    }

    private fun checkOpen(): Unit {
        if (closed) throw IOException()
    }
}
