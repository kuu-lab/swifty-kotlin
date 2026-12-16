package kotlin.collections

public fun <T, R> Iterable<T>.runningFold(initial: R, operation: (R, T) -> R): List<R> = null!!

public inline fun <T> Iterable<T>.count(predicate: (T) -> Boolean): Int {
    var count = 0
    for (element in this) {
        if (predicate(element)) {
            count += 1
            if (count < 0) throw ArithmeticException("Count overflow has happened.")
        }
    }
    return count
}

public fun Iterable<Double>.maxOrNull(): Double? = null!!
public fun Iterable<Float>.maxOrNull(): Float? = null!!
public fun <T : Comparable<T>> Iterable<T>.maxOrNull(): T? = null!!

public fun Iterable<Double>.minOrNull(): Double? = null!!
public fun Iterable<Float>.minOrNull(): Float? = null!!
public fun <T : Comparable<T>> Iterable<T>.minOrNull(): T? = null!!

public fun Iterable<Double>.max(): Double = null!!
public fun Iterable<Float>.max(): Float = null!!
public fun <T : Comparable<T>> Iterable<T>.max(): T = null!!
public fun Iterable<Double>.min(): Double = null!!
public fun Iterable<Float>.min(): Float = null!!
public fun <T : Comparable<T>> Iterable<T>.min(): T = null!!
public fun <T, R : Comparable<R>> Iterable<T>.maxOf(selector: (T) -> R): R = null!!
public fun <T, R : Comparable<R>> Iterable<T>.maxByOrNull(selector: (T) -> R): T? = null!!
public fun <T, R : Comparable<R>> Iterable<T>.minByOrNull(selector: (T) -> R): T? = null!!
public fun <T, R : Comparable<R>> Iterable<T>.maxBy(selector: (T) -> R): T = null!!
public fun <T, R : Comparable<R>> Iterable<T>.minBy(selector: (T) -> R): T = null!!
public fun <T, R> Iterable<T>.maxOfWith(comparator: Comparator<in R>, selector: (T) -> R): R = null!!
