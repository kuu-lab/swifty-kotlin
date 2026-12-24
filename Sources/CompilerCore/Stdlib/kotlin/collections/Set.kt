/*
 * Copyright 2010-2024 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Licensed under the Apache License, Version 2.0.
 *
 * Derived from kotlin-stdlib libraries/stdlib/src/kotlin/collections/Collections.kt
 * (builtins declaration of kotlin.collections.Set).
 */

package kotlin.collections

import kotlin.internal.KsSymbolName

@KsSymbolName("__kk_set_size")
private external fun <E> __kkSetSize(set: Set<E>): Int

// Unlike kotlin-stdlib's `Set`, which inherits every member from `Collection`,
// this interface redeclares `contains`/`isEmpty`/`size`/`iterator` with
// set-specific runtime links (`__kk_set_*`): the runtime Set box does not
// register in the itable, so a `Set<E>`-typed receiver needs a direct bridge
// rather than virtual dispatch through the inherited `Collection` members
// (BUG-166, see `HeaderHelpers+SyntheticCollectionTypeFallbacks.swift`).
//
// `size` cannot carry `@KsSymbolName` directly on the property because the
// annotation pipeline only attaches link names to function/constructor
// symbols. Keep the property source-backed by delegating through a private
// external bridge instead.

public interface Set<out E> : Collection<E> {
    public override val size: Int
        get() = __kkSetSize(this)

    // These body-less declarations are runtime bridges rather than abstract
    // contracts. The annotation lets a receiver statically typed as exactly
    // `Set<E>` (a raw runtime set box with no concrete override in play)
    // dispatch straight to the bridge instead of the itable (BUG-166).
    @KsSymbolName("__kk_set_is_empty")
    public override fun isEmpty(): Boolean

    @KsSymbolName("__kk_set_contains")
    public override operator fun contains(element: @UnsafeVariance E): Boolean

    // Set-typed calls must preserve source overrides and their exception channel.
    @KsSymbolName("__kk_set_iterator_checked")
    public override fun iterator(): Iterator<E>
}
