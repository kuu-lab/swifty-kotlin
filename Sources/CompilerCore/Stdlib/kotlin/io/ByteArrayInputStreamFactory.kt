package kotlin.io

import java.io.ByteArrayInputStream
import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_bytearray_inputStream")
public external fun ByteArray.inputStream(): ByteArrayInputStream

// Native retains the existing checked range contract; this declaration
// does not adopt the JVM constructor's permissive invalid-range behavior.
@KsSymbolName("__kk_bytearray_inputStream_range")
public external fun ByteArray.inputStream(offset: Int, length: Int): ByteArrayInputStream
