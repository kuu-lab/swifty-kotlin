@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Raw address belongs to every variable handle, independent of the concrete
// invariant CPointer type of each variable subclass. The compiler retains
// the historical open-owner layout slot for old separately compiled subclasses.
public abstract class CVariable : CPointed() {
    @KsSymbolName("kk_cvar_raw_ptr")
    public external val rawPtr: NativePtr
}
