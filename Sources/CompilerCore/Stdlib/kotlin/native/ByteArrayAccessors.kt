package kotlin.native

import kotlin.internal.KsSymbolName
import kotlin.experimental.ExperimentalNativeApi

// Native byte-array accessors retain their existing runtime calling convention.
// The declarations, parameter names, return types and opt-in requirements are
// ordinary Kotlin declarations rather than compiler-invented extension members.

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getByteAt")
public external fun kotlin.ByteArray.getByteAt(index: Int): Byte

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getShortAt")
public external fun kotlin.ByteArray.getShortAt(index: Int): Short

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getIntAt")
public external fun kotlin.ByteArray.getIntAt(index: Int): Int

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getLongAt")
public external fun kotlin.ByteArray.getLongAt(index: Int): Long

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_getUByteAt")
public external fun kotlin.ByteArray.getUByteAt(index: Int): UByte

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_getUShortAt")
public external fun kotlin.ByteArray.getUShortAt(index: Int): UShort

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_getUIntAt")
public external fun kotlin.ByteArray.getUIntAt(index: Int): UInt

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_getULongAt")
public external fun kotlin.ByteArray.getULongAt(index: Int): ULong

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getCharAt")
public external fun kotlin.ByteArray.getCharAt(index: Int): Char

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getFloatAt")
public external fun kotlin.ByteArray.getFloatAt(index: Int): Float

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_getDoubleAt")
public external fun kotlin.ByteArray.getDoubleAt(index: Int): Double

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setByteAt")
public external fun kotlin.ByteArray.setByteAt(index: Int, value: Byte): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setShortAt")
public external fun kotlin.ByteArray.setShortAt(index: Int, value: Short): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setIntAt")
public external fun kotlin.ByteArray.setIntAt(index: Int, value: Int): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setLongAt")
public external fun kotlin.ByteArray.setLongAt(index: Int, value: Long): Unit

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_setUByteAt")
public external fun kotlin.ByteArray.setUByteAt(index: Int, value: UByte): Unit

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_setUShortAt")
public external fun kotlin.ByteArray.setUShortAt(index: Int, value: UShort): Unit

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_setUIntAt")
public external fun kotlin.ByteArray.setUIntAt(index: Int, value: UInt): Unit

@ExperimentalNativeApi
@ExperimentalUnsignedTypes
@KsSymbolName("kk_native_byteArray_setULongAt")
public external fun kotlin.ByteArray.setULongAt(index: Int, value: ULong): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setCharAt")
public external fun kotlin.ByteArray.setCharAt(index: Int, value: Char): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setFloatAt")
public external fun kotlin.ByteArray.setFloatAt(index: Int, value: Float): Unit

@ExperimentalNativeApi
@KsSymbolName("kk_native_byteArray_setDoubleAt")
public external fun kotlin.ByteArray.setDoubleAt(index: Int, value: Double): Unit
