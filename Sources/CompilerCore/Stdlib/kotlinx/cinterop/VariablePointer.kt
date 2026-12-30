@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

// A pointer keeps the receiver's exact CVariable subtype as its invariant
// pointee. The runtime box already carries the concrete allocation/type.
@KsSymbolName("kk_cvar_ptr")
public external val <T : CVariable> T.ptr: CPointer<T>
