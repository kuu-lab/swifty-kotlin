@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Primitive C variable handles already come from the runtime allocator. Keep
// the compatibility nominal class surface and read/write its raw value
// via ordinary Kotlin accessors; do not expose a new public constructor.

@KsSymbolName("kk_cvar_ubyte_load")
private external fun UByteVar.__loadUByte(): UByte
@KsSymbolName("kk_cvar_ubyte_store")
private external fun UByteVar.__storeUByte(value: UByte): Unit

public class UByteVar private constructor() : CPrimitiveVar() {
    public var value: UByte
        get() = __loadUByte()
        set(value) { __storeUByte(value) }
}

@KsSymbolName("kk_cvar_ushort_load")
private external fun UShortVar.__loadUShort(): UShort
@KsSymbolName("kk_cvar_ushort_store")
private external fun UShortVar.__storeUShort(value: UShort): Unit

public class UShortVar private constructor() : CPrimitiveVar() {
    public var value: UShort
        get() = __loadUShort()
        set(value) { __storeUShort(value) }
}

@KsSymbolName("kk_cvar_uint_load")
private external fun UIntVar.__loadUInt(): UInt
@KsSymbolName("kk_cvar_uint_store")
private external fun UIntVar.__storeUInt(value: UInt): Unit

public class UIntVar private constructor() : CPrimitiveVar() {
    public var value: UInt
        get() = __loadUInt()
        set(value) { __storeUInt(value) }
}

@KsSymbolName("kk_cvar_ulong_load")
private external fun ULongVar.__loadULong(): ULong
@KsSymbolName("kk_cvar_ulong_store")
private external fun ULongVar.__storeULong(value: ULong): Unit

public class ULongVar private constructor() : CPrimitiveVar() {
    public var value: ULong
        get() = __loadULong()
        set(value) { __storeULong(value) }
}

@KsSymbolName("kk_cvar_float_load")
private external fun FloatVar.__loadFloat(): Float
@KsSymbolName("kk_cvar_float_store")
private external fun FloatVar.__storeFloat(value: Float): Unit

public class FloatVar private constructor() : CPrimitiveVar() {
    public var value: Float
        get() = __loadFloat()
        set(value) { __storeFloat(value) }
}

@KsSymbolName("kk_cvar_double_load")
private external fun DoubleVar.__loadDouble(): Double
@KsSymbolName("kk_cvar_double_store")
private external fun DoubleVar.__storeDouble(value: Double): Unit

public class DoubleVar private constructor() : CPrimitiveVar() {
    public var value: Double
        get() = __loadDouble()
        set(value) { __storeDouble(value) }
}
