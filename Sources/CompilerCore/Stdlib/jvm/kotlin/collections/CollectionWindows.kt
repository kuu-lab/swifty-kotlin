@file:kotlin.jvm.JvmName("CollectionsKt")
package kotlin.collections

import kotlin.sequences.sortedBy
import kotlin.sequences.sortedByDescending
import kotlin.sequences.toList

fun <T, R: Comparable<R>> Iterable<T>.sortedBy(selector: (T) -> R?): List<T> = this.asSequence().sortedBy(selector).toList()
fun <T, R: Comparable<R>> Iterable<T>.sortedByDescending(selector: (T) -> R?): List<T> = this.asSequence().sortedByDescending(selector).toList()
