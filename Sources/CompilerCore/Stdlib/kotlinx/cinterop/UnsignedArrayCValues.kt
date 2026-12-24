@file:OptIn(ExperimentalForeignApi::class, kotlin.ExperimentalUnsignedTypes::class)
package kotlinx.cinterop

// Preserve each concrete unsigned-array ABI and CValues element type.
@kotlin.internal.KsSymbolName("kk_uIntArray_toCValues")
public external fun kotlin.UIntArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.UIntVar>

@kotlin.internal.KsSymbolName("kk_uLongArray_toCValues")
public external fun kotlin.ULongArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.ULongVar>

@kotlin.internal.KsSymbolName("kk_uByteArray_toCValues")
public external fun kotlin.UByteArray.toCValues(): kotlinx.cinterop.CValues<kotlinx.cinterop.UByteVar>
