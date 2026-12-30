package java.io

import kotlin.internal.KsSymbolName

public class ByteArrayOutputStream : OutputStream {
    @KsSymbolName("__kk_bytearray_output_stream_new_default")
    public constructor()

    @KsSymbolName("__kk_bytearray_output_stream_new")
    public constructor(size: Int)

    @KsSymbolName("__kk_bytearray_output_stream_to_byte_array")
    public external fun toByteArray(): ByteArray

    @KsSymbolName("__kk_bytearray_output_stream_reset")
    public external fun reset(): Unit

    @KsSymbolName("__kk_bytearray_output_stream_size")
    public external fun size(): Int

    @kotlin.internal.KsSymbolName("__kk_bytearray_output_stream_to_string")
    public final external override fun toString(): kotlin.String
}
