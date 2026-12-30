package kotlin.collections

import kotlin.internal.KsSymbolName
import kotlin.js.ExperimentalJsCollectionsApi
import kotlin.js.ExperimentalJsExport
import kotlin.js.collections.JsMap
import kotlin.js.collections.createJsMapViewFrom

public interface MutableMap<K, V> : Map<K, V> {
    public interface MutableEntry<K, V> : Map.Entry<K, V> {
        @IgnorableReturnValue
        public fun setValue(newValue: V): V
    }

    @KsSymbolName("__kk_map_entries_checked")
    public override val entries: MutableSet<MutableMap.MutableEntry<K, V>>
    @KsSymbolName("__kk_map_keys_checked")
    public override val keys: MutableSet<K>
    @KsSymbolName("__kk_map_values_checked")
    public override val values: MutableCollection<V>

    @IgnorableReturnValue
    @KsSymbolName("__kk_mutable_map_put")
    public fun put(key: K, value: V): V?

    @KsSymbolName("__kk_mutable_map_putAll")
    public fun putAll(from: Map<out K, V>)

    @IgnorableReturnValue
    @KsSymbolName("__kk_mutable_map_remove")
    public fun remove(key: K): V?

    @KsSymbolName("__kk_mutable_map_clear")
    public fun clear()

    @ExperimentalJsExport
    @ExperimentalJsCollectionsApi
    @SinceKotlin("2.0")
    public fun asJsMapView(): JsMap<K, V> = createJsMapViewFrom(this)
}
