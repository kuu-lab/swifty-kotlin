package kotlinx.coroutines

import kotlin.internal.KsSymbolName

// Suspend through the existing scheduler continuation bridge.
@KsSymbolName("kk_coroutine_yield")
public external suspend fun yield(): Unit
