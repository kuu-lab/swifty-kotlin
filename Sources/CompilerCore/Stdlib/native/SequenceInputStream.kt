package java.io

import kotlin.internal.KsSymbolName

public class SequenceInputStream : InputStream {
    @KsSymbolName("__kk_sequence_input_stream_new")
    public constructor(first: InputStream, second: InputStream)

    @KsSymbolName("__kk_sequence_input_stream_read")
    public final external override fun read(): Int

    @KsSymbolName("__kk_sequence_input_stream_available_throwing")
    public final external override fun available(): Int

    @KsSymbolName("__kk_sequence_input_stream_close_throwing")
    public final external override fun close(): Unit
}
