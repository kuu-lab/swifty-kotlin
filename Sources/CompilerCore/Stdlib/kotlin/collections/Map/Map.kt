/*
 * Copyright 2010-2025 JetBrains s.r.o. and Kotlin Programming Language contributors.
 * Use of this source code is governed by the Apache 2.0 license that can be found in the
 * license/LICENSE.txt file.
 */

package kotlin.collections

import kotlin.internal.KsSymbolName

// Runtime-backed properties need a direct bridge for built-in map boxes,
// which do not register an itable. Unmigrated links remain in the residual registry.
public interface Map<K, out V> {
    public interface Entry<out K, out V> {
        public val key: K
        public val value: V
    }

    @KsSymbolName("__kk_map_size_checked")
    public val size: Int
    @KsSymbolName("__kk_map_keys_checked")
    public val keys: Set<K>
    @KsSymbolName("__kk_map_values_checked")
    public val values: Collection<V>
    @KsSymbolName("__kk_map_entries_checked")
    public val entries: Set<Map.Entry<K, V>>

    @KsSymbolName("__kk_map_is_empty")
    public fun isEmpty(): Boolean

    @KsSymbolName("__kk_map_get")
    public operator fun get(key: K): V?

    @KsSymbolName("__kk_map_contains_key")
    public fun containsKey(key: K): Boolean

    @KsSymbolName("__kk_map_contains_value")
    public fun containsValue(value: @UnsafeVariance V): Boolean
}
