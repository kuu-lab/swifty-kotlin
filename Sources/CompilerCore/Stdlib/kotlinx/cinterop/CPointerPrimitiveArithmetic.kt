@file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
package kotlinx.cinterop

// Preserve the nullable-receiver arithmetic ABI, including null and
// the pointee stride. Non-null ByteVar/UByteVar Apple extensions retain
// their distinct, more specific signatures.

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.BooleanVarOf<kotlin.Boolean>>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.LongVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.UByteVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.UIntVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.ULongVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.FloatVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>?.plus(index: kotlin.Int): kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>?

@kotlin.internal.KsSymbolName("kk_cpointer_plus")
public external operator fun kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>?.plus(index: kotlin.Long): kotlinx.cinterop.CPointer<kotlinx.cinterop.DoubleVar>?
