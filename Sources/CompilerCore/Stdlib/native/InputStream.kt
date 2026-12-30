package java.io

public abstract class InputStream protected constructor() : Closeable {
    @kotlin.internal.KsSymbolName("__kk_io_stream_to_string")
    public final external override fun toString(): kotlin.String

    @kotlin.internal.KsSymbolName("__kk_input_stream_read")
    public open external fun read(): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_available_throwing")
    public open external fun available(): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_skip")
    public open external fun skip(count: kotlin.Int): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
    public open external fun read(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_read_bytes")
    public open external fun read(buffer: kotlin.ByteArray): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_read_range")
    public open external fun read(buffer: kotlin.ByteArray, offset: kotlin.Int, length: kotlin.Int): kotlin.Int

    @kotlin.internal.KsSymbolName("__kk_input_stream_readAllBytes")
    public open external fun readBytes(): kotlin.ByteArray

    @kotlin.internal.KsSymbolName("__kk_input_stream_mark")
    public open external fun mark(readLimit: kotlin.Int): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_input_stream_reset")
    public open external fun reset(): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_input_stream_mark_supported")
    public open external fun markSupported(): kotlin.Boolean

    @kotlin.internal.KsSymbolName("__kk_input_stream_close_throwing")
    public open external override fun close(): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_input_stream_buffered_default")
    public final external fun buffered(): java.io.BufferedInputStream

    @kotlin.internal.KsSymbolName("__kk_input_stream_buffered")
    public final external fun buffered(bufferSize: kotlin.Int): java.io.BufferedInputStream
}
