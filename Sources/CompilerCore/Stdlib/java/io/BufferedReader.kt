package java.io

import kotlin.internal.KsSymbolName

public open class BufferedReader : Reader {
    @KsSymbolName("__kk_buffered_reader_new")
    public constructor(input: Reader)

    @KsSymbolName("__kk_buffered_reader_readLine")
    public external fun readLine(): String?

    // KSwiftK compatibility members implemented by the existing native bridges.
    // Stock Kotlin exposes readLines as a closing extension and iteration via
    // lineSequence; these existing members keep their non-closing bridge contract.
    @KsSymbolName("__kk_buffered_reader_readLines")
    public external fun readLines(): List<out String>

    @KsSymbolName("__kk_buffered_reader_iterator")
    public external operator fun iterator(): Iterator<out String>

    @KsSymbolName("__kk_buffered_reader_ready")
    public external fun ready(): Boolean

    @KsSymbolName("__kk_buffered_reader_read")
    public external fun read(): Int

    @KsSymbolName("__kk_reader_read_range")
    public external override fun read(buffer: CharArray, offset: Int, length: Int): Int

    @KsSymbolName("__kk_buffered_reader_forEachLine")
    public external fun forEachLine(action: (String) -> Unit): Unit

    @KsSymbolName("__kk_buffered_reader_close")
    public external override fun close(): Unit
}
