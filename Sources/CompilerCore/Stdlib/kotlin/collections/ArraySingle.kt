@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public fun <T> Array<out T>.single(): T {
    if (size == 0) throw NoSuchElementException("Array is empty.")
    if (size != 1) throw IllegalArgumentException("Array has more than one element.")
    return this[0]
}

public fun <T> Array<out T>.singleOrNull(): T? = if (size == 1) this[0] else null

public inline fun <T> Array<out T>.single(predicate: (T) -> Boolean): T {
    var result: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) throw IllegalArgumentException("Array contains more than one matching element.")
            result = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Array contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return result as T
}

public inline fun <T> Array<out T>.singleOrNull(predicate: (T) -> Boolean): T? {
    var result: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) return null
            result = element
            found = true
        }
    }
    return result
}
