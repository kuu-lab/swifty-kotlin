@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// The allocator creates these handles; keep the public nominal and member
// type bound without exposing a new construction route. The getter descriptor
// supplies the instantiated pointee token at the read/reference call site.
public class CPointerVarOf<T : CPointer<*>> private constructor() : CVariable() {
    @get:KsSymbolName("kk_cvar_cpointer_load")
    @set:KsSymbolName("kk_cvar_cpointer_store")
    public external var value: T
}
