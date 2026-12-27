package kotlin.collections

@kotlin.internal.InlineOnly
public inline fun <K, V, R : Comparable<R>> Map<out K, V>.maxByOrNull(
    selector: (Map.Entry<K, V>) -> R
): Map.Entry<K, V>? {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) return null
    var maxEntry = iterator.next()
    if (!iterator.hasNext()) return maxEntry
    var maxValue = selector(maxEntry)
    while (iterator.hasNext()) {
        val entry = iterator.next()
        val value = selector(entry)
        if (maxValue < value) {
            maxEntry = entry
            maxValue = value
        }
    }
    return maxEntry
}

@kotlin.internal.InlineOnly
public inline fun <K, V, R : Comparable<R>> Map<out K, V>.minByOrNull(
    selector: (Map.Entry<K, V>) -> R
): Map.Entry<K, V>? {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) return null
    var minEntry = iterator.next()
    if (!iterator.hasNext()) return minEntry
    var minValue = selector(minEntry)
    while (iterator.hasNext()) {
        val entry = iterator.next()
        val value = selector(entry)
        if (minValue > value) {
            minEntry = entry
            minValue = value
        }
    }
    return minEntry
}

@SinceKotlin("1.4")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.maxWithOrNull(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V>? {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) return null
    var maxEntry = iterator.next()
    while (iterator.hasNext()) {
        val entry = iterator.next()
        if (comparator.compare(maxEntry, entry) < 0) maxEntry = entry
    }
    return maxEntry
}

@SinceKotlin("1.4")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.minWithOrNull(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V>? {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) return null
    var minEntry = iterator.next()
    while (iterator.hasNext()) {
        val entry = iterator.next()
        if (comparator.compare(minEntry, entry) > 0) minEntry = entry
    }
    return minEntry
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxWithOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.maxWith(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V> {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var maxEntry = iterator.next()
    while (iterator.hasNext()) {
        val entry = iterator.next()
        if (comparator.compare(maxEntry, entry) < 0) maxEntry = entry
    }
    return maxEntry
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minWithOrThrow")
@kotlin.internal.InlineOnly
@Suppress("CONFLICTING_OVERLOADS")
public inline fun <K, V> Map<out K, V>.minWith(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V> {
    val iterator = this.entries.iterator()
    if (!iterator.hasNext()) throw NoSuchElementException()
    var minEntry = iterator.next()
    while (iterator.hasNext()) {
        val entry = iterator.next()
        if (comparator.compare(minEntry, entry) > 0) minEntry = entry
    }
    return minEntry
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <K, V, R> Map<out K, V>.maxOfWith(
    comparator: Comparator<in R>,
    selector: (Map.Entry<K, V>) -> R
): R =
    (entries as Iterable<Map.Entry<K, V>>).maxOfWith(comparator, selector)

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <K, V, R> Map<out K, V>.maxOfWithOrNull(
    comparator: Comparator<in R>,
    selector: (Map.Entry<K, V>) -> R
): R? =
    (entries as Iterable<Map.Entry<K, V>>).maxOfWithOrNull(comparator, selector)

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <K, V, R> Map<out K, V>.minOfWith(
    comparator: Comparator<in R>,
    selector: (Map.Entry<K, V>) -> R
): R =
    (entries as Iterable<Map.Entry<K, V>>).minOfWith(comparator, selector)

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.internal.InlineOnly
public inline fun <K, V, R> Map<out K, V>.minOfWithOrNull(
    comparator: Comparator<in R>,
    selector: (Map.Entry<K, V>) -> R
): R? =
    (entries as Iterable<Map.Entry<K, V>>).minOfWithOrNull(comparator, selector)
