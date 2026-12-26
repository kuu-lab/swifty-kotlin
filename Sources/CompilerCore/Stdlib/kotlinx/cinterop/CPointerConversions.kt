@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

@KsSymbolName("kk_cpointer_toLong")
public external fun <T : CPointed> CPointer<T>?.toLong(): Long

// Decode the same byte-pointer UTF-8 bridge through an ordinary extension.
@KsSymbolName("kk_cpointer_toKString")
public external fun CPointer<ByteVar>.toKString(): String
