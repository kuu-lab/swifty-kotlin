package kotlin.collections
fun <T> Iterable<T>.isEmpty(): Boolean {
    if (this is Collection<*>) return (this as Collection<*>).isEmpty()
    return !iterator().hasNext()
}
fun <T> Iterable<T>.isNotEmpty(): Boolean {
    if (this is Collection<*>) return !(this as Collection<*>).isEmpty()
    return iterator().hasNext()
}
fun <T> Iterable<T>.any(): Boolean {
    if (this is Collection<*>) return !(this as Collection<*>).isEmpty()
    return iterator().hasNext()
}
inline fun <T> Iterable<T>.any(predicate: (T) -> Boolean): Boolean {
    for (element in this) if (predicate(element)) return true
    return false
}
inline fun <T> Iterable<T>.all(predicate: (T) -> Boolean): Boolean {
    for (element in this) if (!predicate(element)) return false
    return true
}
fun <T> Iterable<T>.none(): Boolean {
    if (this is Collection<*>) return (this as Collection<*>).isEmpty()
    return !iterator().hasNext()
}
inline fun <T> Iterable<T>.none(predicate: (T) -> Boolean): Boolean {
    if (this is Collection<*> && (this as Collection<*>).isEmpty()) return true
    for (element in this) if (predicate(element)) return false
    return true
}
inline fun <T, K> Iterable<T>.groupBy(keySelector: (T) -> K): Map<K, List<T>> { val result = mutableMapOf<K, MutableList<T>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<T>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <T, K, V> Iterable<T>.groupBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <T, K, V> Iterable<T>.associate(transform: (T) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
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
inline fun <T, K> Iterable<T>.associateBy(keySelector: (T) -> K): Map<K, T> { val result = mutableMapOf<K, T>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <T, K, V> Iterable<T>.associateBy(keySelector: (T) -> K, valueTransform: (T) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <T, V> Iterable<T>.associateWith(valueSelector: (T) -> V): Map<T, V> { val result = mutableMapOf<T, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun <T> Iterable<T>.partition(predicate: (T) -> Boolean): Pair<List<T>, List<T>> { val yes = mutableListOf<T>(); val no = mutableListOf<T>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <T, R> Iterable<T>.map(transform: (T) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun <T, R, C : MutableCollection<in R>> Iterable<T>.mapTo(destination: C, transform: (T) -> R): C {
    for (item in this) destination.add(transform(item))
    return destination
}
inline fun <T, R> Iterable<T>.mapIndexed(transform: (Int, T) -> R): List<R> { val result = mutableListOf<R>(); var index = 0; for (item in this) { result.add(transform(index, item)); index++ }; return result }
inline fun <T, R: Any> Iterable<T>.mapNotNull(transform: (T) -> R?): List<R> { val result = mutableListOf<R>(); for (item in this) { val mapped = transform(item); if (mapped != null) result.add(mapped) }; return result }
fun <T: Any> Iterable<T?>.filterNotNull(): List<T> { val result = mutableListOf<T>(); for (item in this) if (item != null) result.add(item); return result }
inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Iterable<R>): List<R> { val result = mutableListOf<R>(); for (item in this) { val iterator = transform(item).iterator(); while (iterator.hasNext()) result.add(iterator.next()) }; return result }
inline fun <T, K> Iterable<T>.distinctBy(selector: (T) -> K): List<T> { val result = mutableListOf<T>(); val seen = mutableSetOf<K>(); for (item in this) if (seen.add(selector(item))) result.add(item); return result }
inline fun <T> Iterable<T>.filter(predicate: (T) -> Boolean): List<T> { val result = mutableListOf<T>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun <T> Iterable<T>.filterNot(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (item in this) if (!predicate(item)) result.add(item)
    return result
}
inline fun <T> Iterable<T>.forEach(action: (T) -> Unit): Unit { for (item in this) action(item) }
inline fun <T> Iterable<T>.forEachIndexed(action: (Int, T) -> Unit) {
    var index = 0
    for (item in this) {
        if (index < 0) throw ArithmeticException("Index overflow has happened.")
        action(index++, item)
    }
}
inline fun <T, R> Iterable<T>.fold(initial: R, operation: (R, T) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <T> Iterable<T>.sumBy(selector: (T) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun <T> Iterable<T>.sumByDouble(selector: (T) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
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
inline fun <T, R> kotlin.Array<out T>.fold(initial: R, operation: (R, T) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <T> kotlin.Array<out T>.sumBy(selector: (T) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ByteArray.sumBy(selector: (Byte) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ShortArray.sumBy(selector: (Short) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.IntArray.sumBy(selector: (Int) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.LongArray.sumBy(selector: (Long) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.FloatArray.sumBy(selector: (Float) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.DoubleArray.sumBy(selector: (Double) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.BooleanArray.sumBy(selector: (Boolean) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.CharArray.sumBy(selector: (Char) -> Int): Int { var sum = 0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UByteArray.sumBy(selector: (UByte) -> UInt): UInt { var sum = 0u; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UShortArray.sumBy(selector: (UShort) -> UInt): UInt { var sum = 0u; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UIntArray.sumBy(selector: (UInt) -> UInt): UInt { var sum = 0u; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ULongArray.sumBy(selector: (ULong) -> UInt): UInt { var sum = 0u; for (item in this) sum += selector(item); return sum }
inline fun <T> kotlin.Array<out T>.sumByDouble(selector: (T) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ByteArray.sumByDouble(selector: (Byte) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ShortArray.sumByDouble(selector: (Short) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.IntArray.sumByDouble(selector: (Int) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.LongArray.sumByDouble(selector: (Long) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.FloatArray.sumByDouble(selector: (Float) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.DoubleArray.sumByDouble(selector: (Double) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.BooleanArray.sumByDouble(selector: (Boolean) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.CharArray.sumByDouble(selector: (Char) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UByteArray.sumByDouble(selector: (UByte) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UShortArray.sumByDouble(selector: (UShort) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.UIntArray.sumByDouble(selector: (UInt) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun kotlin.ULongArray.sumByDouble(selector: (ULong) -> Double): Double { var sum = 0.0; for (item in this) sum += selector(item); return sum }
inline fun <K> kotlin.IntArray.groupBy(keySelector: (Int) -> K): Map<K, List<Int>> { val result = mutableMapOf<K, MutableList<Int>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Int>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.IntArray.groupBy(keySelector: (Int) -> K, valueTransform: (Int) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.IntArray.associate(transform: (Int) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.IntArray.associateBy(keySelector: (Int) -> K): Map<K, Int> { val result = mutableMapOf<K, Int>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.IntArray.associateBy(keySelector: (Int) -> K, valueTransform: (Int) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.IntArray.associateWith(valueSelector: (Int) -> V): Map<Int, V> { val result = mutableMapOf<Int, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.IntArray.partition(predicate: (Int) -> Boolean): Pair<List<Int>, List<Int>> { val yes = mutableListOf<Int>(); val no = mutableListOf<Int>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.IntArray.map(transform: (Int) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.IntArray.filter(predicate: (Int) -> Boolean): List<Int> { val result = mutableListOf<Int>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.IntArray.forEach(action: (Int) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.IntArray.fold(initial: R, operation: (R, Int) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <R> kotlin.IntArray.foldIndexed(initial: R, operation: (index: Int, acc: R, Int) -> R): R {
    var index = 0
    var accumulator = initial
    for (element in this) accumulator = operation(index++, accumulator, element)
    return accumulator
}
inline fun <K> kotlin.LongArray.groupBy(keySelector: (Long) -> K): Map<K, List<Long>> { val result = mutableMapOf<K, MutableList<Long>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Long>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.LongArray.groupBy(keySelector: (Long) -> K, valueTransform: (Long) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.LongArray.associate(transform: (Long) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.LongArray.associateBy(keySelector: (Long) -> K): Map<K, Long> { val result = mutableMapOf<K, Long>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.LongArray.associateBy(keySelector: (Long) -> K, valueTransform: (Long) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.LongArray.associateWith(valueSelector: (Long) -> V): Map<Long, V> { val result = mutableMapOf<Long, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.LongArray.partition(predicate: (Long) -> Boolean): Pair<List<Long>, List<Long>> { val yes = mutableListOf<Long>(); val no = mutableListOf<Long>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.LongArray.map(transform: (Long) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.LongArray.filter(predicate: (Long) -> Boolean): List<Long> { val result = mutableListOf<Long>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.LongArray.forEach(action: (Long) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.LongArray.fold(initial: R, operation: (R, Long) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.FloatArray.groupBy(keySelector: (Float) -> K): Map<K, List<Float>> { val result = mutableMapOf<K, MutableList<Float>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Float>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.FloatArray.groupBy(keySelector: (Float) -> K, valueTransform: (Float) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.FloatArray.associate(transform: (Float) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.FloatArray.associateBy(keySelector: (Float) -> K): Map<K, Float> { val result = mutableMapOf<K, Float>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.FloatArray.associateBy(keySelector: (Float) -> K, valueTransform: (Float) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.FloatArray.associateWith(valueSelector: (Float) -> V): Map<Float, V> { val result = mutableMapOf<Float, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.FloatArray.partition(predicate: (Float) -> Boolean): Pair<List<Float>, List<Float>> { val yes = mutableListOf<Float>(); val no = mutableListOf<Float>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.FloatArray.map(transform: (Float) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.FloatArray.filter(predicate: (Float) -> Boolean): List<Float> { val result = mutableListOf<Float>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.FloatArray.forEach(action: (Float) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.FloatArray.fold(initial: R, operation: (R, Float) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.DoubleArray.groupBy(keySelector: (Double) -> K): Map<K, List<Double>> { val result = mutableMapOf<K, MutableList<Double>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Double>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.DoubleArray.groupBy(keySelector: (Double) -> K, valueTransform: (Double) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.DoubleArray.associate(transform: (Double) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.DoubleArray.associateBy(keySelector: (Double) -> K): Map<K, Double> { val result = mutableMapOf<K, Double>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.DoubleArray.associateBy(keySelector: (Double) -> K, valueTransform: (Double) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.DoubleArray.associateWith(valueSelector: (Double) -> V): Map<Double, V> { val result = mutableMapOf<Double, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.DoubleArray.partition(predicate: (Double) -> Boolean): Pair<List<Double>, List<Double>> { val yes = mutableListOf<Double>(); val no = mutableListOf<Double>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.DoubleArray.map(transform: (Double) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.DoubleArray.filter(predicate: (Double) -> Boolean): List<Double> { val result = mutableListOf<Double>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.DoubleArray.forEach(action: (Double) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.DoubleArray.fold(initial: R, operation: (R, Double) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.BooleanArray.groupBy(keySelector: (Boolean) -> K): Map<K, List<Boolean>> { val result = mutableMapOf<K, MutableList<Boolean>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Boolean>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.BooleanArray.groupBy(keySelector: (Boolean) -> K, valueTransform: (Boolean) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.BooleanArray.associate(transform: (Boolean) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.BooleanArray.associateBy(keySelector: (Boolean) -> K): Map<K, Boolean> { val result = mutableMapOf<K, Boolean>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.BooleanArray.associateBy(keySelector: (Boolean) -> K, valueTransform: (Boolean) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.BooleanArray.associateWith(valueSelector: (Boolean) -> V): Map<Boolean, V> { val result = mutableMapOf<Boolean, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.BooleanArray.partition(predicate: (Boolean) -> Boolean): Pair<List<Boolean>, List<Boolean>> { val yes = mutableListOf<Boolean>(); val no = mutableListOf<Boolean>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.BooleanArray.map(transform: (Boolean) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.BooleanArray.filter(predicate: (Boolean) -> Boolean): List<Boolean> { val result = mutableListOf<Boolean>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.BooleanArray.forEach(action: (Boolean) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.BooleanArray.fold(initial: R, operation: (R, Boolean) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.CharArray.groupBy(keySelector: (Char) -> K): Map<K, List<Char>> { val result = mutableMapOf<K, MutableList<Char>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Char>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.CharArray.groupBy(keySelector: (Char) -> K, valueTransform: (Char) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.CharArray.associate(transform: (Char) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.CharArray.associateBy(keySelector: (Char) -> K): Map<K, Char> { val result = mutableMapOf<K, Char>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.CharArray.associateBy(keySelector: (Char) -> K, valueTransform: (Char) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.CharArray.associateWith(valueSelector: (Char) -> V): Map<Char, V> { val result = mutableMapOf<Char, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.CharArray.partition(predicate: (Char) -> Boolean): Pair<List<Char>, List<Char>> { val yes = mutableListOf<Char>(); val no = mutableListOf<Char>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.CharArray.map(transform: (Char) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.CharArray.filter(predicate: (Char) -> Boolean): List<Char> { val result = mutableListOf<Char>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.CharArray.forEach(action: (Char) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.CharArray.fold(initial: R, operation: (R, Char) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.ByteArray.groupBy(keySelector: (Byte) -> K): Map<K, List<Byte>> { val result = mutableMapOf<K, MutableList<Byte>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Byte>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.ByteArray.groupBy(keySelector: (Byte) -> K, valueTransform: (Byte) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.ByteArray.associate(transform: (Byte) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.ByteArray.associateBy(keySelector: (Byte) -> K): Map<K, Byte> { val result = mutableMapOf<K, Byte>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.ByteArray.associateBy(keySelector: (Byte) -> K, valueTransform: (Byte) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.ByteArray.associateWith(valueSelector: (Byte) -> V): Map<Byte, V> { val result = mutableMapOf<Byte, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.ByteArray.partition(predicate: (Byte) -> Boolean): Pair<List<Byte>, List<Byte>> { val yes = mutableListOf<Byte>(); val no = mutableListOf<Byte>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.ByteArray.map(transform: (Byte) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.ByteArray.filter(predicate: (Byte) -> Boolean): List<Byte> { val result = mutableListOf<Byte>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.ByteArray.forEach(action: (Byte) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.ByteArray.fold(initial: R, operation: (R, Byte) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.ShortArray.groupBy(keySelector: (Short) -> K): Map<K, List<Short>> { val result = mutableMapOf<K, MutableList<Short>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<Short>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.ShortArray.groupBy(keySelector: (Short) -> K, valueTransform: (Short) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.ShortArray.associate(transform: (Short) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.ShortArray.associateBy(keySelector: (Short) -> K): Map<K, Short> { val result = mutableMapOf<K, Short>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.ShortArray.associateBy(keySelector: (Short) -> K, valueTransform: (Short) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.ShortArray.associateWith(valueSelector: (Short) -> V): Map<Short, V> { val result = mutableMapOf<Short, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.ShortArray.partition(predicate: (Short) -> Boolean): Pair<List<Short>, List<Short>> { val yes = mutableListOf<Short>(); val no = mutableListOf<Short>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.ShortArray.map(transform: (Short) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.ShortArray.filter(predicate: (Short) -> Boolean): List<Short> { val result = mutableListOf<Short>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.ShortArray.forEach(action: (Short) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.ShortArray.fold(initial: R, operation: (R, Short) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.UIntArray.groupBy(keySelector: (UInt) -> K): Map<K, List<UInt>> { val result = mutableMapOf<K, MutableList<UInt>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<UInt>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.UIntArray.groupBy(keySelector: (UInt) -> K, valueTransform: (UInt) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.UIntArray.associate(transform: (UInt) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.UIntArray.associateBy(keySelector: (UInt) -> K): Map<K, UInt> { val result = mutableMapOf<K, UInt>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.UIntArray.associateBy(keySelector: (UInt) -> K, valueTransform: (UInt) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.UIntArray.associateWith(valueSelector: (UInt) -> V): Map<UInt, V> { val result = mutableMapOf<UInt, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.UIntArray.partition(predicate: (UInt) -> Boolean): Pair<List<UInt>, List<UInt>> { val yes = mutableListOf<UInt>(); val no = mutableListOf<UInt>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.UIntArray.map(transform: (UInt) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.UIntArray.filter(predicate: (UInt) -> Boolean): List<UInt> { val result = mutableListOf<UInt>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.UIntArray.forEach(action: (UInt) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.UIntArray.fold(initial: R, operation: (R, UInt) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.ULongArray.groupBy(keySelector: (ULong) -> K): Map<K, List<ULong>> { val result = mutableMapOf<K, MutableList<ULong>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<ULong>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.ULongArray.groupBy(keySelector: (ULong) -> K, valueTransform: (ULong) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.ULongArray.associate(transform: (ULong) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.ULongArray.associateBy(keySelector: (ULong) -> K): Map<K, ULong> { val result = mutableMapOf<K, ULong>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.ULongArray.associateBy(keySelector: (ULong) -> K, valueTransform: (ULong) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.ULongArray.associateWith(valueSelector: (ULong) -> V): Map<ULong, V> { val result = mutableMapOf<ULong, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.ULongArray.partition(predicate: (ULong) -> Boolean): Pair<List<ULong>, List<ULong>> { val yes = mutableListOf<ULong>(); val no = mutableListOf<ULong>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.ULongArray.map(transform: (ULong) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.ULongArray.filter(predicate: (ULong) -> Boolean): List<ULong> { val result = mutableListOf<ULong>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.ULongArray.forEach(action: (ULong) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.ULongArray.fold(initial: R, operation: (R, ULong) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.UByteArray.groupBy(keySelector: (UByte) -> K): Map<K, List<UByte>> { val result = mutableMapOf<K, MutableList<UByte>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<UByte>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.UByteArray.groupBy(keySelector: (UByte) -> K, valueTransform: (UByte) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.UByteArray.associate(transform: (UByte) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.UByteArray.associateBy(keySelector: (UByte) -> K): Map<K, UByte> { val result = mutableMapOf<K, UByte>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.UByteArray.associateBy(keySelector: (UByte) -> K, valueTransform: (UByte) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.UByteArray.associateWith(valueSelector: (UByte) -> V): Map<UByte, V> { val result = mutableMapOf<UByte, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.UByteArray.partition(predicate: (UByte) -> Boolean): Pair<List<UByte>, List<UByte>> { val yes = mutableListOf<UByte>(); val no = mutableListOf<UByte>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.UByteArray.map(transform: (UByte) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.UByteArray.filter(predicate: (UByte) -> Boolean): List<UByte> { val result = mutableListOf<UByte>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.UByteArray.forEach(action: (UByte) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.UByteArray.fold(initial: R, operation: (R, UByte) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline fun <K> kotlin.UShortArray.groupBy(keySelector: (UShort) -> K): Map<K, List<UShort>> { val result = mutableMapOf<K, MutableList<UShort>>(); for (item in this) { val key = keySelector(item); val list = result[key]; if (list == null) { val created = mutableListOf<UShort>(); result[key] = created; created.add(item) } else list.add(item) }; return result }
inline fun <K, V> kotlin.UShortArray.groupBy(keySelector: (UShort) -> K, valueTransform: (UShort) -> V): Map<K, List<V>> { val result = mutableMapOf<K, MutableList<V>>(); for (item in this) { val key = keySelector(item); var list = result[key]; if (list == null) { list = mutableListOf<V>(); result[key] = list }; list.add(valueTransform(item)) }; return result }
inline fun <K, V> kotlin.UShortArray.associate(transform: (UShort) -> Pair<K, V>): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val pair = transform(item); result[pair.first] = pair.second }; return result }
inline fun <K> kotlin.UShortArray.associateBy(keySelector: (UShort) -> K): Map<K, UShort> { val result = mutableMapOf<K, UShort>(); for (item in this) result[keySelector(item)] = item; return result }
inline fun <K, V> kotlin.UShortArray.associateBy(keySelector: (UShort) -> K, valueTransform: (UShort) -> V): Map<K, V> { val result = mutableMapOf<K, V>(); for (item in this) { val key = keySelector(item); result[key] = valueTransform(item) }; return result }
inline fun <V> kotlin.UShortArray.associateWith(valueSelector: (UShort) -> V): Map<UShort, V> { val result = mutableMapOf<UShort, V>(); for (item in this) result[item] = valueSelector(item); return result }
inline fun kotlin.UShortArray.partition(predicate: (UShort) -> Boolean): Pair<List<UShort>, List<UShort>> { val yes = mutableListOf<UShort>(); val no = mutableListOf<UShort>(); for (item in this) { if (predicate(item)) yes.add(item) else no.add(item) }; return Pair(yes, no) }
inline fun <R> kotlin.UShortArray.map(transform: (UShort) -> R): List<R> { val result = mutableListOf<R>(); for (item in this) result.add(transform(item)); return result }
inline fun kotlin.UShortArray.filter(predicate: (UShort) -> Boolean): List<UShort> { val result = mutableListOf<UShort>(); for (item in this) if (predicate(item)) result.add(item); return result }
inline fun kotlin.UShortArray.forEach(action: (UShort) -> Unit): Unit { for (item in this) action(item) }
inline fun <R> kotlin.UShortArray.fold(initial: R, operation: (R, UShort) -> R): R { var result = initial; for (item in this) result = operation(result, item); return result }
inline infix fun <T, R> Iterable<T>.zip(other: Iterable<R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); val leftIterator = this.iterator(); val iterator = other.iterator(); while (leftIterator.hasNext() && !(!iterator.hasNext())) { val left = leftIterator.next(); val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> Iterable<T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); val leftIterator = this.iterator(); val iterator = other.iterator(); while (leftIterator.hasNext() && !(!iterator.hasNext())) { val left = leftIterator.next(); val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <T, R> Iterable<T>.zip(other: kotlin.Array<out R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> Iterable<T>.zip(other: kotlin.Array<out R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <T, R> kotlin.Array<out T>.zip(other: Iterable<R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> kotlin.Array<out T>.zip(other: Iterable<R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <T, R> kotlin.Array<out T>.zip(other: kotlin.Array<out R>): List<Pair<T, R>> { val result = mutableListOf<Pair<T, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <T, R, V> kotlin.Array<out T>.zip(other: kotlin.Array<out R>, transform: (T, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.IntArray.zip(other: Iterable<R>): List<Pair<Int, R>> { val result = mutableListOf<Pair<Int, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.IntArray.zip(other: Iterable<R>, transform: (Int, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.IntArray.zip(other: kotlin.Array<out R>): List<Pair<Int, R>> { val result = mutableListOf<Pair<Int, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.IntArray.zip(other: kotlin.Array<out R>, transform: (Int, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.LongArray.zip(other: Iterable<R>): List<Pair<Long, R>> { val result = mutableListOf<Pair<Long, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.LongArray.zip(other: Iterable<R>, transform: (Long, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.LongArray.zip(other: kotlin.Array<out R>): List<Pair<Long, R>> { val result = mutableListOf<Pair<Long, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.LongArray.zip(other: kotlin.Array<out R>, transform: (Long, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.FloatArray.zip(other: Iterable<R>): List<Pair<Float, R>> { val result = mutableListOf<Pair<Float, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.FloatArray.zip(other: Iterable<R>, transform: (Float, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.FloatArray.zip(other: kotlin.Array<out R>): List<Pair<Float, R>> { val result = mutableListOf<Pair<Float, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.FloatArray.zip(other: kotlin.Array<out R>, transform: (Float, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.DoubleArray.zip(other: Iterable<R>): List<Pair<Double, R>> { val result = mutableListOf<Pair<Double, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.DoubleArray.zip(other: Iterable<R>, transform: (Double, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.DoubleArray.zip(other: kotlin.Array<out R>): List<Pair<Double, R>> { val result = mutableListOf<Pair<Double, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.DoubleArray.zip(other: kotlin.Array<out R>, transform: (Double, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.BooleanArray.zip(other: Iterable<R>): List<Pair<Boolean, R>> { val result = mutableListOf<Pair<Boolean, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.BooleanArray.zip(other: Iterable<R>, transform: (Boolean, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.BooleanArray.zip(other: kotlin.Array<out R>): List<Pair<Boolean, R>> { val result = mutableListOf<Pair<Boolean, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.BooleanArray.zip(other: kotlin.Array<out R>, transform: (Boolean, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.CharArray.zip(other: Iterable<R>): List<Pair<Char, R>> { val result = mutableListOf<Pair<Char, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.CharArray.zip(other: Iterable<R>, transform: (Char, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.CharArray.zip(other: kotlin.Array<out R>): List<Pair<Char, R>> { val result = mutableListOf<Pair<Char, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.CharArray.zip(other: kotlin.Array<out R>, transform: (Char, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ByteArray.zip(other: Iterable<R>): List<Pair<Byte, R>> { val result = mutableListOf<Pair<Byte, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ByteArray.zip(other: Iterable<R>, transform: (Byte, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ByteArray.zip(other: kotlin.Array<out R>): List<Pair<Byte, R>> { val result = mutableListOf<Pair<Byte, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ByteArray.zip(other: kotlin.Array<out R>, transform: (Byte, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ShortArray.zip(other: Iterable<R>): List<Pair<Short, R>> { val result = mutableListOf<Pair<Short, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ShortArray.zip(other: Iterable<R>, transform: (Short, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ShortArray.zip(other: kotlin.Array<out R>): List<Pair<Short, R>> { val result = mutableListOf<Pair<Short, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ShortArray.zip(other: kotlin.Array<out R>, transform: (Short, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UIntArray.zip(other: Iterable<R>): List<Pair<UInt, R>> { val result = mutableListOf<Pair<UInt, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UIntArray.zip(other: Iterable<R>, transform: (UInt, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UIntArray.zip(other: kotlin.Array<out R>): List<Pair<UInt, R>> { val result = mutableListOf<Pair<UInt, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UIntArray.zip(other: kotlin.Array<out R>, transform: (UInt, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ULongArray.zip(other: Iterable<R>): List<Pair<ULong, R>> { val result = mutableListOf<Pair<ULong, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ULongArray.zip(other: Iterable<R>, transform: (ULong, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.ULongArray.zip(other: kotlin.Array<out R>): List<Pair<ULong, R>> { val result = mutableListOf<Pair<ULong, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.ULongArray.zip(other: kotlin.Array<out R>, transform: (ULong, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UByteArray.zip(other: Iterable<R>): List<Pair<UByte, R>> { val result = mutableListOf<Pair<UByte, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UByteArray.zip(other: Iterable<R>, transform: (UByte, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UByteArray.zip(other: kotlin.Array<out R>): List<Pair<UByte, R>> { val result = mutableListOf<Pair<UByte, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UByteArray.zip(other: kotlin.Array<out R>, transform: (UByte, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UShortArray.zip(other: Iterable<R>): List<Pair<UShort, R>> { val result = mutableListOf<Pair<UShort, R>>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UShortArray.zip(other: Iterable<R>, transform: (UShort, R) -> V): List<V> { val result = mutableListOf<V>(); val iterator = other.iterator(); for (left in this) { if (!iterator.hasNext()) break; val right = iterator.next(); result.add(transform(left, right)) }; return result }
inline infix fun <R> kotlin.UShortArray.zip(other: kotlin.Array<out R>): List<Pair<UShort, R>> { val result = mutableListOf<Pair<UShort, R>>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(Pair(left, right)) }; return result }
inline fun <R, V> kotlin.UShortArray.zip(other: kotlin.Array<out R>, transform: (UShort, R) -> V): List<V> { val result = mutableListOf<V>(); var index = 0; for (left in this) { if (index >= other.size) break; val right = other[index]; index++; result.add(transform(left, right)) }; return result }
inline fun <T, R> Iterable<T>.zipWithNext(transform: (T, T) -> R): List<R> {
    val result = mutableListOf<R>(); val iterator = this.iterator(); if (!iterator.hasNext()) return emptyList()
    var previous = iterator.next(); while (iterator.hasNext()) { val current = iterator.next(); result.add(transform(previous, current)); previous = current }; return result
}
inline fun <T> Iterable<T>.zipWithNext(): List<Pair<T, T>> = zipWithNext { a, b -> Pair(a, b) }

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
