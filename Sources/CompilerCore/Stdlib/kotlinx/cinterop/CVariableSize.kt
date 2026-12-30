@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// The instantiated C variable layout is supplied by the normal reified
// type-token operand of this runtime link.
@KsSymbolName("kk_cinterop_sizeof")
public external inline fun <reified T : CVariable> sizeOf(): Long
