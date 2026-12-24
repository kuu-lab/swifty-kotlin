package kotlin.collections

public fun <K, V> Map<out K, V>.any(): Boolean = !isEmpty()

public fun <K, V> Map<out K, V>.none(): Boolean = isEmpty()
