@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// The runtime creates opaque pointer handles. The linked getter reads the
// pointee type from that handle; no Kotlin allocation or field is introduced.
public class CPointer<T : CPointed> private constructor() {
    @KsSymbolName("kk_cpointer_pointed")
    public external val pointed: T

    @KsSymbolName("kk_cpointer_reinterpret")
    public external inline fun <reified R : CPointed> reinterpret(): CPointer<R>
}
