package kotlin.collections

public inline fun <K, V, R> Map<out K, V>.flatMap(transform: (Map.Entry<K, V>) -> Iterable<R>): List<R> {
    val result = mutableListOf<R>()
    for (entry in this.entries) {
        for (element in transform(entry)) {
            result.add(element)
        }
    }
    return result
}

@SinceKotlin("1.4")
@OptIn(kotlin.experimental.ExperimentalTypeInference::class)
@OverloadResolutionByLambdaReturnType
@kotlin.jvm.JvmName("flatMapSequence")
public inline fun <K, V, R> Map<out K, V>.flatMap(transform: (Map.Entry<K, V>) -> Sequence<R>): List<R> {
    val result = mutableListOf<R>()
    for (entry in this.entries) {
        for (element in transform(entry)) {
            result.add(element)
        }
    }
    return result
}
