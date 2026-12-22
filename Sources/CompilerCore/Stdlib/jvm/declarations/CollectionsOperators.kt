package kotlin.collections
@kotlin.internal.InlineOnly
inline fun <T> Collection<T>.plusElement(element: T): List<T> = plus(element)
@kotlin.internal.InlineOnly
inline fun <T> Iterable<T>.plusElement(element: T): List<T> = plus(element)
@kotlin.internal.InlineOnly
inline fun <T> Iterable<T>.minusElement(element: T): List<T> = minus(element)
