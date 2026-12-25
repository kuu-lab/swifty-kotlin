package kotlin.io

import java.io.BufferedWriter
import java.io.Writer
import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_writer_buffered_default")
public external fun Writer.buffered(): BufferedWriter

@KsSymbolName("__kk_writer_buffered")
public external fun Writer.buffered(bufferSize: Int): BufferedWriter
