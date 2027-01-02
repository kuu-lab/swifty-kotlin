package java.io

public abstract class FilterWriter(protected val out: Writer) : Writer() {
    public override fun write(value: String): Unit = out.write(value)

    public fun write(value: Int): Unit = out.write(value.toChar().toString())

    public fun write(value: CharArray): Unit = write(value, 0, value.size)

    public override fun write(value: CharArray, offset: Int, length: Int): Unit =
        out.write(value, offset, length)

    public fun write(value: String, offset: Int, length: Int): Unit {
        checkReaderWriterRange(offset, length, value)
        out.write(value.substring(offset, offset + length))
    }

    public override fun flush(): Unit = out.flush()

    public override fun close(): Unit = out.close()
}
