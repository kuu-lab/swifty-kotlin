package kotlin.collections

public fun <T> Array<out T>.sortedWith(comparator: Comparator<in T>): List<T> =
    sortedArrayWith(comparator).asList()
