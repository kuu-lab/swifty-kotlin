package kotlin

import kotlin.internal.KsSymbolName

// Use the existing floating-bit ABI conversions. Int.toDouble already has
// a common Kotlin implementation; same-type identities remain primitive.
@kotlin.internal.KsPrimitiveMember
@KsSymbolName("kk_int_to_float")
public external fun Int.toFloat(): Float

@kotlin.internal.KsPrimitiveMember
@KsSymbolName("kk_long_to_float")
public external fun Long.toFloat(): Float

@kotlin.internal.KsPrimitiveMember
@KsSymbolName("kk_long_to_double")
public external fun Long.toDouble(): Double

@KsSymbolName("kk_double_to_float")
public external fun Double.toFloat(): Float
