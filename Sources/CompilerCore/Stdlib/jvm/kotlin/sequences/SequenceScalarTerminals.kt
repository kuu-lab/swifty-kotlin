@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T> Sequence<T>.count(): Int {
    var count = 0
    for (element in this) {
        count++
        if (count < 0) throw ArithmeticException("Count overflow has happened.")
    }
    return count
}
public fun <T> Sequence<T>.any(): Boolean = this.iterator().hasNext()
public fun <T> Sequence<T>.none(): Boolean = !this.iterator().hasNext()
public fun <T> Sequence<T>.first(): T {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    return iterator.next()
}
public fun <T> Sequence<T>.firstOrNull(): T? {
    val iterator = this.iterator()
    return if (iterator.hasNext()) iterator.next() else null
}
public fun <T> Sequence<T>.last(): T {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    var result = iterator.next()
    while (iterator.hasNext()) result = iterator.next()
    return result
}
public fun <T> Sequence<T>.lastOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    var result = iterator.next()
    while (iterator.hasNext()) result = iterator.next()
    return result
}
public fun <T> Sequence<T>.single(): T {
    val iterator = this.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException("Sequence is empty.")
    val result = iterator.next()
    if (iterator.hasNext()) throw IllegalArgumentException("Sequence has more than one element.")
    return result
}
public fun <T> Sequence<T>.singleOrNull(): T? {
    val iterator = this.iterator()
    if (!iterator.hasNext()) return null
    val result = iterator.next()
    return if (iterator.hasNext()) null else result
}

public inline fun <T> Sequence<T>.last(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): T {
    var last: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            last = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Sequence contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return last as T
}

public inline fun <T> Sequence<T>.single(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): T {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) throw IllegalArgumentException("Sequence contains more than one matching element.")
            single = element
            found = true
        }
    }
    if (!found) throw NoSuchElementException("Sequence contains no element matching the predicate.")
    @Suppress("UNCHECKED_CAST")
    return single as T
}

public inline fun <T> Sequence<T>.singleOrNull(predicate: (T) -> @kotlin.jvm.JvmSuppressWildcards Boolean): T? {
    var single: T? = null
    var found = false
    for (element in this) {
        if (predicate(element)) {
            if (found) return null
            single = element
            found = true
        }
    }
    return single
}
