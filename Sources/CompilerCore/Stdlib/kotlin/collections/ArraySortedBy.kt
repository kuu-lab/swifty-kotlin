package kotlin.collections

public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Array<out T>.sortedBy(crossinline selector: (T) -> R?): List<T> {
    @Suppress("UNCHECKED_CAST")
    val array = java.util.Arrays.copyOf<T>(this, size) as Array<T>
    java.util.Arrays.sort<T>(array, 0, array.size, object : java.util.Comparator<T> {
        override fun compare(first: T, second: T): Int {
            val firstKey = selector(first)
            val secondKey = selector(second)
            if (firstKey == null) return if (secondKey == null) 0 else -1
            if (secondKey == null) return 1
            return firstKey.compareTo(secondKey)
        }
    })
    return array.asList()
}
