@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

// These named decoders preserve the existing typed receiver and the
// corrected nonthrowing single-handle runtime calling convention.
@kotlin.internal.KsSymbolName("kk_cpointer_toKStringFromUtf16")
public external fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>.toKStringFromUtf16(): kotlin.String

@kotlin.internal.KsSymbolName("kk_cpointer_toKStringFromUtf32")
public external fun kotlinx.cinterop.CPointer<kotlinx.cinterop.IntVar>.toKStringFromUtf32(): kotlin.String

@kotlin.internal.KsSymbolName("kk_cpointer_toKStringFromUtf16")
public external fun kotlinx.cinterop.CPointer<kotlinx.cinterop.ShortVar>.toKString(): kotlin.String

@kotlin.internal.KsSymbolName("kk_cpointer_toKStringFromUtf16")
public external fun kotlinx.cinterop.CPointer<kotlinx.cinterop.UShortVar>.toKString(): kotlin.String
