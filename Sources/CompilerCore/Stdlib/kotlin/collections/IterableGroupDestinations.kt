@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

@IgnorableReturnValue
public inline fun <T, K, M : MutableMap<in K, MutableList<T>>> Iterable<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K
): M {
    for (element in this) {
        val key = keySelector(element)
        val existing = destination[key]
        val bucket = if (existing == null) {
            val created = mutableListOf<T>()
            destination[key] = created
            created
        } else {
            existing
        }
        bucket.add(element)
    }
    return destination
}

@IgnorableReturnValue
public inline fun <T, K, V, M : MutableMap<in K, MutableList<V>>> Iterable<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K,
    valueTransform: (T) -> V
): M {
    for (element in this) {
        val key = keySelector(element)
        val existing = destination[key]
        val bucket = if (existing == null) {
            val created = mutableListOf<V>()
            destination[key] = created
            created
        } else {
            existing
        }
        bucket.add(valueTransform(element))
    }
    return destination
}
