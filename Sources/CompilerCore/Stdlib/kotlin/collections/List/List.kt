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
// KSP-1063: `size` redeclares the Collection contract; `@KsSymbolName` cannot
// annotate a property, so its `__kk_collection_size` bridge link is supplied by
// the claimed synthetic registration in HeaderHelpers+SyntheticListResiduals.swift
// (the same mechanism Collection.size uses — the Collection-level bridge, not
// __kk_list_size, so receivers typed as user interfaces extending List keep the
// source-implementation fallback). `iterator` is source-owned and uses
// the checked bridge so List-typed calls respect overrides and exceptions;
// source-free callers retain the legacy residual link.
public interface List<out E> : Collection<E> {
    public override val size: Int

    @KsSymbolName("__kk_list_get")
    public operator fun get(index: Int): E

    @KsSymbolName("kk_list_is_empty")
    public override fun isEmpty(): Boolean

    // This remains an abstract Kotlin signature: the bridge dispatches to
    // concrete implementations rather than supplying a competing default.
    @KsSymbolName("__kk_list_iterator_checked")
    public abstract override operator fun iterator(): Iterator<E>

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
