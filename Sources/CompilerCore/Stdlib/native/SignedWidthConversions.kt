package kotlin

// Widen by sign extension; narrow by retaining the low 32 bits.
@kotlin.internal.KsPrimitiveMember
@kotlin.internal.KsSymbolName("kk_int_to_long")
public external fun Int.toLong(): Long

@kotlin.internal.KsPrimitiveMember
@kotlin.internal.KsSymbolName("kk_long_to_int")
public external fun Long.toInt(): Int
