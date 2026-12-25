@file:kotlin.jvm.JvmName("MapsKt")

package kotlin.collections

@SinceKotlin("1.1")
@Suppress("UNCHECKED_CAST")
public inline fun <K, V, M : Map<out K, V>> M.onEach(action: (Map.Entry<K, V>) -> Unit): M {
    val source = this as Map<K, V>
    for (element in source.entries) action(element)
    return this
}

@SinceKotlin("1.4")
@Suppress("UNCHECKED_CAST")
public inline fun <K, V, M : Map<out K, V>> M.onEachIndexed(action: (index: Int, Map.Entry<K, V>) -> Unit): M {
    val source = this as Map<K, V>
    source.entries.forEachIndexed(action)
    return this
}
