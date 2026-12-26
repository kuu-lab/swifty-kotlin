@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

/** The nominal scope used by the compiler's native allocation intrinsics. */
public interface NativePlacement {
    // KSwiftK's raw placement compatibility member preserves the NativePtr
    // handle contract rather than changing it to the upstream NativePointed API.
    @kotlin.internal.KsSymbolName("kk_arena_alloc_raw")
    public fun allocRaw(size: Long, align: Int): NativePtr
}
