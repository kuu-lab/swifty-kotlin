@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

inline infix fun <T, R> Iterable<T>.zip(other: Iterable<R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); val leftIterator = this.iterator(); val iterator = other.iterator(); while (leftIterator.hasNext() && !(!iterator.hasNext())) { val left = leftIterator.next(); val right = iterator.next(); result.add(Pair(left, right)) }; return result }

inline fun <T, R, V> Iterable<T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); val leftIterator = this.iterator(); val iterator = other.iterator(); while (leftIterator.hasNext() && !(!iterator.hasNext())) { val left = leftIterator.next(); val right = iterator.next(); result.add(transform(left, right)) }; return result }

inline infix fun <T, R> Iterable<T>.zip(other: kotlin.Array<out R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }

inline fun <T, R, V> Iterable<T>.zip(other: kotlin.Array<out R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }

inline fun <T, R> Iterable<T>.zipWithNext(transform: (T, T) -> R): List<R> {
    val result = mutableListOf<R>(); val iterator = this.iterator(); if (!iterator.hasNext()) return emptyList()
    var previous = iterator.next(); while (iterator.hasNext()) { val current = iterator.next(); result.add(transform(previous, current)); previous = current }; return result
}

inline fun <T> Iterable<T>.zipWithNext(): List<Pair<T, T>> = zipWithNext { a, b -> Pair(a, b) }
