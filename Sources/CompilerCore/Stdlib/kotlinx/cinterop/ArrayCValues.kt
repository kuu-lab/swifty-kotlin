@file:OptIn(ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
package kotlinx.cinterop

// Preserve each concrete array ABI and CValues element type.
// ByteVar is the alias for ByteVarOf<Byte>. Spell the underlying type here
// to preserve the exact, fully-qualified linked declaration ownership key.
@kotlin.internal.KsSymbolName("kk_byteArray_toCValues")
public external fun kotlin.ByteArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.ByteVarOf<kotlin.Byte>>

@kotlin.internal.KsSymbolName("kk_uIntArray_toCValues")
public external fun kotlin.UIntArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.UIntVar>

@kotlin.internal.KsSymbolName("kk_uLongArray_toCValues")
public external fun kotlin.ULongArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.ULongVar>

@kotlin.internal.KsSymbolName("kk_uByteArray_toCValues")
public external fun kotlin.UByteArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.UByteVar>
