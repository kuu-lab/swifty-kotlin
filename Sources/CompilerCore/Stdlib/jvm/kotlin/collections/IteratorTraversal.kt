@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

@kotlin.internal.InlineOnly
inline operator fun <T> Iterator<T>.iterator(): Iterator<T> = this

public inline fun <T> Iterator<T>.forEach(operation: (T) -> Unit) {
    while (hasNext()) {
        operation(next())
    }
}
