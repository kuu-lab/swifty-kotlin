@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

import kotlin.internal.KsSymbolName

@KsSymbolName("kk_native_null_ptr")
public external fun nativeNullPtr(): NativePtr
