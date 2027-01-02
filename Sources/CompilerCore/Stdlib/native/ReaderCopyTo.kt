package kotlin.io

import kotlin.internal.KsSymbolName

// Keep the two shipped entry points and exact checked callback/Long ABI.
@KsSymbolName("__kk_reader_copyTo_default")
public external fun java.io.Reader.copyTo(out: java.io.Writer): kotlin.Long

@KsSymbolName("__kk_reader_copyTo")
public external fun java.io.Reader.copyTo(out: java.io.Writer, bufferSize: kotlin.Int): kotlin.Long
