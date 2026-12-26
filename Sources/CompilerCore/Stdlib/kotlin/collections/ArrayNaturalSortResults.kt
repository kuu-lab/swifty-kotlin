package kotlin.collections

@Suppress("UNCHECKED_CAST")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.sorted(): List<T> =
    (this as Array<T>).sortedArray().asList()

@Suppress("UNCHECKED_CAST")
public fun <T : Comparable<@kotlin.jvm.JvmWildcard T>> Array<out T>.sortedDescending(): List<T> =
    (this as Array<T>).sortedArrayDescending().asList()
