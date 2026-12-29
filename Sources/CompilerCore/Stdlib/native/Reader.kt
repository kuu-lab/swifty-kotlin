package java.io

import kotlin.internal.KsSymbolName

public abstract class Reader protected constructor() : Closeable {
    @KsSymbolName("__kk_reader_read_range")
    public abstract fun read(buffer: CharArray, offset: Int, length: Int): Int

    @KsSymbolName("__kk_reader_read")
    public external fun read(buffer: CharArray): Int
}
