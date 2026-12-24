@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

public interface NativeFreeablePlacement : NativePlacement {
    @kotlin.internal.KsSymbolName("kk_native_placement_free")
    public fun free(ptr: CPointer<*>?): Unit

    @kotlin.internal.KsSymbolName("kk_native_placement_free")
    public fun free(ptr: NativePtr): Unit
}
