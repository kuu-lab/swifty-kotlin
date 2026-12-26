@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

// KSwiftK's opaque native pointer handle is allocated by the runtime, not by
// Kotlin construction. Keep its existing compatibility nominal and address ABI.
public class NativePtr private constructor() {
    @kotlin.internal.KsSymbolName("kk_native_ptr_toLong")
    public external fun toLong(): Long
}
