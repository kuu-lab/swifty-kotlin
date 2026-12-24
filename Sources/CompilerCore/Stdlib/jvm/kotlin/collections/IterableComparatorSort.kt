@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public fun <T> Iterable<T>.sortedWith(comparator: Comparator<in T>): List<T> {
    val result = this.toMutableList()
    java.util.Collections.sort<T>(result, comparator as java.util.Comparator<T>)
    return result
}
