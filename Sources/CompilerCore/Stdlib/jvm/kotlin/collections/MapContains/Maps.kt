package kotlin.collections

public inline operator fun <K, V> Map<K, V>.contains(key: K): Boolean = this.containsKey(key)
