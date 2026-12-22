package kotlin.sequences
inline fun <T, K> Sequence<T>.groupBy(keySelector: (T) -> K): Map<K, List<T>> { val result = mutableMapOf<K, MutableList<T>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<T>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <T, K, V> Sequence<T>.groupBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <T, K, V> Sequence<T>.associate(transform: (T) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <T, K, V, M : MutableMap<in K, in V>> Sequence<T>.associateTo(
    destination: M,
    transform: (T) -> Pair<K, V>
): M {
    for (item in this) {
        val pair = transform(item)
        destination[pair.first] = pair.second
    }
    return destination
}
inline fun <T, K> Sequence<T>.associateBy(keySelector: (T) -> K): Map<K, T> { val result = mutableMapOf<K, T>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <T, K, V> Sequence<T>.associateBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <T, V> Sequence<T>.associateWith(valueSelector: (T) -> V): Map<T, V> { val result = mutableMapOf<T, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun <T> Sequence<T>.partition(predicate: (T) -> Boolean): Pair<List<T>, List<T>> { val yes = mutableListOf<T>(); val no = mutableListOf<T>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <T> Sequence<T>.forEach(action: (T) -> Unit): Unit { for (item in this) action(item) }
inline fun <T, R> Sequence<T>.fold(initial: R, operation: (R, T) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <T> Sequence<T>.sumBy(selector: (T) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun <T> Sequence<T>.sumByDouble(selector: (T) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }

inline fun <T> Sequence<T>.any(predicate: (T) -> Boolean): Boolean { for (item in this) if (predicate(item)) return true; return false }
inline fun <T> Sequence<T>.all(predicate: (T) -> Boolean): Boolean { for (item in this) if (!predicate(item)) return false; return true }
inline fun <T> Sequence<T>.none(predicate: (T) -> Boolean): Boolean { for (item in this) if (predicate(item)) return false; return true }
inline fun <T> Sequence<T>.count(predicate: (T) -> Boolean): Int { var n = 0; for (item in this) if (predicate(item)) n++; return n }
inline fun <T> Sequence<T>.first(predicate: (T) -> Boolean): T { for (item in this) if (predicate(item)) return item; throw NoSuchElementException("Sequence contains no element matching the predicate.") }
inline fun <T> Sequence<T>.firstOrNull(predicate: (T) -> Boolean): T? { for (item in this) if (predicate(item)) return item; return null }
inline fun <T> Sequence<T>.lastOrNull(predicate: (T) -> Boolean): T? { var last: T? = null; for (item in this) if (predicate(item)) last = item; return last }
inline fun <T> Sequence<T>.findLast(predicate: (T) -> Boolean): T? { var last: T? = null; for (item in this) if (predicate(item)) last = item; return last }
inline fun <T> Sequence<T>.indexOfFirst(predicate: (T) -> Boolean): Int { var index = 0; for (item in this) { if (predicate(item)) return index; index++ }; return -1 }
inline fun <T> Sequence<T>.indexOfLast(predicate: (T) -> Boolean): Int { var last = -1; var index = 0; for (item in this) { if (predicate(item)) last = index; index++ }; return last }
inline fun <T, R : Comparable<R>> Sequence<T>.maxByOrNull(selector: (T) -> R): T? { val iterator = iterator(); if (!iterator.hasNext()) return null; var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (bestKey < key) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.minByOrNull(selector: (T) -> R): T? { val iterator = iterator(); if (!iterator.hasNext()) return null; var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (key < bestKey) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.maxBy(selector: (T) -> R): T { val iterator = iterator(); if (!iterator.hasNext()) throw NoSuchElementException(); var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (bestKey < key) { best = candidate; bestKey = key } }; return best }
inline fun <T, R : Comparable<R>> Sequence<T>.minBy(selector: (T) -> R): T { val iterator = iterator(); if (!iterator.hasNext()) throw NoSuchElementException(); var best = iterator.next(); var bestKey = selector(best); while (iterator.hasNext()) { val candidate = iterator.next(); val key = selector(candidate); if (key < bestKey) { best = candidate; bestKey = key } }; return best }
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.maxOf(selector: (T) -> Double): Double {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.maxOf(selector: (T) -> Float): Float {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Sequence<T>.maxOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (result < value) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.minOf(selector: (T) -> Double): Double {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.minOf(selector: (T) -> Float): Float {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Sequence<T>.minOf(selector: (T) -> R): R {
    val iterator = iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (value < result) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.maxOfOrNull(selector: (T) -> Double): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.maxOfOrNull(selector: (T) -> Float): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.max(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Sequence<T>.maxOfOrNull(selector: (T) -> R): R? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (result < value) result = value
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.minOfOrNull(selector: (T) -> Double): Double? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T> Sequence<T>.minOfOrNull(selector: (T) -> Float): Float? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        result = kotlin.math.min(result, value)
    }
    return result
}
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
public inline fun <T, R : Comparable<R>> Sequence<T>.minOfOrNull(selector: (T) -> R): R? {
    val iterator = iterator()
    if (!iterator.hasNext()) return null
    var result = selector(iterator.next())
    while (iterator.hasNext()) {
        val value = selector(iterator.next())
        if (value < result) result = value
    }
    return result
}

inline fun <T, K, M : MutableMap<in K, in T>> Sequence<T>.associateByTo(
    destination: M,
    keySelector: (T) -> K
): M {
    for (element in this) destination.put(keySelector(element), element)
    return destination
}

inline fun <T, K, V, M : MutableMap<in K, in V>> Sequence<T>.associateByTo(
    destination: M,
    keySelector: (T) -> K,
    valueTransform: (T) -> V
): M {
    for (element in this) destination.put(keySelector(element), valueTransform(element))
    return destination
}

inline fun <T, K, M : MutableMap<in K, MutableList<T>>> Sequence<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K
): M {
    for (element in this) {
        val key = keySelector(element)
        val existing = destination[key]
        if (existing == null) {
            val bucket = mutableListOf<T>()
            bucket.add(element)
            destination[key] = bucket
        } else {
            existing.add(element)
        }
    }
    return destination
}

inline fun <T, K, V, M : MutableMap<in K, MutableList<V>>> Sequence<T>.groupByTo(
    destination: M,
    keySelector: (T) -> K,
    valueTransform: (T) -> V
): M {
    for (element in this) {
        val key = keySelector(element)
        val existing = destination[key]
        if (existing == null) {
            val bucket = mutableListOf<V>()
            bucket.add(valueTransform(element))
            destination[key] = bucket
        } else {
            existing.add(valueTransform(element))
        }
    }
    return destination
}
