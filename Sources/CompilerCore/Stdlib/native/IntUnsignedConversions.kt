package kotlin

import kotlin.internal.KsSymbolName

// Preserve the existing low-bit conversions and the signed extension before
// interpreting an Int as an unsigned 64-bit value.
@KsSymbolName("kk_int_to_ubyte")
public external fun Int.toUByte(): UByte

@KsSymbolName("kk_int_to_ushort")
public external fun Int.toUShort(): UShort

@KsSymbolName("kk_int_to_uint")
public external fun Int.toUInt(): UInt

@KsSymbolName("kk_int_to_ulong")
public external fun Int.toULong(): ULong
