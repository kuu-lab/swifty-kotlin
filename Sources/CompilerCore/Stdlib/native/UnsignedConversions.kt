package kotlin

import kotlin.internal.KsSymbolName

// Long and ULong share a raw 64-bit carrier. Both conversions retain
// the low 32 bits, so this uses the existing Long-to-UInt entry point.
@KsSymbolName("kk_long_to_uint")
public external fun ULong.toUInt(): UInt
