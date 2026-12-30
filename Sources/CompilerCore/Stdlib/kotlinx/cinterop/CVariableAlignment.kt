@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// Kotlin/Native alignOf returns Int (unlike sizeOf, which returns Long).
// The existing word-sized runtime link and reified layout token are unchanged.
@KsSymbolName("kk_cinterop_alignof")
public external inline fun <reified T : CVariable> alignOf(): Int
