@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Signed C variable handles already come from the runtime allocator. Keep
// the compatibility nominal class surface and read/write its raw value
// via ordinary Kotlin accessors; do not expose a new public constructor.

@KsSymbolName("kk_cvar_short_load")
private external fun ShortVar.__loadShort(): Short
@KsSymbolName("kk_cvar_short_store")
private external fun ShortVar.__storeShort(value: Short): Unit

public class ShortVar private constructor() : CPrimitiveVar() {
    public var value: Short
        get() = __loadShort()
        set(value) { __storeShort(value) }
}

@KsSymbolName("kk_cvar_int_load")
private external fun IntVar.__loadInt(): Int
@KsSymbolName("kk_cvar_int_store")
private external fun IntVar.__storeInt(value: Int): Unit

public class IntVar private constructor() : CPrimitiveVar() {
    public var value: Int
        get() = __loadInt()
        set(value) { __storeInt(value) }
}

@KsSymbolName("kk_cvar_long_load")
private external fun LongVar.__loadLong(): Long
@KsSymbolName("kk_cvar_long_store")
private external fun LongVar.__storeLong(value: Long): Unit

public class LongVar private constructor() : CPrimitiveVar() {
    public var value: Long
        get() = __loadLong()
        set(value) { __storeLong(value) }
}
