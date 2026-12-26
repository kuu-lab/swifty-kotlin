@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
package kotlinx.cinterop

// Concrete pointer assignment operators. The generic pointer-element
// overloads and nullable arithmetic are independent and remain unchanged.

@kotlin.internal.KsSymbolName("kk_cpointer_set_bool")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>.set(index: kotlin.Int, value: kotlin.Boolean): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_bool")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>.set(index: kotlin.Long, value: kotlin.Boolean): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_byte")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>.set(index: kotlin.Int, value: kotlin.Byte): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_byte")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>.set(index: kotlin.Long, value: kotlin.Byte): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_short")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>.set(index: kotlin.Int, value: kotlin.Short): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_short")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>.set(index: kotlin.Long, value: kotlin.Short): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_int")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>.set(index: kotlin.Int, value: kotlin.Int): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_int")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>.set(index: kotlin.Long, value: kotlin.Int): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_long")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>.set(index: kotlin.Int, value: kotlin.Long): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_long")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>.set(index: kotlin.Long, value: kotlin.Long): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ubyte")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>.set(index: kotlin.Int, value: kotlin.UByte): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ubyte")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>.set(index: kotlin.Long, value: kotlin.UByte): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ushort")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>.set(index: kotlin.Int, value: kotlin.UShort): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ushort")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>.set(index: kotlin.Long, value: kotlin.UShort): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_uint")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>.set(index: kotlin.Int, value: kotlin.UInt): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_uint")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>.set(index: kotlin.Long, value: kotlin.UInt): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ulong")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>.set(index: kotlin.Int, value: kotlin.ULong): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_ulong")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>.set(index: kotlin.Long, value: kotlin.ULong): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_float")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>.set(index: kotlin.Int, value: kotlin.Float): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_float")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>.set(index: kotlin.Long, value: kotlin.Float): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_double")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>.set(index: kotlin.Int, value: kotlin.Double): kotlin.Unit

@kotlin.internal.KsSymbolName("kk_cpointer_set_double")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>.set(index: kotlin.Long, value: kotlin.Double): kotlin.Unit
