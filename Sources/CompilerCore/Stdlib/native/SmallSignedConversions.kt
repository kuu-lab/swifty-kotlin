package kotlin

import kotlin.internal.KsSymbolName

// These signed narrow receivers already use the sign-extended Int carrier.
@KsSymbolName("kk_int_to_uint")
public external fun Byte.toUInt(): UInt

@KsSymbolName("kk_int_to_ulong")
public external fun Byte.toULong(): ULong

@KsSymbolName("kk_int_to_float")
public external fun Byte.toFloat(): Float

@KsSymbolName("kk_int_to_double_bits")
public external fun Byte.toDouble(): Double

@KsSymbolName("kk_int_to_ubyte")
public external fun Byte.toUByte(): UByte

@KsSymbolName("kk_int_to_ushort")
public external fun Byte.toUShort(): UShort

@KsSymbolName("kk_int_to_uint")
public external fun Short.toUInt(): UInt

@KsSymbolName("kk_int_to_ulong")
public external fun Short.toULong(): ULong

@KsSymbolName("kk_int_to_float")
public external fun Short.toFloat(): Float

@KsSymbolName("kk_int_to_double_bits")
public external fun Short.toDouble(): Double

@KsSymbolName("kk_int_to_ubyte")
public external fun Short.toUByte(): UByte

@KsSymbolName("kk_int_to_ushort")
public external fun Short.toUShort(): UShort

@KsSymbolName("kk_int_to_byte")
public external fun Short.toByte(): Byte
