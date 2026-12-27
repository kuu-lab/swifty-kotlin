@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

inline fun <T> Iterable<T>.forEach(action: (T) -> Unit): Unit { for (item in this) action(item) }
inline fun <T> Iterable<T>.forEachIndexed(action: (Int, T) -> Unit) {
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        action(index++, item)
    }
}
inline fun <T, R> Iterable<T>.fold(initial: R, operation: (R, T) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
