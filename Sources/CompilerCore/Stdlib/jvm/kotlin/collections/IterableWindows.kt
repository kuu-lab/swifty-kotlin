@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.sequences.chunked
import kotlin.sequences.toList
import kotlin.sequences.windowed

fun <T> Iterable<T>.chunked(size: Int): List<List<T>> = this.asSequence().chunked(size).toList()
fun <T, R> Iterable<T>.chunked(size: Int, transform: (List<T>) -> R): List<R> = this.asSequence().chunked(size, transform).toList()
fun <T> Iterable<T>.windowed(size: Int, step: Int = 1, partialWindows: Boolean = false): List<List<T>> = this.asSequence().windowed(size, step, partialWindows).toList()
