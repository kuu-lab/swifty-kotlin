package kotlin.io

import java.io.InputStream
import java.io.OutputStream
import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_input_stream_copyTo")
private external fun InputStream.copyToNative(out: OutputStream, bufferSize: Int): Long

public fun InputStream.copyTo(out: OutputStream, bufferSize: Int = DEFAULT_BUFFER_SIZE): Long =
    copyToNative(out, bufferSize)
