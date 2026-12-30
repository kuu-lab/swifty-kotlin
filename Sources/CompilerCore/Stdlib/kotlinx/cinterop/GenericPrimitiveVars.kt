@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Preserve the compiler-owned raw-pointer handle constructors and nominal
// type aliases. These declarations own only the computed scalar values.

@KsSymbolName("kk_cvar_bool_load")
private external fun <T : Boolean> BooleanVarOf<T>.__loadBoolean(): Boolean
@KsSymbolName("kk_cvar_bool_store")
private external fun <T : Boolean> BooleanVarOf<T>.__storeBoolean(value: Boolean): Unit

public class BooleanVarOf<T : Boolean> private constructor() : CPrimitiveVar() {
    public var value: Boolean
        get() = __loadBoolean()
        set(value) { __storeBoolean(value) }
}

@KsSymbolName("kk_cvar_byte_load")
private external fun <T : Byte> ByteVarOf<T>.__loadByte(): Byte
@KsSymbolName("kk_cvar_byte_store")
private external fun <T : Byte> ByteVarOf<T>.__storeByte(value: Byte): Unit

public class ByteVarOf<T : Byte> private constructor() : CPrimitiveVar() {
    public var value: Byte
        get() = __loadByte()
        set(value) { __storeByte(value) }
}
