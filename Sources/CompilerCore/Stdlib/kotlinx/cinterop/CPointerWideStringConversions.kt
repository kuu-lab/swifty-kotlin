@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// These named decoders preserve the existing typed receiver and the
// corrected nonthrowing single-handle runtime calling convention.
@KsSymbolName("kk_cpointer_toKStringFromUtf16")
public external fun CPointer<UShortVar>.toKStringFromUtf16(): String

@KsSymbolName("kk_cpointer_toKStringFromUtf32")
public external fun CPointer<IntVar>.toKStringFromUtf32(): String
