@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

public inline fun <T> Iterable<T>.count(predicate: (T) -> Boolean): Int {
    if (this is Collection<*> && isEmpty()) return 0
    var count = 0
    for (element in this) {
        if (predicate(element)) {
            count += 1
            if (count < 0) throw ArithmeticException("Count overflow has happened.")
        }
    }
    return count
}

inline fun <T> Iterable<T>.sumBy(selector: (T) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }

inline fun <T> Iterable<T>.sumByDouble(selector: (T) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
