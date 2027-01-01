package kotlin.collections
inline fun <T, K, V, M : MutableMap<in K, in V>> Iterable<T>.associateTo(
    destination: M,
    transform: (T) -> Pair<K, V>
): M {
    for (item in this) {
        val pair = transform(item)
        destination[pair.first] = pair.second
    }
    return destination
}
inline fun <T, K> kotlin.Array<out T>.groupBy(keySelector: (T) -> K): Map<K, List<T>> { val result = mutableMapOf<K, MutableList<T>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<T>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <T, K, V> kotlin.Array<out T>.groupBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <T, K, V> kotlin.Array<out T>.associate(transform: (T) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <T, K> kotlin.Array<out T>.associateBy(keySelector: (T) -> K): Map<K, T> { val result = mutableMapOf<K, T>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <T, K, V> kotlin.Array<out T>.associateBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <T, V> kotlin.Array<out T>.associateWith(valueSelector: (T) -> V): Map<T, V> { val result = mutableMapOf<T, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun <T> kotlin.Array<out T>.partition(predicate: (T) -> Boolean): Pair<List<T>, List<T>> { val yes = mutableListOf<T>(); val no = mutableListOf<T>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <T> kotlin.Array<out T>.find(predicate: (T) -> Boolean): T? {
    for (item in this) {
        if (predicate(item)) return item
    }
    return null
}
public inline fun <T> kotlin.Array<out T>.indexOfFirst(predicate: (T) -> Boolean): Int {
    var index = 0
    val size = this.size
    while (index < size) {
        if (predicate(this[index])) return index
        index++
    }
    return -1
}
inline fun <T, R> kotlin.Array<out T>.map(transform: (T) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun <T> kotlin.Array<out T>.filter(predicate: (T) -> Boolean): List<T> { val result = mutableListOf<T>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun <T> kotlin.Array<out T>.forEach(action: (T) -> Unit): Unit { for (item in this) action(item) }
inline fun <T> kotlin.Array<out T>.sumBy(selector: (T) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun <T> kotlin.Array<out T>.sumByDouble(selector: (T) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline infix fun <T, R> kotlin.Array<out T>.zip(other: Iterable<R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> kotlin.Array<out T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <T, R> kotlin.Array<out T>.zip(other: kotlin.Array<out R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> kotlin.Array<out T>.zip(other: kotlin.Array<out R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }

public inline fun <reified R> Iterable<*>.filterIsInstance(): List<R> {
    val result = mutableListOf<R>()
    for (element in this) {
        if (element is R) result.add(element)
    }
    return result
}

public inline fun <T> List<T>.indexOfFirst(predicate: (T) -> Boolean): Int {
    var index = 0
    for (element in this) {
        if (predicate(element)) return index
        index++
    }
    return -1
}

public inline fun <T> List<T>.indexOfLast(predicate: (T) -> Boolean): Int {
    val cursor = listIterator(size)
    while (cursor.hasPrevious()) {
        val element = cursor.previous()
        if (predicate(element)) return cursor.nextIndex()
    }
    return -1
}

public inline fun <T> Iterable<T>.indexOfFirst(predicate: (T) -> Boolean): Int {
    var index = 0
    for (element in this) {
        if (predicate(element)) return index
        index++
    }
    return -1
}

public inline fun <T> Iterable<T>.indexOfLast(predicate: (T) -> Boolean): Int {
    var index = 0
    var result = -1
    for (element in this) {
        if (predicate(element)) result = index
        index++
    }
    return result
}
