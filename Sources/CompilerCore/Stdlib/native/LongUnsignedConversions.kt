package kotlin

import kotlin.internal.KsSymbolName

// Keep the existing truncating entry points and reinterpret the full
// 64-bit carrier for the Long-to-ULong conversion.
@KsSymbolName("kk_long_to_ubyte")
public external fun Long.toUByte(): UByte

@KsSymbolName("kk_long_to_ushort")
public external fun Long.toUShort(): UShort

@KsSymbolName("kk_long_to_uint")
public external fun Long.toUInt(): UInt

@KsSymbolName("kk_long_to_ulong")
public external fun Long.toULong(): ULong
