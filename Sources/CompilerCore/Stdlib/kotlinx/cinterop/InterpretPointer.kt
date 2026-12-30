@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Retain KSwiftK's historical rawPtr/non-null declaration and concrete
// reified pointee token ABI. The official nullable/non-reified API differs.
@KsSymbolName("kk_interpret_cpointer")
public external inline fun <reified T : CPointed> interpretCPointer(rawPtr: NativePtr): CPointer<T>
