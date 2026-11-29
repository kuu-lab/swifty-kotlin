@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

@Suppress("UNCHECKED_CAST")
public fun <T : Any> Array<out T?>.requireNoNulls(): Array<T> {
    for (element in this) {
        if (element == null) throw IllegalArgumentException("null element found in $this.")
    }
    return this as Array<T>
}
