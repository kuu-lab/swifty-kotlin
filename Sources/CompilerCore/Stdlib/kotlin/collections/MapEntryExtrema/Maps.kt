package kotlin.collections

@kotlin.internal.InlineOnly
public inline fun <K, V, R : Comparable<R>> Map<out K, V>.maxByOrNull(
    selector: (Map.Entry<K, V>) -> R
): Map.Entry<K, V>? =
    (entries as Iterable<Map.Entry<K, V>>).maxByOrNull(selector)

@kotlin.internal.InlineOnly
public inline fun <K, V, R : Comparable<R>> Map<out K, V>.minByOrNull(
    selector: (Map.Entry<K, V>) -> R
): Map.Entry<K, V>? =
    (entries as Iterable<Map.Entry<K, V>>).minByOrNull(selector)

@SinceKotlin("1.4")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.maxWithOrNull(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V>? {
    return entries.maxWithOrNull(comparator)
}

@SinceKotlin("1.4")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.minWithOrNull(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V>? {
    return entries.minWithOrNull(comparator)
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("maxWithOrThrow")
@Suppress("CONFLICTING_OVERLOADS")
@kotlin.internal.InlineOnly
public inline fun <K, V> Map<out K, V>.maxWith(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V> {
    return entries.maxWith(comparator)
}

@SinceKotlin("1.7")
@kotlin.jvm.JvmName("minWithOrThrow")
@kotlin.internal.InlineOnly
@Suppress("CONFLICTING_OVERLOADS")
public inline fun <K, V> Map<out K, V>.minWith(
    comparator: Comparator<in Map.Entry<K, V>>
): Map.Entry<K, V> {
    return entries.minWith(comparator)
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
