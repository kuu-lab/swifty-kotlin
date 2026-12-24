@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

@KsSymbolName("kk_cpointer_toLong")
public external fun <T : CPointed> CPointer<T>?.toLong(): Long
