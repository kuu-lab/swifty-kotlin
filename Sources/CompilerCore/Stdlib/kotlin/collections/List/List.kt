/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/collections/Lists.kt.
 */

package kotlin.collections

import kotlin.internal.KsSymbolName
import kotlin.js.ExperimentalJsCollectionsApi
import kotlin.js.ExperimentalJsExport
import kotlin.js.collections.JsReadonlyArray
import kotlin.js.collections.createJsReadonlyArrayViewFrom

// KSP-700: The link names stay stable for the built-in list boxes; the
// corresponding Swift registrations remain only as no-stdlib/precompiled
// fallbacks.
// KSP-1063: `size` owns its checked source-first getter ABI; source-free
// callers retain the legacy Collection-level link. `iterator` still claims
// its residual registration until the separate checked iterator migration.
public interface List<out E> : Collection<E> {
    @KsSymbolName("__kk_list_size_checked")
    public abstract override val size: Int

    @KsSymbolName("__kk_list_get")
    public operator fun get(index: Int): E

    @KsSymbolName("kk_list_is_empty")
    public override fun isEmpty(): Boolean

    public override fun iterator(): Iterator<E>

    @KsSymbolName("__kk_list_listIterator")
    public fun listIterator(): ListIterator<E>

    @KsSymbolName("kk_list_iterator_at")
    public fun listIterator(index: Int): ListIterator<E>

    public fun indexOf(element: @UnsafeVariance E): Int {
        var index = 0
        while (index < size) {
            if (this[index] == element) return index
            index += 1
        }
        return -1
    }

    public fun lastIndexOf(element: @UnsafeVariance E): Int {
        var index = size - 1
        while (index >= 0) {
            if (this[index] == element) return index
            index -= 1
        }
        return -1
    }

    @KsSymbolName("kk_list_subList")
    public fun subList(fromIndex: Int, toIndex: Int): List<E>

    @ExperimentalJsExport
    @ExperimentalJsCollectionsApi
    @SinceKotlin("2.0")
    public fun asJsReadonlyArrayView(): JsReadonlyArray<E> = createJsReadonlyArrayViewFrom(this)
}
