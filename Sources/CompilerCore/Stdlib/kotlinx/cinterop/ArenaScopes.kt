@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

// KSwiftK's scope objects are opaque arena handles allocated by the runtime.
public class Arena @kotlin.internal.KsSymbolName("kk_arena_new") constructor() : ArenaBase()
public class MemScope @kotlin.internal.KsSymbolName("kk_memscope_new") constructor() : ArenaBase()
