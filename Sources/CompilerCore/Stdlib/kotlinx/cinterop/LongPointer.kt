@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// The public type stays non-reified and nullable, as in Kotlin/Native 2.4.20.
// The linked Runtime conversion consumes an instantiated pointee witness.
@KsSymbolName("kk_long_to_cpointer")
public external fun <T : CPointed> Long.toCPointer(): CPointer<T>?
