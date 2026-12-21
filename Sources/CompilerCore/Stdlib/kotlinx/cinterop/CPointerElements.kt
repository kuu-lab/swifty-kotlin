@file:OptIn(ExperimentalForeignApi::class)

package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Generic indexing returns a variable view, not a loaded primitive value.
// Keep the distinct ByteVar Int overload in AppleBytePointers.kt.
@KsSymbolName("kk_cpointer_get")
public external operator fun <T : CPointed> CPointer<T>.get(index: Int): T

@KsSymbolName("kk_cpointer_get")
public external operator fun <T : CPointed> CPointer<T>.get(index: Long): T
