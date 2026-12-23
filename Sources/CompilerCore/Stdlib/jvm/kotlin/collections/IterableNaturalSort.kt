@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.jvm.internal.__jvmReverseOrder
import kotlin.jvm.internal.__jvmSortList
import kotlin.jvm.internal.__jvmSortListWithComparator

public fun <T : Comparable<T>> Iterable<T>.sorted(): List<T> {
    val original: Iterable<T> = this
    if (this is Collection<*> && this.size <= 1) return original.toList()
    val result = this.toMutableList()
    __jvmSortList(result)
    return result
}
public fun <T : Comparable<T>> Iterable<T>.sortedDescending(): List<T> {
    val original: Iterable<T> = this
    if (this is Collection<*> && this.size <= 1) return original.toList()
    val result = this.toMutableList()
    __jvmSortListWithComparator(result, __jvmReverseOrder())
    return result
}
