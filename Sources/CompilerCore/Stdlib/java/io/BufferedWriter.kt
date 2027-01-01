package java.io

import kotlin.internal.KsSymbolName

public open class BufferedWriter : Writer {
    @KsSymbolName("__kk_buffered_writer_write")
    public external override fun write(text: String): Unit

    @KsSymbolName("__kk_buffered_writer_flush")
    public external override fun flush(): Unit

    @KsSymbolName("__kk_buffered_writer_close_throwing")
    public external override fun close(): Unit

    @KsSymbolName("__kk_buffered_writer_write_range")
    public external override fun write(buffer: CharArray, offset: Int, length: Int): Unit

    @KsSymbolName("__kk_writer_buffered_default")
    public constructor(out: Writer)

    @KsSymbolName("__kk_writer_buffered")
    public constructor(out: Writer, size: Int)

    @KsSymbolName("__kk_buffered_writer_new_line")
    public external fun newLine(): Unit
}
