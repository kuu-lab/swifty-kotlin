@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

public interface NativeFreeablePlacement : NativePlacement {
    @kotlin.internal.KsSymbolName("kk_native_placement_free")
    public fun free(ptr: CPointer<*>?): Unit

    @kotlin.internal.KsSymbolName("kk_native_placement_free")
    public fun free(ptr: NativePtr): Unit
}

// KSwiftK exposes the Native heap through its existing placement-interface
// compatibility type. The native runtime owns the process-wide object.
@kotlin.internal.KsSymbolName("kk_native_heap_get")
private external fun __kkNativeHeap(): NativeFreeablePlacement

public val nativeHeap: NativeFreeablePlacement
    get() = __kkNativeHeap()
