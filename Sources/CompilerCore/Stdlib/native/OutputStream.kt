package java.io

public abstract class OutputStream protected constructor() : Closeable {
    // Preserve the existing nominal layout and final description contract.
    // Ordinary virtual toString support requires the runtime box slot as well.
    @kotlin.internal.KsSymbolName("__kk_io_stream_to_string")
    public final external override fun toString(): kotlin.String

    @kotlin.internal.KsSymbolName("__kk_output_stream_write_byte")
    public open external fun write(value: kotlin.Int): kotlin.Unit

    // Preserve the established Native compatibility overload and slot.
    @kotlin.internal.KsSymbolName("__kk_output_stream_write_bytes")
    public open external fun write(buffer: kotlin.collections.List<out kotlin.Int>): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_output_stream_write_bytes")
    public open external fun write(buffer: kotlin.ByteArray): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_output_stream_write_range")
    public open external fun write(buffer: kotlin.ByteArray, offset: kotlin.Int, length: kotlin.Int): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_output_stream_flush")
    public open external fun flush(): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_output_stream_close_throwing")
    public open external override fun close(): kotlin.Unit

    @kotlin.internal.KsSymbolName("__kk_output_stream_buffered")
    public external fun buffered(): java.io.OutputStream

    @kotlin.internal.KsSymbolName("__kk_output_stream_buffered_sized")
    public external fun buffered(bufferSize: kotlin.Int): java.io.OutputStream
}
