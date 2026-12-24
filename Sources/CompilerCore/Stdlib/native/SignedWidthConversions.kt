package kotlin

import kotlin.internal.KsSymbolName

// Widen by sign extension; narrow by retaining the low 32 bits.
@KsSymbolName("kk_int_to_long")
public external fun Int.toLong(): Long

@KsSymbolName("kk_long_to_int")
public external fun Long.toInt(): Int
