@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T : Comparable<T>> MutableList<T>.sort() {
    if (size > 1) java.util.Collections.sort<T>(this)
}

public fun <T : Comparable<T>> MutableList<T>.sortDescending() {
    if (size > 1) java.util.Collections.sort<T>(this, java.util.Collections.reverseOrder<T>())
}

public fun <T> MutableList<T>.removeAll(predicate: (T) -> Boolean): Boolean {
    val list: MutableList<T> = this
    if (this !is java.util.RandomAccess) return (this as MutableIterable<T>).removeAll(predicate)
    val originalSize = size
    var writeIndex = 0
    for (readIndex in 0 until originalSize) {
        val element = list[readIndex]
        if (!predicate(element)) {
            if (writeIndex != readIndex) list[writeIndex] = element
            writeIndex++
        }
    }
    if (writeIndex == originalSize) return false
    var index = originalSize - 1
    while (index >= writeIndex) removeAt(index--)
    return true
}

public fun <T> MutableIterable<T>.removeAll(predicate: (T) -> Boolean): Boolean {
    val iterator = iterator()
    var changed = false
    while (iterator.hasNext()) {
        if (predicate(iterator.next())) {
            iterator.remove()
            changed = true
        }
    }
    return changed
}
