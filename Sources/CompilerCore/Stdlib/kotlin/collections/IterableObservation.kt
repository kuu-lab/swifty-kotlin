@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@SinceKotlin("1.1")
@Suppress("UNCHECKED_CAST")
public inline fun <T, C : Iterable<T>> C.onEach(action: (T) -> Unit): C {
    val source = this as Iterable<T>
    for (element in source) action(element)
    return this
}

@SinceKotlin("1.4")
@Suppress("UNCHECKED_CAST")
public inline fun <T, C : Iterable<T>> C.onEachIndexed(action: (index: Int, T) -> Unit): C {
    val source = this as Iterable<T>
    source.forEachIndexed(action)
    return this
}
