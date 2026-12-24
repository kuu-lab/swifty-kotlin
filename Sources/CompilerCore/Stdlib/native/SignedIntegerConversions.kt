package kotlin

import kotlin.internal.KsSymbolName

// These conversions retain the low bits of the source integer. Keep the
// existing runtime entry points separate for the Int and Long carriers.
@KsSymbolName("kk_int_to_byte")
public external fun Int.toByte(): Byte

@KsSymbolName("kk_int_to_short")
public external fun Int.toShort(): Short

@KsSymbolName("kk_long_to_byte")
public external fun Long.toByte(): Byte

@KsSymbolName("kk_long_to_short")
public external fun Long.toShort(): Short
