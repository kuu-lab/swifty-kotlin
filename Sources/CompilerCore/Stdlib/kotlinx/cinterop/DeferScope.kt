@file:OptIn(ExperimentalForeignApi::class)
package kotlinx.cinterop

// KSwiftK's native placement/defer hierarchy is backed by arena handles.
public open class DeferScope protected constructor() {
    @kotlin.internal.KsSymbolName("kk_defer_scope_defer")
    public external fun defer(block: () -> Unit): Unit
}
