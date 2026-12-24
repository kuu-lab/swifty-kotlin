package kotlin

import kotlin.internal.KsSymbolName

// Long and ULong share a raw 64-bit carrier. Both conversions retain
// the low 32 bits, so this uses the existing Long-to-UInt entry point.
@KsSymbolName("kk_long_to_uint")
public external fun ULong.toUInt(): UInt

@KsSymbolName("kk_ulong_to_byte")
public external fun ULong.toByte(): Byte

@KsSymbolName("kk_ulong_to_short")
public external fun ULong.toShort(): Short

@KsSymbolName("kk_ulong_to_int")
public external fun ULong.toInt(): Int

@KsSymbolName("kk_ulong_to_long")
public external fun ULong.toLong(): Long

@KsSymbolName("kk_ulong_to_float")
public external fun ULong.toFloat(): Float

@KsSymbolName("kk_ulong_to_double")
public external fun ULong.toDouble(): Double

@KsSymbolName("kk_ulong_to_ubyte")
public external fun ULong.toUByte(): UByte

@KsSymbolName("kk_ulong_to_ushort")
public external fun ULong.toUShort(): UShort
